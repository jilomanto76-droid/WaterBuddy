import AppKit
import CoreGraphics
import Foundation

final class PetPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        ignoresMouseEvents = false
        acceptsMouseMovedEvents = true
        isMovable = false
        isMovableByWindowBackground = false
        hidesOnDeactivate = false
    }

    override var canBecomeKey: Bool { return false }
    override var canBecomeMain: Bool { return false }
}

final class PetView: NSView {
    private enum ParticleKind {
        case heart
        case zzz
        case sparkle
        case waterDrop
        case sweat
        case note
        case swirl
        case dust
    }

    private struct Particle {
        var active: Bool = false
        var kind: ParticleKind = .heart
        var x: CGFloat = 0
        var y: CGFloat = 0
        var vx: CGFloat = 0
        var vy: CGFloat = 0
        var age: CGFloat = 0
        var life: CGFloat = 1
        var size: CGFloat = 8
        var swayPhase: CGFloat = 0
    }

    private let assets: AssetManager
    private let settings: AppSettings
    private weak var contextMenuRef: NSMenu?

    private var catDrawSize: CGFloat = 164
    private var padLeft: CGFloat = 46
    private var padRight: CGFloat = 46
    private var padTop: CGFloat = 72
    private var padBottom: CGFloat = 13
    private var catRect: CGRect = .zero

    private var particles: [Particle] = Array(repeating: Particle(), count: 36)
    private var trackingArea: NSTrackingArea?
    private var animTimer: Timer?
    private var singleClickTimer: Timer?

    private(set) var currentState: PetState = .idle
    private var prePetState: PetState = .idle
    private var pourBasePose: PoseId = .thirsty
    private var stateElapsedSec: TimeInterval = 0
    private var stateDurationSec: TimeInterval = 0
    private var globalTimeSec: TimeInterval = 0
    private var typingToggleAccum: TimeInterval = 0
    private var typingFrameB: Bool = false
    private var pullLandDustSpawned: Bool = false
    private var sleepTargetBodySec: TimeInterval = 24.5
    private var sleepIsAutoIdle: Bool = false
    private var lastTickTime: TimeInterval = ProcessInfo.processInfo.systemUptime
    private var lastRenderPhaseKey: Int = -1
    private var reminderAutoHideEnabled: Bool = false
    private var reminderTimeoutSec: TimeInterval = 180
    private var hiddenByFullscreen: Bool = false
    private var hiddenBySnooze: Bool = false
    private var freezeAnim: Bool = false

    // Soft speech bubble
    private var bubbleText: String = ""
    private var bubbleAlpha: CGFloat = 0
    private var bubbleTargetAlpha: CGFloat = 0

    // Particle spawn timers
    private var particleAccum: TimeInterval = 0
    private var splashAccum: TimeInterval = 0

    // Dangling pendulum physics (Style A drag)
    private var danglingAngleDeg: CGFloat = 0
    private var danglingAngVel: CGFloat = 0
    private var prevDragScreenX: CGFloat = 0

    // Strict 1s vertical petting tracker
    private var hasLastHoverPt: Bool = false
    private var lastHoverPt: CGPoint = .zero
    private var petVertTracking: Bool = false
    private var petVertStartSec: TimeInterval = 0
    private var petVertLastMoveSec: TimeInterval = 0
    private var petVertCumDy: CGFloat = 0
    private var lastPetMoveGlobalSec: TimeInterval = 0

    // Mouse click / drag state
    private var mouseDownActive: Bool = false
    private var isDragging: Bool = false
    private var mouseDownScreen: NSPoint = .zero
    private var dragStartOrigin: NSPoint = .zero
    private var pendingClickLocalPt: NSPoint = .zero
    private var lastLeftClickUptime: TimeInterval = 0
    private var hoveringCat: Bool = false

    var onOpenDashboard: (() -> Void)?
    var onDrinkCompleted: (() -> Void)?
    var onWaterReminderMissed: (() -> Void)?
    var onSedentaryDismissedOrDone: (() -> Void)?
    var onPositionSaved: ((Double, Double) -> Void)?

    override var isFlipped: Bool { return true }
    override var isOpaque: Bool { return false }

    var isBusyWithReminderOrAction: Bool {
        switch currentState {
        case .thirsty, .dehydrated, .pouring, .drinking, .drinkDone,
             .sedentary, .stretching, .rolling, .dangling, .pokeBelly,
             .sleepYawn, .sleepWakeStretch,
             .typingReachBehind, .typingPullArc, .typingPullSettle,
             .typingNormal, .typingFrustrated, .typingFrantic,
             .typingHeadSlam, .typingRecover:
            return true
        case .idle, .sleep, .petting, .bounce:
            return false
        }
    }

    init(assets: AssetManager, settings: AppSettings, contextMenu: NSMenu) {
        self.assets = assets
        self.settings = settings
        self.contextMenuRef = contextMenu
        super.init(frame: NSRect(x: 0, y: 0, width: 256, height: 250))
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        rebuildLayout()
        startAnimTimer(interval: 0.16)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        animTimer?.invalidate()
        singleClickTimer?.invalidate()
    }

    func preferredPanelSize() -> NSSize {
        let winW = catDrawSize + padLeft + padRight
        let winH = catDrawSize + padTop + padBottom
        return NSSize(width: winW, height: winH)
    }

    func rebuildLayout() {
        catDrawSize = max(96, CGFloat(settings.petSizePx))
        padLeft = (catDrawSize * 0.28).rounded()
        padRight = (catDrawSize * 0.28).rounded()
        padTop = (catDrawSize * 0.44).rounded()
        padBottom = (catDrawSize * 0.08).rounded()
        catRect = CGRect(x: padLeft, y: padTop, width: catDrawSize, height: catDrawSize)
        let sz = preferredPanelSize()
        setFrameSize(sz)
        lastRenderPhaseKey = -1
        needsDisplay = true
    }

    func applyInitialPosition() {
        guard let win = window else { return }
        let sz = preferredPanelSize()
        if settings.hasSavedPosition {
            win.setFrame(NSRect(x: settings.petX, y: settings.petY, width: sz.width, height: sz.height), display: true)
            clampWindowToVisibleFrame()
        } else {
            let vf = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
            // Bottom-right corner above Dock (AppKit bottom-left origin)
            let x = vf.maxX - sz.width + padRight - 18
            let y = vf.minY - padBottom + 2
            win.setFrame(NSRect(x: x, y: y, width: sz.width, height: sz.height), display: true)
        }
    }

    func resetToDefaultCorner() {
        settings.hasSavedPosition = false
        applyInitialPosition()
        needsDisplay = true
    }

    func clampWindowToVisibleFrame() {
        guard let win = window else { return }
        let frame = win.frame
        let catCenter = NSPoint(x: frame.minX + padLeft + catDrawSize * 0.5,
                                y: frame.minY + padBottom + catDrawSize * 0.5)
        let targetScreen = NSScreen.screens.first(where: { $0.frame.contains(catCenter) }) ?? NSScreen.main
        guard let vf = targetScreen?.visibleFrame else { return }

        let minX = vf.minX - padLeft
        let maxX = vf.maxX - frame.width + padRight
        let minY = vf.minY - padBottom
        let maxY = vf.maxY - frame.height + padTop

        let nx = min(maxX, max(minX, frame.minX))
        let ny = min(maxY, max(minY, frame.minY))
        if abs(nx - frame.minX) > 0.5 || abs(ny - frame.minY) > 0.5 {
            win.setFrameOrigin(NSPoint(x: nx, y: ny))
        }
    }

    func showNoActivate() {
        guard let win = window else { return }
        if hiddenByFullscreen || hiddenBySnooze { return }
        win.orderFrontRegardless()
        needsDisplay = true
    }

    func setFullscreenHidden(_ hidden: Bool) {
        guard hiddenByFullscreen != hidden else { return }
        hiddenByFullscreen = hidden
        syncVisibility()
    }

    func setSnoozeHidden(_ hidden: Bool) {
        guard hiddenBySnooze != hidden else { return }
        hiddenBySnooze = hidden
        syncVisibility()
    }

    private func syncVisibility() {
        guard let win = window else { return }
        if hiddenByFullscreen || hiddenBySnooze {
            win.orderOut(nil)
        } else {
            win.orderFrontRegardless()
            needsDisplay = true
        }
    }

    func refreshAppearanceSettings() {
        guard let win = window else { return }
        let targetDraw = max(96, CGFloat(settings.petSizePx))
        if abs(targetDraw - catDrawSize) > 0.5 {
            let oldFrame = win.frame
            let oldCenterX = oldFrame.minX + padLeft + catDrawSize * 0.5
            let oldBottomY = oldFrame.minY + padBottom
            rebuildLayout()
            let newSz = preferredPanelSize()
            let newOrigin = NSPoint(x: oldCenterX - padLeft - catDrawSize * 0.5,
                                    y: oldBottomY - padBottom)
            win.setFrame(NSRect(origin: newOrigin, size: newSz), display: true)
            clampWindowToVisibleFrame()
        }
        if !settings.showBubbles {
            bubbleTargetAlpha = 0
        } else if currentState == .thirsty || currentState == .dehydrated || currentState == .sedentary {
            bubbleTargetAlpha = 1
        }
        needsDisplay = true
    }

    func forceRepaintStyleSwitch() {
        if settings.style == .styleB && (currentState == .dangling || currentState == .pokeBelly) {
            triggerIdleReset()
        }
        lastRenderPhaseKey = -1
        needsDisplay = true
    }

    // === Public state triggers ===

    func triggerThirstyReminder(autoHide: Bool, timeoutSec: TimeInterval) {
        freezeAnim = false
        clearParticles()
        reminderAutoHideEnabled = autoHide
        reminderTimeoutSec = timeoutSec
        pourBasePose = .thirsty
        let msg = Bool.random() ? "有点渴了喵…" : "水盆空啦，点我倒水~"
        enterState(.thirsty, duration: timeoutSec, bubble: msg)
    }

    func triggerDehydratedReminder(autoHide: Bool, timeoutSec: TimeInterval) {
        freezeAnim = false
        clearParticles()
        reminderAutoHideEnabled = autoHide
        reminderTimeoutSec = timeoutSec
        pourBasePose = .dehydrated
        enterState(.dehydrated, duration: timeoutSec, bubble: "要晒成猫干啦…")
        spawnParticle(.sweat, x: catRect.minX + catRect.width * 0.62, y: catRect.minY + catRect.height * 0.44, vx: 0, vy: 18, life: 1.1, size: 7.5)
    }

