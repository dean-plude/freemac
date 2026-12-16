// SPDX-License-Identifier: GPL-3.0-or-later
//
// More of SwiftUI as macOS 14 and 15 declare it (freemac 1.286), for what
// Ice, the menu bar organizer, reaches for. Written for Ferry from the
// names and shapes Apple's SwiftUI documentation gives.
//   GraphicsContext and Image(size:renderer:)   an image an app draws
//       itself, with paths filled and images drawn in it
//   ImageResource and ColorResource             an asset catalog's images
//       and colours by the names Xcode gives them
//   ShadowStyle and the shadow and blend mode shape styles, LinkShapeStyle
//   EquatableView, dismissWindow, sidebarRowSize, isScrollEnabled,
//   commandsRemoved, Section.collapsible, alert(isPresented:error:actions:)
//   and the newer scroll modifiers
// What Ferry draws one way only is taken and changes nothing.
import AppKit
import DeveloperToolsSupport

// ---- an image an app draws itself

/// Where an app draws its own image: paths filled and images drawn, in a
/// top-left origin, as a Mac's SwiftUI gives it to Image(size:renderer:).
/// As on a Mac it holds only a reference to what it draws into.
@frozen public struct GraphicsContext {
    @usableFromInline final class _Storage {
        let foreground: NSColor
        init(foreground: NSColor) { self.foreground = foreground }
    }
    @usableFromInline var _storage: _Storage

    init(foreground: NSColor) { _storage = _Storage(foreground: foreground) }

    /// What a path is filled with.
    public struct Shading {
        enum Kind { case foreground, color(NSColor) }
        let kind: Kind
        /// The colour text and shapes are drawn in where the image is shown.
        public static var foreground: Shading { Shading(kind: .foreground) }
        public static func color(_ color: Color) -> Shading { Shading(kind: .color(color.nsColor)) }
        public static func style<S: ShapeStyle>(_ style: S) -> Shading {
            if let c = SwiftUI._color(of: style, EnvironmentValues()) { return Shading(kind: .color(c.nsColor)) }
            return .foreground
        }
    }

    func _color(_ s: Shading) -> NSColor {
        switch s.kind {
        case .foreground: return _storage.foreground
        case .color(let c): return c
        }
    }

    /// The part of the image that can be drawn in now.
    public var clipBoundingRect: CGRect {
        guard let cg = NSGraphicsContext.current?.cgContext else { return .zero }
        return CGContextGetClipBoundingBox(cg)
    }

    public func fill(_ path: Path, with shading: Shading, style: FillStyle = FillStyle()) {
        let b = path.bezier
        b.windingRule = style.isEOFilled ? .evenOdd : .nonZero
        _color(shading).setFill()
        b.fill()
    }

    public func stroke(_ path: Path, with shading: Shading, lineWidth: CGFloat = 1) {
        let b = path.bezier
        b.lineWidth = lineWidth
        _color(shading).setStroke()
        b.stroke()
    }

    public func stroke(_ path: Path, with shading: Shading, style: StrokeStyle) {
        stroke(path, with: shading, lineWidth: style.lineWidth)
    }

    /// Draws an image into a rectangle; an image that is a template, as a
    /// symbol is, in the foreground colour.
    public func draw(_ image: Image, in rect: CGRect, style: FillStyle = FillStyle()) {
        guard let picture = image._picture else { return }
        if image.provider.template || picture.isTemplate || image.provider.picture == nil {
            let colour = _storage.foreground
            let tinted = NSImage(size: rect.size, flipped: false) { r in
                picture.draw(in: r)
                colour.set()
                r.fill(using: .sourceAtop)
                return true
            }
            tinted.draw(in: rect)
        } else {
            picture.draw(in: rect)
        }
    }

    public func draw(_ image: Image, at point: CGPoint, anchor: UnitPoint = .center) {
        guard let picture = image._picture else { return }
        let s = picture.size
        draw(image, in: CGRect(x: point.x - s.width * anchor.x, y: point.y - s.height * anchor.y, width: s.width, height: s.height))
    }
}

extension Image {
    /// What the image draws: its picture, or its symbol's.
    var _picture: NSImage? {
        if let p = provider.picture { return p }
        if !provider.name.isEmpty { return NSImage(systemSymbolName: provider.name, accessibilityDescription: nil) }
        return nil
    }

