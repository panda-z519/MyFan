import SwiftUI

/// MyFan 自绘图标集，替代界面里的 SF Symbols。
///
/// 每个图标画在 24×24 网格上：线条图标、圆角端点与拐角，线宽按尺寸等比
/// （16pt 时约 1.6pt），少量实心点用于强调。颜色跟随 `foregroundStyle`。
/// 菜单栏状态项不使用这里的图标（那里有单独的渲染器与性能约束）。
enum MyFanGlyph: String, CaseIterable, Identifiable {
    // 系统监控
    case cpu, memory, network, fan, temperature, chart
    // 电池
    case battery, batteryHalf, batteryLow, batteryCharging
    // 设置与导航
    case settings, general, control, display, safety, globe, info, power
    // 风扇控制
    case curve, manual, slider, gauge
    // 手动档位
    case system, quiet, balanced, performance, full
    // 性能模式
    case leaf, bolt, sparkle
    // 助手状态
    case shield, shieldCheck, shieldAlert, shieldWait, unlock
    // 状态与操作
    case check, checkCircle, radioOn, radioOff, warning
    case login, update, sync, refresh, undo, download, upload, external
    case copy, plus, minus, trash, eye, hidden, link, bug
    // 箭头
    case arrowUp, arrowDown, arrowRight, chevronLeft, chevronUp, chevronDown
    // 显示设置
    case modules, color, spacing, command
    // 引导示意
    case terminal, cursor, fingerprint

    var id: String { rawValue }
}

struct MyFanIcon: View {
    let glyph: MyFanGlyph
    var size: CGFloat

    /// 只保存值类型属性，标为 nonisolated，方便在任意上下文（如 Label 便捷初始化）里构造。
    nonisolated init(_ glyph: MyFanGlyph, size: CGFloat = 16) {
        self.glyph = glyph
        self.size = size
    }

    /// 16pt 时 1.6pt；极小尺寸保底，避免发虚。
    static func lineWidth(for size: CGFloat) -> CGFloat {
        max(1.1, size * 0.1)
    }

    var body: some View {
        let drawing = glyph.drawing
        ZStack {
            GlyphShape(path: drawing.stroke)
                .stroke(style: StrokeStyle(lineWidth: Self.lineWidth(for: size), lineCap: .round, lineJoin: .round))
            GlyphShape(path: drawing.fill)
                .fill()
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

extension Label where Title == Text, Icon == MyFanIcon {
    /// 用自绘图标替代 `Label(_:systemImage:)`。
    init(_ title: String, glyph: MyFanGlyph, size: CGFloat = 13) {
        self.init {
            Text(title)
        } icon: {
            MyFanIcon(glyph, size: size)
        }
    }
}

/// 把 24×24 网格里的路径缩放到实际尺寸；线宽在缩放之后描边，保持像素级一致。
private struct GlyphShape: Shape {
    let path: Path

    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 24
        let transform = CGAffineTransform(translationX: rect.minX, y: rect.minY).scaledBy(x: scale, y: scale)
        return path.applying(transform)
    }
}

struct GlyphDrawing {
    var stroke = Path()
    var fill = Path()
}

// MARK: - 绘制工具

private func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
    CGPoint(x: x, y: y)
}

private let center = pt(12, 12)

/// 罗盘角：0° 指向正上方，顺时针增大。
private func polar(_ c: CGPoint, _ r: CGFloat, _ degrees: CGFloat) -> CGPoint {
    let radians = degrees * .pi / 180
    return pt(c.x + r * sin(radians), c.y - r * cos(radians))
}

extension Path {
    fileprivate mutating func poly(_ points: [CGPoint], closed: Bool = false) {
        guard let first = points.first else { return }
        move(to: first)
        for point in points.dropFirst() {
            addLine(to: point)
        }
        if closed { closeSubpath() }
    }

    fileprivate mutating func line(_ a: CGPoint, _ b: CGPoint) {
        move(to: a)
        addLine(to: b)
    }

    fileprivate mutating func circle(_ c: CGPoint, _ r: CGFloat) {
        addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
    }

    fileprivate mutating func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) {
        addRoundedRect(in: CGRect(x: x, y: y, width: w, height: h), cornerSize: CGSize(width: r, height: r), style: .continuous)
    }

