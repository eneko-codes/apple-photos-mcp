import Foundation

extension PhotoTools {

    func list(_ arguments: Arguments, _ session: CallSession) async throws -> ToolReply {
        var query = AssetQuery()
        let collection = try arguments.optionalString("assetCollection")
        let burst = try arguments.optionalString("burstIdentifier")
        let keyAssetsOnly = try arguments.bool("fetchKeyAssets")
        if collection != nil, burst != nil {
            throw ToolError.conflictingArguments("Give assetCollection or burstIdentifier, not both.")
        }
        if keyAssetsOnly, collection == nil {
            throw ToolError.conflictingArguments("fetchKeyAssets needs assetCollection.")
        }
        if let collection {
            query.source = .collection(collection, keyAssetsOnly: keyAssetsOnly)
        } else if let burst {
            query.source = .burst(burst)
        }
        query.terms = try arguments.terms("predicate", as: AssetKey.self)
        query.sort = try arguments.sort("sortDescriptors", as: AssetKey.self)
        query.includeHiddenAssets = try arguments.bool("includeHiddenAssets")
        query.includeAllBurstAssets = try arguments.bool("includeAllBurstAssets")
        query.includeAssetSourceTypes = try arguments.names("includeAssetSourceTypes", in: PhotoNames.sourceType)
        let page = try arguments.page(
            defaultLimit: Configuration.defaultAssetLimit, limits: Configuration.assetLimitRange)
        if let text = try arguments.optionalString("query") {
            guard text.count <= Configuration.queryWidth else {
                throw ToolError.badArgument(name: "query", reason: "it is longer than \(Configuration.queryWidth) characters")
            }
            return try await search(text, query: query, page: page, arguments: arguments, session)
        }
        let found = try await session.reading.assets(query, limit: page.limit, offset: page.offset)
        return pagedReply(
            found, offset: page.offset, things: "assets", notices: session.notes + arguments.notices,
            render: format.rows, object: object)
    }

    func search(
        _ text: String, query: AssetQuery, page: (limit: Int, offset: Int), arguments: Arguments, _ session: CallSession
    ) async throws -> ToolReply {
        let result = try await session.reading.searchAssets(
            query, text: text, limit: page.limit, offset: page.offset, ceiling: Configuration.textSearchCeiling,
            budget: Configuration.textSearchBudget)
        var scanNotices: [String] = []
        let complete = result.stop == .end || result.stop == .enough
        if !complete {
            let narrowBy = continuation(query: query, last: result.lastExaminedDate)
            scanNotices.append(
                result.stop == .ceiling
                    ? Notice.scanStopped(after: result.examined, things: "assets", narrowBy: narrowBy)
                    : Notice.partial(after: result.examined, things: "assets", narrowBy: narrowBy))
            scanNotices.append("The \(result.matches) matching assets found so far were counted among the \(result.examined) examined only; no total is known.")
        }
        let filterNotice = "query is this server's own text filter, not PhotoKit's: it reads caption, keywords and originalFilename, ignoring case and diacritics."
        let fitted = fit(result.rows.count) { size in
            let shown = Array(result.rows.prefix(size))
            var notices = session.notes + arguments.notices + scanNotices
            let cut = size < result.rows.count
            if complete {
                let total: Int? = result.stop == .end && !cut ? result.matches : nil
                if let position = Notice.page(offset: page.offset, count: shown.count, total: total, things: "matching assets"),
                    result.stop == .enough || cut || total != nil
                {
                    notices.append(position)
                }
            } else if cut {
                notices.append("Showing the matches \(page.offset + 1)–\(page.offset + shown.count) of the \(result.matches) found so far; pass offset=\(page.offset + shown.count) for the rest of them.")
            }
            notices.append(filterNotice)
            return ToolStandard.withNotices(notices, format.rows(shown))
        }
        return ToolReply(fitted.text, objects: result.rows.prefix(fitted.size).map(object))
    }

    func continuation(query: AssetQuery, last: Date?) -> String {
        if query.sort.isEmpty, !query.isNaturalOrder, let last,
            let iso = format.date(Date(timeIntervalSince1970: last.timeIntervalSince1970.rounded(.up))).stringValue
        {
            return "predicate, adding to your own terms {\"key\":\"creationDate\",\"operator\":\"lessThanOrEqual\",\"value\":\"\(iso)\"} and starting again at offset 0 (assets created at that very second are examined again)"
        }
        return "predicate or assetCollection, so that fewer than \(Configuration.textSearchCeiling) assets are left to examine, and start again at offset 0"
    }

