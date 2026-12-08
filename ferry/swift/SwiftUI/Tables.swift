// SPDX-License-Identifier: GPL-3.0-or-later
//
// Table (freemac 1.281): rows of values under a header, one column per
// TableColumn, as CodeEdit's settings show them. Declared as on a Mac:
// Table<Value, Rows, Columns>, the rows a TableRowContent
// (TableForEachContent for a collection), the columns a TableColumnContent
// built by TableColumnBuilder (one TableColumn, or a
// TupleTableColumnContent of several). Drawn here as a header row over a
// scrolling list of rows; a click selects a row.
import AppKit
import CoreTransferable
import Foundation

// ---- rows ----------------------------------------------------------------------

/// What gives a table its rows.
public protocol TableRowContent<TableRowValue> {
    associatedtype TableRowValue: Identifiable = TableRowBody.TableRowValue
    associatedtype TableRowBody: TableRowContent
    var tableRowBody: TableRowBody { get }
}

extension Never: TableRowContent {
    public typealias TableRowValue = Never
    public var tableRowBody: Never { fatalError() }
}

/// A table's rows from a collection of identifiable values.
public struct TableForEachContent<Data>: TableRowContent where Data: RandomAccessCollection, Data.Element: Identifiable {
    public typealias TableRowValue = Data.Element
    public typealias TableRowBody = Never
    let data: Data
    public var tableRowBody: Never { fatalError() }
}

/// One row as a table shows it: its value, or a header over rows.
struct _TableRowItem {
    let value: Any?
    let id: AnyHashable
    let depth: Int
    var header: AnyView? = nil
}

/// What rows a row content stands for, in order.
protocol _TableRows {
    func _rowItems(_ depth: Int, _ into: inout [_TableRowItem])
}

func _tableRows(of content: Any, _ depth: Int, _ into: inout [_TableRowItem]) {
    if let r = content as? _TableRows { r._rowItems(depth, &into) }
}

extension TableForEachContent: _TableRows {
    func _rowItems(_ depth: Int, _ into: inout [_TableRowItem]) {
        for e in data { into.append(_TableRowItem(value: e, id: AnyHashable(e.id), depth: depth)) }
    }
}

/// One row of a table, for a value.
public struct TableRow<Value: Identifiable>: TableRowContent {
    public typealias TableRowValue = Value
    public typealias TableRowBody = Never
    let value: Value
    public init(_ value: Value) { self.value = value }
    public var tableRowBody: Never { fatalError() }
}

extension TableRow: _TableRows {
    func _rowItems(_ depth: Int, _ into: inout [_TableRowItem]) {
        into.append(_TableRowItem(value: value, id: AnyHashable(value.id), depth: depth))
    }
}

/// No rows at all: a section's missing footer.
public struct EmptyTableRowContent<Value: Identifiable>: TableRowContent {
    public typealias TableRowValue = Value
    public typealias TableRowBody = Never
    public init() {}
    public var tableRowBody: Never { fatalError() }
}

extension EmptyTableRowContent: _TableRows {
    func _rowItems(_ depth: Int, _ into: inout [_TableRowItem]) {}
}

/// A row across the whole table naming the rows under it: a section's header.
public struct TableHeaderRowContent<Value: Identifiable, Content: View>: TableRowContent {
    public typealias TableRowValue = Value
    public typealias TableRowBody = Never
    let content: Content
    init(_ content: Content) { self.content = content }
    public var tableRowBody: Never { fatalError() }
}

extension TableHeaderRowContent: _TableRows {
    func _rowItems(_ depth: Int, _ into: inout [_TableRowItem]) {
        into.append(_TableRowItem(value: nil, id: AnyHashable("header-\(into.count)"), depth: depth, header: AnyView(content)))
    }
}

/// Several row contents, one after another.
public struct TupleTableRowContent<Value: Identifiable, T>: TableRowContent {
    public typealias TableRowValue = Value
    public typealias TableRowBody = Never
    public var value: T
    public init(_ value: T) { self.value = value }
    public var tableRowBody: Never { fatalError() }
}

