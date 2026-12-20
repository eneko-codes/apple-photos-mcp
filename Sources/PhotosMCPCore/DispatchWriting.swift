import Foundation

extension PhotoTools {

    func exportResource(_ arguments: Arguments, _ session: CallSession) async throws -> ToolReply {
        let identifier = try arguments.requiredString("localIdentifier")
        let hidden = try arguments.bool("includeHiddenAssets")
        let requestedType = try arguments.optionalName("type", in: PhotoNames.resourceType)
        let requestedName = try arguments.optionalString("filename")
        let network = try arguments.bool("isNetworkAccessAllowed")
        let asset = try await requireAsset(identifier, hidden: hidden, session)
        concerning([object(asset)])
        let resources = try await session.reading.resources(of: identifier, includeHiddenAssets: hidden)
        let available = resources.map(\.type)
        let type = requestedType ?? ["photo", "video", "audio"].first(where: available.contains) ?? available.first
        guard let type, let resource = resources.first(where: { $0.type == type }) else {
            throw ToolError.resourceNotFound(type: requestedType ?? "photo", available: available)
        }
        let name = try Self.fileName(requested: requestedName, resource: resource, identifier: identifier)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: downloads.path, isDirectory: &isDirectory), isDirectory.boolValue
        else { throw ToolError.downloadsUnavailable }
        let stagingParent = downloads.url.appendingPathComponent(Configuration.stagingFolderName, isDirectory: true)
        Self.removeStaleStaging(in: stagingParent)
        let staging = try Self.makeStaging(in: stagingParent)
        defer {
            try? FileManager.default.removeItem(at: staging)
            rmdir(stagingParent.path)
        }
        let exported = try await session.reading.exportResource(
            of: identifier, includeHiddenAssets: hidden, type: type, to: staging.appendingPathComponent(name),
            isNetworkAccessAllowed: network)
        try Task.checkCancellation()
        let placed = try Self.publish(URL(fileURLWithPath: exported.path), name: name, in: downloads.url)
        var notices = session.notes + arguments.notices
        if (requestedName ?? resource.filename) != name {
            notices.append("The file name was changed to \"\(ToolStandard.echo(name))\": a name holds no slash, colon, control character or leading dot.")
        }
        let text = ToolStandard.withNotices(
            notices,
            Format.json(
                [
                    "asset": .string(format.name(asset)),
                    "path": .string(placed.path), "type": .string(resource.type),
                    "contentType": .string(resource.contentType), "dataSize": .int(exported.size),
                ]))
        return ToolReply(text, objects: [object(asset)])
    }

    static func fileName(requested: String?, resource: ResourceRecord, identifier: String) throws -> String {
        func clean(_ name: String) -> String {
            var cleaned = String(
                name.unicodeScalars.map { scalar in
                    "/:".unicodeScalars.contains(scalar) || CharacterSet.controlCharacters.contains(scalar) ? "_" : Character(scalar)
                })
            while cleaned.hasPrefix(".") { cleaned.removeFirst() }
            return cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let requested {
            let cleaned = clean(requested)
            guard !cleaned.isEmpty, cleaned.utf8.count <= Configuration.filenameWidth else {
                throw ToolError.badArgument(name: "filename", reason: "a file name of at most \(Configuration.filenameWidth) bytes was expected")
            }
            return cleaned
        }
        if let own = resource.filename.map(clean), !own.isEmpty, own.utf8.count <= Configuration.filenameWidth { return own }
        return clean(String(identifier.prefix(36))) + "." + (resource.contentType.split(separator: ".").last.map(String.init) ?? "bin")
    }

    static func publish(_ staged: URL, name: String, in folder: URL) throws -> URL {
        let base = (name as NSString).deletingPathExtension
        let pathExtension = (name as NSString).pathExtension
        for number in 1...Configuration.exportNameAttempts {
            let candidate =
                number == 1 ? name : base + " \(number)" + (pathExtension.isEmpty ? "" : "." + pathExtension)
            let target = folder.appendingPathComponent(candidate)
            if link(staged.path, target.path) == 0 { return target }
            guard errno == EEXIST else {
                throw ToolError.storeFailure("the exported file could not be placed in Downloads (error \(errno))")
            }
        }
        throw ToolError.storeFailure("no free name for \"\(ToolStandard.echo(name))\" in Downloads after \(Configuration.exportNameAttempts) tries")
    }

    static func makeStaging(in parent: URL) throws -> URL {
        for _ in 0..<Configuration.stagingAttempts {
            let staging = parent.appendingPathComponent(UUID().uuidString, isDirectory: true)
            if (try? FileManager.default.createDirectory(
                at: staging, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])) != nil
            {
                return staging
            }
        }
        throw ToolError.downloadsUnavailable
    }

    static func removeStaleStaging(in folder: URL) {
        let entries = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey], options: [])) ?? []
        for entry in entries {
            let modified = (try? entry.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            if let modified, Date().timeIntervalSince(modified) > Configuration.stagingMaxAge {
                try? FileManager.default.removeItem(at: entry)
            }
        }
    }

    func createAsset(_ arguments: Arguments, _ session: CallSession) async throws -> ToolReply {
        let resources = try arguments.resources(downloads: downloads)
        let choice = try arguments.optionalName("originalResourceChoice", in: PhotoNames.originalResourceChoice)
        let edits = try arguments.assetEdits()
        let created = try await session.editing.createAsset(
            resources: resources, originalResourceChoice: choice, edits: edits)
        return receipt(arguments, session.notes, format.rows([created]), objects: [object(created)])
    }

    func updateAsset(_ arguments: Arguments, _ session: CallSession) async throws -> ToolReply {
        let identifiers = try arguments.identifiers("localIdentifiers")
        let hidden = try arguments.bool("includeHiddenAssets")
        let edits = try arguments.assetEdits()
        guard !edits.isEmpty else { throw ToolError.nothingToChange }
        let before = try await requireAssets(identifiers, hidden: hidden, session)
        concerning(before.map(object))
        let stored = try await session.editing.updateAssets(identifiers, includeHiddenAssets: hidden, edits: edits)
        try Self.verify(edits, stored: stored, identifiers: identifiers)
        try await verifyText(edits, identifiers: identifiers, session: session)
        return assetsReply(stored, arguments, session.notes, remainder: "The others were changed too; read one with photos_get.")
    }

    static func verify(_ edits: AssetEdits, stored: [AssetRecord], identifiers: [String]) throws {
        guard Set(stored.map(\.localIdentifier)) == Set(identifiers) else {
            throw ToolError.writeNotVerified("not every asset can be read back")
        }
        for asset in stored {
            if let favorite = edits.isFavorite, asset.isFavorite != favorite {
                throw ToolError.writeNotVerified("isFavorite of \(asset.localIdentifier) is \(asset.isFavorite)")
            }
            if let hidden = edits.isHidden, asset.isHidden != hidden {
                throw ToolError.writeNotVerified("isHidden of \(asset.localIdentifier) is \(asset.isHidden)")
            }
            if let rating = edits.rating, asset.rating != rating {
                throw ToolError.writeNotVerified("rating of \(asset.localIdentifier) is \(asset.rating)")
            }
            switch edits.location {
            case .set(let location)?:
                guard let stored = asset.location, abs(stored.latitude - location.latitude) < 0.0001,
                    abs(stored.longitude - location.longitude) < 0.0001
                else { throw ToolError.writeNotVerified("location of \(asset.localIdentifier) differs") }
            case .clear?:
                if asset.location != nil { throw ToolError.writeNotVerified("location of \(asset.localIdentifier) is still set") }
            case nil:
                break
            }
            if let date = edits.creationDate, asset.creationDate != date {
                throw ToolError.writeNotVerified("creationDate of \(asset.localIdentifier) differs")
            }
        }
    }

    func verifyText(_ edits: AssetEdits, identifiers: [String], session: CallSession) async throws {
        guard edits.caption != nil || !edits.addKeywords.isEmpty || !edits.removeKeywords.isEmpty else { return }
        for identifier in identifiers {
            let detail = try await session.reading.detail(
                of: identifier, includeHiddenAssets: true, albumLimit: 1, albumOffset: 0)
            if let caption = edits.caption, (detail.caption ?? "") != caption {
                throw ToolError.writeNotVerified("the caption of \(identifier) differs")
            }
            if let missing = edits.addKeywords.first(where: { !detail.keywords.contains($0) }) {
                throw ToolError.writeNotVerified("\(identifier) does not carry the keyword \"\(ToolStandard.echo(missing))\"")
            }
            if let present = edits.removeKeywords.first(where: { !edits.addKeywords.contains($0) && detail.keywords.contains($0) }) {
                throw ToolError.writeNotVerified("\(identifier) still carries the keyword \"\(ToolStandard.echo(present))\"")
            }
        }
    }

    func editAsset(_ arguments: Arguments, _ session: CallSession) async throws -> ToolReply {
        let path = try downloads.resolve(try arguments.requiredString("fileURL"), argument: "fileURL")
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path.path, isDirectory: &isDirectory), !isDirectory.boolValue
        else { throw ToolError.notARegularFile(path.path) }
        guard let data = Data(base64Encoded: try arguments.requiredString("data")),
            data.count <= Configuration.adjustmentDataBytes
        else {
            throw ToolError.badArgument(
                name: "data", reason: "base64 text of at most \(Configuration.adjustmentDataBytes) bytes was expected")
        }
        let expected = try arguments.expectedName()
        try arguments.confirm("Editing an asset, which replaces its last edit")
        let identifier = try arguments.requiredString("localIdentifier")
        let hidden = try arguments.bool("includeHiddenAssets")
        let edit = ContentEdit(
            localIdentifier: identifier, includeHiddenAssets: hidden, renderedFile: path.path,
            formatIdentifier: try arguments.requiredString("formatIdentifier"),
            formatVersion: try arguments.requiredString("formatVersion"), data: data,
            isNetworkAccessAllowed: try arguments.bool("isNetworkAccessAllowed"))
        let before = try await requireAsset(identifier, hidden: hidden, session)
        concerning([object(before)])
        try requireName(expected, is: format.name(before), kind: "asset")
        let edited = try await session.editing.editAsset(edit)
        return receipt(arguments, session.notes, format.rows([edited]), objects: [object(edited)])
    }

    func revertAsset(_ arguments: Arguments, _ session: CallSession) async throws -> ToolReply {
        let identifier = try arguments.requiredString("localIdentifier")
        let hidden = try arguments.bool("includeHiddenAssets")
        let choice = try arguments.optionalName("originalResourceChoice", in: PhotoNames.originalResourceChoice)
        let expected = try arguments.expectedName()
        try arguments.confirm("Reverting an asset to its original, which discards every edit")
        let before = try await requireAsset(identifier, hidden: hidden, session)
        concerning([object(before)])
        try requireName(expected, is: format.name(before), kind: "asset")
        let stored = try await session.editing.revertAsset(
            identifier, includeHiddenAssets: hidden, originalResourceChoice: choice)
        return receipt(arguments, session.notes, format.rows([stored]), objects: [object(stored)])
    }

    func deleteAssets(_ arguments: Arguments, _ session: CallSession) async throws -> ToolReply {
        let identifiers = try arguments.identifiers("localIdentifiers")
        let hidden = try arguments.bool("includeHiddenAssets")
        let expected = try arguments.expectedNames(count: identifiers.count, kind: "asset")
        try arguments.confirm("Deleting assets")
        let before = try await requireAssets(identifiers, hidden: hidden, session)
        concerning(before.map(object))
        try requireNames(expected, are: before)
        let removed = try await session.deleting.deleteAssets(identifiers, includeHiddenAssets: hidden)
        let remaining = await session.reading.existingAssets(identifiers)
        guard remaining.isEmpty else {
            throw ToolError.writeNotVerified("\(remaining.count) of the assets are still in the library")
        }
        return assetsReply(removed, arguments, session.notes, remainder: "The others were deleted too and cannot be read again.")
    }

    func createAlbum(_ arguments: Arguments, _ session: CallSession) async throws -> ToolReply {
        let title = try arguments.title("title", required: true) ?? ""
        let identifiers = try arguments.identifiers("addAssets", required: false)
        let album = try await session.editing.createAlbum(
            title: title, assetIdentifiers: identifiers, includeHiddenAssets: try arguments.bool("includeHiddenAssets"))
        if album.localizedTitle != title {
            throw ToolError.writeNotVerified("the album's title is \(ToolStandard.echo(album.localizedTitle ?? "empty"))")
        }
        if !identifiers.isEmpty {
            var edit = CollectionEdit()
            edit.add = identifiers
            try CollectionVerification.check(edit, before: [], after: try await session.reading.albumMembers(album.localIdentifier), noun: "album")
        }
        return receipt(arguments, session.notes, format.rows([album]), objects: [object(album)])
    }

    func updateAlbum(_ arguments: Arguments, _ session: CallSession) async throws -> ToolReply {
        let identifier = try arguments.requiredString("localIdentifier")
        let hidden = try arguments.bool("includeHiddenAssets")
        let edit = try arguments.collectionEdit(identifiersName: "Assets")
        guard !edit.isEmpty else { throw ToolError.nothingToChange }
        let known = try await session.reading.album(identifier)
        concerning([object(known)])
        let before = edit.changesContent ? try await session.reading.albumMembers(identifier) : []
        let album = try await session.editing.updateAlbum(identifier, edit: edit, includeHiddenAssets: hidden)
        if edit.changesContent {
            try CollectionVerification.check(
                edit, before: before, after: try await session.reading.albumMembers(identifier), noun: "album")
        }
        return receipt(arguments, session.notes, format.rows([album]), objects: [object(album)])
    }

    func renameAlbum(_ arguments: Arguments, _ session: CallSession) async throws -> ToolReply {
        let identifier = try arguments.requiredString("localIdentifier")
        let expected = try arguments.expectedName()
        let title = try arguments.title("title", required: true) ?? ""
        let known = try await session.reading.album(identifier)
        concerning([object(known)])
        try requireName(expected, is: Naming.collection(known), kind: "album")
        var edit = CollectionEdit()
        edit.title = title
        let album = try await session.editing.updateAlbum(identifier, edit: edit, includeHiddenAssets: false)
        if album.localizedTitle != title {
            throw ToolError.writeNotVerified("the album's title is \(ToolStandard.echo(album.localizedTitle ?? "empty"))")
        }
        return receipt(arguments, session.notes, format.rows([album]), objects: [object(album)])
    }

    func deleteAlbum(_ arguments: Arguments, _ session: CallSession) async throws -> ToolReply {
        let identifier = try arguments.requiredString("localIdentifier")
        let expected = try arguments.expectedName()
        try arguments.confirm("Deleting an album")
        let before = try await session.reading.album(identifier)
        concerning([object(before)])
        try requireName(expected, is: Naming.collection(before), kind: "album")
        let album = try await session.deleting.deleteAlbum(identifier)
        guard await session.reading.existingCollections([identifier]).isEmpty else {
            throw ToolError.writeNotVerified("the album is still in the library")
        }
        return receipt(arguments, session.notes, format.rows([album]), objects: [object(album)])
    }

    func createFolder(_ arguments: Arguments, _ session: CallSession) async throws -> ToolReply {
        let title = try arguments.title("title", required: true) ?? ""
        let children = try arguments.identifiers("addChildCollections", required: false)
        let folder = try await session.editing.createFolder(title: title, childIdentifiers: children)
        if folder.localizedTitle != title {
            throw ToolError.writeNotVerified("the folder's title is \(ToolStandard.echo(folder.localizedTitle ?? "empty"))")
        }
        if !children.isEmpty {
            var edit = CollectionEdit()
            edit.add = children
            try CollectionVerification.check(
                edit, before: [], after: try await session.reading.folderChildren(folder.localIdentifier), noun: "folder")
        }
        return receipt(arguments, session.notes, format.rows([folder]), objects: [object(folder)])
    }

    func updateFolder(_ arguments: Arguments, _ session: CallSession) async throws -> ToolReply {
        let identifier = try arguments.optionalString("localIdentifier")
        let edit = try arguments.collectionEdit(identifiersName: "ChildCollections")
        guard !edit.isEmpty else { throw ToolError.nothingToChange }
        let known = try await session.reading.folder(identifier)
        concerning([object(known)])
        let before = edit.changesContent ? try await session.reading.folderChildren(identifier) : []
        let folder = try await session.editing.updateFolder(identifier, edit: edit)
        if edit.changesContent {
            try CollectionVerification.check(
                edit, before: before, after: try await session.reading.folderChildren(identifier), noun: "folder")
        }
        return receipt(arguments, session.notes, format.rows([folder]), objects: [object(folder)])
    }

    func renameFolder(_ arguments: Arguments, _ session: CallSession) async throws -> ToolReply {
        let identifier = try arguments.requiredString("localIdentifier")
        let expected = try arguments.expectedName()
        let title = try arguments.title("title", required: true) ?? ""
        let known = try await session.reading.folder(identifier)
        concerning([object(known)])
        try requireName(expected, is: Naming.collection(known), kind: "folder")
        var edit = CollectionEdit()
        edit.title = title
        let folder = try await session.editing.updateFolder(identifier, edit: edit)
        if folder.localizedTitle != title {
            throw ToolError.writeNotVerified("the folder's title is \(ToolStandard.echo(folder.localizedTitle ?? "empty"))")
        }
        return receipt(arguments, session.notes, format.rows([folder]), objects: [object(folder)])
    }

    func deleteFolder(_ arguments: Arguments, _ session: CallSession) async throws -> ToolReply {
        let identifier = try arguments.requiredString("localIdentifier")
        let expected = try arguments.expectedName()
        try arguments.confirm("Deleting a folder, which also deletes the albums and folders in it")
        let before = try await session.reading.folder(identifier)
        concerning([object(before)])
        try requireName(expected, is: Naming.collection(before), kind: "folder")
        let deletion = try await session.deleting.deleteFolder(identifier)
        let remaining = await session.reading.existingCollections([identifier] + deletion.descendantIdentifiers)
        guard remaining.isEmpty else {
            throw ToolError.writeNotVerified("\(remaining.count) of the folder and the collections in it are still in the library")
        }
        let fitted = fit(deletion.descendants.count) { size in
            var notices = session.notes + arguments.notices
            if size < deletion.descendantsTotal {
                notices.append("Showing 1–\(size) of \(deletion.descendantsTotal) albums and folders that were inside. The rest were deleted too and cannot be read again.")
            }
            var shown = deletion
            shown.descendants = Array(deletion.descendants.prefix(size))
            return ToolStandard.withNotices(notices, format.deletion(shown))
        }
        return ToolReply(
            fitted.text, objects: [object(deletion.folder)] + deletion.descendants.prefix(fitted.size).map(object),
            count: 1 + deletion.descendantsTotal)
    }
}
