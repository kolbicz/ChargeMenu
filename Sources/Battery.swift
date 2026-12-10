import Foundation
import IOKit

struct DeviceBattery: Identifiable {
    let id: String
    let name: String
    let percent: Int

    enum Kind: String { case mouse, keyboard, other }

    /// Mouse and keyboard have their own reminder threshold; everything else shares one.
    var kind: Kind {
        if name.localizedCaseInsensitiveContains("mouse") { return .mouse }
        if name.localizedCaseInsensitiveContains("keyboard") { return .keyboard }
        return .other
    }

    /// SF Symbol for the device type.
    var symbol: String {
        if name.localizedCaseInsensitiveContains("mouse") { return "computermouse" }
        if name.localizedCaseInsensitiveContains("keyboard") { return "keyboard" }
        if name.localizedCaseInsensitiveContains("trackpad") { return "rectangle.and.hand.point.up.left" }
        return "dot.radiowaves.left.and.right"
    }
}

/// Reads battery levels of Bluetooth HID devices (Magic Mouse/Keyboard/Trackpad) from the IORegistry.
func readDeviceBatteries() -> [DeviceBattery] {
    var iterator: io_iterator_t = 0
    guard IOServiceGetMatchingServices(kIOMainPortDefault,
                                       IOServiceMatching("AppleDeviceManagementHIDEventService"),
                                       &iterator) == KERN_SUCCESS else { return [] }
    defer { IOObjectRelease(iterator) }

    var result: [DeviceBattery] = []
    while case let service = IOIteratorNext(iterator), service != 0 {
        defer { IOObjectRelease(service) }
        func property(_ key: String) -> Any? {
            IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        }
        guard let percent = property("BatteryPercent") as? Int else { continue }
        let name = property("Product") as? String ?? "Device"
        let address = property("DeviceAddress") as? String ?? name
        result.append(DeviceBattery(id: address, name: name, percent: percent))
    }
    return result.sorted { $0.name < $1.name }
}
