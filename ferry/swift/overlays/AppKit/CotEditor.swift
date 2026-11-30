// SPDX-License-Identifier: GPL-3.0-or-later
//
// What CotEditor's official download uses of AppKit's Swift side (freemac
// 1.287): a view controller's view-loading property wrapper, the layout
// regions of macOS 26, menu section headers, a storyboard's typed initial
// controller, asset-catalog colours by resource, and layout priorities as
// numbers. Written for Ferry from Apple's public documentation of these
// Swift names.
import AppKit
import Foundation
import DeveloperToolsSupport

extension NSViewController {
    /// A property of a view controller that is set when its view loads, as
    /// an outlet is: reading it loads the view first.
    @propertyWrapper
    public struct ViewLoading<Value> {
        var _stored: Value?

        public init() {}

        @available(*, unavailable, message: "ViewLoading is for a view controller's properties")
        public var wrappedValue: Value {
            get { fatalError() }
            set { fatalError() }
        }

        public static subscript<EnclosingSelf: NSViewController>(
            _enclosingInstance controller: EnclosingSelf,
            wrapped wrappedKeyPath: ReferenceWritableKeyPath<EnclosingSelf, Value>,
            storage storageKeyPath: ReferenceWritableKeyPath<EnclosingSelf, ViewLoading<Value>>
        ) -> Value {
            get {
                controller.loadViewIfNeeded()
                guard let value = controller[keyPath: storageKeyPath]._stored else {
                    fatalError("\(type(of: controller)): a ViewLoading property was read before it was set")
                }
                return value
            }
            set {
                controller[keyPath: storageKeyPath]._stored = newValue
            }
        }
    }
}

extension NSView {
    /// A part of a view that content keeps clear of: the safe area, or the
    /// margins inside it.
    public struct LayoutRegion: Sendable {
        /// Which way a region bends round a window's rounded corner.
        public enum AdaptivityAxis: Sendable, Hashable {
            case horizontal
            case vertical
        }

        enum _Kind: Sendable { case safeArea, margins }
        let _kind: _Kind
        let _corner: AdaptivityAxis?

        public static func safeArea(cornerAdaptation: AdaptivityAxis? = nil) -> LayoutRegion {
            LayoutRegion(_kind: .safeArea, _corner: cornerAdaptation)
        }

        public static func margins(cornerAdaptation: AdaptivityAxis? = nil) -> LayoutRegion {
            LayoutRegion(_kind: .margins, _corner: cornerAdaptation)
        }
    }

    /// How far in from each edge a region lies. Ferry's windows put nothing
    /// over their content, so the safe area is the whole view; the margins
    /// are the standard 20 points of a window's content.
    public func edgeInsets(for region: LayoutRegion) -> NSEdgeInsets {
        let safe = safeAreaInsets
        switch region._kind {
        case .safeArea:
            return safe
        case .margins:
            return NSEdgeInsets(top: safe.top + 20, left: safe.left + 20,
                                bottom: safe.bottom + 20, right: safe.right + 20)
        }
    }
}

extension NSMenuItem {
    /// A menu item that heads a section of a menu, as a title over it.
    public static func sectionHeader(title: String) -> NSMenuItem {
        NSMenuItem.sectionHeader(withTitle: title)
    }
}

extension NSStoryboard {
    /// The storyboard's initial view controller, as the type asked for,
    /// made by the block when one is given.
    public func instantiateInitialController<Controller: NSViewController>(
        creator: ((NSCoder) -> Controller?)? = nil
    ) -> Controller? {
        if let creator {
            return instantiateInitialController(creator: { coder in creator(coder) }) as? Controller
        }
        return instantiateInitialController() as? Controller
    }
}

extension NSLayoutConstraint.Priority: _AppKitKitNumericRawRepresentable {
    public static var required: NSLayoutConstraint.Priority { .init(rawValue: 1000) }
    public static var defaultHigh: NSLayoutConstraint.Priority { .init(rawValue: 750) }
    public static var dragThatCanResizeWindow: NSLayoutConstraint.Priority { .init(rawValue: 510) }
    public static var windowSizeStayPut: NSLayoutConstraint.Priority { .init(rawValue: 500) }
    public static var dragThatCannotResizeWindow: NSLayoutConstraint.Priority { .init(rawValue: 490) }
    public static var defaultLow: NSLayoutConstraint.Priority { .init(rawValue: 250) }
    public static var fittingSizeCompression: NSLayoutConstraint.Priority { .init(rawValue: 50) }
}

extension NSColor {
    /// The colour an asset catalog's ColorResource names, from its bundle,
    /// following the appearance as the catalog's colour does.
    public convenience init(resource: ColorResource) {
        let name = resource.name, bundle = resource.bundle
        self.init(name: nil, dynamicProvider: { _ in
            NSColor(named: name, bundle: bundle) ?? .black
        })
    }
}
