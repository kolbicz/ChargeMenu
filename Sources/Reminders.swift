import AVFoundation
import CoreGraphics
import IOKit
import IOKit.pwr_mgt
import UserNotifications

// IOKit power messages (IOMessage.h); the C macros are not imported into Swift.
private let kMsgCanSystemSleep: UInt32 = 0xE000_0270
private let kMsgSystemWillSleep: UInt32 = 0xE000_0280
private let kMsgSystemWillNotSleep: UInt32 = 0xE000_0290

/// Low-battery notifications, plus a spoken reminder when the Mac is manually put to sleep.
///
/// Automatic (idle) sleep is never blocked or delayed: the system asks permission for it with
/// "can sleep", which is always granted immediately. A sleep the user forces (Apple menu, power
/// button, lid) skips that question and goes straight to "will sleep" — that is how the two are
/// told apart. A forced sleep cannot be cancelled, only held for a few seconds while we speak.
final class Reminders: NSObject, UNUserNotificationCenterDelegate, AVSpeechSynthesizerDelegate {
    static let shared = Reminders()

    static let defaultThreshold = 15

    /// UserDefaults key holding the threshold for a kind of device, e.g. "lowThresholdMouse".
    static func thresholdKey(_ kind: DeviceBattery.Kind) -> String {
        "lowThreshold" + kind.rawValue.capitalized
    }

    /// Percent at or below which this device counts as low; chosen per device kind in the menu.
    /// For testing, any value can be forced, e.g.
    /// `defaults write com.kolbicz.ChargeMenu lowThresholdMouse -int 90`.
    func threshold(for device: DeviceBattery) -> Int {
        let value = UserDefaults.standard.integer(forKey: Self.thresholdKey(device.kind))
        return value > 0 ? value : Self.defaultThreshold
    }

    private func isLow(_ device: DeviceBattery) -> Bool { device.percent <= threshold(for: device) }

    private var notifyLow: Bool { UserDefaults.standard.bool(forKey: "notifyLow") }
    private var remindOnSleep: Bool { UserDefaults.standard.bool(forKey: "remindOnSleep") }

    private var alreadyNotified: Set<String> = []
    private var rootPort: io_connect_t = 0
    private var notifyPort: IONotificationPortRef?
    private var notifier: io_object_t = 0
    private var idleSleepAskedAt: Date?
    private var heldSleepID: Int?
    private let speech = AVSpeechSynthesizer()

    private override init() {
        super.init()
        migrateSharedThreshold()
        UNUserNotificationCenter.current().delegate = self
        speech.delegate = self

        rootPort = IORegisterForSystemPower(nil, &notifyPort, { _, _, messageType, argument in
            Reminders.shared.handlePower(messageType, id: Int(bitPattern: argument))
        }, &notifier)
        if rootPort != 0, let notifyPort {
            CFRunLoopAddSource(CFRunLoopGetMain(),
                               IONotificationPortGetRunLoopSource(notifyPort).takeUnretainedValue(),
                               .commonModes)
        }
    }

    /// Earlier versions had one threshold for all devices; carry it over to each kind.
    private func migrateSharedThreshold() {
        let defaults = UserDefaults.standard
        let shared = defaults.integer(forKey: "lowThreshold")
        guard shared > 0 else { return }
        for kind in [DeviceBattery.Kind.mouse, .keyboard, .other] where defaults.object(forKey: Self.thresholdKey(kind)) == nil {
            defaults.set(shared, forKey: Self.thresholdKey(kind))
        }
        defaults.removeObject(forKey: "lowThreshold")
    }

    func requestAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    // MARK: Low-battery notification

    /// Notifies once per device each time it drops to its threshold.
    func checkLow(_ batteries: [DeviceBattery]) {
        for device in batteries {
            if !isLow(device) {
                alreadyNotified.remove(device.id)
            } else if notifyLow, !alreadyNotified.contains(device.id) {
                alreadyNotified.insert(device.id)
                notify(id: "low-\(device.id)", title: String(localized: "Low Battery"),
                       body: String(localized: "\(device.name) is at \(device.percent)%."))
            }
        }
    }

    private func notify(id: String, title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    // MARK: Sleep reminder

    private func handlePower(_ message: UInt32, id: Int) {
        switch message {
        case kMsgCanSystemSleep:
            // Idle sleep asking permission: always allow, right away.
            idleSleepAskedAt = Date()
            IOAllowPowerChange(rootPort, id)
        case kMsgSystemWillNotSleep:
            idleSleepAskedAt = nil
        case kMsgSystemWillSleep:
            let automatic = idleSleepAskedAt.map { Date().timeIntervalSince($0) < 120 } ?? false
            idleSleepAskedAt = nil
            let low = (remindOnSleep && !automatic && userWasRecentlyActive)
                ? readDeviceBatteries().filter(isLow) : []
            guard !low.isEmpty else {
                IOAllowPowerChange(rootPort, id)
                return
            }
            remind(low, holdingSleep: id)
        default:
            break
        }
    }

    /// Guards against speaking when the Mac briefly wakes by itself at night and sleeps again.
    private var userWasRecentlyActive: Bool {
        let anyInput = CGEventType(rawValue: ~0)!
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput) < 300
    }

    private func remind(_ low: [DeviceBattery], holdingSleep id: Int) {
        notify(id: "sleep-reminder", title: String(localized: "Charge Before You Go"),
               body: low.map { "\($0.name): \($0.percent)%" }.joined(separator: ", "))

        heldSleepID = id
        let text = low.map { String(localized: "\($0.name) battery at \($0.percent) percent.") }
            .joined(separator: " ")
        let utterance = AVSpeechUtterance(string: text)
        // The voice follows the app language ("en-US" or "de-DE"), so it matches the spoken text.
        utterance.voice = AVSpeechSynthesisVoice(language: String(localized: "speech-voice"))
        speech.speak(utterance)
        // Never hold sleep longer than this, even if speech fails to finish.
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in self?.releaseSleep(id) }
    }

    private func releaseSleep(_ id: Int? = nil) {
        guard let held = heldSleepID, id == nil || id == held else { return }
        heldSleepID = nil
        IOAllowPowerChange(rootPort, held)
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { self.releaseSleep() }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { self.releaseSleep() }
    }
}
