import Foundation

public struct ChangeRecord: Sendable, Equatable {
    public var changeToken: String
    public var objectType: String
    public var inserted: [LibraryObject]
    public var updated: [LibraryObject]
    public var deletedCollections: [String]
    public var insertedTotal: Int
    public var updatedTotal: Int
    public var deletedCollectionsTotal: Int

    static let assetType = "asset"

    init?<Found>(
        changeToken: String, objectType: String, inserted: Set<String>, updated: Set<String>, deleted: Set<String>,
        limit: Int, fetch: ([String]) -> [String: Found], record: (Found) -> LibraryObject
    ) {
        let fetched = fetch(inserted.union(updated).sorted())
        let inserted = inserted.sorted().compactMap { fetched[$0] }
        let updated = updated.sorted().compactMap { fetched[$0] }
        let deletedCollections = objectType == Self.assetType ? [] : deleted.sorted()
        guard !(inserted.isEmpty && updated.isEmpty && deletedCollections.isEmpty) else { return nil }

        self.changeToken = changeToken
        self.objectType = objectType
        self.inserted = inserted.prefix(limit).map(record)
        self.updated = updated.prefix(limit - self.inserted.count).map(record)
        self.deletedCollections = Array(deletedCollections.prefix(limit - self.inserted.count - self.updated.count))
        self.insertedTotal = inserted.count
        self.updatedTotal = updated.count
        self.deletedCollectionsTotal = deletedCollections.count
    }

    var identifierCount: Int { inserted.count + updated.count + deletedCollections.count }

    public var isCut: Bool { insertedTotal + updatedTotal + deletedCollectionsTotal > identifierCount }
}

public struct ChangeBatch: Sendable, Equatable {
    public var changes: [ChangeRecord] = []
    public var moreChangesExist = false
    public var continueFrom: String?
    public var currentChangeToken: String

    public init(currentChangeToken: String) {
        self.currentChangeToken = currentChangeToken
    }

    init<Change>(
        reading changes: some Sequence<Change>, identifierLimit: Int, currentChangeToken: String,
        read: (Change, _ remaining: Int) throws -> (changeToken: String, record: ChangeRecord?)
    ) rethrows {
        self.init(currentChangeToken: currentChangeToken)
        var remaining = identifierLimit
        var lastRead: String?
        for change in changes {
            if remaining > 0 {
                let (changeToken, record) = try read(change, remaining)
                if lastRead == nil || record?.isCut != true {
                    lastRead = changeToken
                    if let record { self.changes.append(record) }
                    remaining -= max(1, record?.identifierCount ?? 0)
                    continue
                }
            }
            moreChangesExist = true
            continueFrom = lastRead
            return
        }
    }
}
