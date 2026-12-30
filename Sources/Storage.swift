import Foundation

enum Storage {
    private static let launchAgentLabel = "com.waterbuddy.desktoppet"

    static var dataDirectoryURL: URL {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return base.appendingPathComponent("WaterBuddy", isDirectory: true)
    }

    static var settingsURL: URL {
        return dataDirectoryURL.appendingPathComponent("pet_settings.json", isDirectory: false)
    }

    static var waterLogURL: URL {
        return dataDirectoryURL.appendingPathComponent("pet_water_log.json", isDirectory: false)
    }

    static var launchAgentURL: URL {
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents", isDirectory: true)
            .appendingPathComponent("\(launchAgentLabel).plist", isDirectory: false)
    }

    static func settingsFileExists() -> Bool {
        return FileManager.default.fileExists(atPath: settingsURL.path)
    }

    static func loadSettings() -> AppSettings {
        do {
            guard FileManager.default.fileExists(atPath: settingsURL.path) else {
                return AppSettings()
            }
            let data = try Data(contentsOf: settingsURL)
            guard !data.isEmpty else { return AppSettings() }
            let decoder = JSONDecoder()
            let loaded = try decoder.decode(AppSettings.self, from: data)
            loaded.sanitize()
            return loaded
        } catch {
            return AppSettings()
        }
    }

    static func saveSettings(_ settings: AppSettings) {
        do {
            try ensureDataDirectory()
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(settings)
            try data.write(to: settingsURL, options: .atomic)
        } catch {
            // Silently ignore disk errors to match Windows behavior.
        }
    }

    static func loadWaterLog() -> WaterLogData {
        do {
            guard FileManager.default.fileExists(atPath: waterLogURL.path) else {
                return WaterLogData()
            }
            let data = try Data(contentsOf: waterLogURL)
            guard !data.isEmpty else { return WaterLogData() }
            let decoder = JSONDecoder()
            return try decoder.decode(WaterLogData.self, from: data)
        } catch {
            return WaterLogData()
        }
    }

    static func saveWaterLog(_ log: WaterLogData) {
        do {
            try ensureDataDirectory()
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(log)
            try data.write(to: waterLogURL, options: .atomic)
        } catch {
            // Silently ignore disk errors.
        }
    }

    @discardableResult
    static func setAutoStart(_ enabled: Bool) -> Bool {
        let fm = FileManager.default
        let plistURL = launchAgentURL
        do {
            if enabled {
                let dirURL = plistURL.deletingLastPathComponent()
                if !fm.fileExists(atPath: dirURL.path) {
                    try fm.createDirectory(at: dirURL, withIntermediateDirectories: true, attributes: nil)
                }
                let execPath = Bundle.main.executablePath ?? ProcessInfo.processInfo.arguments[0]
                let plist: [String: Any] = [
                    "Label": launchAgentLabel,
                    "ProgramArguments": [execPath, "--minimized"],
                    "RunAtLoad": true,
                    "KeepAlive": false,
                    "ProcessType": "Interactive"
                ]
                let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
                try data.write(to: plistURL, options: .atomic)
            } else {
                if fm.fileExists(atPath: plistURL.path) {
                    try fm.removeItem(at: plistURL)
                }
            }
            return true
        } catch {
            return false
        }
    }

    private static func ensureDataDirectory() throws {
        let fm = FileManager.default
        let dir = dataDirectoryURL
        if !fm.fileExists(atPath: dir.path) {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: nil)
        }
    }
}