extension TupleTableRowContent: _TableRows {
    func _rowItems(_ depth: Int, _ into: inout [_TableRowItem]) {
        for c in Mirror(reflecting: value).children { _tableRows(of: c.value, depth, &into) }
    }
}

@resultBuilder public struct TableRowBuilder<Value: Identifiable> {
    public static func buildExpression<Content: TableRowContent>(_ content: Content) -> Content where Content.TableRowValue == Value { content }
    public static func buildBlock<C: TableRowContent>(_ content: C) -> C where C.TableRowValue == Value { content }
    public static func buildBlock<C0: TableRowContent, C1: TableRowContent>(_ c0: C0, _ c1: C1) -> TupleTableRowContent<Value, (C0, C1)>
        where C0.TableRowValue == Value, C1.TableRowValue == Value { TupleTableRowContent((c0, c1)) }
    public static func buildBlock<C0: TableRowContent, C1: TableRowContent, C2: TableRowContent>(_ c0: C0, _ c1: C1, _ c2: C2)
        -> TupleTableRowContent<Value, (C0, C1, C2)>
        where C0.TableRowValue == Value, C1.TableRowValue == Value, C2.TableRowValue == Value { TupleTableRowContent((c0, c1, c2)) }
}

/// Rows that come from a collection, which drops can add to.
public protocol DynamicTableRowContent: TableRowContent {
    associatedtype Data: Collection
    var data: Data { get }
}

extension ForEach: TableRowContent where Content: TableRowContent {
    public typealias TableRowValue = Content.TableRowValue
    public typealias TableRowBody = Never
    public var tableRowBody: Never { fatalError() }
}

extension ForEach: DynamicTableRowContent where Content: TableRowContent {}

extension ForEach where Content: TableRowContent {
    public init<V>(_ data: Data, id: KeyPath<Data.Element, ID>, @TableRowBuilder<V> content: @escaping (Data.Element) -> Content)
        where V == Content.TableRowValue {
        self.init(_data: data, id: { $0[keyPath: id] }, content: content)
    }
    public init<V>(_ data: Data, @TableRowBuilder<V> content: @escaping (Data.Element) -> Content)
        where V == Content.TableRowValue, Data.Element: Identifiable, ID == Data.Element.ID {
        self.init(_data: data, id: { $0.id }, content: content)
    }
}

extension ForEach: _TableRows where Content: TableRowContent {
    func _rowItems(_ depth: Int, _ into: inout [_TableRowItem]) {
        for e in data { _tableRows(of: content(e), depth, &into) }
    }
}

extension Section: TableRowContent where Parent: TableRowContent, Content: TableRowContent, Footer: TableRowContent {
    public typealias TableRowValue = Content.TableRowValue
    public typealias TableRowBody = Never
    public var tableRowBody: Never { fatalError() }
}

extension Section {
    /// A section as the inits an app inlines make it.
    public static func create(isExpanded: Binding<Bool>?, content: Content, header: Parent, footer: Footer) -> Section<Parent, Content, Footer> {
        Section(_header: header, content: content, footer: footer, isExpanded: isExpanded)
    }
}

extension Section where Parent: TableRowContent, Content: TableRowContent, Footer: TableRowContent {
    public init<V, H>(@TableRowBuilder<V> content: () -> Content, @ViewBuilder header: () -> H)
        where Parent == TableHeaderRowContent<V, H>, Footer == EmptyTableRowContent<V>, V == Content.TableRowValue, H: View {
        self.init(_header: TableHeaderRowContent(header()), content: content(), footer: EmptyTableRowContent())
    }
    public init<V, S>(_ title: S, @TableRowBuilder<V> content: () -> Content)
        where Parent == TableHeaderRowContent<V, Text>, Footer == EmptyTableRowContent<V>, V == Content.TableRowValue, S: StringProtocol {
        self.init(_header: TableHeaderRowContent(Text(title)), content: content(), footer: EmptyTableRowContent())
    }
    public init<V>(_ titleKey: LocalizedStringKey, @TableRowBuilder<V> content: () -> Content)
        where Parent == TableHeaderRowContent<V, Text>, Footer == EmptyTableRowContent<V>, V == Content.TableRowValue {
        self.init(_header: TableHeaderRowContent(Text(titleKey)), content: content(), footer: EmptyTableRowContent())
    }
}

