import AppKit

@MainActor
enum FanIconRenderer {
    private struct CacheKey: Hashable {
        let red: UInt8
        let green: UInt8
        let blue: UInt8
        let alpha: UInt8
        /// 四叶扇具 90° 旋转对称性，折叠到 0..<90 即可将缓存规模压低 75%。
        let foldedDegree: UInt8
    }

    private static var imageCache = [CacheKey: NSImage]()
    /// 90 帧/色 × 4 种常用色 = 360，避免长时间切换颜色后缓存无限膨胀。
    private static let imageCacheLimit = 360

    private static let canvasSize = NSSize(width: 18, height: 18)
    private static let symbolRect = NSRect(x: 1, y: 1, width: 16, height: 16)
    /// The glyph is rasterized once at this multiple of canvas points; frames
    /// only rotate and downsample that sprite, so blades stay crisp.
    private static let spriteScale: CGFloat = 4
    /// Menu bar backing density. A single 2x rep also downsamples cleanly on
    /// non-retina displays.
    private static let outputScale: CGFloat = 2

    /// Fan glyph baked once into a fixed high-resolution bitmap, plus its
    /// alpha-weighted centroid in sprite pixels. Re-rendering the vector
    /// glyph per angle lets AppKit re-rasterize it against a slightly
    /// different pixel grid on some angles, which reads as the icon jumping
    /// 1-2 px in the menu bar; rotating one fixed bitmap is continuous in the
    /// angle. The centroid is the rotation-invariant center of the blades,
    /// which keeps them still even if the glyph is ever drawn off-center.
    private static let sprite: (image: CGImage, pivot: CGPoint)? = bakeSprite()

    static func image(color: NSColor, rotation: CGFloat) -> NSImage? {
        guard let sprite else { return nil }
        let drawColor = color.usingColorSpace(.sRGB) ?? color
        let foldedDegree = Self.foldedRotationDegree(rotation)
        let cacheKey = cacheKey(color: drawColor, foldedDegree: foldedDegree)
        if let image = imageCache[cacheKey] {
            return image
        }

        let pixelSize = Int(canvasSize.width * outputScale)
        guard
            let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: pixelSize,
                pixelsHigh: pixelSize,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            ),
            let context = NSGraphicsContext(bitmapImageRep: rep)
        else {
            return nil
        }
        rep.size = canvasSize

        let ctx = context.cgContext
        let deviceRect = CGRect(x: 0, y: 0, width: CGFloat(pixelSize), height: CGFloat(pixelSize))
        ctx.clear(deviceRect)
        ctx.interpolationQuality = .high

        // Pivot on the sprite centroid and land it on the canvas center.
        ctx.saveGState()
        ctx.translateBy(x: CGFloat(pixelSize) / 2, y: CGFloat(pixelSize) / 2)
        ctx.rotate(by: CGFloat(foldedDegree) * .pi / 180)
        ctx.scaleBy(x: outputScale / spriteScale, y: outputScale / spriteScale)
        ctx.translateBy(x: -sprite.pivot.x, y: -sprite.pivot.y)
        ctx.draw(
            sprite.image,
            in: CGRect(x: 0, y: 0, width: sprite.image.width, height: sprite.image.height)
        )
        ctx.restoreGState()

        // Tint in device space; sourceAtop only touches drawn glyph pixels.
        ctx.setBlendMode(.sourceAtop)
        ctx.setFillColor(drawColor.cgColor)
        ctx.fill(deviceRect)
        ctx.flush()

