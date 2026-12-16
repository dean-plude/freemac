// SPDX-License-Identifier: GPL-3.0-or-later
// Gauges (freemac 1.434): a value shown between its two bounds, as a bar,
// a thin line with a marker, a ring that fills, or an open ring with a dot,
// as macOS 13's SwiftUI has them. Each built-in style is drawn from the
// views Ferry already has, so an app's own style is drawn the same way.

import Foundation

/// A value shown between its least and greatest, with its labels.
public struct Gauge<Label: View, CurrentValueLabel: View, BoundsLabel: View, MarkedValueLabels: View>: View {
    let _fraction: Double
    let _label: AnyView
    let _current: AnyView?
    let _minimum: AnyView?
    let _maximum: AnyView?
    let _marked: AnyView

    init<V: BinaryFloatingPoint>(_value value: V, bounds: ClosedRange<V>, label: Label,
                                 current: CurrentValueLabel?, minimum: BoundsLabel?, maximum: BoundsLabel?,
                                 marked: MarkedValueLabels) {
        let span = Double(bounds.upperBound - bounds.lowerBound)
        let f = span > 0 ? Double(value - bounds.lowerBound) / span : 0
        _fraction = min(1, max(0, f.isFinite ? f : 0))
        _label = AnyView(label)
        _current = current.map { AnyView($0) }
        _minimum = minimum.map { AnyView($0) }
        _maximum = maximum.map { AnyView($0) }
        _marked = AnyView(marked)
    }

    public init<V: BinaryFloatingPoint>(value: V, in bounds: ClosedRange<V> = 0...1,
                                        @ViewBuilder label: () -> Label,
                                        @ViewBuilder currentValueLabel: () -> CurrentValueLabel,
                                        @ViewBuilder minimumValueLabel: () -> BoundsLabel,
                                        @ViewBuilder maximumValueLabel: () -> BoundsLabel,
                                        @ViewBuilder markedValueLabels: () -> MarkedValueLabels) {
        self.init(_value: value, bounds: bounds, label: label(), current: currentValueLabel(),
                  minimum: minimumValueLabel(), maximum: maximumValueLabel(), marked: markedValueLabels())
    }

    var _configuration: GaugeStyleConfiguration {
        GaugeStyleConfiguration(value: _fraction,
                                label: .init(view: _label),
                                currentValueLabel: _current.map { .init(view: $0) },
                                minimumValueLabel: _minimum.map { .init(view: $0) },
                                maximumValueLabel: _maximum.map { .init(view: $0) },
                                markedValuesLabels: .init(view: _marked))
    }

    public var body: some View {
        _GaugeStyled(configuration: _configuration)
    }
}

extension Gauge where MarkedValueLabels == EmptyView {
    public init<V: BinaryFloatingPoint>(value: V, in bounds: ClosedRange<V> = 0...1,
                                        @ViewBuilder label: () -> Label,
                                        @ViewBuilder currentValueLabel: () -> CurrentValueLabel,
                                        @ViewBuilder minimumValueLabel: () -> BoundsLabel,
                                        @ViewBuilder maximumValueLabel: () -> BoundsLabel) {
        self.init(_value: value, bounds: bounds, label: label(), current: currentValueLabel(),
                  minimum: minimumValueLabel(), maximum: maximumValueLabel(), marked: EmptyView())
    }
}

extension Gauge where BoundsLabel == EmptyView, MarkedValueLabels == EmptyView {
    public init<V: BinaryFloatingPoint>(value: V, in bounds: ClosedRange<V> = 0...1,
                                        @ViewBuilder label: () -> Label,
                                        @ViewBuilder currentValueLabel: () -> CurrentValueLabel) {
        self.init(_value: value, bounds: bounds, label: label(), current: currentValueLabel(),
                  minimum: nil, maximum: nil, marked: EmptyView())
    }
}

extension Gauge where CurrentValueLabel == EmptyView, BoundsLabel == EmptyView, MarkedValueLabels == EmptyView {
    public init<V: BinaryFloatingPoint>(value: V, in bounds: ClosedRange<V> = 0...1,
                                        @ViewBuilder label: () -> Label) {
        self.init(_value: value, bounds: bounds, label: label(), current: nil,
                  minimum: nil, maximum: nil, marked: EmptyView())
    }
}

