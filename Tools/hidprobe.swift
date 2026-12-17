// hidprobe: list the CTH-690's HID interfaces, switch the pen interface to Wacom mode, and dump raw input reports.
//
// Build and run (no Xcode project needed; quit IntuosDriver first so the two don't both drive the tablet):
//   swiftc -O Tools/hidprobe.swift -o /tmp/hidprobe && /tmp/hidprobe 40
// The argument is how many seconds to listen. Each line is "[usagePage/usage] id=<report id> len=<n>: <hex bytes>".
import Foundation
import IOKit.hid

let vid = 0x056a, pid = 0x033e
let mgr = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
IOHIDManagerSetDeviceMatching(mgr, [kIOHIDVendorIDKey: vid, kIOHIDProductIDKey: pid] as CFDictionary)
IOHIDManagerScheduleWithRunLoop(mgr, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)

func prop(_ d: IOHIDDevice, _ k: String) -> Int { (IOHIDDeviceGetProperty(d, k as CFString) as? Int) ?? -1 }
let devs = (IOHIDManagerCopyDevices(mgr) as? Set<IOHIDDevice>) ?? []
var bufs: [UnsafeMutablePointer<UInt8>] = []
var count = 0
for d in devs {
    let page = prop(d, kIOHIDPrimaryUsagePageKey), usage = prop(d, kIOHIDPrimaryUsageKey)
    let inLen = prop(d, kIOHIDMaxInputReportSizeKey), featLen = prop(d, kIOHIDMaxFeatureReportSizeKey)
    let o = IOHIDDeviceOpen(d, IOOptionBits(kIOHIDOptionsTypeNone))
    print(String(format: "iface page=0x%04x usage=0x%02x maxIn=%d maxFeat=%d open=0x%08x", page, usage, inLen, featLen, o))
    IOHIDDeviceScheduleWithRunLoop(d, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
    if page == 0xff0d {
        var rep: [UInt8] = [2, 2]
        let s = IOHIDDeviceSetReport(d, kIOHIDReportTypeFeature, 2, &rep, rep.count)
        var get = [UInt8](repeating: 0, count: max(featLen, 2)); var gl = get.count; get[0] = 2
        let g = IOHIDDeviceGetReport(d, kIOHIDReportTypeFeature, 2, &get, &gl)
        print(String(format: "  set mode 2->2: 0x%08x  get: 0x%08x %@", s, g, get.prefix(gl).map { String(format: "%02x", $0) }.joined(separator: " ")))
    }
    let n = max(inLen, 64)
    let b = UnsafeMutablePointer<UInt8>.allocate(capacity: n); bufs.append(b)
    let ctx = UnsafeMutableRawPointer(bitPattern: (page << 8) | usage)
    IOHIDDeviceRegisterInputReportCallback(d, b, n, { ctx, _, _, _, id, rep, len in
        count += 1
        if count > 6000 { return }
        let tag = Int(bitPattern: ctx)
        let hex = (0..<len).map { String(format: "%02x", rep[$0]) }.joined(separator: " ")
        print(String(format: "[%04x/%02x] id=%d len=%d: %@", tag >> 8, tag & 0xff, id, len, hex))
    }, ctx)
}
let secs = Double(CommandLine.arguments.dropFirst().first ?? "20") ?? 20
print("listening \(secs)s ...")
CFRunLoopRunInMode(.defaultMode, secs, false)
print("reports:", count)