    func triggerSedentaryReminder(autoHide: Bool, timeoutSec: TimeInterval) {
        freezeAnim = false
        clearParticles()
        reminderAutoHideEnabled = autoHide
        reminderTimeoutSec = timeoutSec
        let msg = Bool.random() ? "坐麻了喵…起来动动？" : "腰酸背痛喵，伸个懒腰！"
        enterState(.sedentary, duration: timeoutSec, bubble: msg)
        spawnParticle(.sweat, x: catRect.minX + catRect.width * 0.72, y: catRect.minY + catRect.height * 0.25, vx: 4, vy: 14, life: 1.0, size: 8.0)
    }

    func triggerIdleReset() {
        freezeAnim = false
        clearParticles()
        reminderAutoHideEnabled = false
        sleepIsAutoIdle = false
        bubbleTargetAlpha = 0
        enterState(.idle, duration: 0, bubble: "")
    }

    func triggerSleepTheater(autoIdle: Bool, forceOverride: Bool) {
        if !forceOverride && isBusyWithReminderOrAction { return }
        freezeAnim = false
        clearParticles()
        reminderAutoHideEnabled = false
        sleepIsAutoIdle = autoIdle
        sleepTargetBodySec = autoIdle ? 3600.0 : 24.5
        enterState(.sleepYawn, duration: 2.4, bubble: "哈啊～有点困喵…")
    }

    func triggerTypingTheater(forceOverride: Bool) {
        if !forceOverride && isBusyWithReminderOrAction { return }
        freezeAnim = false
        clearParticles()
        reminderAutoHideEnabled = false
        typingToggleAccum = 0
        typingFrameB = false
        pullLandDustSpawned = false
        enterState(.typingReachBehind, duration: 0.55, bubble: "等等，掏个家伙…")
    }

    func triggerPetPreview(durationSec: TimeInterval) {
        freezeAnim = false
        clearParticles()
        reminderAutoHideEnabled = false
        prePetState = .idle
        lastPetMoveGlobalSec = globalTimeSec
        enterState(.petting, duration: durationSec, bubble: "呼噜呼噜～")
        spawnPetBurst()
    }

    func triggerDanglingPreview(durationSec: TimeInterval) {
        guard settings.style == .styleA else { triggerIdleBounce(); return }
        freezeAnim = false
        clearParticles()
        reminderAutoHideEnabled = false
        danglingAngleDeg = 10
        danglingAngVel = -14
        enterState(.dangling, duration: durationSec, bubble: "被拎起来啦喵！")
    }

    func triggerPokeBelly() {
        guard settings.style == .styleA else { triggerIdleBounce(); return }
        freezeAnim = false
        clearParticles()
        reminderAutoHideEnabled = false
        enterState(.pokeBelly, duration: 2.0, bubble: "痒痒的喵～")
        spawnSparkleBurst(cx: catRect.minX + catRect.width * 0.50, cy: catRect.minY + catRect.height * 0.56, count: 4)
    }

    func startPourAndDrink() {
        freezeAnim = false
        pourBasePose = (currentState == .dehydrated) ? .dehydrated : .thirsty
        reminderAutoHideEnabled = false
        splashAccum = 0
        clearParticles()
        enterState(.pouring, duration: 1.35, bubble: "倒水中…咕嘟咕嘟")
    }

    func startStretchAndRoll() {
        freezeAnim = false
        reminderAutoHideEnabled = false
        clearParticles()
        enterState(.stretching, duration: 1.80, bubble: "呼～大伸懒腰！")
    }

    func triggerIdleBounce() {
        if currentState == .sleep {
            sleepIsAutoIdle = false
            enterState(.sleepWakeStretch, duration: 2.2, bubble: "伸个懒腰醒啦～")
            return
        }
        enterState(.bounce, duration: 0.58, bubble: "")
        spawnSparkleBurst(cx: catRect.minX + catRect.width * 0.50, cy: catRect.minY + catRect.height * 0.25, count: 2)
    }

    func wakeFromAutoSleepIfIdle() {
        if sleepIsAutoIdle && (currentState == .sleep || currentState == .sleepYawn) {
            sleepIsAutoIdle = false
            clearParticles()
            enterState(.sleepWakeStretch, duration: 2.2, bubble: "伸个懒腰醒啦～")
        }
    }

    func setForcedPoseForPreview(_ name: String) {
        let k = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !k.isEmpty else { return }
        clearParticles()
        reminderAutoHideEnabled = false
        sleepIsAutoIdle = false
        freezeAnim = false

        switch k {
        case "idle": triggerIdleReset()
        case "thirsty": triggerThirstyReminder(autoHide: false, timeoutSec: 999)
        case "dehydrated": triggerDehydratedReminder(autoHide: false, timeoutSec: 999)
        case "sedentary": triggerSedentaryReminder(autoHide: false, timeoutSec: 999)
        case "yawn": enterState(.sleepYawn, duration: 999, bubble: "哈啊～有点困喵…")
        case "sleep": enterState(.sleep, duration: 999, bubble: ""); spawnInitialZzz()
        case "typing", "typing_normal": enterState(.typingNormal, duration: 999, bubble: "")
        case "pull_reach":
            enterState(.typingReachBehind, duration: 0.55, bubble: "等等，掏个家伙…")
            stateElapsedSec = 0.30
            freezeAnim = true
        case "pull_behind":
            enterState(.typingPullArc, duration: 0.95, bubble: "等等，掏个家伙…")
            stateElapsedSec = 0.26
            freezeAnim = true
        case "pull_front":
            enterState(.typingPullArc, duration: 0.95, bubble: "开始搬砖喵～")
            stateElapsedSec = 0.66
            freezeAnim = true
        case "pull_arc":
            triggerTypingTheater(forceOverride: true)
        case "pull_keyboard":
            enterState(.typingPullSettle, duration: 999, bubble: "开始搬砖喵～")
        case "typing_frustrated":
            enterState(.typingFrustrated, duration: 999, bubble: "怎么写不对喵…")
            spawnParticle(.sweat, x: catRect.minX + catRect.width * 0.72, y: catRect.minY + catRect.height * 0.24, vx: 3, vy: 14, life: 2.0, size: 7.8)
        case "typing_frantic":
            enterState(.typingFrantic, duration: 999, bubble: "敲敲敲！！")
            spawnSparkleBurst(cx: catRect.minX + catRect.width * 0.56, cy: catRect.minY + catRect.height * 0.30, count: 4)
        case "head_slam":
            enterState(.typingHeadSlam, duration: 999, bubble: "摆烂了喵…")
            stateElapsedSec = 0.65
            spawnParticle(.swirl, x: catRect.minX + catRect.width * 0.44, y: catRect.minY + catRect.height * 0.36, vx: 0, vy: -6, life: 3.0, size: 10.0)
        case "pet", "pet_happy":
            triggerPetPreview(durationSec: 999)
        case "dangling":
            triggerDanglingPreview(durationSec: 999)
            danglingAngleDeg = 7.5
            danglingAngVel = 0
        case "poke_belly":
            if settings.style == .styleA {
                enterState(.pokeBelly, duration: 999, bubble: "痒痒的喵～")
                spawnSparkleBurst(cx: catRect.minX + catRect.width * 0.50, cy: catRect.minY + catRect.height * 0.52, count: 4)
            } else {
                enterState(.idle, duration: 0, bubble: "")
            }
        default:
            break
        }
        if bubbleTargetAlpha > 0 && settings.showBubbles {
            bubbleAlpha = 1
        }
        needsDisplay = true
    }

    // === State machine & timers ===

    private func enterState(_ newState: PetState, duration: TimeInterval, bubble: String) {
        currentState = newState
        stateElapsedSec = 0
        stateDurationSec = duration
        particleAccum = 0
        if !bubble.isEmpty && settings.showBubbles {
            bubbleText = bubble
            bubbleTargetAlpha = 1
        } else {
            bubbleTargetAlpha = 0
        }
        updateTimerIntervalForState()
        needsDisplay = true
    }

    private func updateTimerIntervalForState() {
        let interval: TimeInterval
        switch currentState {
        case .idle, .sleep:
            interval = 0.160 // ~6 fps calm breathing for <1% CPU
        case .typingNormal:
            interval = 0.110
        case .thirsty, .dehydrated, .sedentary:
            interval = 0.040
        default:
            interval = 0.025 // ~40 fps silky smooth pull-arc & slams
        }
        if let t = animTimer, abs(t.timeInterval - interval) < 0.002 {
            return
        }
        startAnimTimer(interval: interval)
    }

