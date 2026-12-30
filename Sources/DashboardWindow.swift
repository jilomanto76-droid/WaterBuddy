import AppKit
import CoreGraphics
import Foundation

// Warm Siamese kitten palette matching Windows DashboardForm.cs
private enum Theme {
    static let bg = NSColor(srgbRed: 250/255, green: 246/255, blue: 240/255, alpha: 1)
    static let card = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
    static let cardBorder = NSColor(srgbRed: 234/255, green: 224/255, blue: 213/255, alpha: 1)
    static let inputBg = NSColor(srgbRed: 250/255, green: 247/255, blue: 242/255, alpha: 1)
    static let inputBorder = NSColor(srgbRed: 228/255, green: 218/255, blue: 206/255, alpha: 1)
    static let text = NSColor(srgbRed: 74/255, green: 62/255, blue: 54/255, alpha: 1)
    static let subText = NSColor(srgbRed: 136/255, green: 118/255, blue: 105/255, alpha: 1)
    static let muted = NSColor(srgbRed: 174/255, green: 159/255, blue: 146/255, alpha: 1)
    static let accent = NSColor(srgbRed: 118/255, green: 182/255, blue: 214/255, alpha: 1)
    static let accentDark = NSColor(srgbRed: 88/255, green: 152/255, blue: 188/255, alpha: 1)
    static let accentSoft = NSColor(srgbRed: 235/255, green: 245/255, blue: 251/255, alpha: 1)
    static let accentBorder = NSColor(srgbRed: 202/255, green: 226/255, blue: 241/255, alpha: 1)
    static let warmPill = NSColor(srgbRed: 242/255, green: 234/255, blue: 224/255, alpha: 1)
    static let warmSoft = NSColor(srgbRed: 247/255, green: 242/255, blue: 235/255, alpha: 1)
    static let warmBorder = NSColor(srgbRed: 232/255, green: 222/255, blue: 210/255, alpha: 1)
    static let roseSoft = NSColor(srgbRed: 252/255, green: 240/255, blue: 241/255, alpha: 1)
    static let roseBorder = NSColor(srgbRed: 238/255, green: 208/255, blue: 212/255, alpha: 1)
    static let roseText = NSColor(srgbRed: 178/255, green: 104/255, blue: 114/255, alpha: 1)
    static let track = NSColor(srgbRed: 238/255, green: 231/255, blue: 222/255, alpha: 1)
    static let error = NSColor(srgbRed: 220/255, green: 120/255, blue: 108/255, alpha: 1)
    static let success = NSColor(srgbRed: 88/255, green: 146/255, blue: 104/255, alpha: 1)
    static let mint = NSColor(srgbRed: 108/255, green: 186/255, blue: 152/255, alpha: 1)
    static let mintSoft = NSColor(srgbRed: 136/255, green: 200/255, blue: 172/255, alpha: 1)
    static let blueSoft = NSColor(srgbRed: 174/255, green: 212/255, blue: 232/255, alpha: 1)

    static func font(_ size: CGFloat, bold: Bool = false) -> NSFont {
        let name = bold ? "PingFangSC-Semibold" : "PingFangSC-Regular"
        return NSFont(name: name, size: size) ?? NSFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular)
    }
}

final class DashboardWindowController: NSWindowController, NSWindowDelegate {
    private let settings: AppSettings
    private let waterLog: WaterLogData
    private let assets: AssetManager
    private let noAutoStartFlag: Bool

    private var rootView: FlippedView!
    private var avatarView: AvatarCircleView!
    private var segStyle: SegmentedPillView!
    private var tabRecord: RoundButtonView!
    private var tabSettings: RoundButtonView!
    private var recordPanel: FlippedView!
    private var settingsPanel: FlippedView!

    // Record tab
    private var ringView: ProgressRingView!
    private var statusLabel: NSTextField!
    private var btnMinus: RoundButtonView!
    private var chartView: WeeklyChartView!

    // Settings tab
    private var segBreed: SegmentedPillView!
    private var txtGoalMl: RoundedFieldView!
    private var txtCupMl: RoundedFieldView!
    private var badgeTargetCups: PillBadgeView!
    private var segSize: SegmentedPillView!
    private var swBubbles: NSSwitch!

    private var txtIntervalMin: RoundedFieldView!
    private var txtIntervalMax: RoundedFieldView!
    private var txtSedentary: RoundedFieldView!
    private var txtAway: RoundedFieldView!
    private var txtAutoHide: RoundedFieldView!
    private var txtQuietStart: RoundedFieldView!
    private var txtQuietEnd: RoundedFieldView!
    private var swAutoStart: NSSwitch!

    private var btnPrevDangle: RoundButtonView!
    private var btnPrevPoke: RoundButtonView!
    private var lblExclusiveHint: NSTextField!
    private var lblSaveHint: NSTextField!
    private var saveHintTimer: Timer?
    private var syncingControls: Bool = false

    var onBreedChanged: ((CatBreed) -> Void)?
    var onStyleChanged: ((PetStyle) -> Void)?
    var onSettingsApplied: (() -> Void)?
    var onAdjustCup: ((Int) -> Void)?
    var onPreview: ((String) -> Void)?

    init(settings: AppSettings, waterLog: WaterLogData, assets: AssetManager, noAutoStartFlag: Bool) {
        self.settings = settings
        self.waterLog = waterLog
        self.assets = assets
        self.noAutoStartFlag = noAutoStartFlag

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 548, height: 678),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        win.title = "WaterBuddy"
        win.backgroundColor = Theme.bg
        win.isReleasedWhenClosed = false
        win.center()

