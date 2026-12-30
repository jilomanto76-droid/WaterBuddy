import Foundation

final class ReminderScheduler {
    private let debugMode: Bool
    private var nextIdleAction: Date = Date()
    private var nextWaterTrigger: Date = Date()
    private var waterSuppressedWhileAwayOrQuiet: Bool = false
    private var snoozeUntil: Date = .distantPast

    private static let isoWithFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let isoBasic: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    init(debugMode: Bool, initialSettings: AppSettings) {
        self.debugMode = debugMode
        let now = Date()
        scheduleNextIdleAction(now: now)
        scheduleNextWaterReminder(settings: initialSettings, now: now)
    }

    func isSnoozed(now: Date) -> Bool {
        return now < snoozeUntil
    }

    func snooze(for duration: TimeInterval) {
        snoozeUntil = Date().addingTimeInterval(duration)
    }

    func clearSnooze() {
        snoozeUntil = .distantPast
    }

    func scheduleNextIdleAction(now: Date) {
        if debugMode {
            nextIdleAction = now.addingTimeInterval(TimeInterval(Int.random(in: 25...44)))
        } else {
            // Every 3 to 6 minutes
            nextIdleAction = now.addingTimeInterval(TimeInterval(Int.random(in: 180...360)))
        }
    }

    func scheduleNextWaterReminder(settings: AppSettings, now: Date) {
        waterSuppressedWhileAwayOrQuiet = false
        if debugMode {
            nextWaterTrigger = now.addingTimeInterval(TimeInterval(Int.random(in: 18...28)))
            return
        }
        let minMin = max(5, settings.waterIntervalMinMinutes)
        let maxMin = max(minMin, settings.waterIntervalMaxMinutes)
        let minSec = minMin * 60
        let maxSec = maxMin * 60
        let pickedSec = minSec >= maxSec ? minSec : Int.random(in: minSec...maxSec)
        nextWaterTrigger = now.addingTimeInterval(TimeInterval(pickedSec))
    }

    func shouldStartIdleAction(now: Date) -> (trigger: Bool, preferTyping: Bool) {
        guard now >= nextIdleAction else { return (false, false) }
        let idleSec = ActivityMonitor.systemIdleSeconds()
        let recentlyActive = idleSec < 20.0
        let roll = Int.random(in: 0..<100)
        let preferTyping = recentlyActive ? (roll < 75) : (roll < 30)
        scheduleNextIdleAction(now: now)
        return (true, preferTyping)
    }

    static func isQuietHours(settings: AppSettings, localNow: Date) -> Bool {
        guard let start = AppSettings.parseTime(settings.quietStart),
              let end = AppSettings.parseTime(settings.quietEnd) else {
            return false
        }
        let comps = Calendar.current.dateComponents([.hour, .minute], from: localNow)
        let nowMin = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
        let startMin = start.hour * 60 + start.minute
        let endMin = end.hour * 60 + end.minute
        if startMin == endMin { return false }
        if startMin < endMin {
            return nowMin >= startMin && nowMin < endMin
        }
        return nowMin >= startMin || nowMin < endMin
    }

    func shouldTriggerWaterReminder(settings: AppSettings, now: Date, awayThreshold: TimeInterval) -> Bool {
        let quiet = ReminderScheduler.isQuietHours(settings: settings, localNow: now)
        let away = ActivityMonitor.systemIdleSeconds() >= awayThreshold

        if quiet || away {
            if now >= nextWaterTrigger {
                waterSuppressedWhileAwayOrQuiet = true
            }
            return false
        }

        if waterSuppressedWhileAwayOrQuiet {
            scheduleNextWaterReminder(settings: settings, now: now)
            return false
        }

        if now >= nextWaterTrigger {
            scheduleNextWaterReminder(settings: settings, now: now)
            return true
        }
        return false
    }

    static func formatIsoUtc(_ date: Date) -> String {
        return isoWithFrac.string(from: date)
    }

    static func shouldShowDehydrated(settings: AppSettings, now: Date) -> Bool {
        if settings.missedWaterCount >= 2 {
            return true
        }
        if settings.missedWaterCount >= 1 && !settings.lastDrinkIsoUtc.isEmpty {
            let parsed = isoWithFrac.date(from: settings.lastDrinkIsoUtc)
                ?? isoBasic.date(from: settings.lastDrinkIsoUtc)
            if let lastDrink = parsed {
                if now.timeIntervalSince(lastDrink) >= 3.5 * 3600.0 {
                    return true
                }
            }
        }
        return false
    }
}
