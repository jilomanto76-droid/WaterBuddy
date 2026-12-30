import AppKit
import Foundation

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var options: AppLaunchOptions!
    private var settings: AppSettings!
    private var waterLog: WaterLogData!
    private var assets: AssetManager!
    private var activityMonitor: ActivityMonitor!
    private var scheduler: ReminderScheduler!

    private var statusItem: NSStatusItem!
    private var sharedMenu: NSMenu!
    private var breedItems: [CatBreed: NSMenuItem] = [:]
    private var miStyleA: NSMenuItem!
    private var miStyleB: NSMenuItem!
    private var miDangle: NSMenuItem!
    private var miPoke: NSMenuItem!
    private var miSnooze: NSMenuItem!
    private var miAutoStart: NSMenuItem!

    private var petPanel: PetPanel!
    private var petView: PetView!
    private var dashboard: DashboardWindowController?
    private var logicTimer: Timer?
    private var currentDateKey: String = WaterLogData.dateKey(for: Date())

    func applicationDidFinishLaunching(_ notification: Notification) {
        installEditMenu()

        options = AppLaunchOptions.parse(arguments: CommandLine.arguments)
        settings = Storage.loadSettings()
        waterLog = Storage.loadWaterLog()

        let os = options.overrideStyle.trimmingCharacters(in: .whitespaces).lowercased()
        if os == "b" || os == "style_b" { settings.style = .styleB }
        else if os == "a" || os == "style_a" { settings.style = .styleA }

        let ob = options.overrideBreed.trimmingCharacters(in: .whitespaces).lowercased()
        if ob == "british" || ob == "bsh" { settings.breed = .british }
        else if ob == "ragdoll" || ob == "rag" { settings.breed = .ragdoll }
        else if ob == "siamese" || ob == "sia" { settings.breed = .siamese }

        if !options.noAutoStart && !Storage.settingsFileExists() && settings.autoStart {
            Storage.setAutoStart(true)
        }

        assets = AssetManager(initialBreed: settings.breed, initialStyle: settings.style)
        settings.breed = assets.currentBreed
        settings.style = assets.currentStyle

        activityMonitor = ActivityMonitor()
        scheduler = ReminderScheduler(debugMode: options.debugMode, initialSettings: settings)

        sharedMenu = buildSharedMenu()
        syncMenuChecks()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.menu = sharedMenu
        updateStatusItemAppearance()

        petView = PetView(assets: assets, settings: settings, contextMenu: sharedMenu)
        let sz = petView.preferredPanelSize()
        petPanel = PetPanel(contentRect: NSRect(x: 0, y: 0, width: sz.width, height: sz.height))
        petPanel.contentView = petView
        petView.applyInitialPosition()

        petView.onOpenDashboard = { [weak self] in self?.openDashboard(tab: 0) }
        petView.onDrinkCompleted = { [weak self] in self?.adjustCups(1) }
        petView.onWaterReminderMissed = { [weak self] in self?.onWaterReminderMissed() }
        petView.onSedentaryDismissedOrDone = { [weak self] in self?.activityMonitor.resetSession() }
        petView.onPositionSaved = { [weak self] x, y in
            guard let self = self else { return }
            self.settings.hasSavedPosition = true
            self.settings.petX = x
            self.settings.petY = y
            Storage.saveSettings(self.settings)
        }

        petView.showNoActivate()

        if !options.previewState.isEmpty {
            petView.setForcedPoseForPreview(options.previewState)
        }
        if options.openDashboardOnStart {
            openDashboard(tab: options.openDashboardTab)
        }

        let interval: TimeInterval = options.debugMode ? 2.0 : 10.0
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            self?.onLogicTick()
        }
        RunLoop.main.add(t, forMode: .common)
        logicTimer = t
    }

    func applicationWillTerminate(_ notification: Notification) {
        logicTimer?.invalidate()
        logicTimer = nil
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }

    /// Minimal mainMenu so Cmd+C/V/X/A/Z work properly inside Dashboard NSTextFields for an accessory app.
    private func installEditMenu() {
        let mainMenu = NSMenu()
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)
        NSApp.mainMenu = mainMenu
    }

    private func buildSharedMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self

        let miOpen = NSMenuItem(title: "打开记录与设置", action: #selector(actOpenDashboard), keyEquivalent: "")
        miOpen.target = self
        menu.addItem(miOpen)

        let miDrink = NSMenuItem(title: "喝了一杯 (+1 杯)", action: #selector(actAddCup), keyEquivalent: "")
        miDrink.target = self
        menu.addItem(miDrink)

        menu.addItem(.separator())

        // Breed submenu
        let miBreedRoot = NSMenuItem(title: "切换猫咪", action: nil, keyEquivalent: "")
        let breedMenu = NSMenu()
        for breed in CatBreed.allCases {
            let avail = assets.isBreedAvailable(breed)
            let title = avail ? breed.displayName : "\(breed.displayName) (敬请期待)"
            let item = NSMenuItem(title: title, action: #selector(actSwitchBreed(_:)), keyEquivalent: "")
            item.target = self
            item.tag = breed.rawValue
            item.isEnabled = avail
            breedItems[breed] = item
            breedMenu.addItem(item)
        }
        miBreedRoot.submenu = breedMenu
        menu.addItem(miBreedRoot)

        // Style submenu
        let miStyleRoot = NSMenuItem(title: "切换画风", action: nil, keyEquivalent: "")
        let styleMenu = NSMenu()
        miStyleA = NSMenuItem(title: "软萌绘本风", action: #selector(actSwitchStyle(_:)), keyEquivalent: "")
        miStyleA.target = self
        miStyleA.tag = PetStyle.styleA.rawValue
        styleMenu.addItem(miStyleA)
        miStyleB = NSMenuItem(title: "写实真猫风", action: #selector(actSwitchStyle(_:)), keyEquivalent: "")
        miStyleB.target = self
        miStyleB.tag = PetStyle.styleB.rawValue
        styleMenu.addItem(miStyleB)
        miStyleRoot.submenu = styleMenu
        menu.addItem(miStyleRoot)

        // Preview submenu
        let miPreviewRoot = NSMenuItem(title: "演示动作", action: nil, keyEquivalent: "")
        let previewMenu = NSMenu()
        previewMenu.autoenablesItems = false
        previewMenu.addItem(makePreviewItem("喝水提醒", action: "thirsty"))
        previewMenu.addItem(makePreviewItem("快渴死彩蛋", action: "dehydrated"))
        previewMenu.addItem(makePreviewItem("久坐提醒", action: "sedentary"))
        previewMenu.addItem(.separator())
        previewMenu.addItem(makePreviewItem("乖乖坐姿", action: "idle"))
        previewMenu.addItem(makePreviewItem("趴着打盹", action: "sleep"))
        previewMenu.addItem(makePreviewItem("敲小键盘", action: "typing"))
        previewMenu.addItem(makePreviewItem("抚摸眯眼", action: "pet"))
        previewMenu.addItem(.separator())
        miDangle = makePreviewItem("拎后颈皮 (绘本专属)", action: "dangling")
        miPoke = makePreviewItem("戳肚子 (绘本专属)", action: "poke_belly")
        previewMenu.addItem(miDangle)
        previewMenu.addItem(miPoke)
        miPreviewRoot.submenu = previewMenu
        menu.addItem(miPreviewRoot)

        breedMenu.autoenablesItems = false
        styleMenu.autoenablesItems = false
        menu.autoenablesItems = false

        miSnooze = NSMenuItem(title: "暂时躲起来 1 小时", action: #selector(actToggleSnooze), keyEquivalent: "")
        miSnooze.target = self
        menu.addItem(miSnooze)

        let miResetPos = NSMenuItem(title: "重置位置到右下角", action: #selector(actResetPosition), keyEquivalent: "")
        miResetPos.target = self
        menu.addItem(miResetPos)

        menu.addItem(.separator())

        miAutoStart = NSMenuItem(title: "开机自动启动", action: #selector(actToggleAutoStart), keyEquivalent: "")
        miAutoStart.target = self
        menu.addItem(miAutoStart)

        let miQuit = NSMenuItem(title: "退出", action: #selector(actQuit), keyEquivalent: "q")
        miQuit.target = self
        menu.addItem(miQuit)

        return menu
    }

    private func makePreviewItem(_ title: String, action: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(actPreview(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = action
        return item
    }

    func menuWillOpen(_ menu: NSMenu) {
        syncMenuChecks()
    }

    private func syncMenuChecks() {
        for breed in CatBreed.allCases {
            breedItems[breed]?.state = (settings.breed == breed) ? .on : .off
        }
        let hasA = assets.isStyleAvailable(breed: settings.breed, style: .styleA)
        let hasB = assets.isStyleAvailable(breed: settings.breed, style: .styleB)
        miStyleA.isEnabled = hasA
        miStyleA.title = hasA ? "软萌绘本风" : "软萌绘本风 (待补齐)"
        miStyleB.isEnabled = hasB
        miStyleB.title = hasB ? "写实真猫风" : "写实真猫风 (待补齐)"

        let isA = (settings.style == .styleA)
        miStyleA.state = isA ? .on : .off
        miStyleB.state = isA ? .off : .on
        miDangle.isEnabled = isA
        miPoke.isEnabled = isA
        miAutoStart.state = settings.autoStart ? .on : .off
        miSnooze.title = scheduler.isSnoozed(now: Date()) ? "立即召唤小猫" : "暂时躲起来 1 小时"
    }

    private func updateStatusItemAppearance() {
        guard let btn = statusItem?.button else { return }
        btn.image = assets.menuBarIcon(for: settings.breed)
        let cups = waterLog.getCups(for: Date())
        let target = settings.targetCups
        btn.toolTip = "WaterBuddy · 今日已喝 \(cups) / \(target) 杯"
    }

    private func onLogicTick() {
        let now = Date()
        let dayKey = WaterLogData.dateKey(for: now)
        if dayKey != currentDateKey {
            currentDateKey = dayKey
            updateStatusItemAppearance()
            dashboard?.refreshDataView()
        }

        let snoozed = scheduler.isSnoozed(now: now)
        petView.setSnoozeHidden(snoozed)
        if snoozed { return }

        let fullscreen = FullscreenDetector.isFullscreenActive()
        petView.setFullscreenHidden(fullscreen)
        if fullscreen { return }

        let quiet = ReminderScheduler.isQuietHours(settings: settings, localNow: now)
        let sedThreshold: TimeInterval = options.debugMode ? 45.0 : TimeInterval(settings.sedentaryMinutes * 60)
        let awayThreshold: TimeInterval = options.debugMode ? 25.0 : TimeInterval(settings.awayResetMinutes * 60)
        let sedentaryHit = activityMonitor.pollAndCheckSedentary(sedentaryThreshold: sedThreshold, awayThreshold: awayThreshold)

        if petView.isBusyWithReminderOrAction { return }

        if !quiet && options.previewState.isEmpty {
            if scheduler.shouldTriggerWaterReminder(settings: settings, now: now, awayThreshold: awayThreshold) {
                let timeoutSec: TimeInterval = options.debugMode ? 20.0 : TimeInterval(settings.reminderAutoHideMinutes * 60)
                if ReminderScheduler.shouldShowDehydrated(settings: settings, now: now) {
                    petView.triggerDehydratedReminder(autoHide: true, timeoutSec: timeoutSec)
                } else {
                    petView.triggerThirstyReminder(autoHide: true, timeoutSec: timeoutSec)
                }
                return
            }
            if sedentaryHit {
                let timeoutSec: TimeInterval = options.debugMode ? 20.0 : TimeInterval(settings.reminderAutoHideMinutes * 60)
                petView.triggerSedentaryReminder(autoHide: true, timeoutSec: timeoutSec)
                return
            }
        }

        if options.previewState.isEmpty {
            let idleSec = ActivityMonitor.systemIdleSeconds()
            let sleepIdleSec: TimeInterval = options.debugMode ? 35.0 : 180.0
            if idleSec >= sleepIdleSec {
                if petView.currentState == .idle {
                    petView.triggerSleepTheater(autoIdle: true, forceOverride: false)
                }
                return
            } else {
                petView.wakeFromAutoSleepIfIdle()
            }

            if petView.currentState == .idle {
                let idleDecision = scheduler.shouldStartIdleAction(now: now)
                if idleDecision.trigger {
                    if idleDecision.preferTyping {
                        petView.triggerTypingTheater(forceOverride: false)
                    } else {
                        petView.triggerSleepTheater(autoIdle: false, forceOverride: false)
                    }
                }
            }
        }
    }

    private func adjustCups(_ delta: Int) {
        let rec = waterLog.getOrCreateDay(date: Date(), targetCups: settings.targetCups)
        rec.cups = max(0, min(30, rec.cups + delta))
        Storage.saveWaterLog(waterLog)

        if delta > 0 {
            let now = Date()
            settings.missedWaterCount = 0
            settings.lastDrinkIsoUtc = ReminderScheduler.formatIsoUtc(now)
            scheduler.scheduleNextWaterReminder(settings: settings, now: now)
            Storage.saveSettings(settings)
        }
        updateStatusItemAppearance()
        dashboard?.refreshDataView()
    }

    private func onWaterReminderMissed() {
        settings.missedWaterCount = min(20, settings.missedWaterCount + 1)
        scheduler.scheduleNextWaterReminder(settings: settings, now: Date())
        Storage.saveSettings(settings)
    }

    private func switchBreed(_ newBreed: CatBreed) {
        guard assets.isBreedAvailable(newBreed) else { return }
        let resolvedStyle = assets.resolveAvailableStyle(for: newBreed, desired: settings.style)
        if settings.breed == newBreed && settings.style == resolvedStyle &&
           assets.currentBreed == newBreed && assets.currentStyle == resolvedStyle {
            return
        }
        settings.breed = newBreed
        settings.style = resolvedStyle
        assets.switchPack(breed: newBreed, style: resolvedStyle)
        updateStatusItemAppearance()
        petView.forceRepaintStyleSwitch()
        syncMenuChecks()
        Storage.saveSettings(settings)
        dashboard?.refreshDataView()
    }

    private func switchStyle(_ newStyle: PetStyle) {
        guard assets.isStyleAvailable(breed: settings.breed, style: newStyle) else { return }
        if settings.style == newStyle && assets.currentStyle == newStyle { return }
        settings.style = newStyle
        assets.switchPack(breed: settings.breed, style: newStyle)
        petView.forceRepaintStyleSwitch()
        syncMenuChecks()
        Storage.saveSettings(settings)
        dashboard?.refreshDataView()
    }

    private func triggerPreview(_ kind: String) {
        scheduler.clearSnooze()
        petView.setSnoozeHidden(false)
        petView.setFullscreenHidden(false)
        petView.showNoActivate()

        let timeoutSec: TimeInterval = options.debugMode ? 25.0 : TimeInterval(settings.reminderAutoHideMinutes * 60)
        switch kind {
        case "thirsty": petView.triggerThirstyReminder(autoHide: true, timeoutSec: timeoutSec)
        case "dehydrated": petView.triggerDehydratedReminder(autoHide: true, timeoutSec: timeoutSec)
        case "sedentary": petView.triggerSedentaryReminder(autoHide: true, timeoutSec: timeoutSec)
        case "idle": petView.triggerIdleReset()
        case "sleep": petView.triggerSleepTheater(autoIdle: false, forceOverride: true)
        case "typing": petView.triggerTypingTheater(forceOverride: true)
        case "pet": petView.triggerPetPreview(durationSec: 5.0)
        case "dangling": petView.triggerDanglingPreview(durationSec: 3.6)
        case "poke_belly": petView.triggerPokeBelly()
        default: break
        }
    }

    private func openDashboard(tab: Int) {
        if dashboard == nil {
            let dc = DashboardWindowController(settings: settings, waterLog: waterLog, assets: assets, noAutoStartFlag: options.noAutoStart)
            dc.onBreedChanged = { [weak self] b in self?.switchBreed(b) }
            dc.onStyleChanged = { [weak self] s in self?.switchStyle(s) }
            dc.onSettingsApplied = { [weak self] in self?.onSettingsApplied() }
            dc.onAdjustCup = { [weak self] d in self?.adjustCups(d) }
            dc.onPreview = { [weak self] k in self?.triggerPreview(k) }
            dashboard = dc
        }
        dashboard?.showTab(tab)
    }

    private func onSettingsApplied() {
        if !options.noAutoStart {
            Storage.setAutoStart(settings.autoStart)
        }
        let rec = waterLog.getOrCreateDay(date: Date(), targetCups: settings.targetCups)
        rec.targetCups = settings.targetCups
        Storage.saveWaterLog(waterLog)

        scheduler.scheduleNextWaterReminder(settings: settings, now: Date())
        Storage.saveSettings(settings)
        petView.refreshAppearanceSettings()
        updateStatusItemAppearance()
        syncMenuChecks()
    }

    // === Menu Actions ===

    @objc private func actOpenDashboard() {
        openDashboard(tab: 0)
    }

    @objc private func actAddCup() {
        adjustCups(1)
    }

    @objc private func actSwitchBreed(_ sender: NSMenuItem) {
        guard let breed = CatBreed(rawValue: sender.tag) else { return }
        switchBreed(breed)
    }

    @objc private func actSwitchStyle(_ sender: NSMenuItem) {
        guard let style = PetStyle(rawValue: sender.tag) else { return }
        switchStyle(style)
    }

    @objc private func actPreview(_ sender: NSMenuItem) {
        guard let kind = sender.representedObject as? String else { return }
        triggerPreview(kind)
    }

    @objc private func actToggleSnooze() {
        if scheduler.isSnoozed(now: Date()) {
            scheduler.clearSnooze()
            petView.setSnoozeHidden(false)
        } else {
            scheduler.snooze(for: 3600.0)
            petView.setSnoozeHidden(true)
        }
        syncMenuChecks()
    }

    @objc private func actResetPosition() {
        petView.resetToDefaultCorner()
        Storage.saveSettings(settings)
    }

    @objc private func actToggleAutoStart() {
        settings.autoStart.toggle()
        if !options.noAutoStart {
            Storage.setAutoStart(settings.autoStart)
        }
        Storage.saveSettings(settings)
        syncMenuChecks()
    }

    @objc private func actQuit() {
        NSApp.terminate(nil)
    }
}