        super.init(window: win)
        win.delegate = self
        buildUI()
        syncControlsFromSettings()
        refreshDataView()
        switchTab(0)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        saveHintTimer?.invalidate()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.orderOut(nil)
        return false
    }

    func showTab(_ index: Int) {
        refreshDataView()
        switchTab(index)
        if let win = window {
            if !win.isVisible { win.makeKeyAndOrderFront(nil) }
            if win.isMiniaturized { win.deminiaturize(nil) }
            win.orderFrontRegardless()
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    func refreshDataView() {
        let targetCups = settings.targetCups
        let todayCups = waterLog.getCups(for: Date())

        ringView.cups = todayCups
        ringView.targetCups = targetCups
        ringView.needsDisplay = true

        if todayCups <= 0 {
            statusLabel.stringValue = "今天还没开喝喵，快喝第一杯吧~"
        } else if todayCups < targetCups {
            statusLabel.stringValue = "再喝 \(targetCups - todayCups) 杯就达标啦，继续加油喵！"
        } else if todayCups == targetCups {
            statusLabel.stringValue = "今日喝水目标达成！小猫超开心~"
        } else {
            statusLabel.stringValue = "超额完成啦，真是水润好主人喵！"
        }

        btnMinus.isEnabledState = todayCups > 0
        chartView.updateData(log: waterLog, targetCups: targetCups)
        refreshAvatarAndStyleState()
    }

    func refreshAvatarAndStyleState() {
        avatarView.image = assets.poseImage(.idle)
        avatarView.needsDisplay = true

        let isA = settings.style == .styleA
        let hasA = assets.isStyleAvailable(breed: settings.breed, style: .styleA)
        let hasB = assets.isStyleAvailable(breed: settings.breed, style: .styleB)

        syncingControls = true
        segStyle.setSegmentEnabled(0, enabled: hasA)
        segStyle.setSegmentEnabled(1, enabled: hasB)
        segStyle.selectedIndex = isA ? 0 : 1
        if let bIdx = assets.availableBreeds.firstIndex(of: settings.breed) {
            segBreed.selectedIndex = bIdx
        }
        syncingControls = false

        btnPrevDangle.isEnabledState = isA
        btnPrevPoke.isEnabledState = isA
        lblExclusiveHint.stringValue = isA ? "拖拽拎起 / 点肚子互动" : "仅软萌绘本风可用"
    }

    private func buildUI() {
        guard let win = window else { return }
        rootView = FlippedView(frame: NSRect(x: 0, y: 0, width: 548, height: 678), bgColor: Theme.bg)
        win.contentView = rootView

        // Header
        avatarView = AvatarCircleView(frame: NSRect(x: 20, y: 19, width: 54, height: 54))
        avatarView.image = assets.poseImage(.idle)
        rootView.addSubview(avatarView)

        let lblTitle = makeLabel("WaterBuddy", frame: NSRect(x: 84, y: 20, width: 220, height: 26), font: Theme.font(18, bold: true), color: Theme.text)
        rootView.addSubview(lblTitle)

        let lblSub = makeLabel("喝水与活动小管家 · 轻柔陪伴", frame: NSRect(x: 85, y: 49, width: 220, height: 18), font: Theme.font(11.5), color: Theme.subText)
        rootView.addSubview(lblSub)

        segStyle = SegmentedPillView(frame: NSRect(x: 324, y: 30, width: 204, height: 34), items: ["软萌绘本风", "写实真猫风"], trackColor: Theme.warmPill)
        segStyle.onSelectionChanged = { [weak self] idx in
            guard let self = self, !self.syncingControls else { return }
            self.onStyleChanged?(idx == 1 ? .styleB : .styleA)
            self.refreshAvatarAndStyleState()
        }
        rootView.addSubview(segStyle)

        // Sub-tabs
        tabRecord = RoundButtonView(frame: NSRect(x: 20, y: 86, width: 104, height: 34), title: "喝水记录", active: true)
        tabRecord.cornerRadius = 17
        tabRecord.activeBg = Theme.text
        tabRecord.activeHoverBg = NSColor(srgbRed: 92/255, green: 78/255, blue: 68/255, alpha: 1)
        tabRecord.activeFg = .white
        tabRecord.inactiveBg = Theme.warmPill
        tabRecord.inactiveFg = Theme.subText
        tabRecord.onClick = { [weak self] in self?.switchTab(0) }
        rootView.addSubview(tabRecord)

        tabSettings = RoundButtonView(frame: NSRect(x: 132, y: 86, width: 114, height: 34), title: "设置与预览", active: false)
        tabSettings.cornerRadius = 17
        tabSettings.activeBg = Theme.text
        tabSettings.activeHoverBg = NSColor(srgbRed: 92/255, green: 78/255, blue: 68/255, alpha: 1)
        tabSettings.activeFg = .white
        tabSettings.inactiveBg = Theme.warmPill
        tabSettings.inactiveFg = Theme.subText
        tabSettings.onClick = { [weak self] in self?.switchTab(1) }
        rootView.addSubview(tabSettings)

        recordPanel = buildRecordPanel()
        recordPanel.frame = NSRect(x: 20, y: 130, width: 508, height: 532)
        rootView.addSubview(recordPanel)

        settingsPanel = buildSettingsPanel()
        settingsPanel.frame = NSRect(x: 20, y: 130, width: 508, height: 532)
        rootView.addSubview(settingsPanel)
    }

    private func buildRecordPanel() -> FlippedView {
        let p = FlippedView(frame: NSRect(x: 0, y: 0, width: 508, height: 532), bgColor: Theme.bg)

        // Hero Card (cup-only progress ring)
        let hero = CardView(frame: NSRect(x: 0, y: 0, width: 508, height: 226))
        p.addSubview(hero)

        ringView = ProgressRingView(frame: NSRect(x: 28, y: 30, width: 166, height: 166))
        hero.addSubview(ringView)

        hero.addSubview(makeLabel("今日喝水进度", frame: NSRect(x: 220, y: 40, width: 260, height: 22), font: Theme.font(13.5, bold: true), color: Theme.subText))

        statusLabel = makeLabel("", frame: NSRect(x: 220, y: 68, width: 264, height: 24), font: Theme.font(12.5), color: Theme.text)
        hero.addSubview(statusLabel)

        let btnPlus = RoundButtonView(frame: NSRect(x: 220, y: 104, width: 262, height: 42), title: "喝了一杯  (+1 杯)", active: true)
        btnPlus.cornerRadius = 13
        btnPlus.titleFont = Theme.font(13, bold: true)
        btnPlus.activeBg = Theme.accent
        btnPlus.activeHoverBg = Theme.accentDark
        btnPlus.activeFg = .white
        btnPlus.onClick = { [weak self] in self?.onAdjustCup?(1) }
        hero.addSubview(btnPlus)

        btnMinus = RoundButtonView(frame: NSRect(x: 220, y: 156, width: 130, height: 34), title: "减一杯  (-1 杯)", active: false)
        btnMinus.cornerRadius = 11
        btnMinus.inactiveBg = Theme.warmSoft
        btnMinus.inactiveFg = Theme.subText
        btnMinus.borderColor = Theme.cardBorder
        btnMinus.onClick = { [weak self] in self?.onAdjustCup?(-1) }
        hero.addSubview(btnMinus)

        let lblTip = makeLabel("点提醒小猫倒水\n也会自动 +1 杯", frame: NSRect(x: 362, y: 155, width: 124, height: 36), font: Theme.font(10.5), color: Theme.muted)
        lblTip.maximumNumberOfLines = 2
        hero.addSubview(lblTip)

        // 7-day cup bar chart card
        let chartCard = CardView(frame: NSRect(x: 0, y: 240, width: 508, height: 284))
        p.addSubview(chartCard)

        chartCard.addSubview(makeLabel("最近 7 天喝水杯数", frame: NSRect(x: 20, y: 16, width: 220, height: 22), font: Theme.font(13.5, bold: true), color: Theme.text))
        chartCard.addSubview(makeLabel("虚线为每日目标杯数", frame: NSRect(x: 374, y: 19, width: 118, height: 18), font: Theme.font(10.8), color: Theme.muted, alignment: .right))

        chartView = WeeklyChartView(frame: NSRect(x: 16, y: 50, width: 476, height: 218))
        chartCard.addSubview(chartView)

        return p
    }

    private func buildSettingsPanel() -> FlippedView {
        let p = FlippedView(frame: NSRect(x: 0, y: 0, width: 508, height: 532), bgColor: Theme.bg)

        // Card 1: 饮水目标与小猫外观
        let card1 = CardView(frame: NSRect(x: 0, y: 0, width: 508, height: 160))
        p.addSubview(card1)
        card1.addSubview(makeLabel("饮水目标与小猫外观", frame: NSRect(x: 18, y: 12, width: 260, height: 20), font: Theme.font(13.5, bold: true), color: Theme.text))

        card1.addSubview(makeLabel("猫咪品种", frame: NSRect(x: 18, y: 46, width: 58, height: 20), font: Theme.font(12), color: Theme.subText))
        let breedLabels = assets.availableBreeds.map { $0.displayName }
        let breedPillW = max(160, CGFloat(breedLabels.count) * 92.0)
        segBreed = SegmentedPillView(frame: NSRect(x: 80, y: 41, width: breedPillW, height: 30), items: breedLabels, trackColor: Theme.warmPill)
        segBreed.onSelectionChanged = { [weak self] idx in
            guard let self = self, !self.syncingControls else { return }
            if idx >= 0 && idx < self.assets.availableBreeds.count {
                self.onBreedChanged?(self.assets.availableBreeds[idx])
            }
        }
        card1.addSubview(segBreed)

        card1.addSubview(makeLabel("每日目标", frame: NSRect(x: 18, y: 85, width: 58, height: 20), font: Theme.font(12), color: Theme.subText))
        txtGoalMl = RoundedFieldView(frame: NSRect(x: 80, y: 80, width: 68, height: 30), maxLength: 4)
        txtGoalMl.onTextChanged = { [weak self] in self?.updateComputedCupsLabel() }
        card1.addSubview(txtGoalMl)
        card1.addSubview(makeLabel("ml", frame: NSRect(x: 153, y: 86, width: 26, height: 18), font: Theme.font(11), color: Theme.muted))

        card1.addSubview(makeLabel("每杯容量", frame: NSRect(x: 190, y: 85, width: 58, height: 20), font: Theme.font(12), color: Theme.subText))
        txtCupMl = RoundedFieldView(frame: NSRect(x: 252, y: 80, width: 62, height: 30), maxLength: 4)
        txtCupMl.onTextChanged = { [weak self] in self?.updateComputedCupsLabel() }
        card1.addSubview(txtCupMl)
        card1.addSubview(makeLabel("ml", frame: NSRect(x: 319, y: 86, width: 26, height: 18), font: Theme.font(11), color: Theme.muted))

        badgeTargetCups = PillBadgeView(frame: NSRect(x: 364, y: 80, width: 126, height: 30), text: "每天目标 5 杯")
        card1.addSubview(badgeTargetCups)

        card1.addSubview(makeLabel("小猫尺寸", frame: NSRect(x: 18, y: 124, width: 58, height: 20), font: Theme.font(12), color: Theme.subText))
        segSize = SegmentedPillView(frame: NSRect(x: 80, y: 119, width: 156, height: 30), items: ["小", "中", "大"], trackColor: Theme.warmPill)
        card1.addSubview(segSize)

        card1.addSubview(makeLabel("显示气泡", frame: NSRect(x: 374, y: 124, width: 60, height: 20), font: Theme.font(12), color: Theme.subText))
        swBubbles = NSSwitch(frame: NSRect(x: 446, y: 123, width: 42, height: 22))
        swBubbles.controlSize = .small
        swBubbles.sizeToFit()
        swBubbles.frame.origin = NSPoint(x: 490 - swBubbles.frame.width, y: 122 + (22 - swBubbles.frame.height) * 0.5)
        card1.addSubview(swBubbles)

        // Card 2: 提醒与安静时段
        let card2 = CardView(frame: NSRect(x: 0, y: 172, width: 508, height: 156))
        p.addSubview(card2)
        card2.addSubview(makeLabel("提醒与安静时段", frame: NSRect(x: 18, y: 12, width: 260, height: 20), font: Theme.font(13.5, bold: true), color: Theme.text))

        card2.addSubview(makeLabel("喝水提醒", frame: NSRect(x: 18, y: 46, width: 58, height: 20), font: Theme.font(12), color: Theme.subText))
        card2.addSubview(makeLabel("每", frame: NSRect(x: 82, y: 46, width: 18, height: 20), font: Theme.font(12), color: Theme.subText))
        txtIntervalMin = RoundedFieldView(frame: NSRect(x: 104, y: 41, width: 56, height: 30), maxLength: 3)
        card2.addSubview(txtIntervalMin)
        card2.addSubview(makeLabel("至", frame: NSRect(x: 168, y: 46, width: 18, height: 20), font: Theme.font(12), color: Theme.subText))
        txtIntervalMax = RoundedFieldView(frame: NSRect(x: 192, y: 41, width: 56, height: 30), maxLength: 3)
        card2.addSubview(txtIntervalMax)
        card2.addSubview(makeLabel("分钟随机提醒", frame: NSRect(x: 258, y: 46, width: 120, height: 20), font: Theme.font(12), color: Theme.subText))

        card2.addSubview(makeLabel("久坐阈值", frame: NSRect(x: 18, y: 85, width: 58, height: 20), font: Theme.font(12), color: Theme.subText))
        txtSedentary = RoundedFieldView(frame: NSRect(x: 80, y: 80, width: 50, height: 30), maxLength: 3)
        card2.addSubview(txtSedentary)
        card2.addSubview(makeLabel("分钟", frame: NSRect(x: 135, y: 86, width: 32, height: 18), font: Theme.font(11), color: Theme.muted))

        card2.addSubview(makeLabel("离开清零", frame: NSRect(x: 184, y: 85, width: 58, height: 20), font: Theme.font(12), color: Theme.subText))
        txtAway = RoundedFieldView(frame: NSRect(x: 246, y: 80, width: 50, height: 30), maxLength: 3)
        card2.addSubview(txtAway)
        card2.addSubview(makeLabel("分钟", frame: NSRect(x: 301, y: 86, width: 32, height: 18), font: Theme.font(11), color: Theme.muted))

        card2.addSubview(makeLabel("自动收起", frame: NSRect(x: 348, y: 85, width: 58, height: 20), font: Theme.font(12), color: Theme.subText))
        txtAutoHide = RoundedFieldView(frame: NSRect(x: 410, y: 80, width: 46, height: 30), maxLength: 2)
        card2.addSubview(txtAutoHide)
        card2.addSubview(makeLabel("分钟", frame: NSRect(x: 461, y: 86, width: 32, height: 18), font: Theme.font(11), color: Theme.muted))

        card2.addSubview(makeLabel("免打扰", frame: NSRect(x: 18, y: 122, width: 58, height: 20), font: Theme.font(12), color: Theme.subText))
        txtQuietStart = RoundedFieldView(frame: NSRect(x: 80, y: 117, width: 68, height: 30), maxLength: 5)
        card2.addSubview(txtQuietStart)
        card2.addSubview(makeLabel("至", frame: NSRect(x: 155, y: 123, width: 18, height: 18), font: Theme.font(11), color: Theme.muted))
        txtQuietEnd = RoundedFieldView(frame: NSRect(x: 178, y: 117, width: 68, height: 30), maxLength: 5)
        card2.addSubview(txtQuietEnd)

        if noAutoStartFlag {
            card2.addSubview(makeLabel("(本次跳过写入)", frame: NSRect(x: 268, y: 123, width: 96, height: 18), font: Theme.font(10.5), color: Theme.muted))
        }

        card2.addSubview(makeLabel("开机自启", frame: NSRect(x: 374, y: 122, width: 60, height: 20), font: Theme.font(12), color: Theme.subText))
        swAutoStart = NSSwitch(frame: NSRect(x: 446, y: 121, width: 42, height: 22))
        swAutoStart.controlSize = .small
        swAutoStart.sizeToFit()
        swAutoStart.frame.origin = NSPoint(x: 490 - swAutoStart.frame.width, y: 120 + (22 - swAutoStart.frame.height) * 0.5)
        card2.addSubview(swAutoStart)

        // Card 3: 即时动画预览 (3 rows)
        let card3 = CardView(frame: NSRect(x: 0, y: 340, width: 508, height: 142))
        p.addSubview(card3)
        card3.addSubview(makeLabel("即时动画预览", frame: NSRect(x: 18, y: 11, width: 260, height: 20), font: Theme.font(13.5, bold: true), color: Theme.text))

        card3.addSubview(makeLabel("提醒互动", frame: NSRect(x: 18, y: 42, width: 58, height: 18), font: Theme.font(11), color: Theme.muted))
        card3.addSubview(makePreviewPill("喝水提醒", x: 82, y: 37, w: 128, tone: 0, action: "thirsty"))
        card3.addSubview(makePreviewPill("快渴死彩蛋", x: 222, y: 37, w: 128, tone: 0, action: "dehydrated"))
        card3.addSubview(makePreviewPill("久坐提醒", x: 362, y: 37, w: 128, tone: 0, action: "sedentary"))

        card3.addSubview(makeLabel("日常动作", frame: NSRect(x: 18, y: 77, width: 58, height: 18), font: Theme.font(11), color: Theme.muted))
        card3.addSubview(makePreviewPill("乖乖坐姿", x: 82, y: 72, w: 94, tone: 1, action: "idle"))
        card3.addSubview(makePreviewPill("趴着打盹", x: 187, y: 72, w: 94, tone: 1, action: "sleep"))
        card3.addSubview(makePreviewPill("敲小键盘", x: 292, y: 72, w: 94, tone: 1, action: "typing"))
        card3.addSubview(makePreviewPill("抚摸眯眼", x: 396, y: 72, w: 94, tone: 1, action: "pet"))

        card3.addSubview(makeLabel("绘本专属", frame: NSRect(x: 18, y: 112, width: 58, height: 18), font: Theme.font(11), color: Theme.muted))
        btnPrevDangle = makePreviewPill("拎后颈皮", x: 82, y: 107, w: 102, tone: 2, action: "dangling")
        card3.addSubview(btnPrevDangle)
        btnPrevPoke = makePreviewPill("戳肚子", x: 196, y: 107, w: 102, tone: 2, action: "poke_belly")
        card3.addSubview(btnPrevPoke)

        lblExclusiveHint = makeLabel("", frame: NSRect(x: 310, y: 112, width: 180, height: 18), font: Theme.font(11), color: Theme.muted)
        card3.addSubview(lblExclusiveHint)

        // Bottom Save Bar
        lblSaveHint = makeLabel("", frame: NSRect(x: 6, y: 499, width: 350, height: 22), font: Theme.font(12), color: Theme.success)
        p.addSubview(lblSaveHint)

        let btnSave = RoundButtonView(frame: NSRect(x: 366, y: 492, width: 142, height: 36), title: "保存设置", active: true)
        btnSave.cornerRadius = 12
        btnSave.titleFont = Theme.font(13, bold: true)
        btnSave.activeBg = Theme.accent
        btnSave.activeHoverBg = Theme.accentDark
        btnSave.activeFg = .white
        btnSave.onClick = { [weak self] in self?.handleSaveClicked() }
        p.addSubview(btnSave)

        return p
    }

    private func makeLabel(_ text: String, frame: NSRect, font: NSFont, color: NSColor, alignment: NSTextAlignment = .left) -> NSTextField {
        let tf = NSTextField(labelWithString: text)
        tf.frame = frame
        tf.font = font
        tf.textColor = color
        tf.alignment = alignment
        tf.isBezeled = false
        tf.isEditable = false
        tf.isSelectable = false
        tf.drawsBackground = false
        return tf
    }

    private func makePreviewPill(_ title: String, x: CGFloat, y: CGFloat, w: CGFloat, tone: Int, action: String) -> RoundButtonView {
        let b = RoundButtonView(frame: NSRect(x: x, y: y, width: w, height: 28), title: title, active: false)
        b.cornerRadius = 14
        b.titleFont = Theme.font(12)
        if tone == 0 {
            b.inactiveBg = Theme.accentSoft
            b.inactiveFg = Theme.accentDark
            b.borderColor = Theme.accentBorder
        } else if tone == 2 {
            b.inactiveBg = Theme.roseSoft
            b.inactiveFg = Theme.roseText
            b.borderColor = Theme.roseBorder
        } else {
            b.inactiveBg = Theme.warmSoft
            b.inactiveFg = Theme.text
            b.borderColor = Theme.warmBorder
        }
        b.onClick = { [weak self] in self?.onPreview?(action) }
        return b
    }

    private func switchTab(_ index: Int) {
        let rec = (index == 0)
        recordPanel.isHidden = !rec
        settingsPanel.isHidden = rec
        tabRecord.isActive = rec
        tabSettings.isActive = !rec
        if rec { refreshDataView() }
    }

    private func syncControlsFromSettings() {
        syncingControls = true
        txtGoalMl.text = "\(settings.dailyGoalMl)"
        txtCupMl.text = "\(settings.cupSizeMl)"
        updateComputedCupsLabel()

        segStyle.selectedIndex = (settings.style == .styleB) ? 1 : 0
        if settings.petSizePx <= 128 {
            segSize.selectedIndex = 0
        } else if settings.petSizePx >= 200 {
            segSize.selectedIndex = 2
        } else {
            segSize.selectedIndex = 1
        }
        swBubbles.state = settings.showBubbles ? .on : .off

        txtIntervalMin.text = "\(settings.waterIntervalMinMinutes)"
        txtIntervalMax.text = "\(settings.waterIntervalMaxMinutes)"
        txtSedentary.text = "\(settings.sedentaryMinutes)"
        txtAway.text = "\(settings.awayResetMinutes)"
        txtAutoHide.text = "\(settings.reminderAutoHideMinutes)"
        txtQuietStart.text = settings.quietStart
        txtQuietEnd.text = settings.quietEnd
        swAutoStart.state = settings.autoStart ? .on : .off
        clearAllErrors()
        syncingControls = false
    }

    private func clearAllErrors() {
        let all: [RoundedFieldView?] = [txtGoalMl, txtCupMl, txtIntervalMin, txtIntervalMax, txtSedentary, txtAway, txtAutoHide, txtQuietStart, txtQuietEnd]
        for f in all { f?.hasError = false }
    }

    private func updateComputedCupsLabel() {
        let goalRaw = Int(txtGoalMl.text.trimmingCharacters(in: .whitespaces))
        let cupRaw = Int(txtCupMl.text.trimmingCharacters(in: .whitespaces))
        guard let g0 = goalRaw, g0 > 0, let c0 = cupRaw, c0 > 0 else {
            badgeTargetCups.text = "目标待填写"
            return
        }
        let goal = max(500, min(6000, g0))
        let cup = max(100, min(1500, c0))
        let cups = max(1, (goal + cup - 1) / cup)
        badgeTargetCups.text = "每天目标 \(cups) 杯"
    }

    private func parseIntRange(_ field: RoundedFieldView, minVal: Int, maxVal: Int) -> Int? {
        guard let v = Int(field.text.trimmingCharacters(in: .whitespaces)), v >= minVal && v <= maxVal else {
            field.hasError = true
            return nil
        }
        return v
    }

    private func parseTimeField(_ field: RoundedFieldView) -> String? {
        guard let t = AppSettings.parseTime(field.text) else {
            field.hasError = true
            return nil
        }
        return String(format: "%02d:%02d", t.hour, t.minute)
    }

    private func showSaveHint(_ msg: String, isError: Bool) {
        lblSaveHint.textColor = isError ? Theme.error : Theme.success
        lblSaveHint.stringValue = msg
        saveHintTimer?.invalidate()
        let t = Timer(timeInterval: 2.6, repeats: false) { [weak self] _ in
            self?.lblSaveHint.stringValue = ""
        }
        RunLoop.main.add(t, forMode: .common)
        saveHintTimer = t
    }

    private func handleSaveClicked() {
        clearAllErrors()
        let goalMl = parseIntRange(txtGoalMl, minVal: 500, maxVal: 6000)
        let cupMl = parseIntRange(txtCupMl, minVal: 100, maxVal: 1500)
        let intMin = parseIntRange(txtIntervalMin, minVal: 5, maxVal: 360)
        let intMax = parseIntRange(txtIntervalMax, minVal: 5, maxVal: 360)
        if let lo = intMin, let hi = intMax, lo > hi {
            txtIntervalMin.hasError = true
            txtIntervalMax.hasError = true
            showSaveHint("喝水间隔最小值不能大于最大值哦", isError: true)
            return
        }
        let sedMin = parseIntRange(txtSedentary, minVal: 15, maxVal: 180)
        let awayMin = parseIntRange(txtAway, minVal: 3, maxVal: 60)
        let hideMin = parseIntRange(txtAutoHide, minVal: 1, maxVal: 15)
        let qStart = parseTimeField(txtQuietStart)
        let qEnd = parseTimeField(txtQuietEnd)

        guard let g = goalMl, let c = cupMl, let lo = intMin, let hi = intMax,
              let s = sedMin, let a = awayMin, let h = hideMin,
              let qs = qStart, let qe = qEnd else {
            showSaveHint("请检查标红项（间隔 5–360 分钟，时间如 23:30）", isError: true)
            return
        }

        settings.dailyGoalMl = g
        settings.cupSizeMl = c
        settings.petSizePx = (segSize.selectedIndex == 0) ? 128 : (segSize.selectedIndex == 2 ? 200 : 164)
        settings.showBubbles = (swBubbles.state == .on)
        settings.waterIntervalMinMinutes = lo
        settings.waterIntervalMaxMinutes = hi
        settings.sedentaryMinutes = s
        settings.awayResetMinutes = a
        settings.reminderAutoHideMinutes = h
        settings.quietStart = qs
        settings.quietEnd = qe
        settings.autoStart = (swAutoStart.state == .on)
        settings.sanitize()

        syncControlsFromSettings()
        onSettingsApplied?()
        refreshDataView()
        showSaveHint("✓ 设置已保存并立即生效", isError: false)
    }
}

// === Custom warm AppKit owner-drawn controls ===

private class FlippedView: NSView {
    var bgColor: NSColor?
    override var isFlipped: Bool { return true }

    init(frame: NSRect, bgColor: NSColor? = nil) {
        self.bgColor = bgColor
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ dirtyRect: NSRect) {
        if let bg = bgColor {
            bg.setFill()
            dirtyRect.fill()
        }
    }
}

private final class CardView: FlippedView {
    init(frame: NSRect) {
        super.init(frame: frame, bgColor: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: r, xRadius: 16, yRadius: 16)
        Theme.card.setFill()
        path.fill()
        Theme.cardBorder.setStroke()
        path.lineWidth = 1.0
        path.stroke()
    }
}

private final class AvatarCircleView: NSView {
    var image: NSImage?
    override var isFlipped: Bool { return true }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 1, dy: 1)
        let clip = NSBezierPath(ovalIn: r)
        Theme.card.setFill()
        clip.fill()

        if let img = image {
            NSGraphicsContext.saveGraphicsState()
            clip.addClip()
            // Zoom head crop equivalent to Windows (0.16, 0.04, 0.72, 0.68)
            let sw = r.width / 0.72
            let sh = r.height / 0.68
            let drawRect = NSRect(x: r.minX - 0.16 * sw, y: r.minY - 0.04 * sh, width: sw, height: sh)
            img.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1.0, respectFlipped: true, hints: nil)
            NSGraphicsContext.restoreGraphicsState()
        }
        Theme.cardBorder.setStroke()
        clip.lineWidth = 1.5
        clip.stroke()
    }
}