    private func startAnimTimer(interval: TimeInterval) {
        animTimer?.invalidate()
        lastTickTime = ProcessInfo.processInfo.systemUptime
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            self?.onAnimTick()
        }
        RunLoop.main.add(t, forMode: .common)
        animTimer = t
    }

    private func onAnimTick() {
        if freezeAnim || hiddenByFullscreen || hiddenBySnooze { return }

        let now = ProcessInfo.processInfo.systemUptime
        var dt = now - lastTickTime
        lastTickTime = now
        if dt < 0.001 { dt = 0.001 }
        if dt > 0.25 { dt = 0.25 }

        globalTimeSec += dt
        stateElapsedSec += dt

        var bubbleAnimating = false
        if abs(bubbleAlpha - bubbleTargetAlpha) > 0.005 {
            let speed: CGFloat = bubbleTargetAlpha > bubbleAlpha ? 4.4 : 3.0
            if bubbleAlpha < bubbleTargetAlpha {
                bubbleAlpha = min(bubbleTargetAlpha, bubbleAlpha + CGFloat(dt) * speed)
            } else {
                bubbleAlpha = max(bubbleTargetAlpha, bubbleAlpha - CGFloat(dt) * speed)
            }
            bubbleAnimating = true
        }

        let hasParticles = updateParticles(dt: CGFloat(dt))
        var dirty = false

        switch currentState {
        case .sleepYawn:
            if stateElapsedSec >= stateDurationSec {
                enterState(.sleep, duration: sleepTargetBodySec, bubble: "")
                spawnInitialZzz()
            }
            dirty = true

        case .sleep:
            particleAccum += dt
            if particleAccum >= 1.35 {
                particleAccum = 0
                let zx = catRect.minX + catRect.width * (0.58 + CGFloat.random(in: 0...0.14))
                let zy = catRect.minY + catRect.height * 0.42
                spawnParticle(.zzz, x: zx, y: zy, vx: 7, vy: -16, life: 2.3, size: 9.5 + CGFloat.random(in: 0...4.0))
            }
            if stateDurationSec > 0 && stateElapsedSec >= stateDurationSec {
                sleepIsAutoIdle = false
                clearParticles()
                enterState(.sleepWakeStretch, duration: 2.8, bubble: "伸个懒腰醒啦～")
            }

        case .sleepWakeStretch:
            if stateElapsedSec >= stateDurationSec {
                enterState(.idle, duration: 0, bubble: "")
            }
            dirty = true

        case .typingReachBehind:
            if stateElapsedSec >= stateDurationSec {
                pullLandDustSpawned = false
                enterState(.typingPullArc, duration: 0.95, bubble: "等等，掏个家伙…")
            }
            dirty = true

        case .typingPullArc:
            if !pullLandDustSpawned && stateElapsedSec >= 0.80 {
                pullLandDustSpawned = true
                let dir = assets.keyboardSide()
                let lx = catRect.minX + catRect.width * (dir > 0 ? 0.66 : 0.34)
                let ly = catRect.minY + catRect.height * 0.84
                spawnSparkleBurst(cx: lx, cy: ly - 8, count: 3)
                spawnDustPuff(cx: lx, cy: ly, dir: dir)
            }
            if stateElapsedSec >= stateDurationSec {
                enterState(.typingPullSettle, duration: 0.85, bubble: "开始搬砖喵～")
            }
            dirty = true

        case .typingPullSettle:
            if stateElapsedSec >= stateDurationSec {
                typingToggleAccum = 0
                typingFrameB = false
                enterState(.typingNormal, duration: 6.0, bubble: "")
            }
            dirty = true

        case .typingNormal:
            typingToggleAccum += dt
            if typingToggleAccum >= 0.23 {
                typingToggleAccum -= 0.23
                typingFrameB.toggle()
                dirty = true
            }
            if stateElapsedSec >= stateDurationSec {
                enterState(.typingFrustrated, duration: 6.5, bubble: "怎么写不对喵…")
                spawnParticle(.sweat, x: catRect.minX + catRect.width * 0.72, y: catRect.minY + catRect.height * 0.24, vx: 3, vy: 14, life: 1.15, size: 7.8)
            }

        case .typingFrustrated:
            particleAccum += dt
            if particleAccum >= 2.0 {
                particleAccum = 0
                spawnParticle(.sweat, x: catRect.minX + catRect.width * 0.72, y: catRect.minY + catRect.height * 0.24, vx: 3, vy: 14, life: 1.1, size: 7.6)
            }
            if stateElapsedSec >= stateDurationSec {
                typingToggleAccum = 0
                typingFrameB = false
                enterState(.typingFrantic, duration: 6.0, bubble: "敲敲敲！！")
            }
            dirty = true

        case .typingFrantic:
            let fp = min(1.0, stateElapsedSec / max(0.1, stateDurationSec))
            let interval = 0.150 - 0.065 * fp
            typingToggleAccum += dt
            if typingToggleAccum >= interval {
                typingToggleAccum -= interval
                typingFrameB.toggle()
            }
            particleAccum += dt
            if particleAccum >= 0.28 {
                particleAccum = 0
                let sx = catRect.minX + catRect.width * (0.40 + CGFloat.random(in: 0...0.30))
                let sy = catRect.minY + catRect.height * 0.62
                spawnSparkleBurst(cx: sx, cy: sy, count: 1)
            }
            if stateElapsedSec >= stateDurationSec {
                clearParticles()
                enterState(.typingHeadSlam, duration: 5.5, bubble: "摆烂了喵…")
                spawnParticle(.swirl, x: catRect.minX + catRect.width * 0.44, y: catRect.minY + catRect.height * 0.36, vx: 0, vy: -8, life: 1.9, size: 9.5)
            }
            dirty = true

        case .typingHeadSlam:
            particleAccum += dt
            if particleAccum >= 2.1 {
                particleAccum = 0
                spawnParticle(.swirl, x: catRect.minX + catRect.width * 0.44, y: catRect.minY + catRect.height * 0.36, vx: 0, vy: -7, life: 1.8, size: 9.0)
            }
            if stateElapsedSec >= stateDurationSec {
                enterState(.typingRecover, duration: 2.4, bubble: "收工收工喵～")
            }
            dirty = true

        case .typingRecover:
            if stateElapsedSec >= stateDurationSec {
                enterState(.idle, duration: 0, bubble: "")
            }
            dirty = true

        case .dangling:
            let fdt = CGFloat(dt)
            let accel = -38.0 * danglingAngleDeg - 6.2 * danglingAngVel
            danglingAngVel += accel * fdt
            danglingAngleDeg += danglingAngVel * fdt
            if danglingAngleDeg > 18.0 { danglingAngleDeg = 18.0; danglingAngVel *= -0.3 }
            if danglingAngleDeg < -18.0 { danglingAngleDeg = -18.0; danglingAngVel *= -0.3 }
            if !isDragging && stateDurationSec > 0 && stateElapsedSec >= stateDurationSec {
                enterState(.bounce, duration: 0.50, bubble: "")
            }
            dirty = true

        case .pokeBelly:
            particleAccum += dt
            if particleAccum >= 0.48 {
                particleAccum = 0
                spawnSparkleBurst(cx: catRect.minX + catRect.width * 0.50, cy: catRect.minY + catRect.height * 0.54, count: 1)
            }
            if stateElapsedSec >= stateDurationSec {
                enterState(.idle, duration: 0, bubble: "")
            }
            dirty = true

        case .petting:
            particleAccum += dt
            if particleAccum >= 0.42 {
                particleAccum = 0
                let hx = catRect.minX + catRect.width * (0.28 + CGFloat.random(in: 0...0.44))
                let hy = catRect.minY + catRect.height * 0.20
                let kind: ParticleKind = Int.random(in: 0..<4) == 0 ? .note : .heart
                let vx = (CGFloat.random(in: 0...1) - 0.5) * 14.0
                spawnParticle(kind, x: hx, y: hy, vx: vx, vy: -24.0, life: 1.4, size: 8.5 + CGFloat.random(in: 0...3.5))
            }
            if stateDurationSec > 0 && stateElapsedSec >= stateDurationSec {
                enterState(.idle, duration: 0, bubble: "")
            } else if stateDurationSec <= 0 && (globalTimeSec - lastPetMoveGlobalSec) >= 1.0 {
                let nextState: PetState = (prePetState == .typingNormal) ? .idle : prePetState
                enterState(nextState, duration: 0, bubble: "")
            }
            dirty = true

        case .bounce:
            if stateElapsedSec >= stateDurationSec {
                enterState(.idle, duration: 0, bubble: "")
            }
            dirty = true

        case .thirsty:
            if reminderAutoHideEnabled && stateElapsedSec >= reminderTimeoutSec {
                reminderAutoHideEnabled = false
                enterState(.idle, duration: 0, bubble: "")
                onWaterReminderMissed?()
            }

        case .dehydrated:
            particleAccum += dt
            if particleAccum >= 2.2 {
                particleAccum = 0
                spawnParticle(.sweat, x: catRect.minX + catRect.width * 0.60, y: catRect.minY + catRect.height * 0.46, vx: 0, vy: 16, life: 1.15, size: 7.5)
            }
            if reminderAutoHideEnabled && stateElapsedSec >= reminderTimeoutSec {
                reminderAutoHideEnabled = false
                enterState(.idle, duration: 0, bubble: "")
                onWaterReminderMissed?()
            }
            dirty = true

        case .pouring:
            splashAccum += dt
            if stateElapsedSec >= 0.25 && stateElapsedSec <= 1.10 && splashAccum >= 0.085 {
                splashAccum = 0
                let bowl = bowlPointInCanvas(pourBasePose)
                let vx = (CGFloat.random(in: 0...1) - 0.5) * 34.0
                let vy = -(26.0 + CGFloat.random(in: 0...20.0))
                spawnParticle(.waterDrop, x: bowl.x, y: bowl.y - 2.0, vx: vx, vy: vy, life: 0.55, size: 3.6)
            }
            if stateElapsedSec >= stateDurationSec {
                enterState(.drinking, duration: 2.20, bubble: "")
            }
            dirty = true

        case .drinking:
            particleAccum += dt
            if particleAccum >= 0.35 {
                particleAccum = 0
                let bowl = bowlPointInCanvas(.drinkLap)
                let ox = (CGFloat.random(in: 0...1) - 0.5) * 18.0
                let vx = (CGFloat.random(in: 0...1) - 0.5) * 16.0
                spawnParticle(.waterDrop, x: bowl.x + ox, y: bowl.y - 4.0, vx: vx, vy: -18.0, life: 0.45, size: 2.8)
            }
            if stateElapsedSec >= stateDurationSec {
                enterState(.drinkDone, duration: 1.35, bubble: "吨吨吨，好爽喵～")
                spawnSparkleBurst(cx: catRect.minX + catRect.width * 0.52, cy: catRect.minY + catRect.height * 0.22, count: 5)
                onDrinkCompleted?()
            }
            dirty = true

        case .drinkDone:
            if stateElapsedSec >= stateDurationSec {
                enterState(.idle, duration: 0, bubble: "")
            }
            dirty = true

        case .sedentary:
            particleAccum += dt
            if particleAccum >= 1.9 {
                particleAccum = 0
                spawnParticle(.sweat, x: catRect.minX + catRect.width * 0.72, y: catRect.minY + catRect.height * 0.24, vx: 3, vy: 14, life: 1.05, size: 7.8)
            }
            if reminderAutoHideEnabled && stateElapsedSec >= reminderTimeoutSec {
                reminderAutoHideEnabled = false
                enterState(.idle, duration: 0, bubble: "")
                onSedentaryDismissedOrDone?()
            }
            dirty = true

        case .stretching:
            if stateElapsedSec >= stateDurationSec {
                enterState(.rolling, duration: 2.00, bubble: "伸个大懒腰～舒服！")
                spawnSparkleBurst(cx: catRect.minX + catRect.width * 0.50, cy: catRect.minY + catRect.height * 0.30, count: 5)
            }
            dirty = true

        case .rolling:
            particleAccum += dt
            if particleAccum >= 0.55 {
                particleAccum = 0
                let sx = catRect.minX + catRect.width * (0.28 + CGFloat.random(in: 0...0.44))
                let sy = catRect.minY + catRect.height * 0.34
                spawnSparkleBurst(cx: sx, cy: sy, count: 1)
            }
            if stateElapsedSec >= stateDurationSec {
                enterState(.idle, duration: 0, bubble: "")
                onSedentaryDismissedOrDone?()
            }
            dirty = true

        case .idle:
            let phaseKey = Int(floor((sin(globalTimeSec * 2.1) + 1.0) * 8.0))
            if phaseKey != lastRenderPhaseKey {
                lastRenderPhaseKey = phaseKey
                dirty = true
            }
        }

        if dirty || hasParticles || bubbleAnimating {
            needsDisplay = true
        }
    }

    private func resolveCurrentPose() -> PoseId {
        switch currentState {
        case .sleepYawn: return .yawn
        case .sleep: return .sleep
        case .sleepWakeStretch: return .stretch
        case .typingReachBehind: return .idle
        case .typingPullArc: return .idle
        case .typingPullSettle: return .pullKeyboard
        case .typingNormal: return typingFrameB ? .typingB : .typingA
        case .typingFrustrated: return .typingFrustrated
        case .typingFrantic: return typingFrameB ? .typingFrantic : .typingB
        case .typingHeadSlam: return .headSlam
        case .typingRecover: return .idle
        case .dangling: return settings.style == .styleA ? .dangling : .idle
        case .pokeBelly: return settings.style == .styleA ? .pokeBelly : .idle
        case .petting: return .petHappy
        case .bounce: return stateElapsedSec < 0.40 ? .petHappy : .idle
        case .thirsty: return .thirsty
        case .dehydrated: return .dehydrated
        case .pouring: return pourBasePose
        case .drinking: return .drinkLap
        case .drinkDone: return .drinkDone
        case .sedentary: return .sedentaryFidget
        case .stretching: return .stretch
        case .rolling: return .roll
        case .idle: return .idle
        }
    }

    private func bowlPointInCanvas(_ pose: PoseId) -> CGPoint {
        let norm = assets.bowlAnchor(for: pose)
        return CGPoint(x: catRect.minX + norm.x * catRect.width,
                       y: catRect.minY + norm.y * catRect.height)
    }

    // === Rendering ===

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.interpolationQuality = .high

        let pose = resolveCurrentPose()
        let sprite = assets.poseImage(pose)
        let kbDir = assets.keyboardSide()

        var drawKbBehind = false
        var drawKbFront = false
        var kbPos: CGPoint = .zero
        var kbScale: CGFloat = 1.0
        var kbAngle: CGFloat = 0.0
        var kbAlpha: CGFloat = 1.0

        if currentState == .typingPullArc {
            let t = PetView.clamp01(CGFloat(stateElapsedSec / max(0.1, stateDurationSec)))
            let res = computePullArcKeyboard(rawT: t, dir: kbDir, reverse: false)
            kbPos = res.pos; kbScale = res.scale; kbAngle = res.angleDeg; kbAlpha = res.alpha
            drawKbBehind = res.behindCat
            drawKbFront = !res.behindCat
        } else if currentState == .typingRecover && stateElapsedSec <= 1.0 {
            let t = PetView.clamp01(CGFloat(stateElapsedSec / 1.0))
            let res = computePullArcKeyboard(rawT: t, dir: kbDir, reverse: true)
            kbPos = res.pos; kbScale = res.scale; kbAngle = res.angleDeg; kbAlpha = res.alpha
            drawKbBehind = res.behindCat
            drawKbFront = !res.behindCat
        }

        // LAYER 1: Keyboard behind cat
        if drawKbBehind && kbAlpha > 0.01 {
            drawMiniMechKeyboard(ctx: ctx, cx: kbPos.x, cy: kbPos.y, scale: kbScale, angleDeg: kbAngle, alpha: kbAlpha, dir: kbDir)
        }

        // LAYER 2: Kitten sprite
        if currentState == .dangling && settings.style == .styleA, let img = sprite {
            let pivotX = catRect.minX + catRect.width * 0.50
            let pivotY = catRect.minY + catRect.height * 0.14
            NSGraphicsContext.saveGraphicsState()
            ctx.translateBy(x: pivotX, y: pivotY)
            ctx.rotate(by: danglingAngleDeg * .pi / 180.0)
            let drawRect = NSRect(x: -catRect.width * 0.50, y: -catRect.height * 0.14, width: catRect.width, height: catRect.height)
            img.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1.0, respectFlipped: true, hints: nil)
            NSGraphicsContext.restoreGraphicsState()
        } else if let img = sprite {
            var sx: CGFloat = 1.0
            var sy: CGFloat = 1.0
            var tx: CGFloat = 0.0
            var ty: CGFloat = 0.0
            var rotDeg: CGFloat = 0.0
            let gt = globalTimeSec

            switch currentState {
            case .idle:
                let br = CGFloat(sin(gt * 2.1))
                sy = 1.0 + 0.015 * br
                sx = 1.0 - 0.008 * br

            case .sleepYawn:
                let yp = min(1.0, stateElapsedSec / max(0.1, stateDurationSec))
                let inhale = CGFloat(sin(yp * .pi))
                sy = 1.0 + 0.055 * inhale
                sx = 1.0 - 0.025 * inhale
                ty = -2.5 * inhale

            case .sleep:
                let sl = CGFloat(sin(gt * 1.45))
                sy = 1.0 + 0.022 * sl
                sx = 1.0 - 0.010 * sl

            case .sleepWakeStretch:
                let wp = min(1.0, stateElapsedSec / max(0.1, stateDurationSec))
                let we = CGFloat(sin(wp * .pi))
                sx = 1.0 + 0.085 * we
                sy = 1.0 - 0.04 * we

            case .typingReachBehind:
                let rp = PetView.clamp01(CGFloat(stateElapsedSec / max(0.1, stateDurationSec)))
                let easeR = CGFloat(sin(Double(rp) * .pi * 0.65))
                rotDeg = -8.5 * kbDir * easeR
                tx = -4.5 * kbDir * easeR
                sy = 1.0 - 0.035 * easeR
                sx = 1.0 + 0.025 * easeR

            case .typingPullArc:
                let ap = PetView.clamp01(CGFloat(stateElapsedSec / max(0.1, stateDurationSec)))
                if ap < 0.55 {
                    let u = ap / 0.55
                    let su = u * u * (3.0 - 2.0 * u)
                    rotDeg = (-8.5 + 12.8 * su) * kbDir
                    tx = (-4.5 + 6.5 * su) * kbDir
                    ty = -3.0 * CGFloat(sin(Double(u) * .pi))
                } else {
                    let u = (ap - 0.55) / 0.45
                    let su = 1.0 - (1.0 - u) * (1.0 - u)
                    rotDeg = (4.3 * (1.0 - su)) * kbDir
                    tx = (2.0 * (1.0 - su)) * kbDir
                }

            case .typingPullSettle:
                let sp = PetView.clamp01(CGFloat(stateElapsedSec / max(0.1, stateDurationSec)))
                let settle = CGFloat(sin(Double(sp) * .pi * 2.0)) * (1.0 - sp)
                sy = 1.0 + 0.025 * settle
                sx = 1.0 - 0.015 * settle

            case .typingNormal:
                let tp = CGFloat(sin(gt * 14.0))
                sy = 1.0 + 0.012 * tp
                ty = -1.2 * abs(tp)

            case .typingFrustrated:
                let fr = CGFloat(sin(gt * 5.0))
                rotDeg = 3.2 * fr
                tx = 1.8 * fr

            case .typingFrantic:
                tx = CGFloat(sin(gt * 42.0)) * 1.8
                ty = CGFloat(abs(sin(gt * 36.0))) * -2.6
                sy = 1.0 + 0.025 * CGFloat(sin(gt * 30.0))
                rotDeg = 1.8 * CGFloat(sin(gt * 28.0))

            case .typingHeadSlam:
                if stateElapsedSec < 0.28 {
                    let st = stateElapsedSec
                    let damp = CGFloat(exp(-st * 11.0))
                    ty = 12.0 * damp * CGFloat(cos(st * 28.0))
                    sy = 1.0 - 0.10 * damp * CGFloat(sin(st * 22.0))
                    sx = 1.0 + 0.07 * damp * CGFloat(sin(st * 22.0))
                } else {
                    sy = 1.0 + 0.008 * CGFloat(sin(gt * 1.2))
                }

            case .typingRecover:
                let rcp = min(1.0, stateElapsedSec / max(0.1, stateDurationSec))
                if rcp < 0.42 {
                    let tu = rcp / 0.42
                    rotDeg = -5.5 * kbDir * CGFloat(sin(tu * .pi))
                } else {
                    let su = (rcp - 0.42) / 0.58
                    let shake: CGFloat = su < 0.6 ? CGFloat(sin(su * .pi * 5.0) * (1.0 - su / 0.6)) : 0.0
                    rotDeg = 4.0 * shake
                    tx = 1.8 * shake
                }

            case .pokeBelly:
                let tickle = CGFloat(sin(gt * 15.0))
                let fadeT = CGFloat(max(0.0, 1.0 - stateElapsedSec / max(0.1, stateDurationSec)))
                rotDeg = 6.5 * tickle * (0.4 + 0.6 * fadeT)
                ty = -CGFloat(abs(sin(gt * 9.0))) * 6.0 * (0.3 + 0.7 * fadeT)
                sy = 1.0 + 0.04 * tickle * fadeT

            case .petting:
                let pt = CGFloat(sin(gt * 5.6))
                let pt2 = CGFloat(sin(gt * 11.2))
                rotDeg = 2.4 * pt
                sy = 0.985 + 0.022 * pt2
                sx = 1.015 - 0.018 * pt2

            case .bounce:
                let bp = min(1.0, stateElapsedSec / max(0.1, stateDurationSec))
                ty = -CGFloat(sin(bp * .pi)) * 10.0
                sy = 1.0 + CGFloat(sin(bp * .pi * 2.0)) * 0.055
                sx = 1.0 - CGFloat(sin(bp * .pi * 2.0)) * 0.04

            case .thirsty:
                let th = CGFloat(sin(gt * 2.8))
                sy = 1.0 + 0.018 * th
                sx = 1.0 - 0.010 * th

            case .dehydrated:
                tx = 1.1 * CGFloat(sin(gt * 16.0)) * CGFloat(0.5 + 0.5 * sin(gt * 2.0))
                sy = 0.98 + 0.014 * CGFloat(sin(gt * 2.2))

            case .pouring:
                if pourBasePose == .dehydrated {
                    sy = 1.0 + 0.06 * CGFloat(min(1.0, stateElapsedSec / 1.1))
                } else {
                    sy = 1.0 + 0.02 * CGFloat(sin(gt * 7.5))
                }

            case .drinking:
                let lap = CGFloat(sin(gt * 10.5))
                sy = 0.985 + 0.026 * lap
                ty = 1.8 * max(0.0, lap)
                rotDeg = 1.2 * lap

            case .drinkDone:
                let dd = min(1.0, stateElapsedSec / max(0.1, stateDurationSec))
                let joy = CGFloat(sin(dd * .pi * 3.0) * (1.0 - dd * 0.5))
                ty = -abs(joy) * 5.0
                sy = 1.0 + 0.03 * joy
                rotDeg = 2.0 * CGFloat(sin(dd * .pi * 2.0))

            case .sedentary:
                let fg = CGFloat(sin(gt * 4.5))
                rotDeg = 3.2 * fg
                tx = 2.2 * fg

            case .stretching:
                let st2 = min(1.0, stateElapsedSec / max(0.1, stateDurationSec))
                let ease = CGFloat(sin(st2 * .pi))
                sx = 1.0 + 0.095 * ease
                sy = 1.0 - 0.045 * ease

            case .rolling:
                let rl = CGFloat(sin(gt * 5.2))
                rotDeg = 10.5 * rl
                tx = 3.5 * rl
                ty = -abs(rl) * 2.5

            case .dangling:
                break
            }

            let footPad = 6.0 * (catRect.height / 192.0)
            let pivotX = catRect.minX + catRect.width * 0.5 + tx
            let pivotY = catRect.maxY - footPad + ty
            NSGraphicsContext.saveGraphicsState()
            ctx.translateBy(x: pivotX, y: pivotY)
            if abs(rotDeg) > 0.01 {
                ctx.rotate(by: rotDeg * .pi / 180.0)
            }
            ctx.scaleBy(x: sx, y: sy)
            let drawRect = NSRect(x: -catRect.width * 0.5, y: -catRect.height + footPad, width: catRect.width, height: catRect.height)
            img.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1.0, respectFlipped: true, hints: nil)
            NSGraphicsContext.restoreGraphicsState()
        }

        if currentState == .typingReachBehind {
            drawBehindRustleLines(ctx: ctx, dir: kbDir)
        }

        // LAYER 3: Keyboard in front of cat
        if drawKbFront && kbAlpha > 0.01 {
            drawMiniMechKeyboard(ctx: ctx, cx: kbPos.x, cy: kbPos.y, scale: kbScale, angleDeg: kbAngle, alpha: kbAlpha, dir: kbDir)
        }

        if currentState == .drinking {
            drawBowlRipples(ctx: ctx, bowl: bowlPointInCanvas(.drinkLap))
        }
        if currentState == .pouring {
            drawWaterPouringAnimation(ctx: ctx, basePose: pourBasePose, elapsed: stateElapsedSec)
        }

        drawParticles(ctx: ctx)

        if bubbleAlpha > 0.01 && !bubbleText.isEmpty {
            drawSoftSpeechBubble(ctx: ctx, text: bubbleText, alphaFactor: bubbleAlpha)
        }
    }

    private func computePullArcKeyboard(rawT: CGFloat, dir: CGFloat, reverse: Bool) -> (pos: CGPoint, scale: CGFloat, angleDeg: CGFloat, alpha: CGFloat, behindCat: Bool) {
        let cx = catRect.minX + catRect.width * 0.50
        let topY = catRect.minY
        let W = catRect.width
        let H = catRect.height

        let behindPt = CGPoint(x: cx - dir * W * 0.05, y: topY + H * 0.42)
        let shoulderCtrl = CGPoint(x: cx + dir * W * 0.52, y: topY + H * 0.14)
        let midApexPt = CGPoint(x: cx + dir * W * 0.44, y: topY + H * 0.46)
        let frontCtrl = CGPoint(x: cx + dir * W * 0.40, y: topY + H * 0.72)
        let landingPt = CGPoint(x: cx + dir * W * 0.16, y: topY + H * 0.81)

        let t = reverse ? (1.0 - rawT) : rawT
        var alpha: CGFloat = 1.0
        let baseScale = catDrawSize / 164.0

        if t < 0.48 {
            let u = t / 0.48
            let eu = 1.0 - (1.0 - u) * (1.0 - u)
            let mu = 1.0 - eu
            let px = mu * mu * behindPt.x + 2.0 * mu * eu * shoulderCtrl.x + eu * eu * midApexPt.x
            let py = mu * mu * behindPt.y + 2.0 * mu * eu * shoulderCtrl.y + eu * eu * midApexPt.y
            let sc = (0.40 + 0.40 * eu) * baseScale
            let ang = (-52.0 + 38.0 * eu) * dir
            if u < 0.22 { alpha = u / 0.22 }
            return (CGPoint(x: px, y: py), sc, ang, alpha, true)
        } else {
            let u = (t - 0.48) / 0.52
            if u < 0.72 {
                let su = u / 0.72
                let eu = su * su * (3.0 - 2.0 * su)
                let mu = 1.0 - eu
                let px = mu * mu * midApexPt.x + 2.0 * mu * eu * frontCtrl.x + eu * eu * landingPt.x
                let py = mu * mu * midApexPt.y + 2.0 * mu * eu * frontCtrl.y + eu * eu * landingPt.y
                let sc = (0.80 + 0.20 * eu) * baseScale
                let ang = (-14.0 + 14.0 * eu) * dir
                return (CGPoint(x: px, y: py), sc, ang, 1.0, false)
            } else {
                let bu = (u - 0.72) / 0.28
                let bounceY = -CGFloat(abs(sin(Double(bu) * .pi * 1.5))) * (1.0 - bu) * 8.5
                let sc = (1.0 + 0.04 * CGFloat(sin(Double(bu) * .pi)) * (1.0 - bu)) * baseScale
                return (CGPoint(x: landingPt.x, y: landingPt.y + bounceY), sc, 0.0, 1.0, false)
            }
        }
    }

    private func drawBehindRustleLines(ctx: CGContext, dir: CGFloat) {
        let pulse = CGFloat(abs(sin(stateElapsedSec * 14.0)))
        let alpha = (90.0 + 110.0 * pulse) / 255.0
        let bx = catRect.minX + catRect.width * (dir > 0 ? 0.20 : 0.80)
        let by = catRect.minY + catRect.height * 0.46
        ctx.saveGState()
        ctx.setStrokeColor(CGColor(srgbRed: 168.0/255.0, green: 148.0/255.0, blue: 134.0/255.0, alpha: alpha))
        ctx.setLineWidth(1.8)
        ctx.setLineCap(.round)
        for i in 0..<3 {
            let ox = -dir * (4.0 + CGFloat(i) * 4.0)
            let oy = CGFloat(i - 1) * 7.0
            ctx.move(to: CGPoint(x: bx + ox, y: by + oy))
            ctx.addLine(to: CGPoint(x: bx + ox - dir * 7.0, y: by + oy - 4.0))
        }
        ctx.strokePath()
        ctx.restoreGState()
    }

    private func drawMiniMechKeyboard(ctx: CGContext, cx: CGFloat, cy: CGFloat, scale: CGFloat, angleDeg: CGFloat, alpha: CGFloat, dir: CGFloat) {
        let a = PetView.clamp01(alpha)
        guard a > 0.015 else { return }

        ctx.saveGState()
        ctx.translateBy(x: cx, y: cy)
        ctx.rotate(by: angleDeg * .pi / 180.0)
        ctx.scaleBy(x: scale, y: scale)
        // Isometric skew matching kitten artwork perspective
        ctx.concatenate(CGAffineTransform(a: 1.0, b: -0.07 * dir, c: 0.20 * dir, d: 0.90, tx: 0, ty: 0))

        let kw: CGFloat = 66.0
        let kh: CGFloat = 24.0
        let x = -kw * 0.5
        let y = -kh * 0.5

        // Chassis lip
        let basePath = CGPath(roundedRect: CGRect(x: x, y: y + 3.8, width: kw, height: kh), cornerWidth: 5.0, cornerHeight: 5.0, transform: nil)
        ctx.addPath(basePath)
        ctx.setFillColor(CGColor(srgbRed: 208.0/255.0, green: 201.0/255.0, blue: 194.0/255.0, alpha: a))
        ctx.fillPath()
        ctx.addPath(basePath)
        ctx.setStrokeColor(CGColor(srgbRed: 116.0/255.0, green: 98.0/255.0, blue: 86.0/255.0, alpha: a * 0.88))
        ctx.setLineWidth(1.35)
        ctx.strokePath()

        // Top deck gradient
        let deckRect = CGRect(x: x, y: y, width: kw, height: kh)
        let deckPath = CGPath(roundedRect: deckRect, cornerWidth: 5.0, cornerHeight: 5.0, transform: nil)
        ctx.saveGState()
        ctx.addPath(deckPath)
        ctx.clip()
        let cs = CGColorSpaceCreateDeviceRGB()
        let gradColors: [CGColor] = [
            CGColor(srgbRed: 255.0/255.0, green: 254.0/255.0, blue: 252.0/255.0, alpha: a),
            CGColor(srgbRed: 240.0/255.0, green: 235.0/255.0, blue: 229.0/255.0, alpha: a)
        ]
        if let grad = CGGradient(colorsSpace: cs, colors: gradColors as CFArray, locations: [0.0, 1.0]) {
            ctx.drawLinearGradient(grad, start: CGPoint(x: x, y: y), end: CGPoint(x: x, y: y + kh), options: [])
        }
        ctx.restoreGState()

        ctx.addPath(deckPath)
        ctx.setStrokeColor(CGColor(srgbRed: 116.0/255.0, green: 98.0/255.0, blue: 86.0/255.0, alpha: a * 0.90))
        ctx.setLineWidth(1.35)
        ctx.strokePath()

        // Tiny keycaps + spacebar
        let keyFill = CGColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: a)
        let keyEdge = CGColor(srgbRed: 166.0/255.0, green: 152.0/255.0, blue: 140.0/255.0, alpha: a * 0.55)
        ctx.setFillColor(keyFill)
        ctx.setStrokeColor(keyEdge)
        ctx.setLineWidth(0.85)

        let padX: CGFloat = 4.5
        let padY: CGFloat = 3.5
        let cols = 10
        let gap: CGFloat = 1.6
        let cellW = (kw - padX * 2.0 - gap * CGFloat(cols - 1)) / CGFloat(cols)
        let cellH: CGFloat = 4.5

        for row in 0..<2 {
            let ky = y + padY + CGFloat(row) * (cellH + gap)
            for col in 0..<cols {
                let kx = x + padX + CGFloat(col) * (cellW + gap)
                let kp = CGPath(roundedRect: CGRect(x: kx, y: ky, width: cellW, height: cellH), cornerWidth: 1.1, cornerHeight: 1.1, transform: nil)
                ctx.addPath(kp)
                ctx.drawPath(using: .fillStroke)
            }
        }
        let by = y + padY + 2.0 * (cellH + gap)
        let widths: [CGFloat] = [6.5, 5.5, 24.5, 5.5, 6.5]
        var curX = x + padX + 0.4
        for w in widths {
            let kp = CGPath(roundedRect: CGRect(x: curX, y: by, width: w, height: cellH), cornerWidth: 1.1, cornerHeight: 1.1, transform: nil)
            ctx.addPath(kp)
            ctx.drawPath(using: .fillStroke)
            curX += w + 1.9
        }

        ctx.restoreGState()
    }

    private func drawBowlRipples(ctx: CGContext, bowl: CGPoint) {
        let baseR: CGFloat = 9.0
        ctx.saveGState()
        ctx.setLineWidth(1.4)
        for i in 0..<2 {
            let t = CGFloat((globalTimeSec * 1.4 + Double(i) * 0.5).truncatingRemainder(dividingBy: 1.0))
            let rx = baseR * (0.45 + t * 0.95)
            let ry = rx * 0.36
            let alpha = (1.0 - t) * (140.0 / 255.0)
            ctx.setStrokeColor(CGColor(srgbRed: 235.0/255.0, green: 250.0/255.0, blue: 1.0, alpha: alpha))
            ctx.strokeEllipse(in: CGRect(x: bowl.x - rx, y: bowl.y - ry, width: rx * 2.0, height: ry * 2.0))
        }
        ctx.restoreGState()
    }

    private func drawWaterPouringAnimation(ctx: CGContext, basePose: PoseId, elapsed: TimeInterval) {
        let bowl = bowlPointInCanvas(basePose)
        let bowlOnRight = (basePose == .dehydrated)
        let dir: CGFloat = bowlOnRight ? 1.0 : -1.0
        let enterP = PetView.clamp01(CGFloat(elapsed / 0.24))
        let exitP: CGFloat = elapsed > 1.05 ? PetView.clamp01(CGFloat((elapsed - 1.05) / 0.30)) : 0.0
        let vis = (1.0 - (1.0 - enterP) * (1.0 - enterP)) * (1.0 - exitP * exitP)
        guard vis > 0.01 else { return }

        var tiltAmount: CGFloat = 0.0
        if elapsed >= 0.12 && elapsed <= 1.15 {
            let rise = PetView.clamp01(CGFloat((elapsed - 0.12) / 0.18))
            let fall: CGFloat = elapsed > 0.98 ? PetView.clamp01(CGFloat((elapsed - 0.98) / 0.17)) : 0.0
            tiltAmount = rise * (1.0 - fall)
        }

        if elapsed > 0.28 {
            let fill = PetView.clamp01(CGFloat((elapsed - 0.28) / 0.72))
            let wrx = 7.0 + 7.5 * fill
            let wry = wrx * 0.36
            ctx.saveGState()
            let waterAlpha = vis * ((110.0 + 75.0 * fill) / 255.0)
            ctx.setFillColor(CGColor(srgbRed: 135.0/255.0, green: 208.0/255.0, blue: 246.0/255.0, alpha: waterAlpha))
            ctx.fillEllipse(in: CGRect(x: bowl.x - wrx, y: bowl.y - wry, width: wrx * 2.0, height: wry * 2.0))
            let phase = CGFloat((elapsed * 3.0).truncatingRemainder(dividingBy: 1.0))
            let prx = wrx * (0.4 + 0.55 * phase)
            ctx.setStrokeColor(CGColor(srgbRed: 235.0/255.0, green: 250.0/255.0, blue: 1.0, alpha: vis * (180.0 / 255.0)))
            ctx.setLineWidth(1.1)
            ctx.strokeEllipse(in: CGRect(x: bowl.x - prx, y: bowl.y - prx * 0.36, width: prx * 2.0, height: prx * 0.72))
            ctx.restoreGState()
        }

        let px = bowl.x + dir * (40.0 + 16.0 * (1.0 - vis))
        let py = bowl.y - (56.0 + 12.0 * (1.0 - vis))
        let angleDeg: CGFloat = bowlOnRight ? (12.0 + 42.0 * tiltAmount) : -(12.0 + 42.0 * tiltAmount)
        let scale: CGFloat = 0.95 + 0.05 * vis

        if tiltAmount > 0.35 {
            let streamVis = min(1.0, (tiltAmount - 0.35) / 0.35) * vis
            let spoutLocalX: CGFloat = bowlOnRight ? -18.0 * scale : 18.0 * scale
            let spoutLocalY: CGFloat = -2.0 * scale
            let rad = Double(angleDeg) * .pi / 180.0
            let p0 = CGPoint(
                x: px + spoutLocalX * CGFloat(cos(rad)) - spoutLocalY * CGFloat(sin(rad)),
                y: py + spoutLocalX * CGFloat(sin(rad)) + spoutLocalY * CGFloat(cos(rad))
            )
            let p1 = CGPoint(x: (p0.x + bowl.x) * 0.5 - dir * 2.0, y: p0.y + 12.0)
            let p2 = CGPoint(x: bowl.x, y: bowl.y - 1.0)

            ctx.saveGState()
            ctx.setLineCap(.round)
            ctx.move(to: p0)
            ctx.addQuadCurve(to: p2, control: p1)
            ctx.setStrokeColor(CGColor(srgbRed: 118.0/255.0, green: 200.0/255.0, blue: 245.0/255.0, alpha: streamVis * (165.0 / 255.0)))
            ctx.setLineWidth(5.0)
            ctx.strokePath()

            ctx.move(to: p0)
            ctx.addQuadCurve(to: p2, control: p1)
            ctx.setStrokeColor(CGColor(srgbRed: 215.0/255.0, green: 244.0/255.0, blue: 1.0, alpha: streamVis * (225.0 / 255.0)))
            ctx.setLineWidth(2.3)
            ctx.strokePath()

            ctx.setFillColor(CGColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: streamVis * (240.0 / 255.0)))
            for i in 0..<3 {
                let u = CGFloat((elapsed * 3.8 + Double(i) * 0.33).truncatingRemainder(dividingBy: 1.0))
                let mu = 1.0 - u
                let gr: CGFloat = 1.9
                let gx = mu * mu * p0.x + 2.0 * mu * u * p1.x + u * u * p2.x
                let gy = mu * mu * p0.y + 2.0 * mu * u * p1.y + u * u * p2.y
                ctx.fillEllipse(in: CGRect(x: gx - gr, y: gy - gr, width: gr * 2.0, height: gr * 2.0))
            }
            ctx.restoreGState()
        }

        // Pitcher vector body
        ctx.saveGState()
        ctx.translateBy(x: px, y: py)
        ctx.rotate(by: angleDeg * .pi / 180.0)
        ctx.scaleBy(x: bowlOnRight ? scale : -scale, y: scale)

        let alpha = vis * (245.0 / 255.0)
        let handlePath = CGMutablePath()
        let handleT = CGAffineTransform(translationX: 13.5, y: -0.5).scaledBy(x: 6.5, y: 8.5)
        handlePath.addArc(center: .zero, radius: 1.0, startAngle: -80.0 * .pi / 180.0, endAngle: 85.0 * .pi / 180.0, clockwise: false, transform: handleT)
        ctx.addPath(handlePath)
        ctx.setStrokeColor(CGColor(srgbRed: 145.0/255.0, green: 198.0/255.0, blue: 226.0/255.0, alpha: alpha))
        ctx.setLineWidth(3.6)
        ctx.setLineCap(.round)
        ctx.strokePath()
        ctx.addPath(handlePath)
        ctx.setStrokeColor(CGColor(srgbRed: 108.0/255.0, green: 92.0/255.0, blue: 82.0/255.0, alpha: vis * (210.0 / 255.0)))
        ctx.setLineWidth(1.3)
        ctx.strokePath()

        let bodyPts: [CGPoint] = [
            CGPoint(x: -19, y: -4), CGPoint(x: -10, y: -12), CGPoint(x: 8, y: -12),
            CGPoint(x: 11, y: -6), CGPoint(x: 13, y: 9), CGPoint(x: 7, y: 14),
            CGPoint(x: -9, y: 14), CGPoint(x: -13, y: 7), CGPoint(x: -11, y: -2)
        ]
        let bodyPath = PetView.closedSmoothPath(bodyPts, tension: 0.85)
        ctx.saveGState()
        ctx.addPath(bodyPath)
        ctx.clip()
        let cs = CGColorSpaceCreateDeviceRGB()
        let colors: [CGColor] = [
            CGColor(srgbRed: 240.0/255.0, green: 250.0/255.0, blue: 1.0, alpha: alpha),
            CGColor(srgbRed: 168.0/255.0, green: 218.0/255.0, blue: 244.0/255.0, alpha: alpha)
        ]
        if let grad = CGGradient(colorsSpace: cs, colors: colors as CFArray, locations: [0.0, 1.0]) {
            ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: -14), end: CGPoint(x: 0, y: 16), options: [])
        }
        ctx.setFillColor(CGColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: vis * (140.0 / 255.0)))
        ctx.fillEllipse(in: CGRect(x: -6, y: -5, width: 6, height: 13))
        ctx.restoreGState()

        ctx.addPath(bodyPath)
        ctx.setStrokeColor(CGColor(srgbRed: 104.0/255.0, green: 90.0/255.0, blue: 82.0/255.0, alpha: vis * (215.0 / 255.0)))
        ctx.setLineWidth(1.45)
        ctx.setLineJoin(.round)
        ctx.strokePath()

        let dropPath = PetView.closedSmoothPath([
            CGPoint(x: 2.0, y: -2.0), CGPoint(x: 5.5, y: 4.0),
            CGPoint(x: 2.0, y: 7.5), CGPoint(x: -1.5, y: 4.0)
        ], tension: 1.1)
        ctx.addPath(dropPath)
        ctx.setFillColor(CGColor(srgbRed: 105.0/255.0, green: 182.0/255.0, blue: 232.0/255.0, alpha: vis * (185.0 / 255.0)))
        ctx.fillPath()

        ctx.restoreGState()
    }

    private func drawSoftSpeechBubble(ctx: CGContext, text: String, alphaFactor: CGFloat) {
        let font = NSFont(name: "PingFangSC-Regular", size: 11.5) ?? NSFont.systemFont(ofSize: 11.5)
        let fgColor = NSColor(srgbRed: 108.0/255.0, green: 92.0/255.0, blue: 82.0/255.0, alpha: (230.0/255.0) * alphaFactor)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: fgColor
        ]
        let nsText = text as NSString
        let textSize = nsText.size(withAttributes: attrs)
        let padX: CGFloat = 11.0
        let padY: CGFloat = 5.5
        let bw = min(bounds.width - 12.0, ceil(textSize.width) + padX * 2.0)
        let bh = ceil(textSize.height) + padY * 2.0
        let bx = (bounds.width - bw) * 0.5
        let tailH: CGFloat = 6.5
        let by = max(4.0, catRect.minY - bh - tailH + 14.0)
        let tailW = tailH * 1.15
        let r = min(bh * 0.48, max(2.0, (bw - tailW) * 0.45))
        let cx = bx + bw * 0.5

        let path = CGMutablePath()
        path.move(to: CGPoint(x: bx + r, y: by))
        path.addArc(tangent1End: CGPoint(x: bx + bw, y: by), tangent2End: CGPoint(x: bx + bw, y: by + bh), radius: r)
        path.addArc(tangent1End: CGPoint(x: bx + bw, y: by + bh), tangent2End: CGPoint(x: bx, y: by + bh), radius: r)
        path.addLine(to: CGPoint(x: cx + tailW * 0.5, y: by + bh))
        path.addLine(to: CGPoint(x: cx, y: by + bh + tailH))
        path.addLine(to: CGPoint(x: cx - tailW * 0.5, y: by + bh))
        path.addArc(tangent1End: CGPoint(x: bx, y: by + bh), tangent2End: CGPoint(x: bx, y: by), radius: r)
        path.addArc(tangent1End: CGPoint(x: bx, y: by), tangent2End: CGPoint(x: bx + bw, y: by), radius: r)
        path.closeSubpath()

        ctx.saveGState()
        ctx.addPath(path)
        ctx.setFillColor(CGColor(srgbRed: 1.0, green: 251.0/255.0, blue: 245.0/255.0, alpha: (216.0/255.0) * alphaFactor))
        ctx.fillPath()
        ctx.addPath(path)
        ctx.setStrokeColor(CGColor(srgbRed: 196.0/255.0, green: 178.0/255.0, blue: 160.0/255.0, alpha: (100.0/255.0) * alphaFactor))
        ctx.setLineWidth(1.0)
        ctx.strokePath()
        ctx.restoreGState()

        let tx = bx + (bw - textSize.width) * 0.5
        let ty = by + (bh - textSize.height) * 0.5
        nsText.draw(at: NSPoint(x: tx, y: ty), withAttributes: attrs)
    }

    // === Particles ===

    private func clearParticles() {
        for i in 0..<particles.count { particles[i].active = false }
    }

    private func spawnInitialZzz() {
        spawnParticle(.zzz, x: catRect.minX + catRect.width * 0.60, y: catRect.minY + catRect.height * 0.42, vx: 6, vy: -16, life: 2.3, size: 11.5)
        spawnParticle(.zzz, x: catRect.minX + catRect.width * 0.66, y: catRect.minY + catRect.height * 0.28, vx: 5, vy: -14, life: 2.4, size: 13.5)
    }

    private func spawnPetBurst() {
        for i in 0..<3 {
            let x = catRect.minX + catRect.width * (0.28 + CGFloat(i) * 0.22)
            let y = catRect.minY + catRect.height * (0.24 - CGFloat(i % 2) * 0.06)
            spawnParticle(.heart, x: x, y: y, vx: CGFloat(i - 1) * 8.0, vy: -(22.0 + CGFloat(i) * 4.0), life: 1.35, size: 9.5)
        }
    }

    private func spawnSparkleBurst(cx: CGFloat, cy: CGFloat, count: Int) {
        for _ in 0..<count {
            let angle = CGFloat.random(in: 0...(2.0 * .pi))
            let spd = 12.0 + CGFloat.random(in: 0...18.0)
            let x = cx + cos(angle) * 8.0
            let y = cy + sin(angle) * 6.0
            spawnParticle(.sparkle, x: x, y: y, vx: cos(angle) * spd, vy: sin(angle) * spd - 8.0, life: 0.85 + CGFloat.random(in: 0...0.35), size: 6.5 + CGFloat.random(in: 0...3.5))
        }
    }

    private func spawnDustPuff(cx: CGFloat, cy: CGFloat, dir: CGFloat) {
        for i in 0..<4 {
            let s: CGFloat = (i < 2) ? -1.0 : 1.0
            let vx = s * (18.0 + CGFloat.random(in: 0...18.0)) + dir * 6.0
            let vy = -(10.0 + CGFloat.random(in: 0...12.0))
            spawnParticle(.dust, x: cx + (CGFloat(i) - 1.5) * 8.0, y: cy, vx: vx, vy: vy, life: 0.45, size: 5.5 + CGFloat.random(in: 0...3.0))
        }
    }

    private func spawnParticle(_ kind: ParticleKind, x: CGFloat, y: CGFloat, vx: CGFloat, vy: CGFloat, life: CGFloat, size: CGFloat) {
        for i in 0..<particles.count where !particles[i].active {
            particles[i] = Particle(
                active: true, kind: kind,
                x: x, y: y, vx: vx, vy: vy,
                age: 0, life: life, size: size,
                swayPhase: CGFloat.random(in: 0...(2.0 * .pi))
            )
            return
        }
    }

    private func updateParticles(dt: CGFloat) -> Bool {
        var any = false
        for i in 0..<particles.count where particles[i].active {
            particles[i].age += dt
            if particles[i].age >= particles[i].life {
                particles[i].active = false
                continue
            }
            any = true
            particles[i].x += particles[i].vx * dt
            particles[i].y += particles[i].vy * dt
            switch particles[i].kind {
            case .waterDrop:
                particles[i].vy += 110.0 * dt
            case .dust:
                particles[i].vx *= 0.90
                particles[i].vy *= 0.92
            case .heart, .zzz:
                particles[i].x += sin(particles[i].age * 4.2 + particles[i].swayPhase) * 9.0 * dt
            default:
                break
            }
        }
        return any
    }

    private func drawParticles(ctx: CGContext) {
        for p in particles where p.active {
            let t = p.age / max(0.01, p.life)
            let env = max(0.0, min(1.0, min(t / 0.18, (1.0 - t) / 0.38)))
            let alpha = env * (215.0 / 255.0)
            guard alpha > 0.01 else { continue }

            switch p.kind {
            case .heart:
                drawHeart(ctx: ctx, cx: p.x, cy: p.y, size: p.size, alpha: alpha)
            case .zzz:
                let font = NSFont(name: "PingFangSC-Semibold", size: p.size) ?? NSFont.boldSystemFont(ofSize: p.size)
                let col = NSColor(srgbRed: 152.0/255.0, green: 160.0/255.0, blue: 188.0/255.0, alpha: alpha * 0.78)
                ("Z" as NSString).draw(at: NSPoint(x: p.x, y: p.y), withAttributes: [.font: font, .foregroundColor: col])
            case .note:
                let font = NSFont.systemFont(ofSize: p.size * 1.2)
                let col = NSColor(srgbRed: 224.0/255.0, green: 152.0/255.0, blue: 178.0/255.0, alpha: alpha)
                ("♪" as NSString).draw(at: NSPoint(x: p.x, y: p.y), withAttributes: [.font: font, .foregroundColor: col])
            case .sparkle:
                drawSparkle(ctx: ctx, cx: p.x, cy: p.y, r: p.size * (0.7 + 0.35 * (1.0 - t)), alpha: alpha)
            case .waterDrop:
                let r = p.size * 0.5
                ctx.saveGState()
                ctx.setFillColor(CGColor(srgbRed: 130.0/255.0, green: 206.0/255.0, blue: 246.0/255.0, alpha: alpha))
                ctx.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: r * 2.0, height: r * 2.0))
                ctx.restoreGState()
            case .dust:
                let dr = p.size * (0.55 + 0.45 * t)
                ctx.saveGState()
                ctx.setFillColor(CGColor(srgbRed: 226.0/255.0, green: 218.0/255.0, blue: 208.0/255.0, alpha: alpha * 0.55))
                ctx.fillEllipse(in: CGRect(x: p.x - dr, y: p.y - dr * 0.7, width: dr * 2.0, height: dr * 1.4))
                ctx.restoreGState()
            case .sweat:
                drawSweatDrop(ctx: ctx, cx: p.x, cy: p.y, size: p.size, alpha: alpha)
            case .swirl:
                drawDizzySwirl(ctx: ctx, cx: p.x, cy: p.y, radius: p.size, spin: p.age * 5.0, alpha: alpha)
            }
        }
    }

    private func drawHeart(ctx: CGContext, cx: CGFloat, cy: CGFloat, size: CGFloat, alpha: CGFloat) {
        let s = size * 0.5
        let hp = CGMutablePath()
        hp.move(to: CGPoint(x: cx, y: cy + s * 0.85))
        hp.addCurve(to: CGPoint(x: cx, y: cy - s * 0.25),
                    control1: CGPoint(x: cx - s * 1.2, y: cy + s * 0.1),
                    control2: CGPoint(x: cx - s * 1.05, y: cy - s * 0.95))
        hp.addCurve(to: CGPoint(x: cx, y: cy + s * 0.85),
                    control1: CGPoint(x: cx + s * 1.05, y: cy - s * 0.95),
                    control2: CGPoint(x: cx + s * 1.2, y: cy + s * 0.1))
        hp.closeSubpath()
        ctx.saveGState()
        ctx.addPath(hp)
        ctx.setFillColor(CGColor(srgbRed: 240.0/255.0, green: 150.0/255.0, blue: 166.0/255.0, alpha: alpha))
        ctx.fillPath()
        ctx.restoreGState()
    }

    private func drawSparkle(ctx: CGContext, cx: CGFloat, cy: CGFloat, r: CGFloat, alpha: CGFloat) {
        let inner = r * 0.28
        let sp = CGMutablePath()
        sp.addLines(between: [
            CGPoint(x: cx, y: cy - r), CGPoint(x: cx + inner, y: cy - inner),
            CGPoint(x: cx + r, y: cy), CGPoint(x: cx + inner, y: cy + inner),
            CGPoint(x: cx, y: cy + r), CGPoint(x: cx - inner, y: cy + inner),
            CGPoint(x: cx - r, y: cy), CGPoint(x: cx - inner, y: cy - inner)
        ])
        sp.closeSubpath()
        ctx.saveGState()
        ctx.addPath(sp)
        ctx.setFillColor(CGColor(srgbRed: 252.0/255.0, green: 214.0/255.0, blue: 128.0/255.0, alpha: alpha))
        ctx.fillPath()
        ctx.restoreGState()
    }

    private func drawSweatDrop(ctx: CGContext, cx: CGFloat, cy: CGFloat, size: CGFloat, alpha: CGFloat) {
        let s = size * 0.5
        let dp = PetView.closedSmoothPath([
            CGPoint(x: cx, y: cy - s * 1.15),
            CGPoint(x: cx + s * 0.78, y: cy + s * 0.2),
            CGPoint(x: cx, y: cy + s * 0.95),
            CGPoint(x: cx - s * 0.78, y: cy + s * 0.2)
        ], tension: 0.95)
        ctx.saveGState()
        ctx.addPath(dp)
        ctx.setFillColor(CGColor(srgbRed: 150.0/255.0, green: 208.0/255.0, blue: 245.0/255.0, alpha: alpha))
        ctx.fillPath()
        ctx.setStrokeColor(CGColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: alpha * 0.8))
        ctx.setLineWidth(1.0)
        ctx.setLineCap(.round)
        ctx.addArc(center: CGPoint(x: cx - s * 0.175, y: cy + s * 0.175), radius: s * 0.25, startAngle: 120.0 * .pi / 180.0, endAngle: 230.0 * .pi / 180.0, clockwise: false)
        ctx.strokePath()
        ctx.restoreGState()
    }

    private func drawDizzySwirl(ctx: CGContext, cx: CGFloat, cy: CGFloat, radius: CGFloat, spin: CGFloat, alpha: CGFloat) {
        let path = CGMutablePath()
        let steps = 24
        for i in 0..<steps {
            let u = CGFloat(i) / CGFloat(steps - 1)
            let ang = spin + u * CGFloat.pi * 3.1
            let rr = radius * (0.15 + 0.85 * u)
            let pt = CGPoint(x: cx + cos(ang) * rr, y: cy + sin(ang) * rr * 0.6)
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setStrokeColor(CGColor(srgbRed: 168.0/255.0, green: 156.0/255.0, blue: 174.0/255.0, alpha: alpha * 0.85))
        ctx.setLineWidth(1.4)
        ctx.setLineCap(.round)
        ctx.strokePath()
        ctx.restoreGState()
    }

    private static func closedSmoothPath(_ pts: [CGPoint], tension: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let n = pts.count
        guard n >= 3 else { return path }
        path.move(to: pts[0])
        for i in 0..<n {
            let p0 = pts[(i - 1 + n) % n]
            let p1 = pts[i]
            let p2 = pts[(i + 1) % n]
            let p3 = pts[(i + 2) % n]
            let cp1 = CGPoint(x: p1.x + (p2.x - p0.x) * tension / 6.0,
                              y: p1.y + (p2.y - p0.y) * tension / 6.0)
            let cp2 = CGPoint(x: p2.x - (p3.x - p1.x) * tension / 6.0,
                              y: p2.y - (p3.y - p1.y) * tension / 6.0)
            path.addCurve(to: p2, control1: cp1, control2: cp2)
        }
        path.closeSubpath()
        return path
    }

    private static func clamp01(_ v: CGFloat) -> CGFloat {
        return v < 0 ? 0 : (v > 1 ? 1 : v)
    }

    // === Hit testing, hover cursor & mouse interactions ===

    private func isLocalPointOnCat(_ pt: NSPoint) -> Bool {
        if currentState == .pouring || currentState == .typingPullArc || currentState == .dangling {
            return catRect.insetBy(dx: -18, dy: -18).contains(pt)
        }
        guard catRect.contains(pt) else { return false }
        let nx = (pt.x - catRect.minX) / max(1, catRect.width)
        let ny = (pt.y - catRect.minY) / max(1, catRect.height)
        return assets.isOpaqueAt(pose: resolveCurrentPose(), normX: nx, normY: ny, threshold: 18)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden else { return nil }
        if isDragging || mouseDownActive { return self }
        let local = convert(point, from: superview)
        return isLocalPointOnCat(local) ? self : nil
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let ta = trackingArea {
            removeTrackingArea(ta)
        }
        let ta = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .mouseMoved, .cursorUpdate, .activeAlways],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(ta)
        trackingArea = ta
    }

    override func cursorUpdate(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        if isDragging || isLocalPointOnCat(local) {
            assets.petHandCursor.set()
        } else {
            NSCursor.arrow.set()
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let local = convert(event.locationInWindow, from: nil)
        return isLocalPointOnCat(local) ? contextMenuRef : nil
    }

    override func mouseEntered(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        hoveringCat = isLocalPointOnCat(local)
        if hoveringCat { assets.petHandCursor.set() }
    }

    override func mouseExited(with event: NSEvent) {
        hoveringCat = false
        resetVerticalPetting()
        NSCursor.arrow.set()
    }

    override func mouseMoved(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        let onCat = isLocalPointOnCat(local)
        if onCat != hoveringCat {
            hoveringCat = onCat
            if onCat { assets.petHandCursor.set() } else { NSCursor.arrow.set() }
        }
        guard !mouseDownActive else { return }

        let overPetZone = local.x >= catRect.minX && local.x <= catRect.maxX &&
                          local.y >= catRect.minY && local.y <= catRect.minY + catRect.height * 0.85
        guard overPetZone else { resetVerticalPetting(); return }

        let canPet = currentState == .idle || currentState == .sleep || currentState == .sleepYawn ||
                     currentState == .typingNormal || currentState == .petting || currentState == .bounce
        guard canPet else { resetVerticalPetting(); return }

        if !hasLastHoverPt {
            hasLastHoverPt = true
            lastHoverPt = local
            return
        }
        let ady = abs(local.y - lastHoverPt.y)
        lastHoverPt = local
        if ady < 1.0 || ady > 60.0 { return }

        if currentState == .petting {
            lastPetMoveGlobalSec = globalTimeSec
            return
        }

        if !petVertTracking || (globalTimeSec - petVertLastMoveSec) > 0.45 {
            petVertTracking = true
            petVertStartSec = globalTimeSec
            petVertCumDy = 0
        }
        petVertLastMoveSec = globalTimeSec
        petVertCumDy += ady

        if (globalTimeSec - petVertStartSec) >= 1.0 && petVertCumDy >= 40.0 {
            prePetState = (currentState == .bounce) ? .idle : currentState
            lastPetMoveGlobalSec = globalTimeSec
            petVertTracking = false
            petVertCumDy = 0
            enterState(.petting, duration: 0, bubble: "呼噜呼噜～")
            spawnPetBurst()
        }
    }

    private func resetVerticalPetting() {
        hasLastHoverPt = false
        petVertTracking = false
        petVertCumDy = 0
    }

    override func mouseDown(with event: NSEvent) {
        freezeAnim = false
        mouseDownActive = true
        isDragging = false
        mouseDownScreen = NSEvent.mouseLocation
        prevDragScreenX = mouseDownScreen.x
        dragStartOrigin = window?.frame.origin ?? .zero
        resetVerticalPetting()
        assets.petHandCursor.set()
    }

    override func mouseDragged(with event: NSEvent) {
        guard mouseDownActive, let win = window else { return }
        let cur = NSEvent.mouseLocation
        let dx = cur.x - mouseDownScreen.x
        let dy = cur.y - mouseDownScreen.y
        if !isDragging && (dx * dx + dy * dy) >= 36.0 {
            isDragging = true
            singleClickTimer?.invalidate()
            if settings.style == .styleA {
                clearParticles()
                reminderAutoHideEnabled = false
                danglingAngleDeg = 0
                danglingAngVel = 0
                enterState(.dangling, duration: 0, bubble: "被拎起来啦喵！")
            }
        }
        if isDragging {
            let stepX = cur.x - prevDragScreenX
            prevDragScreenX = cur.x
            if currentState == .dangling {
                danglingAngVel -= stepX * 1.45
                if danglingAngVel > 160.0 { danglingAngVel = 160.0 }
                if danglingAngVel < -160.0 { danglingAngVel = -160.0 }
            }
            win.setFrameOrigin(NSPoint(x: dragStartOrigin.x + dx, y: dragStartOrigin.y + dy))
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard mouseDownActive else { return }
        mouseDownActive = false
        if isDragging {
            isDragging = false
            clampWindowToVisibleFrame()
            if let origin = window?.frame.origin {
                onPositionSaved?(origin.x, origin.y)
            }
            if currentState == .dangling {
                enterState(.bounce, duration: 0.45, bubble: "")
            }
            return
        }

        let nowUp = ProcessInfo.processInfo.systemUptime
        let delta = nowUp - lastLeftClickUptime
        let isDouble = (lastLeftClickUptime > 0) && (delta > 0) && (delta <= NSEvent.doubleClickInterval)
        lastLeftClickUptime = isDouble ? 0 : nowUp

        if isDouble {
            singleClickTimer?.invalidate()
            onOpenDashboard?()
            return
        }
        if currentState == .thirsty || currentState == .dehydrated {
            startPourAndDrink()
            return
        }
        if currentState == .sedentary {
            startStretchAndRoll()
            return
        }

        pendingClickLocalPt = convert(event.locationInWindow, from: nil)
        singleClickTimer?.invalidate()
        let t = Timer(timeInterval: 0.23, repeats: false) { [weak self] _ in
            self?.handleSingleClick()
        }
        RunLoop.main.add(t, forMode: .common)
        singleClickTimer = t
    }

    private func handleSingleClick() {
        if currentState == .idle && settings.style == .styleA {
            let nx = (pendingClickLocalPt.x - catRect.minX) / max(1, catRect.width)
            let ny = (pendingClickLocalPt.y - catRect.minY) / max(1, catRect.height)
            if nx >= 0.28 && nx <= 0.72 && ny >= 0.56 && ny <= 0.86 {
                triggerPokeBelly()
                return
            }
        }
        if currentState == .idle || currentState == .sleep || currentState == .typingNormal || currentState == .petting {
            triggerIdleBounce()
        }
    }
}