    /// An image the app draws itself, when it is shown, into a context of
    /// this size (freemac 1.286, Ice's menu bar layouts).
    public init(size: CGSize, label: Text? = nil, opaque: Bool = false, colorMode: ColorRenderingMode = .nonLinear,
                renderer: @escaping (inout GraphicsContext) -> Void) {
        let picture = NSImage(size: size, flipped: true) { _ in
            var context = GraphicsContext(foreground: NSColor.labelColor)
            renderer(&context)
            return true
        }
        self.init(nsImage: picture)
    }

    /// An image of the app's asset catalog, by the name Xcode gives it.
    public init(_ resource: ImageResource) {
        self.init(resource.name, bundle: resource.bundle)
    }
}

extension Color {
    /// A colour of the app's asset catalog, by the name Xcode gives it.
    public init(_ resource: ColorResource) {
        self.init(nsColor: NSColor(named: resource.name, bundle: resource.bundle) ?? NSColor.labelColor)
    }
}

// ---- shadows and blend modes as shape styles

/// A shadow drawn with a style: outside the shape, or inside it.
public struct ShadowStyle: Equatable, Sendable {
    enum Kind: Equatable, Sendable { case drop, inner }
    let kind: Kind
    let color: Color
    let radius: CGFloat
    let x: CGFloat
    let y: CGFloat
    public static func drop(color: Color = Color(white: 0, opacity: 0.33), radius: CGFloat, x: CGFloat = 0, y: CGFloat = 0) -> ShadowStyle {
        ShadowStyle(kind: .drop, color: color, radius: radius, x: x, y: y)
    }
    public static func inner(color: Color = Color(white: 0, opacity: 0.55), radius: CGFloat, x: CGFloat = 0, y: CGFloat = 0) -> ShadowStyle {
        ShadowStyle(kind: .inner, color: color, radius: radius, x: x, y: y)
    }
}

/// A style with a shadow; Ferry draws the style.
@frozen public struct _ShadowShapeStyle<Style: ShapeStyle>: ShapeStyle {
    public var style: Style
    public var shadowStyle: ShadowStyle
    @inlinable public init(style: Style, shadowStyle: ShadowStyle) { self.style = style; self.shadowStyle = shadowStyle }
}

extension _ShadowShapeStyle: _ColorStyle {
    func _color(_ env: EnvironmentValues) -> Color? { SwiftUI._color(of: style, env) }
}

/// A style drawn with a blend mode; Ferry draws the style.
@frozen public struct _BlendModeShapeStyle<Style: ShapeStyle>: ShapeStyle {
    public var style: Style
    public var blendMode: BlendMode
    @inlinable public init(style: Style, blendMode: BlendMode) { self.style = style; self.blendMode = blendMode }
}

extension _BlendModeShapeStyle: _ColorStyle {
    func _color(_ env: EnvironmentValues) -> Color? { SwiftUI._color(of: style, env) }
}

extension ShapeStyle {
    @inlinable public func shadow(_ style: ShadowStyle) -> some ShapeStyle { _ShadowShapeStyle(style: self, shadowStyle: style) }
    @inlinable public func blendMode(_ mode: BlendMode) -> some ShapeStyle { _BlendModeShapeStyle(style: self, blendMode: mode) }
}

extension ShapeStyle where Self == ForegroundStyle {
    @inlinable public static func shadow(_ style: ShadowStyle) -> some ShapeStyle { _ShadowShapeStyle(style: ForegroundStyle(), shadowStyle: style) }
}

/// The colour of a link.
public struct LinkShapeStyle: ShapeStyle {
    public init() {}
}

extension LinkShapeStyle: _ColorStyle {
    func _color(_ env: EnvironmentValues) -> Color? { Color(nsColor: NSColor.linkColor) }
}

extension ShapeStyle where Self == LinkShapeStyle {
    public static var link: LinkShapeStyle { .init() }
}

// ---- a view drawn again only when it changes