extension Gauge where BoundsLabel == EmptyView {
    public init<V: BinaryFloatingPoint>(value: V, in bounds: ClosedRange<V> = 0...1,
                                        @ViewBuilder label: () -> Label,
                                        @ViewBuilder currentValueLabel: () -> CurrentValueLabel,
                                        @ViewBuilder markedValueLabels: () -> MarkedValueLabels) {
        self.init(_value: value, bounds: bounds, label: label(), current: currentValueLabel(),
                  minimum: nil, maximum: nil, marked: markedValueLabels())
    }
}

/// What a gauge style is given: the value as a fraction of the way from
/// the least to the greatest, and the gauge's labels.
public struct GaugeStyleConfiguration {
    public struct Label: View, _PrimitiveView {
        public typealias Body = Never
        let view: AnyView
        func _resolve(_ cx: ResolveContext) -> RNode { cx.resolve(view, at: 0) }
    }
    public struct CurrentValueLabel: View, _PrimitiveView {
        public typealias Body = Never
        let view: AnyView
        func _resolve(_ cx: ResolveContext) -> RNode { cx.resolve(view, at: 0) }
    }
    public struct MinimumValueLabel: View, _PrimitiveView {
        public typealias Body = Never
        let view: AnyView
        func _resolve(_ cx: ResolveContext) -> RNode { cx.resolve(view, at: 0) }
    }
    public struct MaximumValueLabel: View, _PrimitiveView {
        public typealias Body = Never
        let view: AnyView
        func _resolve(_ cx: ResolveContext) -> RNode { cx.resolve(view, at: 0) }
    }
    public struct MarkedValueLabel: View, _PrimitiveView {
        public typealias Body = Never
        let view: AnyView
        func _resolve(_ cx: ResolveContext) -> RNode { cx.resolve(view, at: 0) }
    }
    /// How far along the value is, from 0 at the least to 1 at the greatest.
    public var value: Double
    public var label: Label
    public var currentValueLabel: CurrentValueLabel?
    public var minimumValueLabel: MinimumValueLabel?
    public var maximumValueLabel: MaximumValueLabel?
    public var markedValuesLabels: MarkedValueLabel
}

/// A way of drawing a gauge.
public protocol GaugeStyle {
    associatedtype Body: View
    @ViewBuilder func makeBody(configuration: Configuration) -> Body
    typealias Configuration = GaugeStyleConfiguration
}

struct _GaugeStyleKey: EnvironmentKey {
    static var defaultValue: ((GaugeStyleConfiguration) -> AnyView)? { nil }
}

/// A gauge drawn in the style its environment asks for.
struct _GaugeStyled: View {
    let configuration: GaugeStyleConfiguration
    @Environment(\._gaugeStyle) var style
    var body: some View {
        if let style { style(configuration) }
        else { LinearCapacityGaugeStyle().makeBody(configuration: configuration) }
    }
}

extension EnvironmentValues {
    var _gaugeStyle: ((GaugeStyleConfiguration) -> AnyView)? {
        get { self[_GaugeStyleKey.self] }
        set { self[_GaugeStyleKey.self] = newValue }
    }
}

extension View {
    public func gaugeStyle<S: GaugeStyle>(_ style: S) -> some View {
        _environment {
            $0[_GaugeStyleKey.self] = { AnyView(style.makeBody(configuration: $0)) }
        }
    }
}

/// The style a gauge has on a Mac unless it asks for another: a bar.
public struct DefaultGaugeStyle: GaugeStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        LinearCapacityGaugeStyle().makeBody(configuration: configuration)
    }
}

/// A bar that fills as far as the value, the label above it and the
/// bounds at its two ends.
public struct LinearCapacityGaugeStyle: GaugeStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            configuration.label
            HStack(spacing: 6) {
                if let m = configuration.minimumValueLabel { m.font(.caption).foregroundStyle(.secondary) }
                _GaugeBar(value: configuration.value, height: 6)
                if let m = configuration.maximumValueLabel { m.font(.caption).foregroundStyle(.secondary) }
            }
            if let c = configuration.currentValueLabel { c.font(.caption).foregroundStyle(.secondary) }
        }
    }
}