extension Section: _TableRows where Parent: TableRowContent, Content: TableRowContent, Footer: TableRowContent {
    func _rowItems(_ depth: Int, _ into: inout [_TableRowItem]) {
        if let header { _tableRows(of: header, depth, &into) }
        _tableRows(of: content, depth, &into)
        if let footer { _tableRows(of: footer, depth, &into) }
    }
}

/// A tree of values shown as rows, each with its children under it, as a
/// table's outline of nested items.
public struct OutlineGroup<Data, ID, Parent, Leaf, Subgroup> where Data: RandomAccessCollection, ID: Hashable {
    let _rows: (Int, inout [_TableRowItem]) -> Void
}

extension OutlineGroup: TableRowContent
    where ID == Data.Element.ID, Parent: TableRowContent, Parent == Leaf, Leaf == Subgroup, Data.Element == Parent.TableRowValue {
    public typealias TableRowValue = Data.Element
    public typealias TableRowBody = Never
    public var tableRowBody: Never { fatalError() }
}

extension OutlineGroup
    where ID == Data.Element.ID, Parent: TableRowContent, Parent == Leaf, Leaf == Subgroup, Data.Element == Parent.TableRowValue {
    public init<E>(_ data: Data, children: KeyPath<E, Data?>)
        where ID == E.ID, Parent == TableRow<E>, Leaf == TableRow<E>, Subgroup == TableRow<E>, E: Identifiable, E == Data.Element {
        func walk(_ items: Data, _ depth: Int, _ into: inout [_TableRowItem]) {
            for e in items {
                into.append(_TableRowItem(value: e, id: AnyHashable(e.id), depth: depth))
                if let kids = e[keyPath: children] { walk(kids, depth + 1, &into) }
            }
        }
        _rows = { depth, into in walk(data, depth, &into) }
    }
}

extension OutlineGroup: _TableRows {
    func _rowItems(_ depth: Int, _ into: inout [_TableRowItem]) { _rows(depth, &into) }
}

/// What can be done to a table row content.
public protocol _TableRowContentModifier {}

extension ModifiedContent: TableRowContent where Content: TableRowContent, Modifier: _TableRowContentModifier {
    public typealias TableRowValue = Content.TableRowValue
    public typealias TableRowBody = Never
    public var tableRowBody: Never { fatalError() }
}

extension ModifiedContent: _TableRows where Content: TableRowContent, Modifier: _TableRowContentModifier {
    func _rowItems(_ depth: Int, _ into: inout [_TableRowItem]) { _tableRows(of: content, depth, &into) }
}

/// What dropDestination puts on rows: where values dropped between rows go.
public struct OnInsertTableRowModifier: _TableRowContentModifier {
    let action: (Int, [Any]) -> Void
}

extension DynamicTableRowContent {
    public func dropDestination<T: Transferable>(for payloadType: T.Type = T.self, action: @escaping (Int, [T]) -> Void)
        -> ModifiedContent<Self, OnInsertTableRowModifier> {
        ModifiedContent(content: self, modifier: OnInsertTableRowModifier(action: { i, items in action(i, items.compactMap { $0 as? T }) }))
    }
}

extension TableRowContent {
    /// The row can be dragged, carrying the value.
    public func draggable<T: Transferable>(_ payload: @autoclosure @escaping () -> T) -> some TableRowContent<TableRowValue> { self }
    public func contextMenu<M: View>(@ViewBuilder menuItems: () -> M) -> some TableRowContent<TableRowValue> { self }
}

