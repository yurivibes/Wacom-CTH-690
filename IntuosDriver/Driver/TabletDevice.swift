import Foundation
import IOKit.hid

/// Finds the tablet, switches it to Wacom mode and forwards raw reports. Handles hot-plug.
final class TabletDevice {
    var onPenReport: (([UInt8]) -> Void)?
    var onPadReport: (([UInt8]) -> Void)?
    var onConnectionChange: ((Bool) -> Void)?

    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    private var buffers: [IOHIDDevice: UnsafeMutablePointer<UInt8>] = [:]
    private var penDevices = Set<IOHIDDevice>()

    var isConnected: Bool { !penDevices.isEmpty }

    func start() {
        let matches: [[String: Any]] = WacomProtocol.productIDs.flatMap { pid in
            [WacomProtocol.penUsagePage, WacomProtocol.padUsagePage].map { page in
                [kIOHIDVendorIDKey: WacomProtocol.vendorID, kIOHIDProductIDKey: pid,
                 kIOHIDPrimaryUsagePageKey: page]
            }
        }
        IOHIDManagerSetDeviceMatchingMultiple(manager, matches as CFArray)
        let me = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { ctx, _, _, dev in
            Unmanaged<TabletDevice>.fromOpaque(ctx!).takeUnretainedValue().attach(dev)
        }, me)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { ctx, _, _, dev in
            Unmanaged<TabletDevice>.fromOpaque(ctx!).takeUnretainedValue().detach(dev)
        }, me)
        // Common modes, not default: while a menu is open (e.g. our own status menu) the main run loop runs in
        // event-tracking mode. In default mode alone, pen reports would stop and the pen could never close the menu.
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        // Opening the manager can report "not permitted" for interfaces we never match; devices are opened one by one.
        IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    /// Re-sends the mode switch, e.g. after the Mac wakes (the tablet falls back to mouse mode).
    func reapplyMode() { penDevices.forEach(setWacomMode) }

    private func usagePage(_ d: IOHIDDevice) -> Int {
        (IOHIDDeviceGetProperty(d, kIOHIDPrimaryUsagePageKey as CFString) as? Int) ?? -1
    }

    private func attach(_ dev: IOHIDDevice) {
        guard buffers[dev] == nil else { return }
        let r = IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone))
        guard r == kIOReturnSuccess else { NSLog("IntuosDriver: open failed 0x%08x", r); return }
        let page = usagePage(dev)
        let size = max((IOHIDDeviceGetProperty(dev, kIOHIDMaxInputReportSizeKey as CFString) as? Int) ?? 64, 64)
        let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: size)
        buffers[dev] = buf
        let me = Unmanaged.passUnretained(self).toOpaque()
        if page == WacomProtocol.penUsagePage {
            penDevices.insert(dev)
            setWacomMode(dev)
            IOHIDDeviceRegisterInputReportCallback(dev, buf, size, { ctx, _, _, _, _, rep, len in
                let bytes = Array(UnsafeBufferPointer(start: rep, count: len))
                Unmanaged<TabletDevice>.fromOpaque(ctx!).takeUnretainedValue().onPenReport?(bytes)
            }, me)
            onConnectionChange?(true)
        } else {
            IOHIDDeviceRegisterInputReportCallback(dev, buf, size, { ctx, _, _, _, _, rep, len in
                let bytes = Array(UnsafeBufferPointer(start: rep, count: len))
                Unmanaged<TabletDevice>.fromOpaque(ctx!).takeUnretainedValue().onPadReport?(bytes)
            }, me)
        }
    }

    private func detach(_ dev: IOHIDDevice) {
        if let buf = buffers.removeValue(forKey: dev) { buf.deallocate() }
        if penDevices.remove(dev) != nil { onConnectionChange?(isConnected) }
    }

    private func setWacomMode(_ dev: IOHIDDevice) {
        var rep = WacomProtocol.modeFeatureReport
        let r = IOHIDDeviceSetReport(dev, kIOHIDReportTypeFeature, CFIndex(rep[0]), &rep, rep.count)
        if r != kIOReturnSuccess { NSLog("IntuosDriver: mode switch failed 0x%08x", r) }
    }
}
