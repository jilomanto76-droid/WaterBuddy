import Foundation
import CoreGraphics

enum CatBreed: Int, CaseIterable, Codable {
    case siamese = 0 // 小暹罗
    case british = 1 // 英短蓝猫
    case ragdoll = 2 // 小布偶

    var key: String {
        switch self {
        case .siamese: return "siamese"
        case .british: return "british"
        case .ragdoll: return "ragdoll"
        }
    }

    var displayName: String {
        switch self {
        case .siamese: return "小暹罗"
        case .british: return "英短蓝猫"
        case .ragdoll: return "小布偶"
        }
    }
}

enum PetStyle: Int, CaseIterable, Codable {
    case styleA = 0 // 软萌绘本风 (19 poses)
    case styleB = 1 // 写实真猫风 (17 poses)

    var key: String {
        switch self {
        case .styleA: return "style_a"
        case .styleB: return "style_b"
        }
    }

    var displayName: String {
        switch self {
        case .styleA: return "软萌绘本风"
        case .styleB: return "写实真猫风"
        }
    }

    var poseCount: Int {
        switch self {
        case .styleA: return 19
        case .styleB: return 17
        }
    }
}

enum PoseId: Int, CaseIterable {
    case idle = 0
    case thirsty = 1
    case typingA = 2
    case typingB = 3
    case petHappy = 4
    case sleep = 5
    case drinkLap = 6
    case drinkDone = 7
    case dehydrated = 8
    case sedentaryFidget = 9
    case stretch = 10
    case roll = 11
    case yawn = 12
    case pullKeyboard = 13
    case typingFrustrated = 14
    case typingFrantic = 15
    case headSlam = 16
    // Style A exclusive poses:
    case dangling = 17
    case pokeBelly = 18

    var fileName: String {
        switch self {
        case .idle: return "idle"
        case .thirsty: return "thirsty"
        case .typingA: return "typing_a"
        case .typingB: return "typing_b"
        case .petHappy: return "pet_happy"
        case .sleep: return "sleep"
        case .drinkLap: return "drink_lap"
        case .drinkDone: return "drink_done"
        case .dehydrated: return "dehydrated"
        case .sedentaryFidget: return "sedentary_fidget"
        case .stretch: return "stretch"
        case .roll: return "roll"
        case .yawn: return "yawn"
        case .pullKeyboard: return "pull_keyboard"
        case .typingFrustrated: return "typing_frustrated"
        case .typingFrantic: return "typing_frantic"
        case .headSlam: return "head_slam"
        case .dangling: return "dangling"
        case .pokeBelly: return "poke_belly"
        }
    }
}

enum PetState: Int {
    case idle = 0
    case sleepYawn = 1
    case sleep = 2
    case sleepWakeStretch = 3
    case typingReachBehind = 4
    case typingPullArc = 5
    case typingPullSettle = 6
    case typingNormal = 7
    case typingFrustrated = 8
    case typingFrantic = 9
    case typingHeadSlam = 10
    case typingRecover = 11
    case petting = 12
    case bounce = 13
    case thirsty = 14
    case dehydrated = 15
    case pouring = 16
    case drinking = 17
    case drinkDone = 18
    case sedentary = 19
    case stretching = 20
    case rolling = 21
    case dangling = 22
    case pokeBelly = 23
}

final class AppLaunchOptions {
    var debugMode: Bool = false
    var noAutoStart: Bool = false
    var startMinimized: Bool = false
    var openDashboardOnStart: Bool = false
    var openDashboardTab: Int = 0
    var previewState: String = ""
    var overrideStyle: String = ""
    var overrideBreed: String = ""

    static func parse(arguments: [String]) -> AppLaunchOptions {
        let opts = AppLaunchOptions()
        for raw in arguments.dropFirst() {
            let arg = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let low = arg.lowercased()
            if low == "--debug" {
                opts.debugMode = true
            } else if low == "--no-autostart" {
                opts.noAutoStart = true
            } else if low == "--minimized" {
                opts.startMinimized = true
            } else if low == "--dashboard" {
                opts.openDashboardOnStart = true
                opts.openDashboardTab = 0
            } else if low == "--settings" {
                opts.openDashboardOnStart = true
                opts.openDashboardTab = 1
            } else if low.hasPrefix("--preview=") {
                opts.previewState = String(arg.dropFirst("--preview=".count))
            } else if low.hasPrefix("--style=") {
                opts.overrideStyle = String(arg.dropFirst("--style=".count))
            } else if low.hasPrefix("--breed=") {
                opts.overrideBreed = String(arg.dropFirst("--breed=".count))
            }
        }
        return opts
    }
}