// ---- columns -------------------------------------------------------------------

/// What gives a table its columns.
public protocol TableColumnContent<TableRowValue, TableColumnSortComparator> {
    associatedtype TableRowValue: Identifiable = TableColumnBody.TableRowValue
    associatedtype TableColumnSortComparator: SortComparator = TableColumnBody.TableColumnSortComparator
    associatedtype TableColumnBody: TableColumnContent
    var tableColumnBody: TableColumnBody { get }
}

// A column that sorts nothing has Never as its comparator: Foundation's
// Never: SortComparator, as on a Mac.

extension Never: TableColumnContent {
    public typealias TableColumnSortComparator = Never
    public typealias TableColumnBody = Never
    public var tableColumnBody: Never { fatalError() }
}

/// One column of a table: its title, what each row shows in it, how wide
/// it is and what sorts by it.
struct _TableColumnPart {
    let title: String
    let cell: (Any) -> AnyView
    var width: (min: CGFloat?, ideal: CGFloat?, max: CGFloat?) = (nil, nil, nil)
    var alignment: Int = 0
    var sort: Any? = nil
}

/// The columns a column content stands for, in order.
protocol _TableColumns {
    var _parts: [_TableColumnPart] { get }
}

public struct TableColumn<RowValue, Sort, Content, Label>: TableColumnContent
    where RowValue: Identifiable, Sort: SortComparator, Content: View, Label: View {
    public typealias TableRowValue = RowValue
    public typealias TableColumnSortComparator = Sort
    public typealias TableColumnBody = Never
    let title: String
    let content: (RowValue) -> Content
    var _width: (min: CGFloat?, ideal: CGFloat?, max: CGFloat?) = (nil, nil, nil)
    var _sort: Sort? = nil
    init(_title title: String, sort: Sort?, content: @escaping (RowValue) -> Content) {
        self.title = title
        self._sort = sort
        self.content = content
    }
    public var tableColumnBody: Never { fatalError() }

    /// The column with a fixed width.
    public func width(_ width: CGFloat? = nil) -> TableColumn<RowValue, Sort, Content, Label> {
        var c = self
        c._width = (width, width, width)
        return c
    }
    /// The column with bounds on its width.
    public func width(min: CGFloat? = nil, ideal: CGFloat? = nil, max: CGFloat? = nil) -> TableColumn<RowValue, Sort, Content, Label> {
        var c = self
        c._width = (min, ideal, max)
        return c
    }
}

extension TableColumn: _TableColumns {
    var _parts: [_TableColumnPart] {
        let content = self.content
        return [_TableColumnPart(title: title, cell: { AnyView(content($0 as! RowValue)) }, width: _width, sort: _sort)]
    }
}

extension TableColumn where Sort == Never, Label == Text {
    public init<S>(_ title: S, content: @escaping (RowValue) -> Content) where S: StringProtocol {
        self.init(_title: String(title), sort: nil, content: content)
    }
    public init(_ titleKey: LocalizedStringKey, content: @escaping (RowValue) -> Content) {
        self.init(_title: Text(titleKey).string, sort: nil, content: content)
    }
    public init(_ text: Text, content: @escaping (RowValue) -> Content) {
        self.init(_title: text.string, sort: nil, content: content)
    }
}

extension TableColumn where Sort == Never, Content == Text, Label == Text {
    public init<S>(_ title: S, value: KeyPath<RowValue, String>) where S: StringProtocol {
        self.init(_title: String(title), sort: nil, content: { Text($0[keyPath: value]) })
    }
    public init(_ titleKey: LocalizedStringKey, value: KeyPath<RowValue, String>) {
        self.init(_title: Text(titleKey).string, sort: nil, content: { Text($0[keyPath: value]) })
    }
}

extension TableColumn where RowValue == Sort.Compared, Label == Text {
    public init(_ text: Text, sortUsing comparator: Sort, content: @escaping (RowValue) -> Content) {
        self.init(_title: text.string, sort: comparator, content: content)
    }
}

