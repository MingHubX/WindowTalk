import Foundation
import IOKit
import IOKit.pwr_mgt

/// Read the physical lid switch, independent of whether closing it puts the Mac to sleep.
final class LidMonitor {
    static let shared = LidMonitor()
    static let powerChanged = Notification.Name("WindowTalkOSS.powerDomainChanged")
    private let root: io_service_t
    private var port: IONotificationPortRef?
    private var interest: io_object_t = 0
    private var hasLid = false

    private init() {
        root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0, let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        self.port = port
        IONotificationPortSetDispatchQueue(port, .main)
        // Re-read the current property instead of relying on the order of queued events.
        IOServiceAddInterestNotification(port, root, kIOGeneralInterest, { _, _, _, _ in
            NotificationCenter.default.post(name: LidMonitor.powerChanged, object: nil)
        }, nil, &interest)
    }

    var observing: Bool { interest != 0 }

    func isClosed() -> Bool {
        guard root != 0 else { return true }
        guard let closed = IORegistryEntryCreateCFProperty(root, kAppleClamshellStateKey as CFString,
                kCFAllocatorDefault, 0)?.takeRetainedValue() as? Bool else {
            // Desktops omit the property. On a known laptop, pause if the sensor becomes unavailable.
            return hasLid
        }
        hasLid = true
        return closed
    }

    deinit {
        if interest != 0 { IOObjectRelease(interest) }
        if let port { IONotificationPortDestroy(port) }
        if root != 0 { IOObjectRelease(root) }
    }
}