/// A view that is drawn again only when it is no longer equal to what it
/// was; Ferry works views out when their state changes, so it is the view.
@frozen public struct EquatableView<Content: View & Equatable>: View, _PrimitiveView {
    public typealias Body = Never
    public var content: Content
    @inlinable public init(content: Content) { self.content = content }
    func _resolve(_ cx: ResolveContext) -> RNode { cx.resolve(content, at: 0) }
}

extension View where Self: Equatable {
    @inlinable public func equatable() -> EquatableView<Self> { EquatableView(content: self) }
}

// ---- windows

/// Closes one of the app's windows, by the id its scene was given.
public struct DismissWindowAction {
    let close: (String?) -> Void
    public func callAsFunction(id: String) { close(id) }
    public func callAsFunction() { close(nil) }
    public func callAsFunction<D: Decodable & Encodable & Hashable>(value: D) { _dismissValueWindowHandler(AnyHashable(value)) }
    public func callAsFunction<D: Decodable & Encodable & Hashable>(id: String, value: D) { close(id) }
}

/// Closes the app's own windows by id; App.swift sets it once the scenes are known.
nonisolated(unsafe) var _dismissWindowHandler: (String?) -> Void = { _ in }
/// Closes the window opened for a value (freemac 1.435).
nonisolated(unsafe) var _dismissValueWindowHandler: (AnyHashable) -> Void = { _ in }

extension EnvironmentValues {
    public var dismissWindow: DismissWindowAction { DismissWindowAction(close: { _dismissWindowHandler($0) }) }
}

extension Scene {
    /// Leaves the scene's own commands out of the menus: a window group's
    /// New Window (freemac 1.406).
    public func commandsRemoved() -> some Scene { _ModifiedScene(base: self) { $0.isGroup = false } }
}

// ---- sidebars and scrolling

/// How tall a sidebar's rows are.
public enum SidebarRowSize: Hashable, Sendable {
    case small, medium, large
}

private struct _SidebarRowSizeKey: EnvironmentKey { static let defaultValue = SidebarRowSize.medium }
struct _ScrollEnabledKey: EnvironmentKey { static let defaultValue = true }

extension EnvironmentValues {
    public var sidebarRowSize: SidebarRowSize {
        get { self[_SidebarRowSizeKey.self] }
        set { self[_SidebarRowSizeKey.self] = newValue }
    }
    /// Whether the scroll views inside can be scrolled; scrollDisabled sets it.
    public var isScrollEnabled: Bool {
        get { self[_ScrollEnabledKey.self] }
        set { self[_ScrollEnabledKey.self] = newValue }
    }
}

extension Section where Parent: View, Content: View, Footer: View {
    /// Whether a sidebar's section can be folded away; Ferry shows it open.
    public func collapsible(_ collapsible: Bool) -> some View { self }
}

extension ModifiedContent where Modifier == AccessibilityAttachmentModifier {
    public func accessibilityAction(named nameKey: LocalizedStringKey, _ handler: @escaping () -> Void) -> ModifiedContent<Content, AccessibilityAttachmentModifier> { _same() }
}

extension View {
    public func contentMargins(_ edges: Edge.Set = .all, _ insets: EdgeInsets, for placement: ContentMarginPlacement = .automatic) -> some View { self }
    public func defaultScrollAnchor(_ anchor: UnitPoint?) -> some View { self }
    public func scrollIndicatorsFlash<T: Equatable>(trigger value: T) -> some View { self }
    public func scrollIndicatorsFlash(onAppear: Bool) -> some View { self }

    /// An alert about an error, titled with its description, while
    /// isPresented is true.
    public func alert<E: LocalizedError, A: View>(isPresented: Binding<Bool>, error: E?, @ViewBuilder actions: () -> A) -> some View {
        let title = error?.errorDescription ?? ""
        let message = [error?.failureReason, error?.recoverySuggestion].compactMap { $0 }.joined(separator: " ")
        return alert(title, isPresented: isPresented, actions: actions, message: { Text(message) })
    }
}

extension Path {
    /// The area this path or the other covers. Ferry gives both outlines in
    /// one path, which fills the same where they are drawn the same way
    /// round, as the shapes an app adds together are.
    public func union(_ other: Path, eoFill: Bool = false) -> Path {
        var both = self
        both.elements.append(contentsOf: other.elements)
        return both
    }
}