extension TableColumn where Sort == KeyPathComparator<RowValue>, Label == Text {
    public init<V, C>(_ text: Text, value: KeyPath<RowValue, V>, comparator: C, content: @escaping (RowValue) -> Content)
        where V == C.Compared, C: SortComparator {
        self.init(_title: text.string, sort: KeyPathComparator(value, comparator: comparator), content: content)
    }
    public init<V>(_ text: Text, value: KeyPath<RowValue, V>, content: @escaping (RowValue) -> Content) where V: Comparable {
        self.init(_title: text.string, sort: KeyPathComparator(value), content: content)
    }
    public init(_ text: Text, value: KeyPath<RowValue, String>, comparator: String.StandardComparator = .localizedStandard)
        where Content == Text {
        self.init(_title: text.string, sort: KeyPathComparator(value, comparator: comparator), content: { Text($0[keyPath: value]) })
    }
    /// A sortable column titled with a string (freemac 1.398, SwiftBar's
    /// shortcut plugins).
    public init<S, V>(_ title: S, value: KeyPath<RowValue, V>, content: @escaping (RowValue) -> Content)
        where S: StringProtocol, V: Comparable {
        self.init(_title: String(title), sort: KeyPathComparator(value), content: content)
    }
    public init<S>(_ title: S, value: KeyPath<RowValue, String>, comparator: String.StandardComparator = .localizedStandard)
        where S: StringProtocol, Content == Text {
        self.init(_title: String(title), sort: KeyPathComparator(value, comparator: comparator), content: { Text($0[keyPath: value]) })
    }
    public init<V>(_ titleKey: LocalizedStringKey, value: KeyPath<RowValue, V>, content: @escaping (RowValue) -> Content) where V: Comparable {
        self.init(_title: Text(titleKey).string, sort: KeyPathComparator(value), content: content)
    }
    public init(_ titleKey: LocalizedStringKey, value: KeyPath<RowValue, String>, comparator: String.StandardComparator = .localizedStandard)
        where Content == Text {
        self.init(_title: Text(titleKey).string, sort: KeyPathComparator(value, comparator: comparator), content: { Text($0[keyPath: value]) })
    }
}

/// A column whose cells line up as asked.
public struct _AlignedTableColumn<Base: TableColumnContent>: TableColumnContent {
    public typealias TableRowValue = Base.TableRowValue
    public typealias TableColumnSortComparator = Base.TableColumnSortComparator
    public typealias TableColumnBody = Never
    let base: Base
    let alignment: TableColumnAlignment
    public var tableColumnBody: Never { fatalError() }
}

extension _AlignedTableColumn: _TableColumns {
    var _parts: [_TableColumnPart] {
        ((base as? _TableColumns)?._parts ?? []).map { var p = $0; p.alignment = alignment._kind; return p }
    }
}

extension TableColumnContent {
    /// The cells of the column line up at its leading edge, centre or
    /// trailing edge.
    public func alignment(_ alignment: TableColumnAlignment) -> some TableColumnContent<TableRowValue, TableColumnSortComparator> {
        _AlignedTableColumn(base: self, alignment: alignment)
    }
}

/// Several columns, from a TableColumnBuilder block. Its one stored value is
/// the tuple of columns, as on a Mac, where the builder makes it inline.
@frozen public struct TupleTableColumnContent<RowValue, Sort, T>: TableColumnContent
    where RowValue: Identifiable, Sort: SortComparator {
    public typealias TableRowValue = RowValue
    public typealias TableColumnSortComparator = Sort
    public typealias TableColumnBody = Never
    public var value: T
    @inlinable public init(_ value: T) { self.value = value }
    public var tableColumnBody: Never { fatalError() }
}

extension TupleTableColumnContent: _TableColumns {
    var _parts: [_TableColumnPart] {
        Mirror(reflecting: value).children.flatMap { ($0.value as? _TableColumns)?._parts ?? [] }
    }
}

