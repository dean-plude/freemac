// Accessibility: the labels, hints and traits that apps give their views,
// with the Mac's types and signatures (freemac 1.280). Ferry keeps them out
// of the drawing; a screen reader is for a later release.

import Foundation

/// The modifier that every accessibility call returns.
public struct AccessibilityAttachmentModifier: ViewModifier, _PassThroughModifier {
    public typealias Body = Never
    var _label: String?
    var _identifier: String?
    var _hidden: Bool
    init(label: String? = nil, identifier: String? = nil, hidden: Bool = false) {
        _label = label; _identifier = identifier; _hidden = hidden
    }
}

/// What a view is to a screen reader: a button, selected, plain text...
public struct AccessibilityTraits: SetAlgebra, Sendable {
    public typealias Element = AccessibilityTraits
    public typealias ArrayLiteralElement = AccessibilityTraits
    var _bits: UInt64
    init(_bits: UInt64) { self._bits = _bits }
    public init() { _bits = 0 }

    public static var isButton: AccessibilityTraits { .init(_bits: 1 << 0) }
    public static var isHeader: AccessibilityTraits { .init(_bits: 1 << 1) }
    public static var isSelected: AccessibilityTraits { .init(_bits: 1 << 2) }
    public static var isLink: AccessibilityTraits { .init(_bits: 1 << 3) }
    public static var isSearchField: AccessibilityTraits { .init(_bits: 1 << 4) }
    public static var isImage: AccessibilityTraits { .init(_bits: 1 << 5) }
    public static var playsSound: AccessibilityTraits { .init(_bits: 1 << 6) }
    public static var isKeyboardKey: AccessibilityTraits { .init(_bits: 1 << 7) }
    public static var isStaticText: AccessibilityTraits { .init(_bits: 1 << 8) }
    public static var isSummaryElement: AccessibilityTraits { .init(_bits: 1 << 9) }
    public static var updatesFrequently: AccessibilityTraits { .init(_bits: 1 << 10) }
    public static var startsMediaSession: AccessibilityTraits { .init(_bits: 1 << 11) }
    public static var allowsDirectInteraction: AccessibilityTraits { .init(_bits: 1 << 12) }
    public static var causesPageTurn: AccessibilityTraits { .init(_bits: 1 << 13) }
    public static var isModal: AccessibilityTraits { .init(_bits: 1 << 14) }
    public static var isToggle: AccessibilityTraits { .init(_bits: 1 << 15) }
    public static var isTabBar: AccessibilityTraits { .init(_bits: 1 << 16) }

    public func contains(_ member: AccessibilityTraits) -> Bool { _bits & member._bits == member._bits }
    public func union(_ other: AccessibilityTraits) -> AccessibilityTraits { .init(_bits: _bits | other._bits) }
    public func intersection(_ other: AccessibilityTraits) -> AccessibilityTraits { .init(_bits: _bits & other._bits) }
    public func symmetricDifference(_ other: AccessibilityTraits) -> AccessibilityTraits { .init(_bits: _bits ^ other._bits) }
    @discardableResult
    public mutating func insert(_ newMember: AccessibilityTraits) -> (inserted: Bool, memberAfterInsert: AccessibilityTraits) {
        let had = contains(newMember); _bits |= newMember._bits
        return (!had, newMember)
    }
    @discardableResult
    public mutating func remove(_ member: AccessibilityTraits) -> AccessibilityTraits? {
        let had = intersection(member); _bits &= ~member._bits
        return had._bits == 0 ? nil : had
    }
    @discardableResult
    public mutating func update(with newMember: AccessibilityTraits) -> AccessibilityTraits? {
        let had = contains(newMember); _bits |= newMember._bits
        return had ? newMember : nil
    }
    public mutating func formUnion(_ other: AccessibilityTraits) { _bits |= other._bits }
    public mutating func formIntersection(_ other: AccessibilityTraits) { _bits &= other._bits }
    public mutating func formSymmetricDifference(_ other: AccessibilityTraits) { _bits ^= other._bits }
}

/// What an accessibility action does: the default one, escape, the menu...
public struct AccessibilityActionKind: Equatable, Sendable {
    var _raw: Int
    public init(named name: Text) { _raw = 100 }
    init(_raw: Int) { self._raw = _raw }
    public static let `default` = AccessibilityActionKind(_raw: 0)
    public static let escape = AccessibilityActionKind(_raw: 1)
    public static let magicTap = AccessibilityActionKind(_raw: 2)
    public static let delete = AccessibilityActionKind(_raw: 3)
    public static let showMenu = AccessibilityActionKind(_raw: 4)
}

/// How a view's children appear to a screen reader.
public struct AccessibilityChildBehavior: Hashable {
    var _raw: Int
    init(_raw: Int) { self._raw = _raw }
    public static let ignore = AccessibilityChildBehavior(_raw: 0)
    public static let contain = AccessibilityChildBehavior(_raw: 1)
    public static let combine = AccessibilityChildBehavior(_raw: 2)
}

typealias _AX<C> = ModifiedContent<C, AccessibilityAttachmentModifier>

