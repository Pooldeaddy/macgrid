import AppKit
import IOKit

/// A stable per-machine identifier and a human-readable name for activation.
enum DeviceIdentity {

    /// The hardware platform UUID (stable across reinstalls); falls back to a
    /// stored random UUID if it can't be read.
    static var id: String {
        // `kIOMainPortDefault` is macOS 12+; older systems use the (now
        // deprecated) `kIOMasterPortDefault`. Both are the null port.
        let mainPort: mach_port_t
        if #available(macOS 12.0, *) {
            mainPort = kIOMainPortDefault
        } else {
            mainPort = kIOMasterPortDefault
        }
        let service = IOServiceGetMatchingService(mainPort,
                                                  IOServiceMatching("IOPlatformExpertDevice"))
        if service != 0 {
            defer { IOObjectRelease(service) }
            if let cf = IORegistryEntryCreateCFProperty(service,
                                                        "IOPlatformUUID" as CFString,
                                                        kCFAllocatorDefault, 0)?.takeRetainedValue() as? String,
               !cf.isEmpty {
                return cf
            }
        }
        let key = "device.fallbackId"
        let defaults = UserDefaults.standard
        if let stored = defaults.string(forKey: key) { return stored }
        let generated = UUID().uuidString
        defaults.set(generated, forKey: key)
        return generated
    }

    /// A friendly name for the machine, e.g. "MacBook Pro de Jose".
    static var name: String {
        Host.current().localizedName ?? ProcessInfo.processInfo.hostName
    }
}