@resultBuilder public struct TableColumnBuilder<RowValue, Sort> where RowValue: Identifiable, Sort: SortComparator {
    @_alwaysEmitIntoClient public static func buildExpression<Content>(_ content: Content) -> Content
        where Content: TableColumnContent, RowValue == Content.TableRowValue, Sort == Content.TableColumnSortComparator { content }
    @_alwaysEmitIntoClient public static func buildBlock<Column>(_ column: Column) -> Column
        where Column: TableColumnContent, RowValue == Column.TableRowValue, Sort == Column.TableColumnSortComparator { column }
    // Columns of several, as on a Mac, may mix a sorting comparator with
    // columns that don't sort (Sort is Never), as SwiftBar's shortcut
    // plugins do (freemac 1.398); the table's sort order says which sorts.
    @_disfavoredOverload
    @_alwaysEmitIntoClient public static func buildExpression<Content>(_ content: Content) -> Content
        where Content: TableColumnContent, RowValue == Content.TableRowValue, Content.TableColumnSortComparator == Never { content }
    @_alwaysEmitIntoClient public static func buildBlock<C0, C1>(_ c0: C0, _ c1: C1) -> TupleTableColumnContent<RowValue, Sort, (C0, C1)>
        where C0: TableColumnContent, C1: TableColumnContent,
              RowValue == C0.TableRowValue,
              RowValue == C1.TableRowValue {
        TupleTableColumnContent((c0, c1))
    }
    @_alwaysEmitIntoClient public static func buildBlock<C0, C1, C2>(_ c0: C0, _ c1: C1, _ c2: C2)
        -> TupleTableColumnContent<RowValue, Sort, (C0, C1, C2)>
        where C0: TableColumnContent, C1: TableColumnContent, C2: TableColumnContent,
              RowValue == C0.TableRowValue,
              RowValue == C1.TableRowValue,
              RowValue == C2.TableRowValue {
        TupleTableColumnContent((c0, c1, c2))
    }
    @_alwaysEmitIntoClient public static func buildBlock<C0, C1, C2, C3>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3)
        -> TupleTableColumnContent<RowValue, Sort, (C0, C1, C2, C3)>
        where C0: TableColumnContent, C1: TableColumnContent, C2: TableColumnContent, C3: TableColumnContent,
              RowValue == C0.TableRowValue,
              RowValue == C1.TableRowValue,
              RowValue == C2.TableRowValue,
              RowValue == C3.TableRowValue {
        TupleTableColumnContent((c0, c1, c2, c3))
    }
    @_alwaysEmitIntoClient public static func buildBlock<C0, C1, C2, C3, C4>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4)
        -> TupleTableColumnContent<RowValue, Sort, (C0, C1, C2, C3, C4)>
        where C0: TableColumnContent, C1: TableColumnContent, C2: TableColumnContent, C3: TableColumnContent,
              C4: TableColumnContent,
              RowValue == C0.TableRowValue,
              RowValue == C1.TableRowValue,
              RowValue == C2.TableRowValue,
              RowValue == C3.TableRowValue,
              RowValue == C4.TableRowValue {
        TupleTableColumnContent((c0, c1, c2, c3, c4))
    }
}

// ---- the table -----------------------------------------------------------------

