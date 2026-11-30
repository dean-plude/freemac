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

/// One column of a table: its title and what each row shows in it.
struct _TableColumnPart {
    let title: String
    let cell: (Any) -> AnyView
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
    public var tableColumnBody: Never { fatalError() }
}

extension TableColumn: _TableColumns {
    var _parts: [_TableColumnPart] {
        let content = self.content
        return [_TableColumnPart(title: title, cell: { AnyView(content($0 as! RowValue)) })]
    }
}

extension TableColumn where Sort == Never, Label == Text {
    public init<S>(_ title: S, content: @escaping (RowValue) -> Content) where S: StringProtocol {
        self.title = String(title)
        self.content = content
    }
    public init(_ titleKey: LocalizedStringKey, content: @escaping (RowValue) -> Content) {
        self.title = Text(titleKey).string
        self.content = content
    }
}

extension TableColumn where Sort == Never, Content == Text, Label == Text {
    public init<S>(_ title: S, value: KeyPath<RowValue, String>) where S: StringProtocol {
        self.title = String(title)
        self.content = { Text($0[keyPath: value]) }
    }
    public init(_ titleKey: LocalizedStringKey, value: KeyPath<RowValue, String>) {
        self.title = Text(titleKey).string
        self.content = { Text($0[keyPath: value]) }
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
    @_alwaysEmitIntoClient public static func buildBlock<C0, C1>(_ c0: C0, _ c1: C1) -> TupleTableColumnContent<RowValue, Sort, (C0, C1)>
        where C0: TableColumnContent, C1: TableColumnContent,
              RowValue == C0.TableRowValue, Sort == C0.TableColumnSortComparator,
              RowValue == C1.TableRowValue, Sort == C1.TableColumnSortComparator {
        TupleTableColumnContent((c0, c1))
    }
    @_alwaysEmitIntoClient public static func buildBlock<C0, C1, C2>(_ c0: C0, _ c1: C1, _ c2: C2)
        -> TupleTableColumnContent<RowValue, Sort, (C0, C1, C2)>
        where C0: TableColumnContent, C1: TableColumnContent, C2: TableColumnContent,
              RowValue == C0.TableRowValue, Sort == C0.TableColumnSortComparator,
              RowValue == C1.TableRowValue, Sort == C1.TableColumnSortComparator,
              RowValue == C2.TableRowValue, Sort == C2.TableColumnSortComparator {
        TupleTableColumnContent((c0, c1, c2))
    }
    @_alwaysEmitIntoClient public static func buildBlock<C0, C1, C2, C3>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3)
        -> TupleTableColumnContent<RowValue, Sort, (C0, C1, C2, C3)>
        where C0: TableColumnContent, C1: TableColumnContent, C2: TableColumnContent, C3: TableColumnContent,
              RowValue == C0.TableRowValue, Sort == C0.TableColumnSortComparator,
              RowValue == C1.TableRowValue, Sort == C1.TableColumnSortComparator,
              RowValue == C2.TableRowValue, Sort == C2.TableColumnSortComparator,
              RowValue == C3.TableRowValue, Sort == C3.TableColumnSortComparator {
        TupleTableColumnContent((c0, c1, c2, c3))
    }
    @_alwaysEmitIntoClient public static func buildBlock<C0, C1, C2, C3, C4>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4)
        -> TupleTableColumnContent<RowValue, Sort, (C0, C1, C2, C3, C4)>
        where C0: TableColumnContent, C1: TableColumnContent, C2: TableColumnContent, C3: TableColumnContent,
              C4: TableColumnContent,
              RowValue == C0.TableRowValue, Sort == C0.TableColumnSortComparator,
              RowValue == C1.TableRowValue, Sort == C1.TableColumnSortComparator,
              RowValue == C2.TableRowValue, Sort == C2.TableColumnSortComparator,
              RowValue == C3.TableRowValue, Sort == C3.TableColumnSortComparator,
              RowValue == C4.TableRowValue, Sort == C4.TableColumnSortComparator {
        TupleTableColumnContent((c0, c1, c2, c3, c4))
    }
}

// ---- the table -----------------------------------------------------------------

public struct Table<Value, Rows, Columns>: View
    where Value == Rows.TableRowValue, Rows: TableRowContent, Columns: TableColumnContent,
          Rows.TableRowValue == Columns.TableRowValue {
    let rows: [Value]
    let columns: Columns
    let selected: (Value.ID) -> Bool
    let select: (Value.ID) -> Void

    public var body: some View {
        let parts = (columns as? _TableColumns)?._parts ?? []
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                ForEach(0..<parts.count, id: \.self) { i in
                    Text(parts[i].title).fontWeight(.semibold).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 4)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(0..<rows.count, id: \.self) { r in
                        let row = rows[r]
                        HStack(spacing: 8) {
                            ForEach(0..<parts.count, id: \.self) { i in
                                parts[i].cell(row).frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(selected(row.id) ? Color.accentColor.opacity(0.25) : Color.clear)
                        .onTapGesture { select(row.id) }
                    }
                }
            }
        }
    }
}

extension Table {
    public init<Data>(_ data: Data, @TableColumnBuilder<Value, Never> columns: () -> Columns)
        where Rows == TableForEachContent<Data>, Data: RandomAccessCollection, Columns.TableRowValue == Data.Element {
        rows = Array(data)
        self.columns = columns()
        selected = { _ in false }
        select = { _ in }
    }
    public init<Data>(_ data: Data, selection: Binding<Set<Value.ID>>, @TableColumnBuilder<Value, Never> columns: () -> Columns)
        where Rows == TableForEachContent<Data>, Data: RandomAccessCollection, Columns.TableRowValue == Data.Element {
        rows = Array(data)
        self.columns = columns()
        selected = { selection.wrappedValue.contains($0) }
        select = { selection.wrappedValue = [$0] }
    }
    public init<Data>(_ data: Data, selection: Binding<Value.ID?>, @TableColumnBuilder<Value, Never> columns: () -> Columns)
        where Rows == TableForEachContent<Data>, Data: RandomAccessCollection, Columns.TableRowValue == Data.Element {
        rows = Array(data)
        self.columns = columns()
        selected = { selection.wrappedValue == $0 }
        select = { selection.wrappedValue = $0 }
    }
}