private final class PillBadgeView: NSView {
    var text: String { didSet { needsDisplay = true } }
    override var isFlipped: Bool { return true }

    init(frame: NSRect, text: String) {
        self.text = text
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 0.5, dy: 0.5)
        let rad = min(r.height * 0.5, 15)
        let path = NSBezierPath(roundedRect: r, xRadius: rad, yRadius: rad)
        Theme.accentSoft.setFill()
        path.fill()
        Theme.accentBorder.setStroke()
        path.lineWidth = 1.0
        path.stroke()

        let attrs: [NSAttributedString.Key: Any] = [
            .font: Theme.font(12, bold: true),
            .foregroundColor: Theme.accentDark
        ]
        let ns = text as NSString
        let sz = ns.size(withAttributes: attrs)
        ns.draw(at: NSPoint(x: (bounds.width - sz.width) * 0.5, y: (bounds.height - sz.height) * 0.5), withAttributes: attrs)
    }
}

private final class RoundedFieldView: NSView, NSTextFieldDelegate {
    private let textField: NSTextField
    private let maxLength: Int
    private var isFocused: Bool = false { didSet { needsDisplay = true } }
    var hasError: Bool = false { didSet { needsDisplay = true } }
    var onTextChanged: (() -> Void)?

    var text: String {
        get { return textField.stringValue }
        set { textField.stringValue = newValue }
    }

