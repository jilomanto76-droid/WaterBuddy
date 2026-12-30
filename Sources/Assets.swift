import AppKit
import Foundation

final class AssetManager {
    private(set) var availableBreeds: [CatBreed] = []
    private var availablePacks: Set<String> = []
    private var breedIcons: [CatBreed: NSImage] = [:]
    private var menuBarIcons: [CatBreed: NSImage] = [:]
    private var activePoses: [PoseId: NSImage] = [:]
    private var activeAlphaMaps: [PoseId: AlphaMap] = [:]

    private(set) var currentBreed: CatBreed = .siamese
    private(set) var currentStyle: PetStyle = .styleA
    private(set) var petHandCursor: NSCursor = .pointingHand

    private struct AlphaMap {
        let width: Int
        let height: Int
        let bytesPerRow: Int
        let alphaOffset: Int
        let data: [UInt8]
        let bytesPerPixel: Int

        func alpha(normX: CGFloat, normY: CGFloat) -> UInt8 {
            guard width > 0, height > 0, normX >= 0, normX < 1, normY >= 0, normY < 1 else {
                return 0
            }
            let px = min(width - 1, max(0, Int(normX * CGFloat(width))))
            let py = min(height - 1, max(0, Int(normY * CGFloat(height))))
            let idx = py * bytesPerRow + px * bytesPerPixel + alphaOffset
            guard idx >= 0 && idx < data.count else { return 0 }
            return data[idx]
        }
    }

    init(initialBreed: CatBreed, initialStyle: PetStyle) {
        self.availablePacks = AssetManager.detectAvailablePacks()
        self.availableBreeds = AssetManager.detectAvailableBreeds(from: availablePacks)
        if availableBreeds.isEmpty {
            self.availableBreeds = [.siamese]
        }
        self.currentBreed = isBreedAvailable(initialBreed) ? initialBreed : availableBreeds[0]
        self.currentStyle = resolveAvailableStyle(for: currentBreed, desired: initialStyle)

        loadAllBreedIcons()
        self.petHandCursor = AssetManager.buildCuteHandCursor()
        loadActivePack(breed: currentBreed, style: currentStyle)
    }

    func isBreedAvailable(_ breed: CatBreed) -> Bool {
        return availableBreeds.contains(breed)
    }

    func isStyleAvailable(breed: CatBreed, style: PetStyle) -> Bool {
        return availablePacks.contains("\(breed.key):\(style.key)")
    }

    func resolveAvailableStyle(for breed: CatBreed, desired: PetStyle) -> PetStyle {
        if isStyleAvailable(breed: breed, style: desired) { return desired }
        let other: PetStyle = (desired == .styleB) ? .styleA : .styleB
        if isStyleAvailable(breed: breed, style: other) { return other }
        return .styleA
    }

    func iconImage(for breed: CatBreed) -> NSImage? {
        if let ic = breedIcons[breed] { return ic }
        return breedIcons[.siamese]
    }

    func menuBarIcon(for breed: CatBreed) -> NSImage? {
        if let ic = menuBarIcons[breed] { return ic }
        return menuBarIcons[.siamese]
    }

    func poseImage(_ pose: PoseId) -> NSImage? {
        return activePoses[pose] ?? activePoses[.idle]
    }

    func isOpaqueAt(pose: PoseId, normX: CGFloat, normY: CGFloat, threshold: UInt8 = 18) -> Bool {
        guard let map = activeAlphaMaps[pose] ?? activeAlphaMaps[.idle] else {
            return normX >= 0.08 && normX <= 0.92 && normY >= 0.05 && normY <= 0.95
        }
        return map.alpha(normX: normX, normY: normY) >= threshold
    }

    /// Strictly lazy-loads ONLY the active (Breed, Style) pack and drops the previous cache immediately.
    func switchPack(breed newBreed: CatBreed, style newStyle: PetStyle) {
        let resolvedBreed = isBreedAvailable(newBreed) ? newBreed : availableBreeds[0]
        let resolvedStyle = resolveAvailableStyle(for: resolvedBreed, desired: newStyle)
        if resolvedBreed == currentBreed && resolvedStyle == currentStyle && !activePoses.isEmpty {
            return
        }
        activePoses.removeAll(keepingCapacity: false)
        activeAlphaMaps.removeAll(keepingCapacity: false)
        currentBreed = resolvedBreed
        currentStyle = resolvedStyle
        loadActivePack(breed: resolvedBreed, style: resolvedStyle)
    }

