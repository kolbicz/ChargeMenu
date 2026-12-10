import SwiftUI
import ServiceManagement

@main
struct ChargeMenuApp: App {
    @StateObject private var monitor = BatteryMonitor()
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @StateObject private var updates = UpdateChecker()
    @AppStorage("notifyLow") private var notifyLow = false
    @AppStorage("remindOnSleep") private var remindOnSleep = false
    @AppStorage(Reminders.thresholdKey(.mouse)) private var mouseThreshold = Reminders.defaultThreshold
    @AppStorage(Reminders.thresholdKey(.keyboard)) private var keyboardThreshold = Reminders.defaultThreshold
    @AppStorage(Reminders.thresholdKey(.other)) private var otherThreshold = Reminders.defaultThreshold
    @AppStorage("percentFirst") private var percentFirst = false
    @AppStorage("reverseDevices") private var reverseDevices = false

    /// Devices in the order the user chose (alphabetical by name, or reversed).
    private var devices: [DeviceBattery] {
        reverseDevices ? monitor.batteries.reversed() : monitor.batteries
    }

    var body: some Scene {
        MenuBarExtra {
            if monitor.batteries.isEmpty {
                Text("No battery devices connected")
            }
            ForEach(devices) { device in
                Label("\(device.name): \(device.percent)%", systemImage: device.symbol)
            }
            Divider()
            Menu("Menu Bar Layout") {
                Picker("Icon and Percentage", selection: $percentFirst) {
                    Text("Icon, Then Percentage").tag(false)
                    Text("Percentage, Then Icon").tag(true)
                }
                .pickerStyle(.inline)
                Picker("Device Order", selection: $reverseDevices) {
                    Text("A to Z").tag(false)
                    Text("Z to A").tag(true)
                }
                .pickerStyle(.inline)
            }
            Menu("Low Battery Threshold") {
                thresholdPicker("Mouse", $mouseThreshold)
                thresholdPicker("Keyboard", $keyboardThreshold)
                // Trackpads and the like: only offered when such a device is connected.
                if monitor.batteries.contains(where: { $0.kind == .other }) {
                    thresholdPicker("Other Devices", $otherThreshold)
                }
            }
            Toggle("Notify at Threshold", isOn: Binding(
                get: { notifyLow },
                set: {
                    notifyLow = $0
                    if $0 {
                        Reminders.shared.requestAuthorization()
                        monitor.refresh()
                    }
                }
            ))
            Toggle("Remind When Putting Mac to Sleep", isOn: Binding(
                get: { remindOnSleep },
                set: {
                    remindOnSleep = $0
                    if $0 { Reminders.shared.requestAuthorization() }
                }
            ))
            Toggle("Launch at Login", isOn: Binding(
                get: { launchAtLogin },
                set: { _ in
                    // Act on the real registration state, not on what the menu last displayed:
                    // the menu is not redrawn after a change, so the value it passes in can be stale.
                    let service = SMAppService.mainApp
                    try? service.status == .enabled ? service.unregister() : service.register()
                    launchAtLogin = service.status == .enabled
                }
            ))
            Divider()
            Button("About ChargeMenu") { showAboutPanel() }
            if let version = updates.availableVersion {
                Button("Update Available: \(version)…") { updates.showUpdateAvailable(version) }
            } else {
                Button("Check for Updates…") { updates.check(userInitiated: true) }
            }
            Divider()
            Button("Quit") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        } label: {
            if monitor.batteries.isEmpty {
                Image(systemName: "battery.0")
            } else {
                Image(nsImage: menuBarImage)
            }
        }
    }

    private func thresholdPicker(_ title: LocalizedStringKey, _ value: Binding<Int>) -> some View {
        Picker(title, selection: Binding(
            get: { value.wrappedValue },
            set: {
                value.wrappedValue = $0
                monitor.refresh()
            }
        )) {
            ForEach([5, 10, 15, 20, 25, 30], id: \.self) { percent in
                Text("\(percent)%").tag(percent)
            }
        }
        .pickerStyle(.inline)
    }

    /// The menu bar strips SF Symbols embedded in text, so the device icons + percentages are
    /// drawn into a template image (tinted automatically for light/dark menu bars).
    private var menuBarImage: NSImage {
        let content = HStack(spacing: 8) {
            ForEach(devices) { device in
                HStack(spacing: 4) {
                    if percentFirst { Text(verbatim: "\(device.percent)%") }
                    Image(systemName: device.symbol)
                    if !percentFirst { Text(verbatim: "\(device.percent)%") }
                }
            }
        }
        .font(.system(size: 13).monospacedDigit())
        .foregroundStyle(.black)
        // Render at natural width; otherwise ImageRenderer can squeeze and truncate text ("10…").
        .fixedSize()

        let renderer = ImageRenderer(content: content)
        renderer.scale = NSScreen.main?.backingScaleFactor ?? 2
        let image = renderer.nsImage ?? NSImage()
        image.isTemplate = true
        return image
    }
}

/// Publishes device battery levels, re-reading them once a minute.
final class BatteryMonitor: ObservableObject {
    @Published var batteries = readDeviceBatteries()
    private var timer: Timer?

    init() {
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in self?.refresh() }
        timer.tolerance = 5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        Reminders.shared.checkLow(batteries)
    }

    func refresh() {
        batteries = readDeviceBatteries()
        Reminders.shared.checkLow(batteries)
    }
}