    func get(_ arguments: Arguments, _ session: CallSession) async throws -> ToolReply {
        let identifier = try arguments.requiredString("localIdentifier")
        let hidden = try arguments.bool("includeHiddenAssets")
        let albums = try arguments.page(
            defaultLimit: Configuration.defaultAlbumsPerAsset, limits: Configuration.albumsPerAssetRange)
        let window = try arguments.window()
        let detail = try await session.reading.detail(
            of: identifier, includeHiddenAssets: hidden, albumLimit: albums.limit, albumOffset: albums.offset)
        var notices = session.notes + arguments.notices
        if let position = Notice.page(
            offset: albums.offset, count: detail.albums.count, total: detail.albumsTotal, things: "albums")
        {
            notices.append(position)
        }
        let text = ToolStandard.fitting(window.maxCharacters) { size in
            let record = format.detail(detail, albums: detail.albums)
            let part = ToolStandard.window(of: record, characterOffset: window.characterOffset, maxCharacters: size)
            return ToolStandard.withNotices(notices + [part.notice].compactMap { $0 }, part.text)
        }
        return ToolReply(text, objects: [object(detail.asset)])
    }

    func getImage(_ arguments: Arguments, _ session: CallSession) async throws -> ToolReply {
        let identifier = try arguments.requiredString("localIdentifier")
        let size = try arguments.size("targetSize")
        let hidden = try arguments.bool("includeHiddenAssets")
        let request = ImageRequest(
            localIdentifier: identifier, includeHiddenAssets: hidden,
            width: size.width, height: size.height,
            contentMode: try arguments.optionalName("contentMode", in: PhotoNames.contentMode) ?? "aspectFit",
            version: try arguments.optionalName("version", in: PhotoNames.imageVersion) ?? "current",
            normalizedCropRect: try arguments.cropRect("normalizedCropRect"),
            isNetworkAccessAllowed: try arguments.bool("isNetworkAccessAllowed"))
        let known = try await requireAsset(identifier, hidden: hidden, session)
        concerning([object(known)])
        let image = try await session.reading.image(request)
        let summary = "\(format.name(known)): \(image.pixelWidth)×\(image.pixelHeight) pixels, \(image.mimeType), \(image.data.count) bytes."
        var notices = session.notes + arguments.notices
        if image.scaledDown {
            notices.append("The image was scaled down to \(image.pixelWidth)×\(image.pixelHeight) pixels to fit \(Configuration.imageSizeRange.upperBound) pixels a side and \(Configuration.imageByteLimit) bytes.")
        }
        if image.degraded {
            notices.append("Photos delivered only a lower-quality version of this image. The full version may be in iCloud: pass isNetworkAccessAllowed=true to download it.")
        }
        return ToolReply(
            content: [
                .text(ToolStandard.withNotices(notices, summary)),
                .image(data: image.data.base64EncodedString(), mimeType: image.mimeType),
            ], objects: [object(known)])
    }

    func requireAsset(_ identifier: String, hidden: Bool, _ session: CallSession) async throws -> AssetRecord {
        guard let record = try await session.reading.assetRecords([identifier], includeHiddenAssets: hidden).first else {
            throw ToolError.assetNotFound(identifier)
        }
        return record
    }

    func requireAssets(_ identifiers: [String], hidden: Bool, _ session: CallSession) async throws -> [AssetRecord] {
        let found = try await session.reading.assetRecords(identifiers, includeHiddenAssets: hidden)
        let present = Set(found.map(\.localIdentifier))
        let missing = identifiers.filter { !present.contains($0) }
        guard missing.isEmpty else {
            throw identifiers.count == 1 ? ToolError.assetNotFound(missing[0]) : ToolError.assetsNotFound(missing)
        }
        return identifiers.compactMap { identifier in found.first { $0.localIdentifier == identifier } }
    }

    func listAlbums(_ arguments: Arguments, _ session: CallSession) async throws -> ToolReply {
        var query = AlbumQuery()
        query.assetCollectionType =
            try arguments.optionalName("assetCollectionType", in: PhotoNames.assetCollectionType) ?? "album"
        query.assetCollectionSubtype =
            try arguments.optionalName("assetCollectionSubtype", in: PhotoNames.assetCollectionSubtype) ?? "any"
        let identifiers = try arguments.identifiers("localIdentifiers", required: false)
        query.localIdentifiers = identifiers.isEmpty ? nil : identifiers
        query.terms = try arguments.terms("predicate", as: AlbumKey.self)
        query.sort = try arguments.sort("sortDescriptors", as: AlbumKey.self)
        let page = try arguments.page(
            defaultLimit: Configuration.defaultCollectionLimit, limits: Configuration.collectionLimitRange)
        let found = try await session.reading.albums(query, limit: page.limit, offset: page.offset)
        return pagedReply(
            found, offset: page.offset, things: "albums", notices: session.notes + arguments.notices,
            render: format.rows, object: object)
    }

    func listFolders(_ arguments: Arguments, _ session: CallSession) async throws -> ToolReply {
        let list = try arguments.optionalString("collectionList")
        let type = try arguments.optionalName("collectionListType", in: PhotoNames.collectionListType)
        let subtype = try arguments.optionalName("collectionListSubtype", in: PhotoNames.collectionListSubtype)
        if list != nil, type != nil {
            throw ToolError.conflictingArguments("Give collectionList or collectionListType, not both.")
        }
        if subtype != nil, type == nil {
            throw ToolError.conflictingArguments("collectionListSubtype needs collectionListType.")
        }
        let listing: CollectionListing =
            if let list { .children(of: list) } else if let type { .lists(type: type, subtype: subtype ?? "any") } else { .topLevel }
        let page = try arguments.page(
            defaultLimit: Configuration.defaultCollectionLimit, limits: Configuration.collectionLimitRange)
        let found = try await session.reading.collections(listing, limit: page.limit, offset: page.offset)
        return pagedReply(
            found, offset: page.offset, things: "collections", notices: session.notes + arguments.notices,
            render: format.rows, object: object)
    }