    /// 罗盘角圆弧：`to` 大于 `from` 顺时针，否则逆时针。
    /// `connect` 为真时接着当前点画，否则另起一段。
    fileprivate mutating func arc(_ c: CGPoint, _ r: CGFloat, from: CGFloat, to: CGFloat, connect: Bool = false) {
        let steps = max(4, Int(abs(to - from) / 3))
        for index in 0...steps {
            let point = polar(c, r, from + (to - from) * CGFloat(index) / CGFloat(steps))
            if index == 0, !connect {
                move(to: point)
            } else {
                addLine(to: point)
            }
        }
    }

    /// 在 `tip` 处画一个指向 `direction` 的箭头折线。
    fileprivate mutating func arrowHead(at tip: CGPoint, direction: CGVector, size: CGFloat = 4) {
        let length = max(0.001, (direction.dx * direction.dx + direction.dy * direction.dy).squareRoot())
        let t = CGVector(dx: direction.dx / length, dy: direction.dy / length)
        let n = CGVector(dx: -t.dy, dy: t.dx)
        poly([
            pt(tip.x - t.dx * size + n.dx * size, tip.y - t.dy * size + n.dy * size),
            tip,
            pt(tip.x - t.dx * size - n.dx * size, tip.y - t.dy * size - n.dy * size),
        ])
    }

    /// 圆弧末端的箭头：沿弧的走向指出去。
    fileprivate mutating func arcArrow(_ c: CGPoint, _ r: CGFloat, from: CGFloat, to: CGFloat, head: CGFloat = 3.6) {
        arc(c, r, from: from, to: to)
        let radians = to * .pi / 180
        let sign: CGFloat = to >= from ? 1 : -1
        arrowHead(at: polar(c, r, to), direction: CGVector(dx: cos(radians) * sign, dy: sin(radians) * sign), size: head)
    }

    fileprivate func rotated(_ degrees: CGFloat, around c: CGPoint = center) -> Path {
        let transform = CGAffineTransform(translationX: c.x, y: c.y)
            .rotated(by: degrees * .pi / 180)
            .translatedBy(x: -c.x, y: -c.y)
        return applying(transform)
    }
}

/// 盾牌外形，助手状态系列共用。
private var shieldOutline: Path {
    var path = Path()
    path.move(to: pt(12, 2.8))
    path.addLine(to: pt(19.5, 5.6))
    path.addLine(to: pt(19.5, 11))
    path.addCurve(to: pt(12, 21.2), control1: pt(19.5, 16.2), control2: pt(16, 19.6))
    path.addCurve(to: pt(4.5, 11), control1: pt(8, 19.6), control2: pt(4.5, 16.2))
    path.addLine(to: pt(4.5, 5.6))
    path.closeSubpath()
    return path
}

/// 仪表盘：底部开口的圆弧 + 指针 + 实心轴心。
private func gaugeDrawing(needle degrees: CGFloat) -> GlyphDrawing {
    var d = GlyphDrawing()
    let hub = pt(12, 14)
    d.stroke.arc(hub, 8.6, from: -118, to: 118)
    d.stroke.line(hub, polar(hub, 6.2, degrees))
    d.fill.circle(hub, 2)
    return d
}

private func eyeOutline() -> Path {
    var path = Path()
    path.move(to: pt(2.5, 12))
    path.addQuadCurve(to: pt(21.5, 12), control: pt(12, 2.5))
    path.addQuadCurve(to: pt(2.5, 12), control: pt(12, 21.5))
    path.closeSubpath()
    path.circle(center, 3)
    return path
}

// MARK: - 图标

extension MyFanGlyph {
    /// 60 个自绘矢量图标全部只构建一次路径，避免每次重绘反复跑三角函数与曲线采样。
    private static let cachedDrawings: [MyFanGlyph: GlyphDrawing] = Dictionary(
        uniqueKeysWithValues: allCases.map { ($0, $0.buildDrawing()) }
    )

