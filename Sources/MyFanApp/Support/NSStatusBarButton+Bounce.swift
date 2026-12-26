import AppKit

extension NSStatusBarButton {
    /// Quick squash-and-pop scale used by every status item on click.
    /// 围绕图层当前几何中心构造 CATransform3D 关键帧，不篡改 anchorPoint / position，
    /// 避免状态项宽度变化后出现偏移。
    func bounce() {
        wantsLayer = true
        guard let layer else { return }
        let cx = layer.bounds.midX - layer.bounds.width * layer.anchorPoint.x
        let cy = layer.bounds.midY - layer.bounds.height * layer.anchorPoint.y

        func centeredScale(_ scale: CGFloat) -> NSValue {
            var transform = CATransform3DIdentity
            transform = CATransform3DTranslate(transform, cx, cy, 0)
            transform = CATransform3DScale(transform, scale, scale, 1)
            transform = CATransform3DTranslate(transform, -cx, -cy, 0)
            return NSValue(caTransform3D: transform)
        }

        let bounce = CAKeyframeAnimation(keyPath: "transform")
        bounce.values = [1.0, 0.86, 1.08, 1.0].map(centeredScale)
        bounce.keyTimes = [0, 0.35, 0.7, 1]
        bounce.duration = 0.28
        bounce.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(bounce, forKey: "bounce")
    }
}