extension View {
    func _ax(_ m: AccessibilityAttachmentModifier = .init()) -> _AX<Self> {
        ModifiedContent(content: self, modifier: m)
    }
    public func accessibilityLabel(_ label: Text) -> ModifiedContent<Self, AccessibilityAttachmentModifier> { _ax() }
    public func accessibilityLabel(_ labelKey: LocalizedStringKey) -> ModifiedContent<Self, AccessibilityAttachmentModifier> { _ax() }
    @_disfavoredOverload
    public func accessibilityLabel<S: StringProtocol>(_ label: S) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        _ax(.init(label: String(label)))
    }
    public func accessibilityHint(_ hint: Text) -> ModifiedContent<Self, AccessibilityAttachmentModifier> { _ax() }
    public func accessibilityHint(_ hintKey: LocalizedStringKey) -> ModifiedContent<Self, AccessibilityAttachmentModifier> { _ax() }
    @_disfavoredOverload
    public func accessibilityHint<S: StringProtocol>(_ hint: S) -> ModifiedContent<Self, AccessibilityAttachmentModifier> { _ax() }
    public func accessibilityValue(_ valueDescription: Text) -> ModifiedContent<Self, AccessibilityAttachmentModifier> { _ax() }
    public func accessibilityValue(_ valueKey: LocalizedStringKey) -> ModifiedContent<Self, AccessibilityAttachmentModifier> { _ax() }
    @_disfavoredOverload
    public func accessibilityValue<S: StringProtocol>(_ value: S) -> ModifiedContent<Self, AccessibilityAttachmentModifier> { _ax() }
    public func accessibilityIdentifier(_ identifier: String) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        _ax(.init(identifier: identifier))
    }
    public func accessibilityHidden(_ hidden: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        _ax(.init(hidden: hidden))
    }
    public func accessibility(hidden: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        _ax(.init(hidden: hidden))
    }
    public func accessibility(label: Text) -> ModifiedContent<Self, AccessibilityAttachmentModifier> { _ax() }
    public func accessibility(identifier: String) -> ModifiedContent<Self, AccessibilityAttachmentModifier> { _ax() }
    public func accessibilityAddTraits(_ traits: AccessibilityTraits) -> ModifiedContent<Self, AccessibilityAttachmentModifier> { _ax() }
    public func accessibilityRemoveTraits(_ traits: AccessibilityTraits) -> ModifiedContent<Self, AccessibilityAttachmentModifier> { _ax() }
    public func accessibilitySortPriority(_ sortPriority: Double) -> ModifiedContent<Self, AccessibilityAttachmentModifier> { _ax() }
    public func accessibilityAction(_ actionKind: AccessibilityActionKind = .default, _ handler: @escaping () -> Void) -> ModifiedContent<Self, AccessibilityAttachmentModifier> { _ax() }
    public func accessibilityElement(children: AccessibilityChildBehavior = .ignore) -> some View { self }
}

extension ModifiedContent where Modifier == AccessibilityAttachmentModifier {
    func _same(_ f: (inout AccessibilityAttachmentModifier) -> Void = { _ in }) -> ModifiedContent<Content, AccessibilityAttachmentModifier> {
        var m = modifier; f(&m); return ModifiedContent(content: content, modifier: m)
    }
    public func accessibilityLabel(_ label: Text) -> ModifiedContent<Content, AccessibilityAttachmentModifier> { _same() }
    public func accessibilityLabel(_ labelKey: LocalizedStringKey) -> ModifiedContent<Content, AccessibilityAttachmentModifier> { _same() }
    @_disfavoredOverload
    public func accessibilityLabel<S: StringProtocol>(_ label: S) -> ModifiedContent<Content, AccessibilityAttachmentModifier> {
        _same { $0._label = String(label) }
    }
    public func accessibilityHint(_ hint: Text) -> ModifiedContent<Content, AccessibilityAttachmentModifier> { _same() }
    public func accessibilityHint(_ hintKey: LocalizedStringKey) -> ModifiedContent<Content, AccessibilityAttachmentModifier> { _same() }
    @_disfavoredOverload
    public func accessibilityHint<S: StringProtocol>(_ hint: S) -> ModifiedContent<Content, AccessibilityAttachmentModifier> { _same() }
    public func accessibilityValue(_ valueDescription: Text) -> ModifiedContent<Content, AccessibilityAttachmentModifier> { _same() }
    public func accessibilityValue(_ valueKey: LocalizedStringKey) -> ModifiedContent<Content, AccessibilityAttachmentModifier> { _same() }
    @_disfavoredOverload
    public func accessibilityValue<S: StringProtocol>(_ value: S) -> ModifiedContent<Content, AccessibilityAttachmentModifier> { _same() }
    public func accessibilityIdentifier(_ identifier: String) -> ModifiedContent<Content, AccessibilityAttachmentModifier> {
        _same { $0._identifier = identifier }
    }
    public func accessibilityHidden(_ hidden: Bool) -> ModifiedContent<Content, AccessibilityAttachmentModifier> {
        _same { $0._hidden = hidden }
    }
    public func accessibilityAddTraits(_ traits: AccessibilityTraits) -> ModifiedContent<Content, AccessibilityAttachmentModifier> { _same() }
    public func accessibilityRemoveTraits(_ traits: AccessibilityTraits) -> ModifiedContent<Content, AccessibilityAttachmentModifier> { _same() }
    public func accessibilityAction(_ actionKind: AccessibilityActionKind = .default, _ handler: @escaping () -> Void) -> ModifiedContent<Content, AccessibilityAttachmentModifier> { _same() }
}