public struct Table<Value, Rows, Columns>: View
    where Value == Rows.TableRowValue, Rows: TableRowContent, Columns: TableColumnContent,
          Rows.TableRowValue == Columns.TableRowValue {
    let rows: Rows
    let columns: Columns
    let selected: (Value.ID) -> Bool
    let select: (Value.ID) -> Void
    /// Asked with a column's comparator when its header is clicked; tells
    /// whether the table is sorted by it, and which way.
    var sortTap: ((Any) -> Void)? = nil
    var sortState: ((Any) -> SortOrder?)? = nil

    public var body: some View {
        let parts = (columns as? _TableColumns)?._parts ?? []
        var items: [_TableRowItem] = []
        _tableRows(of: rows, 0, &items)
        let sortTap = self.sortTap, sortState = self.sortState
        func cellFrame<V: View>(_ v: V, _ p: _TableColumnPart) -> AnyView {
            let align: Alignment = p.alignment == 2 ? .center : p.alignment == 3 ? .trailing : .leading
            if let w = p.width.ideal ?? p.width.min, p.width.max != nil, p.width.max == p.width.min {
                return AnyView(v.frame(width: w, alignment: align))
            }
            if let w = p.width.ideal ?? p.width.min {
                return AnyView(v.frame(minWidth: p.width.min ?? 0, idealWidth: w, maxWidth: p.width.max ?? .infinity, alignment: align))
            }
            return AnyView(v.frame(maxWidth: .infinity, alignment: align))
        }
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                ForEach(0..<parts.count, id: \.self) { i in
                    let p = parts[i]
                    let order = p.sort.flatMap { sortState?($0) }
                    let title = order == nil ? p.title : p.title + (order == .forward ? " \u{25B4}" : " \u{25BE}")
                    cellFrame(Text(title).fontWeight(.semibold), p)
                        .contentShape(Rectangle())
                        .onTapGesture { if let s = p.sort { sortTap?(s) } }
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 4)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(0..<items.count, id: \.self) { r in
                        let item = items[r]
                        if let header = item.header {
                            header.fontWeight(.semibold).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 8).padding(.top, 6).padding(.bottom, 2)
                        } else if let row = item.value as? Value {
                            HStack(spacing: 8) {
                                ForEach(0..<parts.count, id: \.self) { i in
                                    cellFrame(parts[i].cell(row).padding(.leading, i == 0 ? CGFloat(item.depth) * 16 : 0), parts[i])
                                }
                            }
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(selected(row.id) ? Color.accentColor.opacity(0.25) : Color.clear)
                            .contentShape(Rectangle())
                            .onTapGesture { select(row.id) }
                        }
                    }
                }
            }
        }
    }
}

/// Clicking a sortable column's header sorts by it, or turns its order
/// round when the table is sorted by it already.
func _sortHandlers<C: SortComparator>(_ sortOrder: Binding<[C]>) -> (tap: (Any) -> Void, state: (Any) -> SortOrder?) {
    func same(_ a: C, _ b: C) -> Bool {
        var a = a, b = b
        a.order = .forward
        b.order = .forward
        return a == b
    }
    return (tap: { any in
        guard var c = any as? C else { return }
        var order = sortOrder.wrappedValue
        if let i = order.firstIndex(where: { same($0, c) }) {
            if i == 0 {
                order[0].order = order[0].order == .forward ? .reverse : .forward
            } else {
                c = order.remove(at: i)
                order.insert(c, at: 0)
            }
        } else {
            c.order = .forward
            order.insert(c, at: 0)
        }
        sortOrder.wrappedValue = order
    }, state: { any in
        guard let c = any as? C, let first = sortOrder.wrappedValue.first, same(first, c) else { return nil }
        return first.order
    })
}

extension Table {
    public init<Data>(_ data: Data, @TableColumnBuilder<Value, Never> columns: () -> Columns)
        where Rows == TableForEachContent<Data>, Data: RandomAccessCollection, Columns.TableRowValue == Data.Element {
        rows = TableForEachContent(data: data)
        self.columns = columns()
        selected = { _ in false }
        select = { _ in }
    }
    public init<Data>(_ data: Data, selection: Binding<Set<Value.ID>>, @TableColumnBuilder<Value, Never> columns: () -> Columns)
        where Rows == TableForEachContent<Data>, Data: RandomAccessCollection, Columns.TableRowValue == Data.Element {
        rows = TableForEachContent(data: data)
        self.columns = columns()
        selected = { selection.wrappedValue.contains($0) }
        select = { selection.wrappedValue = [$0] }
    }
    public init<Data>(_ data: Data, selection: Binding<Value.ID?>, @TableColumnBuilder<Value, Never> columns: () -> Columns)
        where Rows == TableForEachContent<Data>, Data: RandomAccessCollection, Columns.TableRowValue == Data.Element {
        rows = TableForEachContent(data: data)
        self.columns = columns()
        selected = { selection.wrappedValue == $0 }
        select = { selection.wrappedValue = $0 }
    }

