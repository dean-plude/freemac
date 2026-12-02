// SPDX-License-Identifier: GPL-3.0-or-later
//
// ImageRenderer: views drawn into a picture (freemac 1.301, AeroSpace, whose
// menu bar item is a picture of its workspaces). The views are laid out in
// a hosting view of their ideal size, or the size proposed, and the hosting
// view is drawn into a bitmap, as AppKit draws any view it caches. Written
// for Ferry from Apple's documentation of SwiftUI.

import AppKit

public final class ImageRenderer<Content: View>: ObservableObject {
    /// The views drawn.
    public var content: Content { didSet { objectWillChange.send() } }
    /// The size offered to the views; unspecified, their ideal size.
    public var proposedSize: ProposedViewSize = .unspecified { didSet { objectWillChange.send() } }
    /// Pixels a point.
    public var scale: CGFloat = 1 { didSet { objectWillChange.send() } }
    /// Whether the picture has no transparent parts.
    public var isOpaque = false { didSet { objectWillChange.send() } }
    public var colorMode: ColorRenderingMode = .nonLinear { didSet { objectWillChange.send() } }
    /// What the picture shows, in words.
    public var accessibilityLabel: String?

    public init(content view: Content) { content = view }

    /// The views as a picture: nil when they have no size.
    public var cgImage: CGImage? { _bitmap()?.cgImage }

    public var nsImage: NSImage? {
        guard let rep = _bitmap() else { return nil }
        let k = scale > 0 ? scale : 1
        let image = NSImage(size: NSSize(width: CGFloat(rep.pixelsWide) / k, height: CGFloat(rep.pixelsHigh) / k))
        image.addRepresentation(rep)
        return image
    }

    /// Draws the views with a renderer of the caller's: it is given their
    /// size and a function that draws them into a context.
    public func render(rasterizationScale: CGFloat = 1, renderer: (CGSize, (CGContext) -> Void) -> Void) {
        guard let rep = _bitmap(), let picture = rep.cgImage else { return }
        let k = scale > 0 ? scale : 1
        let size = CGSize(width: CGFloat(rep.pixelsWide) / k, height: CGFloat(rep.pixelsHigh) / k)
        renderer(size) { cx in cx.draw(picture, in: CGRect(origin: .zero, size: size)) }
    }

    private func _bitmap() -> NSBitmapImageRep? {
        let root = content
        let host = _HostingViewBase(root: { root })
        host.core.update()
        let proposal: CGSize? = proposedSize == .unspecified ? nil
            : CGSize(width: proposedSize.width ?? .infinity, height: proposedSize.height ?? .infinity)
        var size = host.core.fittingSize(proposal)
        if let w = proposedSize.width, w.isFinite { size.width = w }
        if let h = proposedSize.height, h.isFinite { size.height = h }
        size = CGSize(width: ceil(size.width), height: ceil(size.height))
        guard size.width >= 1, size.height >= 1, size.width < 16384, size.height < 16384 else { return nil }
        host.frame = NSRect(origin: .zero, size: size)
        host.core.layout()
        host.layoutSubtreeIfNeeded()
        let k = scale > 0 ? scale : 1
        let made: NSBitmapImageRep? = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * k),
                                         pixelsHigh: Int(size.height * k), bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: "NSDeviceRGBColorSpace",
                                         bytesPerRow: 0, bitsPerPixel: 0)
        guard let rep = made else { return nil }
        rep.size = size
        host.cacheDisplay(in: host.bounds, to: rep)
        return rep
    }
}

/// What .compositingGroup() sets on a view: its parts are drawn together,
/// then their opacity and effects applied. Ferry draws each view on its own
/// layer, so the views are drawn as they are.
@frozen public struct _CompositingGroupEffect: ViewModifier, Equatable, _PassThroughModifier {
    public typealias Body = Never
    @inlinable public init() {}
}

extension View {
    public func compositingGroup() -> some View { modifier(_CompositingGroupEffect()) }

    /// The text in a view in bold, or not (macOS 13).
    public func bold(_ isActive: Bool = true) -> some View { fontWeight(isActive ? .bold : nil) }
}
