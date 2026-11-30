// Taken from the Swift project (stdlib/public/core/EnumeratedSequence.swift,
// tag swift-6.2-RELEASE), under the Apache License 2.0 with the Runtime
// Library Exception (swift.org/LICENSE.txt). Swift 6.2 made enumerated()
// a collection when its base is one (SE-0459), and apps built with it use
// that, so Ferry (freemac 1.282) adds this part to the 6.1.3 standard
// library it builds (swift/build-runtime.sh). Unchanged from line 101 on.
//
//===----------------------------------------------------------------------===//
//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2014 - 2025 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for the list of Swift project authors
//
//===----------------------------------------------------------------------===//

@available(SwiftStdlib 6.2, *)
extension EnumeratedSequence: Collection where Base: Collection {
  @available(SwiftStdlib 6.2, *)
  @frozen
  public struct Index {
    /// The position in the underlying collection.
    public let base: Base.Index

    /// The offset corresponding to this index when `base` is not the end index,
    /// `0` otherwise.
    @usableFromInline
    let _offset: Int

    @available(SwiftStdlib 6.2, *)
    @_alwaysEmitIntoClient
    init(base: Base.Index, offset: Int) {
      self.base = base
      self._offset = offset
    }
  }

  @available(SwiftStdlib 6.2, *)
  @_alwaysEmitIntoClient
  public var startIndex: Index {
    Index(base: _base.startIndex, offset: 0)
  }

  @available(SwiftStdlib 6.2, *)
  @_alwaysEmitIntoClient
  public var endIndex: Index {
    Index(base: _base.endIndex, offset: 0)
  }

  @available(SwiftStdlib 6.2, *)
  @_alwaysEmitIntoClient
  public var count: Int {
    _base.count
  }

  @available(SwiftStdlib 6.2, *)
  @_alwaysEmitIntoClient
  public var isEmpty: Bool {
    _base.isEmpty
  }

  /// Returns the offset corresponding to `index`.
  ///
  /// - Complexity: O(*n*) if `index == endIndex` and `Base` does not conform to
  ///   `RandomAccessCollection`, O(1) otherwise.
  @available(SwiftStdlib 6.2, *)
  @_alwaysEmitIntoClient
  func _offset(of index: Index) -> Int {
    index.base == _base.endIndex ? _base.count : index._offset
  }

  @available(SwiftStdlib 6.2, *)
  @_alwaysEmitIntoClient
  public func distance(from start: Index, to end: Index) -> Int {
    if start.base == _base.endIndex || end.base == _base.endIndex {
      return _base.distance(from: start.base, to: end.base)
    } else {
      return end._offset - start._offset
    }
  }

  @available(SwiftStdlib 6.2, *)
  @_alwaysEmitIntoClient
  public func index(after index: Index) -> Index {
    Index(base: _base.index(after: index.base), offset: index._offset + 1)
  }

  @available(SwiftStdlib 6.2, *)
  @_alwaysEmitIntoClient
  public func index(_ i: Index, offsetBy distance: Int) -> Index {
    let index = _base.index(i.base, offsetBy: distance)
    let offset = distance >= 0 ? i._offset : _offset(of: i)
    return Index(base: index, offset: offset + distance)
  }

  @available(SwiftStdlib 6.2, *)
  @_alwaysEmitIntoClient
  public func index(
    _ i: Index,
    offsetBy distance: Int,
    limitedBy limit: Index
  ) -> Index? {
    guard let index = _base.index(
      i.base,
      offsetBy: distance,
      limitedBy: limit.base
    ) else {
      return nil
    }

    let offset = distance >= 0 ? i._offset : _offset(of: i)
    return Index(base: index, offset: offset + distance)
  }

  @available(SwiftStdlib 6.2, *)
  @_alwaysEmitIntoClient
  public subscript(_ position: Index) -> Element {
    _precondition(
      _base.startIndex <= position.base && position.base < _base.endIndex,
      "Index out of bounds"
    )

    return (position._offset, _base[position.base])
  }
}

@available(SwiftStdlib 6.2, *)
extension EnumeratedSequence.Index: Comparable {
  @available(SwiftStdlib 6.2, *)
  @_alwaysEmitIntoClient
  public static func ==(lhs: Self, rhs: Self) -> Bool {
    lhs.base == rhs.base
  }

  @available(SwiftStdlib 6.2, *)
  @_alwaysEmitIntoClient
  public static func <(lhs: Self, rhs: Self) -> Bool {
    lhs.base < rhs.base
  }
}

@available(SwiftStdlib 6.2, *)
extension EnumeratedSequence: BidirectionalCollection where Base: BidirectionalCollection & RandomAccessCollection {
  @available(SwiftStdlib 6.2, *)
  @_alwaysEmitIntoClient
  public func index(before index: Index) -> Index {
    Index(base: _base.index(before: index.base), offset: _offset(of: index) - 1)
  }
}

@available(SwiftStdlib 6.2, *)
extension EnumeratedSequence: RandomAccessCollection where Base: RandomAccessCollection {}