final class AppSettings: Codable {
    var breedIndex: Int = 0              // 0 = Siamese, 1 = British, 2 = Ragdoll
    var styleIndex: Int = 0              // 0 = StyleA (软萌绘本风), 1 = StyleB (写实真猫风)
    var petSizePx: Int = 164             // 128 / 164 / 200
    var showBubbles: Bool = true
    var dailyGoalMl: Int = 2500
    var cupSizeMl: Int = 500
    var waterIntervalMinMinutes: Int = 30
    var waterIntervalMaxMinutes: Int = 50
    var reminderAutoHideMinutes: Int = 3
    var sedentaryMinutes: Int = 60
    var awayResetMinutes: Int = 10
    var quietStart: String = "23:30"
    var quietEnd: String = "08:00"
    var autoStart: Bool = true
    var hasSavedPosition: Bool = false
    var petX: Double = 0
    var petY: Double = 0
    var missedWaterCount: Int = 0
    var lastDrinkIsoUtc: String = ""

    var breed: CatBreed {
        get {
            if breedIndex == 1 { return .british }
            if breedIndex == 2 { return .ragdoll }
            return .siamese
        }
        set {
            breedIndex = newValue.rawValue
        }
    }

    var style: PetStyle {
        get {
            return styleIndex == 1 ? .styleB : .styleA
        }
        set {
            styleIndex = newValue == .styleB ? 1 : 0
        }
    }

    var targetCups: Int {
        let goal = max(200, dailyGoalMl)
        let cup = max(50, cupSizeMl)
        return max(1, (goal + cup - 1) / cup)
    }

    func sanitize() {
        if breedIndex < 0 || breedIndex > 2 { breedIndex = 0 }
        if styleIndex != 0 && styleIndex != 1 { styleIndex = 0 }
        if petSizePx != 128 && petSizePx != 164 && petSizePx != 200 {
            if petSizePx < 146 {
                petSizePx = 128
            } else if petSizePx > 182 {
                petSizePx = 200
            } else {
                petSizePx = 164
            }
        }
        dailyGoalMl = max(500, min(6000, dailyGoalMl))
        cupSizeMl = max(100, min(1500, cupSizeMl))
        waterIntervalMinMinutes = max(5, min(360, waterIntervalMinMinutes))
        waterIntervalMaxMinutes = max(5, min(360, waterIntervalMaxMinutes))
        if waterIntervalMaxMinutes < waterIntervalMinMinutes {
            waterIntervalMaxMinutes = waterIntervalMinMinutes
        }
        reminderAutoHideMinutes = max(1, min(15, reminderAutoHideMinutes))
        sedentaryMinutes = max(15, min(180, sedentaryMinutes))
        awayResetMinutes = max(3, min(60, awayResetMinutes))

        if let qs = AppSettings.parseTime(quietStart) {
            quietStart = String(format: "%02d:%02d", qs.hour, qs.minute)
        } else {
            quietStart = "23:30"
        }
        if let qe = AppSettings.parseTime(quietEnd) {
            quietEnd = String(format: "%02d:%02d", qe.hour, qe.minute)
        } else {
            quietEnd = "08:00"
        }
        missedWaterCount = max(0, min(20, missedWaterCount))
    }

    static func parseTime(_ text: String) -> (hour: Int, minute: Int)? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let parts = trimmed.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2,
              let h = Int(parts[0].trimmingCharacters(in: .whitespaces)),
              let m = Int(parts[1].trimmingCharacters(in: .whitespaces)),
              h >= 0 && h <= 23,
              m >= 0 && m <= 59 else {
            return nil
        }
        return (h, m)
    }
}

final class DayRecord: Codable {
    var date: String
    var cups: Int
    var targetCups: Int

    init(date: String, cups: Int, targetCups: Int) {
        self.date = date
        self.cups = cups
        self.targetCups = targetCups
    }
}

final class WaterLogData: Codable {
    var days: [DayRecord] = []

    private static let dayFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.calendar = Calendar(identifier: .gregorian)
        df.timeZone = TimeZone.current
        df.dateFormat = "yyyy-MM-dd"
        return df
    }()

    static func dateKey(for date: Date) -> String {
        return dayFormatter.string(from: date)
    }

    func getOrCreateDay(date: Date, targetCups: Int) -> DayRecord {
        let key = WaterLogData.dateKey(for: date)
        if let existing = days.first(where: { $0.date == key }) {
            existing.targetCups = targetCups
            return existing
        }
        let rec = DayRecord(date: key, cups: 0, targetCups: targetCups)
        days.append(rec)
        pruneOldDays()
        return rec
    }

    func getCups(for date: Date) -> Int {
        let key = WaterLogData.dateKey(for: date)
        if let existing = days.first(where: { $0.date == key }) {
            return max(0, existing.cups)
        }
        return 0
    }

    private func pruneOldDays() {
        guard days.count > 90 else { return }
        guard let cutoffDate = Calendar.current.date(byAdding: .day, value: -90, to: Date()) else { return }
        let cutoff = WaterLogData.dateKey(for: cutoffDate)
        days.removeAll { $0.date < cutoff }
    }
}