    override var isFlipped: Bool { return true }

    init(frame: NSRect, maxLength: Int) {
        self.maxLength = maxLength
        self.textField = NSTextField(frame: NSRect(x: 6, y: (frame.height - 19) * 0.5, width: max(10, frame.width - 12), height: 19))
        super.init(frame: frame)

        textField.isBezeled = false
        textField.drawsBackground = false
        textField.focusRingType = .none
        textField.alignment = .center
        textField.font = Theme.font(12.5)
        textField.textColor = Theme.text
        textField.delegate = self
        addSubview(textField)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func controlTextDidBeginEditing(_ obj: Notification) {
        isFocused = true
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        isFocused = false
    }

    func controlTextDidChange(_ obj: Notification) {
        if textField.stringValue.count > maxLength {
            textField.stringValue = String(textField.stringValue.prefix(maxLength))
        }
        if hasError { hasError = false }
        onTextChanged?()
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(textField)
    }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 1, dy: 1)
        let path = NSBezierPath(roundedRect: r, xRadius: 10, yRadius: 10)
        (isFocused ? NSColor.white : Theme.inputBg).setFill()
        path.fill()
        let border = hasError ? Theme.error : (isFocused ? Theme.accent : Theme.inputBorder)
        border.setStroke()
        path.lineWidth = (isFocused || hasError) ? 1.4 : 1.0
        path.stroke()
    }
}