    /// Returns keyboard pull-arc side per (Breed, Style): +1 = right side, -1 = left side.
    func keyboardSide() -> CGFloat {
        if currentBreed == .siamese && currentStyle == .styleA {
            return 1.0
        }
        return -1.0
    }

    /// Exact normalized (top-down) bowl anchor positions matching Windows Assets.cs.
    func bowlAnchor(for pose: PoseId) -> CGPoint {
        if currentBreed == .ragdoll {
            switch pose {
            case .thirsty:
                return currentStyle == .styleB ? CGPoint(x: 0.245, y: 0.795) : CGPoint(x: 0.255, y: 0.805)
            case .dehydrated:
                return currentStyle == .styleB ? CGPoint(x: 0.73, y: 0.79) : CGPoint(x: 0.755, y: 0.79)
            case .drinkLap:
                return currentStyle == .styleB ? CGPoint(x: 0.75, y: 0.79) : CGPoint(x: 0.755, y: 0.79)
            default:
                return CGPoint(x: 0.50, y: 0.80)
            }
        }
        if currentBreed == .british {
            switch pose {
            case .thirsty: return CGPoint(x: 0.255, y: 0.80)
            case .dehydrated: return CGPoint(x: 0.73, y: 0.79)
            case .drinkLap: return CGPoint(x: 0.75, y: 0.79)
            default: return CGPoint(x: 0.50, y: 0.80)
            }
        }
        // Siamese exact verified anchors
        switch pose {
        case .thirsty:
            return currentStyle == .styleB ? CGPoint(x: 0.245, y: 0.795) : CGPoint(x: 0.265, y: 0.815)
        case .dehydrated:
            return currentStyle == .styleB ? CGPoint(x: 0.695, y: 0.79) : CGPoint(x: 0.735, y: 0.79)
        case .drinkLap:
            return currentStyle == .styleB ? CGPoint(x: 0.775, y: 0.785) : CGPoint(x: 0.73, y: 0.785)
        default:
            return CGPoint(x: 0.50, y: 0.80)
        }
    }

    private static func resourcesBaseURL() -> URL? {
        if let res = Bundle.main.resourceURL {
            let sprites = res.appendingPathComponent("sprites", isDirectory: true)
            if FileManager.default.fileExists(atPath: sprites.path) {
                return res
            }
        }
        // Fallback when running unbundled during dev
        let cwdRes = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Resources", isDirectory: true)
        if FileManager.default.fileExists(atPath: cwdRes.appendingPathComponent("sprites", isDirectory: true).path) {
            return cwdRes
        }
        return Bundle.main.resourceURL
    }

    private static func detectAvailablePacks() -> Set<String> {
        var packs = Set<String>()
        guard let base = resourcesBaseURL() else { return packs }
        let fm = FileManager.default
        for breed in CatBreed.allCases {
            for style in PetStyle.allCases {
                let idleURL = base
                    .appendingPathComponent("sprites", isDirectory: true)
                    .appendingPathComponent(breed.key, isDirectory: true)
                    .appendingPathComponent(style.key, isDirectory: true)
                    .appendingPathComponent("idle.png", isDirectory: false)
                if fm.fileExists(atPath: idleURL.path) {
                    packs.insert("\(breed.key):\(style.key)")
                }
            }
        }
        return packs
    }

    private static func detectAvailableBreeds(from packs: Set<String>) -> [CatBreed] {
        var result: [CatBreed] = []
        for breed in CatBreed.allCases {
            if packs.contains("\(breed.key):style_a") || packs.contains("\(breed.key):style_b") {
                result.append(breed)
            }
        }
        return result
    }

    private func loadAllBreedIcons() {
        guard let base = AssetManager.resourcesBaseURL() else { return }
        for breed in availableBreeds {
            let url = base
                .appendingPathComponent("icons", isDirectory: true)
                .appendingPathComponent("icon_\(breed.key).png", isDirectory: false)
            if let img = NSImage(contentsOf: url) {
                breedIcons[breed] = img
                menuBarIcons[breed] = AssetManager.makeCircularMenuBarIcon(from: img, size: 18)
            }
        }
    }

