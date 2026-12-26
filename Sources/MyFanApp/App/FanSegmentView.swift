import AppKit

/// The fan icon and temperature drawn as the last segment of the Together
/// block, where the status item button also hosts the modules. Uses
/// `wantsUpdateLayer` with two static sublayers (rotated icon + cached
/// temperature bitmap) so 15–30 fps fan spins never rerun CoreText or
/// `NSView.draw(_:)` on unchanged temperature text.
@MainActor
final class FanSegmentView: NSView {
    static let iconSize = NSSize(width: 18, height: 18)

    private let iconLayer = CALayer()
    private let titleLayer = CALayer()
    private var sublayersInstalled = false
    private var cachedTitleSize: NSSize = .zero
    private var cachedTitleScale: CGFloat = 0
    private var lastRenderedHeight: CGFloat = 0
    private var titleImageNeedsRefresh = true
    private var iconNeedsRefresh = true

    var image: NSImage? {
        didSet {
            guard image !== oldValue else { return }
            iconNeedsRefresh = true
            needsDisplay = true
        }
    }

    var title = NSAttributedString() {
        didSet {
            guard !title.isEqual(to: oldValue) else { return }
            cachedTitleSize = title.size()
            titleImageNeedsRefresh = true
            invalidateIntrinsicContentSize()
            needsLayout = true
            needsDisplay = true
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        installSublayersIfNeeded()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        wantsLayer = true
        installSublayersIfNeeded()
    }

    override var wantsUpdateLayer: Bool { true }

    override var intrinsicContentSize: NSSize {
        NSSize(width: Self.iconSize.width + ceil(cachedTitleSize.width), height: NSView.noIntrinsicMetric)
    }

    override func layout() {
        super.layout()
        installSublayersIfNeeded()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let iconY = ((bounds.height - Self.iconSize.height) / 2).rounded()
        iconLayer.frame = CGRect(x: 0, y: iconY, width: Self.iconSize.width, height: Self.iconSize.height)
        let titleWidth = ceil(cachedTitleSize.width)
        let titleHeight = max(1, bounds.height)
        titleLayer.frame = CGRect(x: Self.iconSize.width, y: 0, width: titleWidth, height: titleHeight)
        CATransaction.commit()
        if titleHeight != lastRenderedHeight {
            titleImageNeedsRefresh = true
            needsDisplay = true
        }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        let scale = resolvedBackingScale
        if scale != cachedTitleScale {
            titleImageNeedsRefresh = true
            needsDisplay = true
        }
    }

    override func updateLayer() {
        installSublayersIfNeeded()
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        if iconNeedsRefresh {
            iconNeedsRefresh = false
            iconLayer.contents =
                (image?.representations.first as? NSBitmapImageRep)?.cgImage
                ?? image?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        }

        if titleImageNeedsRefresh {
            titleImageNeedsRefresh = false
            let scale = resolvedBackingScale
            cachedTitleScale = scale
            let height = max(22, bounds.height)
            lastRenderedHeight = height
            titleLayer.contentsScale = scale
            titleLayer.contents = rasterizeTitle(height: height, scale: scale)
        }

        CATransaction.commit()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    // MARK: - 子层与文字位图缓存

    private var resolvedBackingScale: CGFloat {
        max(1, window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2)
    }

    private func installSublayersIfNeeded() {
        guard !sublayersInstalled, let hostLayer = layer else { return }
        sublayersInstalled = true
        iconLayer.contentsGravity = .resizeAspect
        iconLayer.contentsScale = 2
        titleLayer.contentsGravity = .resize
        hostLayer.addSublayer(iconLayer)
        hostLayer.addSublayer(titleLayer)
    }

    private func rasterizeTitle(height: CGFloat, scale: CGFloat) -> CGImage? {
        let width = ceil(cachedTitleSize.width)
        guard width > 0, height > 0 else { return nil }
        let pixelsW = Int(ceil(width * scale))
        let pixelsH = Int(ceil(height * scale))
        guard
            pixelsW > 0,
            pixelsH > 0,
            let ctx = CGContext(
                data: nil,
                width: pixelsW,
                height: pixelsH,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: Self.sRGBColorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        else { return nil }

        ctx.scaleBy(x: scale, y: scale)
        let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = nsCtx
        effectiveAppearance.performAsCurrentDrawingAppearance {
            self.title.draw(at: NSPoint(x: 0, y: (height - self.cachedTitleSize.height) / 2))
        }
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }

    private static let sRGBColorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
}