private final class SegmentedPillView: NSView {
    private let items: [String]
    private var enabledFlags: [Bool]
    private var hoverIndex: Int = -1
    private var trackingArea: NSTrackingArea?
    private let trackColor: NSColor
    var onSelectionChanged: ((Int) -> Void)?

    var selectedIndex: Int = 0 {
        didSet {
            let clamped = max(0, min(max(0, items.count - 1), selectedIndex))
            if selectedIndex != clamped {
                selectedIndex = clamped
                return
            }
            needsDisplay = true
        }
    }

    override var isFlipped: Bool { return true }

    init(frame: NSRect, items: [String], trackColor: NSColor) {
        self.items = items
        self.enabledFlags = Array(repeating: true, count: items.count)
        self.trackColor = trackColor
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setSegmentEnabled(_ index: Int, enabled: Bool) {
        guard index >= 0 && index < enabledFlags.count else { return }
        if enabledFlags[index] != enabled {
            enabledFlags[index] = enabled
            needsDisplay = true
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let ta = trackingArea { removeTrackingArea(ta) }
        let ta = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow], owner: self, userInfo: nil)
        addTrackingArea(ta)
        trackingArea = ta
    }

    override func mouseMoved(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        let idx = hitSegment(local.x)
        let next = (idx >= 0 && idx < enabledFlags.count && enabledFlags[idx]) ? idx : -1
        if next != hoverIndex {
            hoverIndex = next
            needsDisplay = true
        }
        if next >= 0 { NSCursor.pointingHand.set() } else { NSCursor.arrow.set() }
    }