        let image = NSImage(size: canvasSize)
        image.addRepresentation(rep)
        image.isTemplate = false
        if imageCache.count >= imageCacheLimit {
            imageCache.removeAll(keepingCapacity: true)
        }
        imageCache[cacheKey] = image
        return image
    }

    /// 四重旋转对称：任意角度折叠到 0..<90°，消除 360° 冗余帧与负角差异。
    static func foldedRotationDegree(_ rotation: CGFloat) -> Int {
        let rounded = Int(rotation.rounded())
        return ((rounded % 90) + 90) % 90
    }

    private static func cacheKey(color: NSColor, foldedDegree: Int) -> CacheKey {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)

        return CacheKey(
            red: UInt8(min(max((red * 255).rounded(), 0), 255)),
            green: UInt8(min(max((green * 255).rounded(), 0), 255)),
            blue: UInt8(min(max((blue * 255).rounded(), 0), 255)),
            alpha: UInt8(min(max((alpha * 255).rounded(), 0), 255)),
            foldedDegree: UInt8(foldedDegree)
        )
    }

    /// Renders the unrotated glyph once into the sprite bitmap and locates
    /// its alpha-weighted centroid in sprite pixels.
    private static func bakeSprite() -> (image: CGImage, pivot: CGPoint)? {
        let pixelSize = Int(canvasSize.width * spriteScale)
        guard
            let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: pixelSize,
                pixelsHigh: pixelSize,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            ),
            let context = NSGraphicsContext(bitmapImageRep: rep)
        else {
            return nil
        }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.cgContext.clear(CGRect(x: 0, y: 0, width: pixelSize, height: pixelSize))
        // Scale user space explicitly; relying on rep.size-based scaling is
        // fragile depending on the surrounding graphics-context state.
        let scaleTransform = NSAffineTransform()
        scaleTransform.scale(by: spriteScale)
        scaleTransform.concat()
        drawFanGlyph(in: symbolRect)
        context.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()

        guard let data = rep.bitmapData, let cgImage = rep.cgImage else { return nil }
        let bytesPerRow = rep.bytesPerRow
        let samplesPerPixel = rep.samplesPerPixel
        let alphaIndex = samplesPerPixel - 1

        var alphaSum = 0.0
        var xSum = 0.0
        var ySum = 0.0
        for y in 0..<pixelSize {
            let row = data + y * bytesPerRow
            for x in 0..<pixelSize {
                let alpha = Double(row[x * samplesPerPixel + alphaIndex])
                guard alpha > 0 else { continue }
                alphaSum += alpha
                xSum += alpha * (Double(x) + 0.5)
                ySum += alpha * (Double(y) + 0.5)
            }
        }
        guard alphaSum > 0 else { return nil }

        // Bitmap rows run top-down while CG draws bottom-up.
        let pivot = CGPoint(x: xSum / alphaSum, y: Double(pixelSize) - ySum / alphaSum)

        // The glyph is drawn centered, so the centroid can only sit near the
        // sprite center; anything farther means the measurement context was
        // broken, and the sprite-center fallback beats a wild pivot.
        let center = CGFloat(pixelSize) / 2
        guard abs(pivot.x - center) < 3 * spriteScale, abs(pivot.y - center) < 3 * spriteScale else {
            return (cgImage, CGPoint(x: center, y: center))
        }
        return (cgImage, pivot)
    }

    /// 自绘扇叶：四片圆润后掠叶 + 中心轮毂，与应用图标的扇叶同一造型。
    /// 单色绘制（颜色由 image(color:rotation:) 着色），且四重旋转对称，
    /// 转速动画旋转时轮廓不变。
    private static func drawFanGlyph(in rect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2
        func polar(_ r: CGFloat, _ angle: CGFloat) -> CGPoint {
            CGPoint(x: center.x + cos(angle) * radius * r, y: center.y + sin(angle) * radius * r)
        }

        ctx.setFillColor(NSColor.black.cgColor)
        for index in 0..<4 {
            let a = CGFloat(index) * .pi / 2 + .pi / 4
            // 前缘从轮毂向外后掠，叶尖圆润，后缘收回轮毂。
            let blade = CGMutablePath()
            blade.move(to: polar(0.2, a - 0.55))
            blade.addCurve(
                to: polar(0.97, a - 0.12), control1: polar(0.5, a - 0.5), control2: polar(0.84, a - 0.3))
            blade.addCurve(
                to: polar(0.8, a + 0.66), control1: polar(1.05, a + 0.2), control2: polar(1.0, a + 0.56))
            blade.addCurve(
                to: polar(0.2, a + 0.45), control1: polar(0.58, a + 0.56), control2: polar(0.32, a + 0.42))
            blade.closeSubpath()
            ctx.addPath(blade)
        }
        ctx.fillPath()

        // 轮毂：实心圆盘把叶根连成一体，中心挖一个小孔当转轴，读起来是风扇而不是花瓣。
        let hub = radius * 0.32
        ctx.fillEllipse(in: CGRect(x: center.x - hub, y: center.y - hub, width: hub * 2, height: hub * 2))
        ctx.setBlendMode(.clear)
        let axle = radius * 0.12
        ctx.fillEllipse(in: CGRect(x: center.x - axle, y: center.y - axle, width: axle * 2, height: axle * 2))
        ctx.setBlendMode(.normal)
    }
}