    // sorted by the columns' comparators

    public init<Data, Sort>(_ data: Data, sortOrder: Binding<[Sort]>, @TableColumnBuilder<Value, Sort> columns: () -> Columns)
        where Rows == TableForEachContent<Data>, Data: RandomAccessCollection, Sort: SortComparator,
              Columns.TableRowValue == Data.Element, Data.Element == Sort.Compared {
        rows = TableForEachContent(data: data)
        self.columns = columns()
        selected = { _ in false }
        select = { _ in }
        (sortTap, sortState) = _sortHandlers(sortOrder)
    }
    public init<Data, Sort>(_ data: Data, selection: Binding<Value.ID?>, sortOrder: Binding<[Sort]>,
                            @TableColumnBuilder<Value, Sort> columns: () -> Columns)
        where Rows == TableForEachContent<Data>, Data: RandomAccessCollection, Sort: SortComparator,
              Columns.TableRowValue == Data.Element, Data.Element == Sort.Compared {
        rows = TableForEachContent(data: data)
        self.columns = columns()
        selected = { selection.wrappedValue == $0 }
        select = { selection.wrappedValue = $0 }
        (sortTap, sortState) = _sortHandlers(sortOrder)
    }
    public init<Data, Sort>(_ data: Data, selection: Binding<Set<Value.ID>>, sortOrder: Binding<[Sort]>,
                            @TableColumnBuilder<Value, Sort> columns: () -> Columns)
        where Rows == TableForEachContent<Data>, Data: RandomAccessCollection, Sort: SortComparator,
              Columns.TableRowValue == Data.Element, Data.Element == Sort.Compared {
        rows = TableForEachContent(data: data)
        self.columns = columns()
        selected = { selection.wrappedValue.contains($0) }
        select = { selection.wrappedValue = [$0] }
        (sortTap, sortState) = _sortHandlers(sortOrder)
    }

    // columns and rows given apart

    public init(@TableColumnBuilder<Value, Never> columns: () -> Columns, @TableRowBuilder<Value> rows: () -> Rows) {
        self.rows = rows()
        self.columns = columns()
        selected = { _ in false }
        select = { _ in }
    }
    public init(selection: Binding<Value.ID?>, @TableColumnBuilder<Value, Never> columns: () -> Columns,
                @TableRowBuilder<Value> rows: () -> Rows) {
        self.rows = rows()
        self.columns = columns()
        selected = { selection.wrappedValue == $0 }
        select = { selection.wrappedValue = $0 }
    }
    public init(selection: Binding<Set<Value.ID>>, @TableColumnBuilder<Value, Never> columns: () -> Columns,
                @TableRowBuilder<Value> rows: () -> Rows) {
        self.rows = rows()
        self.columns = columns()
        selected = { selection.wrappedValue.contains($0) }
        select = { selection.wrappedValue = [$0] }
    }
}

// ---- styles ----------------------------------------------------------------------

/// How a table draws its rows and lines.
public protocol TableStyle {}
public struct AutomaticTableStyle: TableStyle { public init() {} }
extension TableStyle where Self == AutomaticTableStyle { public static var automatic: AutomaticTableStyle { .init() } }
public struct InsetTableStyle: TableStyle { public init() {} }
extension TableStyle where Self == InsetTableStyle { public static var inset: InsetTableStyle { .init() } }
/// A table with a border round it.
public struct BorderedTableStyle: TableStyle { public init() {} }
extension TableStyle where Self == BorderedTableStyle { public static var bordered: BorderedTableStyle { .init() } }

extension View {
    public func tableStyle<S: TableStyle>(_ style: S) -> some View { _wrap { n, _ in n } }
}