    override func mouseExited(with event: NSEvent) {
        hoverIndex = -1
        needsDisplay = true
        NSCursor.arrow.set()
    }

    override func mouseDown(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        let idx = hitSegment(local.x)
        if idx >= 0 && idx < items.count && enabledFlags[idx] && idx != selectedIndex {
            selectedIndex = idx
            onSelectionChanged?(idx)
        }
    }

    private func hitSegment(_ x: CGFloat) -> Int {
        guard !items.isEmpty, bounds.width > 0 else { return -1 }
        let idx = Int(x / (bounds.width / CGFloat(items.count)))
        return max(0, min(items.count - 1, idx))
    }

    override func draw(_ dirtyRect: NSRect) {
        let outer = bounds.insetBy(dx: 0.5, dy: 0.5)
        let rOuter = min(outer.height * 0.5, 15)
        let trackPath = NSBezierPath(roundedRect: outer, xRadius: rOuter, yRadius: rOuter)
        trackColor.setFill()
        trackPath.fill()

        guard !items.isEmpty else { return }
        let pad: CGFloat = 3
        let segW = (bounds.width - pad * 2) / CGFloat(items.count)
        let selRect = NSRect(x: pad + CGFloat(selectedIndex) * segW, y: pad, width: segW, height: bounds.height - pad * 2)
        let rInner = max(4, rOuter - pad)
        let selPath = NSBezierPath(roundedRect: selRect, xRadius: rInner, yRadius: rInner)
        NSColor.white.setFill()
        selPath.fill()
        NSColor(srgbRed: 160/255, green: 142/255, blue: 126/255, alpha: 45/255).setStroke()
        selPath.lineWidth = 1.0
        selPath.stroke()

        for (i, title) in items.enumerated() {
            let fg: NSColor
            if !enabledFlags[i] {
                fg = NSColor(srgbRed: 188/255, green: 177/255, blue: 166/255, alpha: 1)
            } else if i == selectedIndex || i == hoverIndex {
                fg = Theme.text
            } else {
                fg = Theme.subText
            }
            let attrs: [NSAttributedString.Key: Any] = [
                .font: Theme.font(12, bold: true),
                .foregroundColor: fg
            ]
            let ns = title as NSString
            let sz = ns.size(withAttributes: attrs)
            let sx = pad + CGFloat(i) * segW + (segW - sz.width) * 0.5
            let sy = (bounds.height - sz.height) * 0.5
            ns.draw(at: NSPoint(x: sx, y: sy), withAttributes: attrs)
        }
    }
}