    private static func makeCircularMenuBarIcon(from source: NSImage, size: CGFloat) -> NSImage {
        let targetSize = NSSize(width: size, height: size)
        let img = NSImage(size: targetSize, flipped: false) { rect in
            NSGraphicsContext.saveGraphicsState()
            let insetRect = rect.insetBy(dx: 0.5, dy: 0.5)
            let clip = NSBezierPath(ovalIn: insetRect)
            clip.addClip()
            source.draw(in: insetRect, from: .zero, operation: .sourceOver, fraction: 1.0)
            NSGraphicsContext.restoreGraphicsState()

            NSColor(srgbRed: 0.72, green: 0.63, blue: 0.55, alpha: 0.45).setStroke()
            clip.lineWidth = 0.7
            clip.stroke()
            return true
        }
        img.isTemplate = false
        return img
    }

    private func loadActivePack(breed: CatBreed, style: PetStyle) {
        guard let base = AssetManager.resourcesBaseURL() else {
            activePoses[.idle] = AssetManager.createFallbackPose()
            return
        }
        let dir = base
            .appendingPathComponent("sprites", isDirectory: true)
            .appendingPathComponent(breed.key, isDirectory: true)
            .appendingPathComponent(style.key, isDirectory: true)

        let maxCount = style.poseCount
        for pose in PoseId.allCases where pose.rawValue < maxCount {
            let url = dir.appendingPathComponent("\(pose.fileName).png", isDirectory: false)
            if let img = NSImage(contentsOf: url) {
                activePoses[pose] = img
                if let map = AssetManager.extractAlphaMap(from: img) {
                    activeAlphaMaps[pose] = map
                }
            } else {
                activePoses[pose] = AssetManager.createFallbackPose()
            }
        }
    }