    var drawing: GlyphDrawing {
        Self.cachedDrawings[self] ?? buildDrawing()
    }

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    private func buildDrawing() -> GlyphDrawing {
        var d = GlyphDrawing()
        switch self {
        case .cpu:
            d.stroke.box(5.5, 5.5, 13, 13, 3)
            for v: CGFloat in [9.5, 14.5] {
                d.stroke.line(pt(v, 5.5), pt(v, 2.5))
                d.stroke.line(pt(v, 18.5), pt(v, 21.5))
                d.stroke.line(pt(5.5, v), pt(2.5, v))
                d.stroke.line(pt(18.5, v), pt(21.5, v))
            }
            d.fill.box(9.6, 9.6, 4.8, 4.8, 1.2)

        case .memory:
            d.stroke.box(2.5, 5.5, 19, 10.5, 2.5)
            d.fill.box(6.2, 8.8, 4.4, 4, 1)
            d.fill.box(13.4, 8.8, 4.4, 4, 1)
            for x: CGFloat in [7, 12, 17] {
                d.stroke.line(pt(x, 16), pt(x, 19.5))
            }

        case .network:
            let hub = pt(12, 13.2)
            let nodes = [pt(12, 4.4), pt(4.4, 18.6), pt(19.6, 18.6)]
            for node in nodes {
                d.stroke.circle(node, 2.3)
                let dx = node.x - hub.x
                let dy = node.y - hub.y
                let length = (dx * dx + dy * dy).squareRoot()
                d.stroke.line(
                    pt(hub.x + dx / length * 3.9, hub.y + dy / length * 3.9),
                    pt(node.x - dx / length * 3.6, node.y - dy / length * 3.6)
                )
            }
            d.fill.circle(hub, 2.6)

        case .battery, .batteryHalf, .batteryLow:
            let level: CGFloat = self == .battery ? 1 : (self == .batteryHalf ? 0.55 : 0.2)
            d.stroke.box(2.5, 7, 16.5, 10, 2.6)
            d.stroke.line(pt(21.5, 10.5), pt(21.5, 13.5))
            d.fill.box(5.4, 9.9, 10.7 * level, 4.2, 1)

        case .batteryCharging:
            d.stroke.box(2.5, 7, 16.5, 10, 2.6)
            d.stroke.line(pt(21.5, 10.5), pt(21.5, 13.5))
            d.fill.poly([pt(12, 8.6), pt(7.6, 12.6), pt(10.6, 12.6), pt(9.8, 15.4), pt(14.2, 11.4), pt(11.2, 11.4)], closed: true)

        case .fan:
            // 四片后掠叶片 + 带轴孔的轮毂，与菜单栏图标（FanIconRenderer）同一造型：
            // 前缘较直、叶尖宽圆、后缘内凹。用实心填充而不是描边，小尺寸下才不会糊成“⌘”。
            var blade = Path()
            blade.move(to: polar(center, 2.4, -32))
            blade.addCurve(
                to: polar(center, 10.4, -7), control1: polar(center, 5.5, -29), control2: polar(center, 9, -17))
            blade.addCurve(
                to: polar(center, 8.6, 38), control1: polar(center, 11.2, 11), control2: polar(center, 10.8, 32))
            blade.addCurve(
                to: polar(center, 2.4, 26), control1: polar(center, 6.2, 32), control2: polar(center, 3.6, 24))
            blade.closeSubpath()
            for angle: CGFloat in [45, 135, 225, 315] {
                d.fill.addPath(blade.rotated(angle))
            }
            // 轮毂顺时针、轴孔逆时针，非零环绕规则下轴孔镂空。
            d.fill.addArc(center: center, radius: 3.6, startAngle: .zero, endAngle: .degrees(360), clockwise: false)
            d.fill.addArc(center: center, radius: 1.3, startAngle: .zero, endAngle: .degrees(-360), clockwise: true)

        case .temperature:
            let cx: CGFloat = 10
            d.stroke.move(to: pt(cx - 2.5, 13.6))
            d.stroke.addLine(to: pt(cx - 2.5, 5.5))
            d.stroke.arc(pt(cx, 5.5), 2.5, from: -90, to: 90, connect: true)
            d.stroke.addLine(to: pt(cx + 2.5, 13.6))
            d.stroke.arc(pt(cx, 17), 4.2, from: 36.5, to: 323.5, connect: true)
            d.stroke.closeSubpath()
            d.stroke.line(pt(cx, 15), pt(cx, 9))
            d.fill.circle(pt(cx, 17), 1.9)
            d.stroke.line(pt(16.5, 5.5), pt(19.5, 5.5))
            d.stroke.line(pt(16.5, 9.5), pt(19.5, 9.5))

        case .chart:
            d.stroke.poly([pt(3, 18.5), pt(8.5, 11.5), pt(12.5, 15), pt(19.5, 6.5)])
            d.stroke.line(pt(3, 21.5), pt(21, 21.5))
            d.fill.circle(pt(19.5, 6.5), 2)

        case .settings:
            var points: [CGPoint] = []
            for tooth in 0..<6 {
                let a = CGFloat(tooth) * 60
                points += [
                    polar(center, 6.6, a - 24), polar(center, 9.3, a - 12),
                    polar(center, 9.3, a + 12), polar(center, 6.6, a + 24),
                ]
            }
            d.stroke.poly(points, closed: true)
            d.stroke.circle(center, 2.7)

        case .general:
            d.stroke.box(2.5, 4, 19, 7, 3.5)
            d.fill.circle(pt(17.9, 7.5), 1.8)
            d.stroke.box(2.5, 13, 19, 7, 3.5)
            d.fill.circle(pt(6.1, 16.5), 1.8)

        case .control:
            let knob = pt(12, 13)
            d.stroke.circle(knob, 6.6)
            d.stroke.line(knob, polar(knob, 3.8, 40))
            for angle: CGFloat in [-120, -60, 0, 60, 120] {
                d.fill.circle(polar(knob, 9.6, angle), 1.2)
            }

        case .display:
            d.stroke.box(2.5, 3.5, 19, 14, 2.6)
            d.stroke.line(pt(3.5, 7.8), pt(20.5, 7.8))
            d.stroke.line(pt(8.5, 21), pt(15.5, 21))
            d.fill.circle(pt(17.4, 12.6), 1.5)

        case .safety:
            d.stroke.addPath(shieldOutline)
            d.fill.circle(pt(12, 10.2), 2)
            d.stroke.line(pt(12, 11.5), pt(12, 15))

        case .globe:
            d.stroke.circle(center, 9.2)
            d.stroke.addEllipse(in: CGRect(x: 8, y: 2.8, width: 8, height: 18.4))
            d.stroke.line(pt(3, 12), pt(21, 12))

        case .info:
            d.stroke.circle(center, 9.2)
            d.stroke.line(pt(12, 11), pt(12, 16.5))
            d.fill.circle(pt(12, 7.6), 1.4)

        case .power:
            d.stroke.arc(pt(12, 13), 7.8, from: 40, to: 320)
            d.stroke.line(pt(12, 3), pt(12, 11))

        case .curve:
            d.stroke.poly([pt(3.5, 3.5), pt(3.5, 20.5), pt(20.5, 20.5)])
            d.stroke.move(to: pt(7.5, 16.5))
            d.stroke.addCurve(to: pt(19.5, 5.5), control1: pt(12.5, 16.5), control2: pt(14.5, 5.5))
            d.fill.circle(pt(7.5, 16.5), 2.4)
            d.fill.circle(pt(13.6, 11), 2.4)
            d.fill.circle(pt(19.5, 5.5), 2.4)

        case .manual:
            let knobs: [(CGFloat, CGFloat)] = [(5.5, 15), (12, 8), (18.5, 12.5)]
            for (x, y) in knobs {
                d.stroke.line(pt(x, 3.5), pt(x, 20.5))
                d.fill.circle(pt(x, y), 2.7)
            }

        case .slider:
            d.stroke.line(pt(3, 12), pt(10.6, 12))
            d.stroke.line(pt(17.4, 12), pt(21, 12))
            d.stroke.circle(pt(14, 12), 3.4)

        case .gauge:
            // 速度表：底部开口的表盘 + 刻度点 + 偏右的指针，表示“性能”。
            let hub = pt(12, 14.5)
            d.stroke.arc(hub, 9.3, from: -122, to: 122)
            for angle: CGFloat in [-78, -26, 26, 78] {
                d.fill.circle(polar(hub, 6.1, angle), 1.1)
            }
            d.stroke.line(hub, polar(hub, 6.4, 52))
            d.fill.circle(hub, 2.3)

        case .performance:
            d = gaugeDrawing(needle: 52)

        case .balanced:
            d = gaugeDrawing(needle: 0)

        case .system:
            d.stroke.box(4.5, 4.5, 15, 11, 2.2)
            d.stroke.line(pt(2.5, 19.5), pt(21.5, 19.5))
            d.stroke.line(pt(10.5, 12), pt(13.5, 12))

        case .quiet:
            d.stroke.arc(center, 8.5, from: 94.3, to: 355.7)
            d.stroke.arc(pt(16.5, 7.5), 6.5, from: 307.7, to: 142.3, connect: true)
            d.stroke.closeSubpath()
            d.fill.circle(pt(19.4, 17.8), 1.2)

        case .full:
            d.stroke.poly(
                [pt(13.5, 2.5), pt(5.5, 13.5), pt(11.5, 13.5), pt(10.5, 21.5), pt(18.5, 10.5), pt(12.5, 10.5)],
                closed: true
            )

        case .leaf:
            // 饱满的叶片 + 弯曲叶脉 + 短叶柄，表示“节能”。
            d.stroke.move(to: pt(6, 18))
            d.stroke.addCurve(to: pt(19.5, 4.5), control1: pt(3.6, 10.2), control2: pt(10.4, 4.2))
            d.stroke.addCurve(to: pt(6, 18), control1: pt(19.8, 13.6), control2: pt(13.8, 20.4))
            d.stroke.move(to: pt(6, 18))
            d.stroke.addQuadCurve(to: pt(15.2, 8.8), control: pt(9.6, 12.2))
            d.stroke.line(pt(6, 18), pt(3.5, 20.5))

        case .bolt:
            // 闪电，表示“完整”性能。
            d.stroke.poly(
                [pt(13.8, 2.5), pt(5.2, 13.4), pt(11.2, 13.4), pt(10.2, 21.5), pt(18.8, 10.5), pt(12.8, 10.5)],
                closed: true
            )

        case .sparkle:
            d.stroke.move(to: pt(10.5, 3))
            d.stroke.addQuadCurve(to: pt(18.5, 11.5), control: pt(11.8, 10.2))
            d.stroke.addQuadCurve(to: pt(10.5, 20), control: pt(11.8, 12.8))
            d.stroke.addQuadCurve(to: pt(2.5, 11.5), control: pt(9.2, 12.8))
            d.stroke.addQuadCurve(to: pt(10.5, 3), control: pt(9.2, 10.2))
            d.stroke.closeSubpath()
            d.fill.circle(pt(19, 4.5), 1.6)
            d.fill.circle(pt(19.5, 19.5), 1.1)

        case .shield:
            d.stroke.addPath(shieldOutline)

        case .shieldCheck:
            d.stroke.addPath(shieldOutline)
            d.stroke.poly([pt(8.6, 12), pt(11, 14.4), pt(15.6, 9.4)])

        case .shieldAlert:
            d.stroke.addPath(shieldOutline)
            d.stroke.line(pt(12, 7.5), pt(12, 12))
            d.fill.circle(pt(12, 15.4), 1.35)

        case .shieldWait:
            d.stroke.addPath(shieldOutline)
            for x: CGFloat in [8.6, 12, 15.4] {
                d.fill.circle(pt(x, 11.6), 1.3)
            }

        case .unlock:
            d.stroke.box(4.5, 11, 15, 10, 2.6)
            d.stroke.move(to: pt(8.5, 11))
            d.stroke.addLine(to: pt(8.5, 7.5))
            d.stroke.arc(pt(12, 7.5), 3.5, from: -90, to: 80, connect: true)
            d.fill.circle(pt(12, 16), 1.6)

        case .check:
            d.stroke.poly([pt(4.5, 12.5), pt(9.5, 17.5), pt(19.5, 6.5)])

        case .checkCircle:
            d.stroke.circle(center, 9.2)
            d.stroke.poly([pt(8, 12.3), pt(10.9, 15.2), pt(16.2, 9.2)])

        case .radioOn:
            d.stroke.circle(center, 9.2)
            d.fill.circle(center, 4.6)

        case .radioOff:
            d.stroke.circle(center, 9.2)

        case .warning:
            d.stroke.poly([pt(12, 3.5), pt(21.5, 20), pt(2.5, 20)], closed: true)
            d.stroke.line(pt(12, 9.5), pt(12, 13.8))
            d.fill.circle(pt(12, 17), 1.35)

        case .login:
            d.stroke.poly([pt(13, 3.5), pt(19.5, 3.5), pt(19.5, 20.5), pt(13, 20.5)])
            d.stroke.line(pt(3.5, 12), pt(14, 12))
            d.stroke.poly([pt(10, 8), pt(14, 12), pt(10, 16)])

        case .update:
            d.stroke.circle(center, 9.2)
            d.stroke.line(pt(12, 7), pt(12, 16))
            d.stroke.poly([pt(8.2, 12.6), pt(12, 16.4), pt(15.8, 12.6)])

        case .sync:
            d.stroke.arcArrow(center, 8, from: 250, to: 385)
            d.stroke.arcArrow(center, 8, from: 70, to: 205)

        case .refresh:
            d.stroke.arcArrow(pt(12, 12.5), 8, from: 100, to: 380)

        case .undo:
            d.stroke.move(to: pt(4.5, 9))
            d.stroke.addLine(to: pt(14.5, 9))
            d.stroke.addCurve(to: pt(14.5, 20), control1: pt(21.8, 9), control2: pt(21.8, 20))
            d.stroke.addLine(to: pt(9, 20))
            d.stroke.poly([pt(8.5, 5), pt(4.5, 9), pt(8.5, 13)])

        case .download:
            d.stroke.line(pt(12, 3.5), pt(12, 14.5))
            d.stroke.poly([pt(7.5, 10), pt(12, 14.5), pt(16.5, 10)])
            d.stroke.poly([pt(3.5, 15.5), pt(3.5, 20.5), pt(20.5, 20.5), pt(20.5, 15.5)])

        case .upload:
            d.stroke.line(pt(12, 14.5), pt(12, 3.5))
            d.stroke.poly([pt(7.5, 8), pt(12, 3.5), pt(16.5, 8)])
            d.stroke.poly([pt(3.5, 15.5), pt(3.5, 20.5), pt(20.5, 20.5), pt(20.5, 15.5)])

        case .external:
            d.stroke.move(to: pt(11, 4.5))
            d.stroke.addLine(to: pt(7, 4.5))
            d.stroke.addQuadCurve(to: pt(4.5, 7), control: pt(4.5, 4.5))
            d.stroke.addLine(to: pt(4.5, 17))
            d.stroke.addQuadCurve(to: pt(7, 19.5), control: pt(4.5, 19.5))
            d.stroke.addLine(to: pt(17, 19.5))
            d.stroke.addQuadCurve(to: pt(19.5, 17), control: pt(19.5, 19.5))
            d.stroke.addLine(to: pt(19.5, 13))
            d.stroke.line(pt(11, 13), pt(19.5, 4.5))
            d.stroke.poly([pt(13.5, 4.5), pt(19.5, 4.5), pt(19.5, 10.5)])

        case .copy:
            d.stroke.move(to: pt(3.5, 13.5))
            d.stroke.addLine(to: pt(3.5, 6.2))
            d.stroke.addQuadCurve(to: pt(6.2, 3.5), control: pt(3.5, 3.5))
            d.stroke.addLine(to: pt(13.5, 3.5))
            d.stroke.box(8.5, 8.5, 12, 12, 2.6)

        case .plus:
            d.stroke.line(pt(12, 5), pt(12, 19))
            d.stroke.line(pt(5, 12), pt(19, 12))

        case .minus:
            d.stroke.line(pt(5, 12), pt(19, 12))

        case .trash:
            d.stroke.line(pt(4, 6.5), pt(20, 6.5))
            d.stroke.poly([pt(9.5, 6.5), pt(9.5, 3.8), pt(14.5, 3.8), pt(14.5, 6.5)])
            d.stroke.poly([pt(6.2, 6.5), pt(7.2, 20.2), pt(16.8, 20.2), pt(17.8, 6.5)])
            d.stroke.line(pt(10.3, 10.5), pt(10.3, 16))
            d.stroke.line(pt(13.7, 10.5), pt(13.7, 16))

        case .eye:
            d.stroke.addPath(eyeOutline())

        case .hidden:
            d.stroke.addPath(eyeOutline())
            d.stroke.line(pt(4.5, 3.5), pt(19.5, 20.5))

        case .link:
            var links = Path()
            links.box(2.5, 8.8, 11, 6.4, 3.2)
            links.box(10.5, 8.8, 11, 6.4, 3.2)
            d.stroke.addPath(links.rotated(-45))

        case .bug:
            d.stroke.addEllipse(in: CGRect(x: 7, y: 7.5, width: 10, height: 13))
            d.stroke.arc(pt(12, 7.5), 2.6, from: -90, to: 90)
            d.stroke.line(pt(12, 10.5), pt(12, 20))
            d.stroke.line(pt(7, 12), pt(3.5, 10.5))
            d.stroke.line(pt(7, 16.5), pt(3.5, 18))
            d.stroke.line(pt(17, 12), pt(20.5, 10.5))
            d.stroke.line(pt(17, 16.5), pt(20.5, 18))

        case .arrowUp:
            d.stroke.line(pt(12, 20), pt(12, 4.5))
            d.stroke.poly([pt(6.5, 10), pt(12, 4.5), pt(17.5, 10)])

        case .arrowDown:
            d.stroke.line(pt(12, 4), pt(12, 19.5))
            d.stroke.poly([pt(6.5, 14), pt(12, 19.5), pt(17.5, 14)])

        case .arrowRight:
            d.stroke.line(pt(4, 12), pt(19.5, 12))
            d.stroke.poly([pt(14, 6.5), pt(19.5, 12), pt(14, 17.5)])

        case .chevronLeft:
            d.stroke.poly([pt(15, 5), pt(8, 12), pt(15, 19)])

        case .chevronUp:
            d.stroke.poly([pt(5, 15.5), pt(12, 8.5), pt(19, 15.5)])

        case .chevronDown:
            d.stroke.poly([pt(5, 8.5), pt(12, 15.5), pt(19, 8.5)])

        case .modules:
            d.stroke.box(3, 3, 8, 8, 2.2)
            d.stroke.box(13, 3, 8, 8, 2.2)
            d.stroke.box(3, 13, 8, 8, 2.2)
            d.fill.box(12, 12, 10, 10, 2.8)

        case .color:
            d.stroke.move(to: pt(12, 2.8))
            d.stroke.addCurve(to: pt(18.5, 14.2), control1: pt(14.6, 6.6), control2: pt(18.5, 10))
            d.stroke.arc(pt(12, 14.2), 6.5, from: 90, to: 270, connect: true)
            d.stroke.addCurve(to: pt(12, 2.8), control1: pt(5.5, 10), control2: pt(9.4, 6.6))
            d.stroke.closeSubpath()
            d.stroke.arc(pt(12, 14.2), 3.3, from: 200, to: 255)

        case .spacing:
            d.stroke.line(pt(3.5, 4), pt(3.5, 20))
            d.stroke.line(pt(20.5, 4), pt(20.5, 20))
            d.stroke.line(pt(8, 12), pt(16, 12))
            d.stroke.poly([pt(10.8, 9), pt(7.8, 12), pt(10.8, 15)])
            d.stroke.poly([pt(13.2, 9), pt(16.2, 12), pt(13.2, 15)])

        case .command:
            d.stroke.line(pt(9, 6), pt(9, 18))
            d.stroke.line(pt(15, 6), pt(15, 18))
            d.stroke.line(pt(6, 9), pt(18, 9))
            d.stroke.line(pt(6, 15), pt(18, 15))
            d.stroke.arc(pt(6, 6), 3, from: 90, to: -180)
            d.stroke.arc(pt(18, 6), 3, from: 270, to: 540)
            d.stroke.arc(pt(6, 18), 3, from: 90, to: 360)
            d.stroke.arc(pt(18, 18), 3, from: 270, to: 0)

        case .terminal:
            d.stroke.box(2.5, 4, 19, 16, 3)
            d.stroke.poly([pt(7, 9), pt(10, 12), pt(7, 15)])
            d.stroke.line(pt(12.5, 15), pt(16.5, 15))

        case .cursor:
            // 实心指针：示意图里模仿系统鼠标，描边让尖角变圆。
            let arrow = [pt(6, 3.5), pt(6, 19), pt(10, 15.3), pt(12.6, 21), pt(15.2, 19.8), pt(12.6, 14.2), pt(18, 14)]
            d.stroke.poly(arrow, closed: true)
            d.fill.poly(arrow, closed: true)

        case .fingerprint:
            // 三层同心“∩”，长短错落，像指纹的纹路。
            let c = pt(12, 11.5)
            d.stroke.move(to: pt(3.4, 16.5))
            d.stroke.addLine(to: pt(3.4, 11.5))
            d.stroke.arc(c, 8.6, from: -90, to: 90, connect: true)
            d.stroke.addLine(to: pt(20.6, 13.5))
            d.stroke.move(to: pt(6.4, 20.5))
            d.stroke.addLine(to: pt(6.4, 11.5))
            d.stroke.arc(c, 5.6, from: -90, to: 90, connect: true)
            d.stroke.addLine(to: pt(17.6, 17.5))
            d.stroke.move(to: pt(9.4, 15.5))
            d.stroke.addLine(to: pt(9.4, 11.5))
            d.stroke.arc(c, 2.6, from: -90, to: 90, connect: true)
            d.stroke.addLine(to: pt(14.6, 21))
        }
        return d
    }
}