private final class RoundButtonView: NSView {
    private let title: String
    private var isHovered: Bool = false { didSet { needsDisplay = true } }
    private var trackingArea: NSTrackingArea?

    var isActive: Bool { didSet { needsDisplay = true } }
    var isEnabledState: Bool = true { didSet { needsDisplay = true } }
    var cornerRadius: CGFloat = 10
    var titleFont: NSFont = Theme.font(12.5, bold: true)
    var activeBg: NSColor = Theme.accent
    var activeHoverBg: NSColor = Theme.accentDark
    var activeFg: NSColor = .white
    var inactiveBg: NSColor = .white
    var inactiveFg: NSColor = Theme.text
    var borderColor: NSColor?
    var onClick: (() -> Void)?

    override var isFlipped: Bool { return true }

    init(frame: NSRect, title: String, active: Bool) {
        self.title = title
        self.isActive = active
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let ta = trackingArea { removeTrackingArea(ta) }
        let ta = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow], owner: self, userInfo: nil)
        addTrackingArea(ta)
        trackingArea = ta
    }

    override func mouseEntered(with event: NSEvent) {
        if isEnabledState {
            isHovered = true
            NSCursor.pointingHand.set()
        }
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        NSCursor.arrow.set()
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabledState else { return }
        onClick?()
    }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: r, xRadius: cornerRadius, yRadius: cornerRadius)

        let bg: NSColor
        let fg: NSColor
        if !isEnabledState {
            bg = NSColor(srgbRed: 245/255, green: 241/255, blue: 236/255, alpha: 1)
            fg = NSColor(srgbRed: 196/255, green: 185/255, blue: 174/255, alpha: 1)
        } else if isActive {
            bg = isHovered ? activeHoverBg : activeBg
            fg = activeFg
        } else {
            bg = isHovered ? (inactiveBg.blended(withFraction: 0.06, of: Theme.text) ?? inactiveBg) : inactiveBg
            fg = inactiveFg
        }

        bg.setFill()
        path.fill()
        if !isActive, let bc = borderColor {
            (isEnabledState ? bc : NSColor(srgbRed: 232/255, green: 224/255, blue: 216/255, alpha: 1)).setStroke()
            path.lineWidth = 1.0
            path.stroke()
        }

        let attrs: [NSAttributedString.Key: Any] = [
            .font: titleFont,
            .foregroundColor: fg
        ]
        let ns = title as NSString
        let sz = ns.size(withAttributes: attrs)
        ns.draw(at: NSPoint(x: (bounds.width - sz.width) * 0.5, y: (bounds.height - sz.height) * 0.5), withAttributes: attrs)
    }
}

