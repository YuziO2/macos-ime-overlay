import AppKit
import Carbon
import CoreGraphics
import Foundation

struct WindowSnapshot: Equatable {
    let number: Int
    let ownerPID: Int
    let ownerName: String
    let bundleID: String
    let name: String
    let layer: Int
    let alpha: Double
    let x: Int
    let y: Int
    let width: Int
    let height: Int
    let isOnscreen: Bool
    let inOnScreenQuery: Bool
}

var bundleIDCache: [Int: String] = [:]

func bundleID(for pid: Int) -> String {
    if let cached = bundleIDCache[pid] {
        return cached
    }
    let id = NSRunningApplication(processIdentifier: pid_t(pid))?.bundleIdentifier ?? ""
    bundleIDCache[pid] = id
    return id
}

func currentInputSourceID() -> String {
    guard let src = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
          let ptr = TISGetInputSourceProperty(src, kTISPropertyInputSourceID) else {
        return "<unknown>"
    }
    return Unmanaged<CFString>.fromOpaque(ptr).takeUnretainedValue() as String
}

func fetchAllWithOnscreenFlag() -> [Int: WindowSnapshot] {
    let onscreenList = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]) ?? []
    var onscreenIDs = Set<Int>()
    for item in onscreenList {
        if let n = item[kCGWindowNumber as String] as? Int {
            onscreenIDs.insert(n)
        }
    }

    let allList = (CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]]) ?? []
    var result: [Int: WindowSnapshot] = [:]
    for item in allList {
        let number = item[kCGWindowNumber as String] as? Int ?? -1
        let ownerPID = item[kCGWindowOwnerPID as String] as? Int ?? -1
        let ownerName = item[kCGWindowOwnerName as String] as? String ?? ""
        let name = item[kCGWindowName as String] as? String ?? ""
        let layer = item[kCGWindowLayer as String] as? Int ?? 0
        let alpha = item[kCGWindowAlpha as String] as? Double ?? 1.0
        let isOnscreen = (item[kCGWindowIsOnscreen as String] as? Bool) ?? false

        var rect = CGRect.zero
        if let boundsDict = item[kCGWindowBounds as String] as? NSDictionary {
            CGRectMakeWithDictionaryRepresentation(boundsDict, &rect)
        }

        result[number] = WindowSnapshot(
            number: number,
            ownerPID: ownerPID,
            ownerName: ownerName,
            bundleID: bundleID(for: ownerPID),
            name: name,
            layer: layer,
            alpha: alpha,
            x: Int(rect.origin.x.rounded()),
            y: Int(rect.origin.y.rounded()),
            width: Int(rect.size.width.rounded()),
            height: Int(rect.size.height.rounded()),
            isOnscreen: isOnscreen,
            inOnScreenQuery: onscreenIDs.contains(number)
        )
    }
    return result
}

func formatWindow(_ w: WindowSnapshot) -> String {
    let bid = w.bundleID.isEmpty ? "" : " bundle=\(w.bundleID)"
    let namePart = w.name.isEmpty ? "" : " name=\"\(w.name)\""
    return "id=\(w.number) owner=\"\(w.ownerName)\"(pid=\(w.ownerPID))\(bid)\(namePart) layer=\(w.layer) alpha=\(String(format: "%.2f", w.alpha)) flagOn=\(w.isOnscreen) queryOn=\(w.inOnScreenQuery) rect=(\(w.x),\(w.y) \(w.width)x\(w.height))"
}

let args = CommandLine.arguments
let dumpAll = args.contains("--dump-all")

print("macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)")
print("Current Input Source: \(currentInputSourceID())")
print("AXIsProcessTrusted: \(AXIsProcessTrusted())")
print("CGPreflightScreenCaptureAccess: \(CGPreflightScreenCaptureAccess())")
print("---")

if dumpAll {
    let all = fetchAllWithOnscreenFlag().values.sorted { $0.number > $1.number }
    print("Total windows: \(all.count)")
    for w in all where w.inOnScreenQuery || w.bundleID.hasPrefix("com.apple.inputmethod.") {
        print("  " + formatWindow(w))
    }
    exit(0)
}

print("Watching ALL window changes (unfiltered, both optionAll and optionOnScreenOnly)...")
fflush(stdout)

let startTime = Date()
var lastMap = fetchAllWithOnscreenFlag()
var lastSource = currentInputSourceID()

while true {
    let now = Date().timeIntervalSince(startTime)
    let src = currentInputSourceID()
    if src != lastSource {
        print(String(format: "[%6.2fs] INPUT_SOURCE -> %@", now, src))
        fflush(stdout)
        lastSource = src
    }

    let currentMap = fetchAllWithOnscreenFlag()
    for (id, w) in currentMap {
        if let prev = lastMap[id] {
            if prev != w {
                print(String(format: "[%6.2fs] UPDATE  %@", now, formatWindow(w)))
                fflush(stdout)
            }
        } else {
            print(String(format: "[%6.2fs] CREATE  %@", now, formatWindow(w)))
            fflush(stdout)
        }
    }
    for (id, prev) in lastMap where currentMap[id] == nil {
        print(String(format: "[%6.2fs] DESTROY id=%d owner=\"%@\" bundle=%@ layer=%d rect=(%d,%d %dx%d)", now, id, prev.ownerName, prev.bundleID, prev.layer, prev.x, prev.y, prev.width, prev.height))
        fflush(stdout)
    }

    lastMap = currentMap
    usleep(50_000) // 20Hz
}
