import SwiftUI

/// One metric's scrolling sparkline: gradient fill plus a stroked crest line.
/// Values morph between ticks via `SparklineShape`, which reads as the chart
/// flowing right to left. Shared by the detail popovers and Settings previews.
struct SparklineChart: View {
    let values: [Double]
    let capacity: Int
    let peak: Double
    let color: Color
    var fillOpacity: Double = 0.32
    var lineWidth: Double = 1.5
    let tickSeconds: Double
    /// Whether new samples slide in over the tick. Efficient mode passes false
    /// and bypasses `AnimatableValues` completely to avoid per-tick reversals
    /// and array allocations.
    var animated: Bool = true
    var adaptsToWindowBackground = false

    var body: some View {
        ZStack {
            if animated {
                let newestFirst = [Double](values.reversed())
                SparklineShape(
                    vector: AnimatableValues(values: newestFirst),
                    peak: peak,
                    capacity: capacity,
                    closesToBaseline: true
                )
                .fill(fillGradient)
                SparklineShape(
                    vector: AnimatableValues(values: newestFirst),
                    peak: peak,
                    capacity: capacity,
                    closesToBaseline: false
                )
                .stroke(color.opacity(0.85), style: strokeStyle)
            } else {
                StaticSparklineShape(
                    values: values,
                    peak: peak,
                    capacity: capacity,
                    closesToBaseline: true
                )
                .fill(fillGradient)
                StaticSparklineShape(
                    values: values,
                    peak: peak,
                    capacity: capacity,
                    closesToBaseline: false
                )
                .stroke(color.opacity(0.85), style: strokeStyle)
            }
        }
        .animation(animated ? .linear(duration: min(1, max(0.3, tickSeconds * 0.85))) : nil, value: values)
        .allowsHitTesting(false)
    }

    private var fillGradient: LinearGradient {
        LinearGradient(colors: [fillTop, fillBottom], startPoint: .top, endPoint: .bottom)
    }

    private var strokeStyle: StrokeStyle {
        StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
    }

    private var fillTop: Color {
        guard adaptsToWindowBackground else { return color.opacity(fillOpacity) }
        return AppearancePalette.dynamic(light: color.opacity(0.55), dark: color.opacity(fillOpacity))
    }

    private var fillBottom: Color {
        guard adaptsToWindowBackground else { return color.opacity(0.03) }
        return AppearancePalette.dynamic(light: color.opacity(0.18), dark: color.opacity(0.03))
    }
}

/// 非动画路径：直接倒序遍历原始数组写 Path，零 `values.reversed()` 与 `[CGPoint]` 临时分配。
struct StaticSparklineShape: Shape {
    let values: [Double]
    let peak: Double
    let capacity: Int
    let closesToBaseline: Bool

    func path(in rect: CGRect) -> Path {
        SparklinePathBuilder.path(
            valuesOldestFirst: values,
            peak: peak,
            capacity: capacity,
            closesToBaseline: closesToBaseline,
            in: rect
        )
    }
}

/// Newest-first samples anchored to the right edge; interpolating each slot
/// toward the value sliding into it produces the leftward-flow animation.
struct SparklineShape: Shape {
    var vector: AnimatableValues
    var peak: Double
    let capacity: Int
    let closesToBaseline: Bool

    var animatableData: AnimatablePair<AnimatableValues, Double> {
        get { AnimatablePair(vector, peak) }
        set {
            vector = newValue.first
            peak = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        SparklinePathBuilder.path(
            valuesNewestFirst: vector.values,
            peak: peak,
            capacity: capacity,
            closesToBaseline: closesToBaseline,
            in: rect
        )
    }
}

/// 走势图路径构建：直接按索引写点，不构造临时 `[CGPoint]` 数组。
enum SparklinePathBuilder {
    static func path(
        valuesOldestFirst values: [Double],
        peak: Double,
        capacity: Int,
        closesToBaseline: Bool,
        in rect: CGRect
    ) -> Path {
        var path = Path()
        let count = values.count
        guard count > 1 else { return path }

        let step = rect.width / CGFloat(max(1, capacity - 1))
        let scale = max(peak, 0.001)
        func point(slot: Int) -> CGPoint {
            let value = values[count - 1 - slot]
            return CGPoint(
                x: rect.maxX - CGFloat(slot) * step,
                y: rect.maxY - min(1, max(0, value / scale)) * rect.height
            )
        }

        build(count: count, pointAtSlot: point, closesToBaseline: closesToBaseline, in: rect, into: &path)
        return path
    }

    static func path(
        valuesNewestFirst values: [Double],
        peak: Double,
        capacity: Int,
        closesToBaseline: Bool,
        in rect: CGRect
    ) -> Path {
        var path = Path()
        let count = values.count
        guard count > 1 else { return path }

        let step = rect.width / CGFloat(max(1, capacity - 1))
        let scale = max(peak, 0.001)
        func point(slot: Int) -> CGPoint {
            CGPoint(
                x: rect.maxX - CGFloat(slot) * step,
                y: rect.maxY - min(1, max(0, values[slot] / scale)) * rect.height
            )
        }

        build(count: count, pointAtSlot: point, closesToBaseline: closesToBaseline, in: rect, into: &path)
        return path
    }

    private static func build(
        count: Int,
        pointAtSlot: (Int) -> CGPoint,
        closesToBaseline: Bool,
        in rect: CGRect,
        into path: inout Path
    ) {
        let first = pointAtSlot(0)
        if closesToBaseline {
            path.move(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: first)
        } else {
            path.move(to: first)
        }
        var last = first
        for slot in 1..<count {
            let pt = pointAtSlot(slot)
            path.addLine(to: pt)
            last = pt
        }
        if closesToBaseline {
            path.addLine(to: CGPoint(x: last.x, y: rect.maxY))
            path.closeSubpath()
        }
    }
}

/// Variable-length vector so SwiftUI can interpolate the sample array between
/// ticks. Shorter operands are zero-padded at the tail (the oldest edge).
struct AnimatableValues: VectorArithmetic {
    var values: [Double]

    static var zero: AnimatableValues { AnimatableValues(values: []) }

    static func + (lhs: AnimatableValues, rhs: AnimatableValues) -> AnimatableValues {
        merged(lhs, rhs, +)
    }

    static func - (lhs: AnimatableValues, rhs: AnimatableValues) -> AnimatableValues {
        merged(lhs, rhs, -)
    }

    mutating func scale(by rhs: Double) {
        for index in values.indices {
            values[index] *= rhs
        }
    }

    var magnitudeSquared: Double {
        values.reduce(0) { $0 + $1 * $1 }
    }

    private static func merged(
        _ lhs: AnimatableValues,
        _ rhs: AnimatableValues,
        _ operation: (Double, Double) -> Double
    ) -> AnimatableValues {
        let count = max(lhs.values.count, rhs.values.count)
        var result = [Double](repeating: 0, count: count)
        for index in 0..<count {
            let left = index < lhs.values.count ? lhs.values[index] : 0
            let right = index < rhs.values.count ? rhs.values[index] : 0
            result[index] = operation(left, right)
        }
        return AnimatableValues(values: result)
    }
}