private final class ProgressRingView: NSView {
    var cups: Int = 0
    var targetCups: Int = 5
    override var isFlipped: Bool { return true }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)

        let pad: CGFloat = 12
        let stroke: CGFloat = 13
        let diameter = min(bounds.width, bounds.height) - pad * 2
        let radius = diameter * 0.5
        let center = CGPoint(x: bounds.width * 0.5, y: bounds.height * 0.5)

        // Track ring
        ctx.saveGState()
        ctx.setStrokeColor(Theme.track.cgColor)
        ctx.setLineWidth(stroke)
        ctx.addArc(center: center, radius: radius, startAngle: 0, endAngle: .pi * 2, clockwise: false)
        ctx.strokePath()

        let target = max(1, targetCups)
        let ratio = min(1.0, CGFloat(cups) / CGFloat(target))
        if ratio > 0 {
            let arcColor = (cups >= target) ? Theme.mint : Theme.accent
            ctx.setStrokeColor(arcColor.cgColor)
            ctx.setLineCap(.round)
            // Flipped view: -pi/2 is 12 o'clock; increasing angle (clockwise: false) sweeps visually clockwise!
            ctx.addArc(center: center, radius: radius, startAngle: -.pi * 0.5, endAngle: -.pi * 0.5 + ratio * .pi * 2.0, clockwise: false)
            ctx.strokePath()
        }
        ctx.restoreGState()

        let mainText = "\(cups) / \(target)" as NSString
        let mainAttrs: [NSAttributedString.Key: Any] = [
            .font: Theme.font(29, bold: true),
            .foregroundColor: Theme.text
        ]
        let ms = mainText.size(withAttributes: mainAttrs)
        mainText.draw(at: NSPoint(x: (bounds.width - ms.width) * 0.5, y: bounds.height * 0.43 - ms.height * 0.5), withAttributes: mainAttrs)

        let subText = "今日已喝 (杯)" as NSString
        let subAttrs: [NSAttributedString.Key: Any] = [
            .font: Theme.font(11),
            .foregroundColor: Theme.subText
        ]
        let ss = subText.size(withAttributes: subAttrs)
        subText.draw(at: NSPoint(x: (bounds.width - ss.width) * 0.5, y: bounds.height * 0.65 - ss.height * 0.5), withAttributes: subAttrs)
    }
}

private final class WeeklyChartView: NSView {
    private var cups: [Int] = Array(repeating: 0, count: 7)
    private var labels: [String] = Array(repeating: "", count: 7)
    private var targetCups: Int = 5
    override var isFlipped: Bool { return true }

    func updateData(log: WaterLogData, targetCups: Int) {
        self.targetCups = max(1, targetCups)
        let weekNames = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
        let cal = Calendar.current
        let today = Date()
        for i in 0..<7 {
            let offset = -(6 - i)
            let d = cal.date(byAdding: .day, value: offset, to: today) ?? today
            cups[i] = log.getCups(for: d)
            if i == 6 {
                labels[i] = "今天"
            } else {
                let wd = cal.component(.weekday, from: d) // 1 = Sunday .. 7 = Saturday
                labels[i] = weekNames[max(0, min(6, wd - 1))]
            }
        }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)

        let maxVal = max(targetCups, cups.max() ?? 1, 1)
        let scaleMax = maxVal + 1
        let top: CGFloat = 22
        let bottom: CGFloat = bounds.height - 28
        let chartH = max(20, bottom - top)
        let slotW = bounds.width / 7.0
        let barW = min(34.0, slotW * 0.54)

        let goalY = bottom - (CGFloat(targetCups) / CGFloat(scaleMax)) * chartH
        ctx.saveGState()
        ctx.setStrokeColor(NSColor(srgbRed: 178/255, green: 162/255, blue: 146/255, alpha: 150/255).cgColor)
        ctx.setLineWidth(1.0)
        ctx.setLineDash(phase: 0, lengths: [4, 3])
        ctx.move(to: CGPoint(x: 6, y: goalY))
        ctx.addLine(to: CGPoint(x: bounds.width - 6, y: goalY))
        ctx.strokePath()
        ctx.setLineDash(phase: 0, lengths: [])

        ctx.setStrokeColor(Theme.cardBorder.cgColor)
        ctx.move(to: CGPoint(x: 6, y: bottom))
        ctx.addLine(to: CGPoint(x: bounds.width - 6, y: bottom))
        ctx.strokePath()
        ctx.restoreGState()

        for i in 0..<7 {
            let cx = slotW * CGFloat(i) + slotW * 0.5
            let bx = cx - barW * 0.5
            let val = cups[i]
            let h: CGFloat = val <= 0 ? 0 : max(8, (CGFloat(val) / CGFloat(scaleMax)) * chartH)
            let by = bottom - h

            let slotPath = NSBezierPath(roundedRect: NSRect(x: bx, y: top, width: barW, height: chartH), xRadius: 6, yRadius: 6)
            NSColor(srgbRed: 248/255, green: 245/255, blue: 240/255, alpha: 1).setFill()
            slotPath.fill()

            if val > 0 {
                let col: NSColor
                if val >= targetCups {
                    col = (i == 6) ? Theme.mint : Theme.mintSoft
                } else {
                    col = (i == 6) ? Theme.accent : Theme.blueSoft
                }
                let barPath = NSBezierPath(roundedRect: NSRect(x: bx, y: by, width: barW, height: h), xRadius: 6, yRadius: 6)
                col.setFill()
                barPath.fill()
            }

            let valStr = "\(val)杯" as NSString
            let valAttrs: [NSAttributedString.Key: Any] = [
                .font: Theme.font(10.8),
                .foregroundColor: val > 0 ? Theme.text : Theme.muted
            ]
            let vs = valStr.size(withAttributes: valAttrs)
            let ly = val > 0 ? max(0, by - 18) : (bottom - 18)
            valStr.draw(at: NSPoint(x: cx - vs.width * 0.5, y: ly), withAttributes: valAttrs)

            let dayStr = labels[i] as NSString
            let dayAttrs: [NSAttributedString.Key: Any] = [
                .font: Theme.font(i == 6 ? 11.5 : 10.8, bold: i == 6),
                .foregroundColor: i == 6 ? Theme.text : Theme.subText
            ]
            let ds = dayStr.size(withAttributes: dayAttrs)
            dayStr.draw(at: NSPoint(x: cx - ds.width * 0.5, y: bottom + 6), withAttributes: dayAttrs)
        }
    }
}
