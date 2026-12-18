import Foundation

public struct Format: Sendable {
    let calendar: Calendar

    public init(calendar: Calendar) {
        self.calendar = calendar
    }

    static func json(_ value: Value) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(value), let text = String(data: data, encoding: .utf8) else {
            return "null"
        }
        return text
    }

    func date(_ date: Date?) -> Value {
        guard let date else { return .null }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = calendar.timeZone
        return .string(formatter.string(from: date))
    }

    static func text(_ text: String?) -> Value { text.map(Value.string) ?? .null }

    static func strings(_ texts: [String]) -> Value { .array(texts.map(Value.string)) }

    static func allowed(_ flags: [String: Bool]) -> Value {
        .array(flags.filter(\.value).keys.sorted().map(Value.string))
    }

    static func rounded(_ number: Double, decimals: Int) -> Value {
        let factor = pow(10.0, Double(decimals))
        return .double((number * factor).rounded() / factor)
    }

    func name(_ asset: AssetRecord) -> String { Naming.asset(asset, calendar: calendar) }

    static let unnamed = "no object with this identifier is visible to this call"

    func value(_ location: LocationRecord?) -> Value {
        guard let location else { return .null }
        return [
            "latitude": Self.rounded(location.latitude, decimals: 6),
            "longitude": Self.rounded(location.longitude, decimals: 6),
            "altitude": Self.rounded(location.altitude, decimals: 1),
            "horizontalAccuracy": Self.rounded(location.horizontalAccuracy, decimals: 1),
            "verticalAccuracy": Self.rounded(location.verticalAccuracy, decimals: 1), "timestamp": date(location.timestamp),
        ]
    }

    func fields(_ asset: AssetRecord) -> [String: Value] {
        [
            "name": .string(name(asset)), "localIdentifier": .string(asset.localIdentifier),
            "mediaType": .string(asset.mediaType),
            "mediaSubtypes": Self.strings(asset.mediaSubtypes),
            "playbackStyle": .string(asset.playbackStyle),
            "playbackVariation": .string(asset.playbackVariation),
            "contentType": Self.text(asset.contentType), "pixelWidth": .int(asset.pixelWidth),
            "pixelHeight": .int(asset.pixelHeight), "creationDate": date(asset.creationDate),
            "modificationDate": date(asset.modificationDate), "addedDate": date(asset.addedDate),
            "location": value(asset.location), "duration": Self.rounded(asset.duration, decimals: 3),
            "isHidden": .bool(asset.isHidden), "isFavorite": .bool(asset.isFavorite),
            "rating": .int(asset.rating), "burstIdentifier": Self.text(asset.burstIdentifier),
            "burstSelectionTypes": Self.strings(asset.burstSelectionTypes),
            "representsBurst": .bool(asset.representsBurst),
            "sourceType": Self.strings(asset.sourceType), "hasAdjustments": .bool(asset.hasAdjustments),
            "adjustmentFormatIdentifier": Self.text(asset.adjustmentFormatIdentifier),
            "originalResourceChoice": .string(asset.originalResourceChoice),
            "adjustmentsState": .string(asset.adjustmentsState),
            "adjustmentTimestamp": date(asset.adjustmentTimestamp),
        ]
    }

    func value(_ asset: AssetRecord) -> Value { .object(fields(asset)) }

    static func value(_ resource: ResourceRecord) -> Value {
        [
            "type": .string(resource.type), "filename": text(resource.filename),
            "contentType": .string(resource.contentType), "pixelWidth": .int(resource.pixelWidth),
            "pixelHeight": .int(resource.pixelHeight),
            "dataSize": resource.dataSize.map(Value.int) ?? .null,
        ]
    }

    func value(_ collection: CollectionRecord) -> Value {
        var fields: [String: Value] = [
            "name": .string(Naming.collection(collection)), "localIdentifier": .string(collection.localIdentifier),
            "class": .string(collection.kind), "localizedTitle": Self.text(collection.localizedTitle),
            "canContainAssets": .bool(collection.canContainAssets),
            "canContainCollections": .bool(collection.canContainCollections),
            "modificationDate": date(collection.modificationDate),
            "allowedEditOperations": Self.allowed(collection.allowedEditOperations),
        ]
        if collection.kind == CollectionRecord.assetCollectionKind {
            fields["assetCollectionType"] = Self.text(collection.assetCollectionType)
            fields["assetCollectionSubtype"] = Self.text(collection.assetCollectionSubtype)
            fields["estimatedAssetCount"] = collection.estimatedAssetCount.map(Value.int) ?? .null
        } else {
            fields["collectionListType"] = Self.text(collection.collectionListType)
            fields["collectionListSubtype"] = Self.text(collection.collectionListSubtype)
        }
        return .object(fields)
    }

    func rows(_ assets: [AssetRecord]) -> String {
        Self.json(.array(assets.map(value)))
    }

    func rows(_ collections: [CollectionRecord]) -> String {
        Self.json(.array(collections.map(value)))
    }

    func detail(_ detail: AssetDetail, albums: [CollectionRecord]) -> String {
        var fields = self.fields(detail.asset)
        fields["originalFilename"] = Self.text(detail.asset.originalFilename)
        fields["caption"] = Self.text(detail.caption)
        fields["keywords"] = Self.strings(detail.keywords)
        fields["resources"] = .array(detail.resources.map(Self.value))
        fields["allowedEditOperations"] = Self.allowed(detail.allowedEditOperations)
        fields["albumsTotal"] = .int(detail.albumsTotal)
        fields["albums"] = .array(albums.map(value))
        return Self.json(.object(fields))
    }

    static func failure(_ failure: FailureRecord?) -> Value {
        guard let failure else { return .null }
        return ["domain": .string(failure.domain), "code": .int(failure.code), "name": text(failure.name)]
    }

    func mappings(_ mappings: [IdentifierMapping], names: [String: String]) -> String {
        Self.json(
            .array(
                mappings.map { mapping in
                    [
                        "requested": .string(mapping.requested),
                        "localIdentifier": Self.text(mapping.localIdentifier),
                        "name": mapping.localIdentifier.map { .string(names[$0] ?? Self.unnamed) } ?? .null,
                        "cloudIdentifier": Self.text(mapping.cloudIdentifier),
                        "matchingLocalIdentifiers": Self.strings(mapping.matchingLocalIdentifiers),
                        "error": Self.failure(mapping.failure),
                    ]
                }))
    }

    func changes(_ batch: ChangeBatch, names: [String: String]) -> String {
        func named(_ identifiers: [String]) -> Value {
            .array(
                identifiers.map {
                    ["localIdentifier": .string($0), "name": names[$0].map(Value.string) ?? .null]
                })
        }
        return Self.json(
            [
                "currentChangeToken": .string(batch.currentChangeToken),
                "continueFrom": Self.text(batch.continueFrom),
                "changes": .array(
                    batch.changes.map { change in
                        [
                            "objectType": .string(change.objectType),
                            "inserted": named(change.inserted),
                            "updated": named(change.updated),
                            "deleted": named(change.deleted),
                            "insertedTotal": .int(change.insertedTotal),
                            "updatedTotal": .int(change.updatedTotal),
                            "deletedTotal": .int(change.deletedTotal),
                        ]
                    }),
            ])
    }

    func deletion(_ deletion: FolderDeletion) -> String {
        Self.json(
            [
                "removedFolder": value(deletion.folder),
                "removedDescendantsTotal": .int(deletion.descendantsTotal),
                "removedDescendants": .array(deletion.descendants.map(value)),
            ])
    }
}