    func names(of identifiers: [String], assets includeAssets: Bool, hidden: Bool, _ session: CallSession) async throws
        -> [String: String]
    {
        guard !identifiers.isEmpty else { return [:] }
        var names: [String: String] = [:]
        if includeAssets {
            for record in try await session.reading.assetRecords(identifiers, includeHiddenAssets: hidden) {
                names[record.localIdentifier] = format.name(record)
            }
        } else {
            for record in try await session.reading.collectionRecords(identifiers) {
                names[record.localIdentifier] = Naming.collection(record)
            }
        }
        return names
    }

    func mapIdentifiers(_ arguments: Arguments, _ session: CallSession) async throws -> ToolReply {
        let local = try arguments.identifiers("localIdentifiers", required: false)
        let cloud = try arguments.identifiers("cloudIdentifiers", required: false)
        let synced = try arguments.bool("syncedOnly")
        guard local.isEmpty != cloud.isEmpty else {
            throw ToolError.conflictingArguments("Give localIdentifiers or cloudIdentifiers, one of them.")
        }
        if synced, cloud.isEmpty {
            throw ToolError.conflictingArguments("syncedOnly applies to cloudIdentifiers.")
        }
        let mappings =
            local.isEmpty
            ? try await session.reading.identifierMappings(forCloudIdentifiers: cloud, syncedOnly: synced)
            : try await session.reading.identifierMappings(forLocalIdentifiers: local)
        let found = mappings.compactMap(\.localIdentifier)
        var names = try await self.names(of: found, assets: true, hidden: false, session)
        names.merge(try await self.names(of: found.filter { names[$0] == nil }, assets: false, hidden: false, session)) { first, _ in first }
        let fitted = fit(mappings.count) { size in
            var notices = session.notes + arguments.notices
            if size < mappings.count {
                notices.append("Showing 1–\(size) of \(mappings.count) mappings. Pass the other identifiers in another call.")
            }
            return ToolStandard.withNotices(notices, format.mappings(Array(mappings.prefix(size)), names: names))
        }
        let touched = mappings.prefix(fitted.size).compactMap { mapping in
            mapping.localIdentifier.map {
                TouchedObject(name: names[$0] ?? Format.unnamed, identifier: $0)
            }
        }
        return ToolReply(fitted.text, objects: touched)
    }

    func listChanges(_ arguments: Arguments, _ session: CallSession) async throws -> ToolReply {
        let token = try arguments.optionalString("changeToken")
        let objectType = try arguments.optionalName("objectType", in: PhotoNames.objectType) ?? "asset"
        let budget = try arguments.int(
            "limit", default: Configuration.defaultChangeIdentifierLimit,
            in: Configuration.changeIdentifierLimitRange)
        let hidden = try arguments.bool("includeHiddenAssets")
        guard let token else {
            let current = try await session.reading.currentChangeToken()
            let batch = ChangeBatch(changes: [], moreChangesExist: false, continueFrom: nil, currentChangeToken: current)
            return ToolReply(
                ToolStandard.withNotices(
                    session.notes + arguments.notices + ["This is the current change token; pass it as changeToken later to read what changed after now."],
                    format.changes(batch, names: [:])),
                objects: [])
        }
        let batch = try await session.reading.changes(
            since: token, objectType: objectType, identifierLimit: budget, includeHiddenAssets: hidden)
        let present = Set(batch.changes.flatMap { $0.inserted + $0.updated })
        let names = try await self.names(
            of: Array(present).sorted(), assets: objectType == "asset", hidden: hidden, session)
        let fitted = fit(batch.changes.count) { size in
            var shown = batch
            var notices = session.notes + arguments.notices
            if size < batch.changes.count {
                shown.changes = Array(batch.changes.prefix(size))
                shown.moreChangesExist = true
                shown.continueFrom = shown.changes.last?.changeToken
            }
            if shown.moreChangesExist, let next = shown.continueFrom {
                notices.append("More changes exist. Pass changeToken=continueFrom (\(next.count) characters) for the next ones.")
            }
            if shown.changes.contains(where: \.isCut) {
                notices.append("A change holds more identifiers than limit allows and its lists are cut; its totals are given. Read the current state with photos_list.")
            }
            return ToolStandard.withNotices(notices, format.changes(shown, names: names))
        }
        let touched = batch.changes.prefix(fitted.size).flatMap { $0.inserted + $0.updated }.map {
            TouchedObject(name: names[$0] ?? Format.unnamed, identifier: $0)
        }
        return ToolReply(fitted.text, objects: touched)
    }
}