/// A thin line with a dot where the value is.
public struct AccessoryLinearGaugeStyle: GaugeStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                configuration.label.font(.caption)
                Spacer(minLength: 0)
                if let c = configuration.currentValueLabel { c.font(.caption) }
            }
            HStack(spacing: 4) {
                if let m = configuration.minimumValueLabel { m.font(.caption2).foregroundStyle(.secondary) }
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.quaternary).frame(height: 4)
                        Circle().fill(.primary).frame(width: 8, height: 8)
                            .offset(x: max(0, g.size.width - 8) * configuration.value)
                    }
                    .frame(maxHeight: .infinity)
                }
                .frame(height: 8)
                if let m = configuration.maximumValueLabel { m.font(.caption2).foregroundStyle(.secondary) }
            }
        }
    }
}

/// A thin bar that fills as far as the value.
public struct AccessoryLinearCapacityGaugeStyle: GaugeStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                configuration.label.font(.caption)
                Spacer(minLength: 0)
                if let c = configuration.currentValueLabel { c.font(.caption) }
            }
            HStack(spacing: 4) {
                if let m = configuration.minimumValueLabel { m.font(.caption2).foregroundStyle(.secondary) }
                _GaugeBar(value: configuration.value, height: 4)
                if let m = configuration.maximumValueLabel { m.font(.caption2).foregroundStyle(.secondary) }
            }
        }
    }
}

/// An open ring with a dot where the value is, the current value in it.
public struct AccessoryCircularGaugeStyle: GaugeStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        _OpenRingGauge(configuration: configuration)
    }
}

/// The open ring: three quarters of the way round, open at the bottom,
/// from the lower left (0) clockwise to the lower right (1).
struct _OpenRingGauge: View {
    let configuration: GaugeStyleConfiguration
    var dot: CGSize {
        let angle = CGFloat((135.0 + 270.0 * configuration.value) * Double.pi / 180)
        return CGSize(width: 18.5 * cos(angle), height: 18.5 * sin(angle))
    }
    var body: some View {
        ZStack {
            Circle().inset(by: 2.5).trim(from: 0, to: 0.75)
                .stroke(.quaternary, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(135))
                .frame(width: 42, height: 42)
            Circle().fill(.primary).frame(width: 7, height: 7)
                .offset(dot)
            if let c = configuration.currentValueLabel { c.font(.system(size: 13, weight: .medium)) }
            else { configuration.label.font(.caption2) }
            HStack {
                if let m = configuration.minimumValueLabel { m.font(.system(size: 8)) }
                Spacer(minLength: 0)
                if let m = configuration.maximumValueLabel { m.font(.system(size: 8)) }
            }
            .frame(width: 44)
            .offset(y: 19)
        }
        .frame(width: 52, height: 52)
    }
}

/// A ring that fills round as far as the value, the current value in it.
public struct AccessoryCircularCapacityGaugeStyle: GaugeStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        ZStack {
            Circle().strokeBorder(.quaternary, lineWidth: 5)
            Circle().inset(by: 2.5).trim(from: 0, to: configuration.value)
                .stroke(.tint, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if let c = configuration.currentValueLabel { c.font(.system(size: 13, weight: .medium)) }
            else { configuration.label.font(.caption2) }
        }
        .frame(width: 42, height: 42)
        .padding(5)
    }
}

/// A rounded bar filled as far along as the value, in the tint.
struct _GaugeBar: View {
    let value: Double
    let height: CGFloat
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule().fill(.tint).frame(width: max(height, g.size.width * value))
            }
        }
        .frame(height: height)
    }
}

extension GaugeStyle where Self == DefaultGaugeStyle {
    public static var automatic: DefaultGaugeStyle { .init() }
}
extension GaugeStyle where Self == LinearCapacityGaugeStyle {
    public static var linearCapacity: LinearCapacityGaugeStyle { .init() }
}
extension GaugeStyle where Self == AccessoryLinearGaugeStyle {
    public static var accessoryLinear: AccessoryLinearGaugeStyle { .init() }
}
extension GaugeStyle where Self == AccessoryLinearCapacityGaugeStyle {
    public static var accessoryLinearCapacity: AccessoryLinearCapacityGaugeStyle { .init() }
}
extension GaugeStyle where Self == AccessoryCircularGaugeStyle {
    public static var accessoryCircular: AccessoryCircularGaugeStyle { .init() }
}
extension GaugeStyle where Self == AccessoryCircularCapacityGaugeStyle {
    public static var accessoryCircularCapacity: AccessoryCircularCapacityGaugeStyle { .init() }
}
