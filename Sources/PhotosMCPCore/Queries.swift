import Foundation

public enum PredicateOperator: String, Sendable, CaseIterable {
    case equal, notEqual, lessThan, lessThanOrEqual, greaterThan, greaterThanOrEqual
    case `in`, hasAnyOf, hasNoneOf
}

public enum OperandKind: Sendable {
    case text, date, number, integer, flag, mediaType, mediaSubtypes

    var operators: [PredicateOperator] {
        switch self {
        case .text: [.equal, .notEqual, .in]
        case .date: [.equal, .notEqual, .lessThan, .lessThanOrEqual, .greaterThan, .greaterThanOrEqual]
        case .number, .integer:
            [.equal, .notEqual, .lessThan, .lessThanOrEqual, .greaterThan, .greaterThanOrEqual]
        case .flag: [.equal, .notEqual]
        case .mediaType: [.equal, .notEqual, .in]
        case .mediaSubtypes: [.hasAnyOf, .hasNoneOf]
        }
    }
}

public enum Operand: Sendable, Equatable {
    case text(String)
    case texts([String])
    case date(Date)
    case number(Double)
    case integer(Int)
    case flag(Bool)
    case names([String])
}

public protocol QueryKey: RawRepresentable, CaseIterable, Sendable where RawValue == String {
    var kind: OperandKind { get }
}

public enum AssetKey: String, QueryKey {
    case localIdentifier, creationDate, modificationDate, mediaType, mediaSubtypes, duration
    case pixelWidth, pixelHeight, isFavorite, burstIdentifier

    public var kind: OperandKind {
        switch self {
        case .localIdentifier, .burstIdentifier: .text
        case .creationDate, .modificationDate: .date
        case .mediaType: .mediaType
        case .mediaSubtypes: .mediaSubtypes
        case .duration: .number
        case .pixelWidth, .pixelHeight: .integer
        case .isFavorite: .flag
        }
    }
}

public enum AlbumKey: String, QueryKey {
    case localIdentifier, localizedTitle

    public var kind: OperandKind {
        switch self {
        case .localIdentifier, .localizedTitle: .text
        }
    }
}

public struct Term<Key: QueryKey>: Sendable {
    public let key: Key
    public let predicateOperator: PredicateOperator
    public let operand: Operand

    public init(key: Key, predicateOperator: PredicateOperator, operand: Operand) {
        self.key = key
        self.predicateOperator = predicateOperator
        self.operand = operand
    }
}

public struct SortKey<Key: QueryKey>: Sendable {
    public let key: Key
    public let ascending: Bool

    public init(key: Key, ascending: Bool) {
        self.key = key
        self.ascending = ascending
    }
}

public enum AssetSource: Sendable, Equatable {
    case library
    case collection(String, keyAssetsOnly: Bool)
    case burst(String)
}

public struct AssetQuery: Sendable {
    public var source: AssetSource = .library
    public var terms: [Term<AssetKey>] = []
    public var sort: [SortKey<AssetKey>] = []
    public var includeAllBurstAssets = false
    public var includeAssetSourceTypes: [String] = []

    public init() {}

    public var isNaturalOrder: Bool {
        if case .collection = source { return sort.isEmpty }
        return false
    }

    var effectiveSort: [SortKey<AssetKey>] {
        sort.isEmpty ? [SortKey(key: .creationDate, ascending: false)] : sort
    }
}

public struct AlbumQuery: Sendable {
    public var assetCollectionType = "album"
    public var assetCollectionSubtype = "any"
    public var localIdentifiers: [String]?
    public var terms: [Term<AlbumKey>] = []
    public var sort: [SortKey<AlbumKey>] = []

    public init() {}
}

public enum CollectionListing: Sendable, Equatable {
    case topLevel
    case children(of: String)
    case lists(type: String, subtype: String)
}

public struct PhotoPage<Row: Sendable>: Sendable {
    public let rows: [Row]
    public let total: Int

    public init(rows: [Row], total: Int) {
        self.rows = rows
        self.total = total
    }
}