    private static func extractAlphaMap(from image: NSImage) -> AlphaMap? {
        var proposed = NSRect(origin: .zero, size: image.size)
        guard let cgImage = image.cgImage(forProposedRect: &proposed, context: nil, hints: nil) else {
            return nil
        }
        let w = cgImage.width
        let h = cgImage.height
        guard w > 0 && h > 0 else { return nil }
        let bpr = w * 4
        var buffer = [UInt8](repeating: 0, count: bpr * h)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        let drawn = buffer.withUnsafeMutableBytes { rawPtr -> Bool in
            guard let ptr = rawPtr.baseAddress,
                  let ctx = CGContext(
                    data: ptr,
                    width: w,
                    height: h,
                    bitsPerComponent: 8,
                    bytesPerRow: bpr,
                    space: colorSpace,
                    bitmapInfo: bitmapInfo
                  ) else {
                return false
            }
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
        // CGContext row 0 is top row in memory (image rendered upright into buffer).
        return AlphaMap(width: w, height: h, bytesPerRow: bpr, alphaOffset: 3, data: buffer, bytesPerPixel: 4)
    }

    private static func createFallbackPose() -> NSImage {
        return NSImage(size: NSSize(width: 192, height: 192), flipped: true) { _ in
            NSColor(srgbRed: 240.0/255.0, green: 232.0/255.0, blue: 220.0/255.0, alpha: 1.0).setFill()
            NSBezierPath(ovalIn: NSRect(x: 48, y: 56, width: 96, height: 96)).fill()
            return true
        }
    }

    /// Programmatic 32x32 cute white gloved hand cursor matching Windows Assets.cs.
    private static func buildCuteHandCursor() -> NSCursor {
        let size = NSSize(width: 32, height: 32)
        let img = NSImage(size: size, flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setAllowsAntialiasing(true)
            ctx.setShouldAntialias(true)

            // Soft shadow
            let shadowPath = makeHandPath(ox: 1.0, oy: 1.5)
            ctx.saveGState()
            ctx.addPath(shadowPath)
            ctx.setFillColor(CGColor(srgbRed: 60.0/255.0, green: 48.0/255.0, blue: 40.0/255.0, alpha: 55.0/255.0))
            ctx.fillPath()
            ctx.restoreGState()

            // Main hand gradient fill
            let handPath = makeHandPath(ox: 0, oy: 0)
            ctx.saveGState()
            ctx.addPath(handPath)
            ctx.clip()
            let cs = CGColorSpaceCreateDeviceRGB()
            let colors: [CGColor] = [
                CGColor(srgbRed: 255.0/255.0, green: 253.0/255.0, blue: 249.0/255.0, alpha: 1.0),
                CGColor(srgbRed: 246.0/255.0, green: 236.0/255.0, blue: 226.0/255.0, alpha: 1.0)
            ]
            if let grad = CGGradient(colorsSpace: cs, colors: colors as CFArray, locations: [0.0, 1.0]) {
                ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: 32), options: [])
            }
            ctx.restoreGState()

            // Warm brown outline
            ctx.saveGState()
            ctx.addPath(handPath)
            ctx.setStrokeColor(CGColor(srgbRed: 118.0/255.0, green: 94.0/255.0, blue: 78.0/255.0, alpha: 235.0/255.0))
            ctx.setLineWidth(1.45)
            ctx.setLineJoin(.round)
            ctx.setLineCap(.round)
            ctx.strokePath()
            ctx.restoreGState()

            // Finger creases
            ctx.saveGState()
            ctx.setStrokeColor(CGColor(srgbRed: 162.0/255.0, green: 134.0/255.0, blue: 116.0/255.0, alpha: 145.0/255.0))
            ctx.setLineWidth(1.0)
            ctx.setLineCap(.round)
            ctx.move(to: CGPoint(x: 12.6, y: 12.2)); ctx.addLine(to: CGPoint(x: 13.0, y: 16.5))
            ctx.move(to: CGPoint(x: 17.0, y: 11.4)); ctx.addLine(to: CGPoint(x: 16.9, y: 16.0))
            ctx.move(to: CGPoint(x: 21.2, y: 12.8)); ctx.addLine(to: CGPoint(x: 20.5, y: 17.0))
            ctx.strokePath()
            ctx.restoreGState()

            // Soft rosy palm blush
            ctx.saveGState()
            ctx.setFillColor(CGColor(srgbRed: 244.0/255.0, green: 178.0/255.0, blue: 178.0/255.0, alpha: 95.0/255.0))
            ctx.fillEllipse(in: CGRect(x: 13.0, y: 17.8, width: 6.2, height: 4.4))
            ctx.restoreGState()

            return true
        }
        return NSCursor(image: img, hotSpot: NSPoint(x: 15, y: 14))
    }

    private static func makeHandPath(ox: CGFloat, oy: CGFloat) -> CGPath {
        let pts: [CGPoint] = [
            CGPoint(x: 11.0 + ox, y: 25.5 + oy), CGPoint(x: 9.0 + ox,  y: 21.5 + oy),
            CGPoint(x: 5.5 + ox,  y: 17.5 + oy), CGPoint(x: 6.2 + ox,  y: 14.2 + oy),
            CGPoint(x: 8.8 + ox,  y: 14.6 + oy), CGPoint(x: 10.0 + ox, y: 16.5 + oy),
            CGPoint(x: 9.3 + ox,  y: 9.2 + oy),  CGPoint(x: 11.2 + ox, y: 7.0 + oy),
            CGPoint(x: 12.9 + ox, y: 9.0 + oy),  CGPoint(x: 13.2 + ox, y: 12.2 + oy),
            CGPoint(x: 13.4 + ox, y: 6.2 + oy),  CGPoint(x: 15.2 + ox, y: 4.4 + oy),
            CGPoint(x: 17.0 + ox, y: 6.2 + oy),  CGPoint(x: 17.0 + ox, y: 11.4 + oy),
            CGPoint(x: 17.8 + ox, y: 7.2 + oy),  CGPoint(x: 19.6 + ox, y: 5.8 + oy),
            CGPoint(x: 21.2 + ox, y: 7.6 + oy),  CGPoint(x: 21.1 + ox, y: 12.6 + oy),
            CGPoint(x: 22.2 + ox, y: 10.2 + oy), CGPoint(x: 24.0 + ox, y: 9.4 + oy),
            CGPoint(x: 25.2 + ox, y: 11.6 + oy), CGPoint(x: 24.4 + ox, y: 18.8 + oy),
            CGPoint(x: 22.6 + ox, y: 23.2 + oy), CGPoint(x: 20.6 + ox, y: 25.5 + oy)
        ]
        // Smooth closed Catmull-Rom spline converted to cubic Bezier segments.
        let path = CGMutablePath()
        let n = pts.count
        guard n >= 3 else { return path }
        let tension: CGFloat = 1.0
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
}
