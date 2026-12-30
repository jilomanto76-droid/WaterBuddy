import AppKit
import CoreGraphics
import Foundation

final class ActivityMonitor {
    private var isSitting: Bool = false
    private var pausedBySystem: Bool = false
    private var sessionStart: Date = .distantPast
    private var lastPoll: Date = Date()
    private var observers: [NSObjectProtocol] = []

    init() {
        let nc = NSWorkspace.shared.notificationCenter

        let pauseNames: [Notification.Name] = [
            NSWorkspace.willSleepNotification,
            NSWorkspace.screensDidSleepNotification,
            NSWorkspace.sessionDidResignActiveNotification
        ]
        for name in pauseNames {
            let tok = nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.pausedBySystem = true
                self?.resetSession()
            }
            observers.append(tok)
        }

        let resumeNames: [Notification.Name] = [
            NSWorkspace.didWakeNotification,
            NSWorkspace.screensDidWakeNotification,
            NSWorkspace.sessionDidBecomeActiveNotification
        ]
        for name in resumeNames {
            let tok = nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.pausedBySystem = false
                self?.lastPoll = Date()
                self?.resetSession()
            }
            observers.append(tok)
        }
    }

    deinit {
        let nc = NSWorkspace.shared.notificationCenter
        for tok in observers {
            nc.removeObserver(tok)
        }
    }

    static func systemIdleSeconds() -> TimeInterval {
        // Does NOT require Accessibility permission on macOS.
        // kCGAnyInputEventType (~0 / UInt32.max) matches any keyboard, mouse, or scroll input.
        guard let anyEvent = CGEventType(rawValue: UInt32.max) else { return 0 }
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyEvent)
        if idle.isNaN || idle.isInfinite || idle < 0 {
            return 0
        }
        return idle
    }

    func resetSession() {
        isSitting = false
        sessionStart = .distantPast
    }

    func pollAndCheckSedentary(sedentaryThreshold: TimeInterval, awayThreshold: TimeInterval) -> Bool {
        let now = Date()

        if pausedBySystem {
            lastPoll = now
            return false
        }

        // Guard against missed sleep/hibernate events via large wall-clock jump.
        if now.timeIntervalSince(lastPoll) > awayThreshold {
            resetSession()
        }
        lastPoll = now

        let idleSec = ActivityMonitor.systemIdleSeconds()
        if idleSec >= awayThreshold {
            resetSession()
            return false
        }

        if !isSitting {
            isSitting = true
            sessionStart = now.addingTimeInterval(-idleSec)
        }

        let sitting = now.timeIntervalSince(sessionStart)
        if sitting >= sedentaryThreshold {
            sessionStart = now
            return true
        }
        return false
    }
}

enum FullscreenDetector {
    private static let ignoredOwners: Set<String> = [
        "Window Server",
        "Dock",
        "Control Center",
        "ControlCenter",
        "Notification Center",
        "NotificationCenter",
        "SystemUIServer",
        "Wallpaper",
        "Finder",
        "Spotlight",
        "screencaptureui",
        "loginwindow",
        "universalAccessAuthWarn"
    ]

    static func isFullscreenActive() -> Bool {
        let myPid = ProcessInfo.processInfo.processIdentifier
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        let screens = NSScreen.screens
        guard let primaryScreen = screens.first else { return false }
        let primaryHeight = primaryScreen.frame.height

        // Precompute each screen's rect in CoreGraphics top-left display coordinates.
        let cgScreenFrames: [CGRect] = screens.map { s in
            let f = s.frame
            return CGRect(
                x: f.origin.x,
                y: primaryHeight - (f.origin.y + f.height),
                width: f.width,
                height: f.height
            )
        }

        for info in list {
            guard let pidNum = info[kCGWindowOwnerPID as String] as? NSNumber else { continue }
            if pidNum.int32Value == myPid { continue }

            let layer = (info[kCGWindowLayer as String] as? NSNumber)?.intValue ?? -1
            if layer != 0 { continue }

            let alpha = (info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1.0
            if alpha < 0.9 { continue }

            if let owner = info[kCGWindowOwnerName as String] as? String, ignoredOwners.contains(owner) {
                continue
            }

            guard let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary) else {
                continue
            }
            if rect.width < 200 || rect.height < 200 { continue }

            for scr in cgScreenFrames {
                if rect.minX <= scr.minX + 2 &&
                   rect.minY <= scr.minY + 2 &&
                   rect.maxX >= scr.maxX - 2 &&
                   rect.maxY >= scr.maxY - 2 {
                    return true
                }
            }
        }
        return false
    }
}
