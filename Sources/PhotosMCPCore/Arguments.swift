import Foundation

public final class Arguments {
    private let values: [String: Value]
    private let calendar: Calendar

    public private(set) var notices: [String] = []

    public init(_ values: [String: Value]?, calendar: Calendar, allowed: [String]) throws {
        self.values = values ?? [:]
        self.calendar = calendar
        let unknown = self.values.keys.filter { !allowed.contains($0) }.sorted()
        if !unknown.isEmpty { throw ToolError.unknownArguments(unknown, allowed: allowed) }
    }

    public func given(_ name: String) -> Value? {
        guard let raw = values[name], !raw.isNull else { return nil }
        return raw
    }

    private static func text(_ raw: Value, _ name: String) throws -> String {
        guard let text = raw.stringValue else {
            throw ToolError.badArgument(name: name, reason: "text was expected")
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public func requiredString(_ name: String) throws -> String {
        guard let raw = given(name) else { throw ToolError.missingArgument(name) }
        let trimmed = try Self.text(raw, name)
        guard !trimmed.isEmpty else { throw ToolError.badArgument(name: name, reason: "it is empty") }
        return trimmed
    }

    public func optionalString(_ name: String) throws -> String? {
        guard let raw = given(name) else { return nil }
        let trimmed = try Self.text(raw, name)
        return trimmed.isEmpty ? nil : trimmed
    }

    public func title(_ name: String, required: Bool) throws -> String? {
        guard let value = required ? try requiredString(name) : try optionalString(name) else { return nil }
        guard value.count <= Configuration.titleWidth else {
            throw ToolError.badArgument(
                name: name, reason: "it is longer than \(Configuration.titleWidth) characters")
        }
        return value
    }

    public func bool(_ name: String) throws -> Bool {
        guard let raw = given(name) else { return false }
        guard let flag = raw.boolValue else {
            throw ToolError.badArgument(name: name, reason: "true or false was expected")
        }
        return flag
    }

    public func optionalBool(_ name: String) throws -> Bool? {
        guard given(name) != nil else { return nil }
        return try bool(name)
    }

    public func int(_ name: String, default fallback: Int, in range: ClosedRange<Int>) throws -> Int {
        guard let raw = given(name) else { return fallback }
        guard let number = raw.intValue else {
            throw ToolError.badArgument(name: name, reason: "a whole number was expected")
        }
        return ToolStandard.clamp(number, to: range, argument: name, notices: &notices)
    }

    public func page(defaultLimit: Int, limits: ClosedRange<Int>) throws -> (limit: Int, offset: Int) {
        (
            try int("limit", default: defaultLimit, in: limits),
            try int("offset", default: 0, in: Configuration.offsetRange)
        )
    }

    public func window() throws -> (characterOffset: Int, maxCharacters: Int) {
        (
            try int("character_offset", default: 0, in: Configuration.offsetRange),
            try int(
                "max_characters", default: Configuration.defaultMaxCharacters,
                in: Configuration.maxCharactersRange)
        )
    }

    public func expectedName() throws -> String {
        guard let raw = given("expected_name") else { throw ToolError.missingArgument("expected_name") }
        guard let text = raw.stringValue else {
            throw ToolError.badArgument(name: "expected_name", reason: "text was expected")
        }
        return text
    }

    public func expectedNames(count: Int, kind: String) throws -> [String] {
        guard let raw = given("expected_names") else { throw ToolError.missingArgument("expected_names") }
        guard let entries = raw.arrayValue, entries.allSatisfy({ $0.stringValue != nil }) else {
            throw ToolError.badArgument(name: "expected_names", reason: "an array of text was expected")
        }
        guard entries.count == count else {
            throw ToolError.expectedNamesCount(kind: kind, expected: count, given: entries.count)
        }
        return entries.compactMap(\.stringValue)
    }

    public func confirm(_ action: String) throws {
        guard try bool("confirm") else { throw ToolError.confirmationRequired(action: action) }
    }

    public func strings(_ name: String, width: Int? = nil) throws -> [String] {
        guard let raw = given(name) else { return [] }
        guard let entries = raw.arrayValue, entries.allSatisfy({ $0.stringValue != nil }) else {
            throw ToolError.badArgument(name: name, reason: "an array of text was expected")
        }
        let cleaned = entries.compactMap(\.stringValue)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard !cleaned.contains(where: \.isEmpty) else {
            throw ToolError.badArgument(name: name, reason: "an entry is empty")
        }
        if let width, cleaned.contains(where: { $0.count > width }) {
            throw ToolError.badArgument(name: name, reason: "an entry is longer than \(width) characters")
        }
        return cleaned
    }

    public func identifiers(_ name: String, required: Bool = true) throws -> [String] {
        let listed = try strings(name)
        if listed.isEmpty {
            if required { throw ToolError.missingArgument(name) }
            return []
        }
        var seen = Set<String>()
        let unique = listed.filter { seen.insert($0).inserted }
        guard Configuration.identifierRange.contains(unique.count) else {
            throw ToolError.badArgument(
                name: name,
                reason:
                    "\(unique.count) identifiers were given; between \(Configuration.identifierRange.lowerBound) and \(Configuration.identifierRange.upperBound) are accepted"
            )
        }
        return unique
    }

    public func optionalName(_ name: String, in names: [String]) throws -> String? {
        guard let text = try optionalString(name) else { return nil }
        return try Self.member(text, of: names, argument: name)
    }

    public static func member(_ text: String, of names: [String], argument: String) throws -> String {
        guard names.contains(text) else {
            throw ToolError.badArgument(
                name: argument,
                reason: "\"\(ToolStandard.echo(text))\" is not one of \(names.joined(separator: ", "))")
        }
        return text
    }

    public func names(_ name: String, in allowed: [String]) throws -> [String] {
        try strings(name).map { try Self.member($0, of: allowed, argument: name) }
    }

    public func optionalDate(_ name: String) throws -> Date? {
        guard let raw = try optionalString(name) else { return nil }
        return try DateParsing.parse(raw, argument: name, calendar: calendar)
    }

    func object(_ name: String, allowed: [String]) throws -> [String: Value]? {
        guard let raw = given(name) else { return nil }
        guard let fields = raw.objectValue else {
            throw ToolError.badArgument(name: name, reason: "an object was expected")
        }
        let unknown = fields.keys.filter { !allowed.contains($0) }.sorted()
        guard unknown.isEmpty else {
            let shown = unknown.prefix(3).map { "\"\(ToolStandard.echo($0))\"" }.joined(separator: ", ")
            let more = unknown.count > 3 ? " and \(unknown.count - 3) more" : ""
            throw ToolError.badArgument(
                name: name, reason: "\(shown)\(more) is not a field; the fields are \(allowed.joined(separator: ", "))")
        }
        return fields
    }

    private static func number(_ fields: [String: Value], _ key: String, in argument: String) throws
        -> Double?
    {
        guard let raw = fields[key], !raw.isNull else { return nil }
        guard let number = raw.doubleValue, number.isFinite else {
            throw ToolError.badArgument(name: argument, reason: "\(key) must be a number")
        }
        return number
    }

    private static func required(_ fields: [String: Value], _ key: String, in argument: String) throws
        -> Double
    {
        guard let number = try number(fields, key, in: argument) else {
            throw ToolError.badArgument(name: argument, reason: "\(key) is required")
        }
        return number
    }

    public func integers(_ name: String, in fields: [String: Value], argument: String) throws -> [Int] {
        guard let raw = fields[name], let entries = raw.arrayValue,
            entries.allSatisfy({ $0.intValue != nil }), !entries.isEmpty
        else {
            throw ToolError.badArgument(name: argument, reason: "\(name) must be a non-empty array of whole numbers")
        }
        let numbers = entries.compactMap(\.intValue)
        guard numbers.allSatisfy({ $0 >= 0 }), Set(numbers).count == numbers.count else {
            throw ToolError.badArgument(name: argument, reason: "\(name) must hold distinct indexes of 0 or more")
        }
        return numbers
    }

    public func location(_ name: String) throws -> LocationRecord? {
        guard
            let fields = try object(
                name,
                allowed: ["latitude", "longitude", "altitude", "horizontalAccuracy", "verticalAccuracy"])
        else { return nil }
        let latitude = try Self.required(fields, "latitude", in: name)
        let longitude = try Self.required(fields, "longitude", in: name)
        guard (-90.0...90.0).contains(latitude), (-180.0...180.0).contains(longitude) else {
            throw ToolError.badArgument(
                name: name, reason: "latitude is −90 to 90 degrees and longitude −180 to 180")
        }
        return LocationRecord(
            latitude: latitude, longitude: longitude,
            altitude: try Self.number(fields, "altitude", in: name) ?? 0,
            horizontalAccuracy: try Self.number(fields, "horizontalAccuracy", in: name) ?? 0,
            verticalAccuracy: try Self.number(fields, "verticalAccuracy", in: name) ?? -1)
    }

    public func size(_ name: String) throws -> (width: Int, height: Int) {
        let range = Configuration.imageSizeRange
        guard let fields = try object(name, allowed: ["width", "height"]) else {
            return (range.upperBound, range.upperBound)
        }
        func side(_ key: String) throws -> Int {
            guard let raw = fields[key], !raw.isNull else { return range.upperBound }
            guard let number = raw.intValue else {
                throw ToolError.badArgument(name: name, reason: "\(key) must be a whole number")
            }
            return ToolStandard.clamp(number, to: range, argument: "\(name).\(key)", notices: &notices)
        }
        return (try side("width"), try side("height"))
    }

    public func cropRect(_ name: String) throws -> CropRect? {
        guard let fields = try object(name, allowed: ["x", "y", "width", "height"]) else { return nil }
        let rect = CropRect(
            x: try Self.required(fields, "x", in: name), y: try Self.required(fields, "y", in: name),
            width: try Self.required(fields, "width", in: name),
            height: try Self.required(fields, "height", in: name))
        guard rect.x >= 0, rect.y >= 0, rect.width > 0, rect.height > 0, rect.x + rect.width <= 1,
            rect.y + rect.height <= 1
        else {
            throw ToolError.badArgument(
                name: name,
                reason: "a rectangle in unit coordinates of the original image: x and y from 0, width and height above 0, and x + width and y + height at most 1"
            )
        }
        return rect
    }


    public func terms<Key: QueryKey>(_ name: String, as: Key.Type) throws -> [Term<Key>] {
        guard let raw = given(name) else { return [] }
        guard let items = raw.arrayValue, items.allSatisfy({ $0.objectValue != nil }) else {
            throw ToolError.badArgument(name: name, reason: "an array of {key, operator, value} objects was expected")
        }
        guard items.count <= Configuration.predicateTerms else {
            throw ToolError.badArgument(name: name, reason: "at most \(Configuration.predicateTerms) terms are accepted")
        }
        return try items.map { try term($0.objectValue ?? [:], name: name) }
    }

    private func term<Key: QueryKey>(_ fields: [String: Value], name: String) throws -> Term<Key> {
        let unknown = fields.keys.filter { !["key", "operator", "value"].contains($0) }
        guard unknown.isEmpty else {
            throw ToolError.badArgument(name: name, reason: "a term has only key, operator and value")
        }
        let keys = Key.allCases.map(\.rawValue)
        guard let keyName = fields["key"]?.stringValue else {
            throw ToolError.badArgument(name: name, reason: "a term needs a key: \(keys.joined(separator: ", "))")
        }
        guard keys.contains(keyName), let key = Key(rawValue: keyName) else {
            throw ToolError.badArgument(name: name, reason: "\"\(ToolStandard.echo(keyName))\" is not a key; the keys are \(keys.joined(separator: ", "))")
        }
        let operators = key.kind.operators
        guard let operatorName = fields["operator"]?.stringValue,
            let predicateOperator = PredicateOperator(rawValue: operatorName),
            operators.contains(predicateOperator)
        else {
            throw ToolError.badArgument(
                name: name,
                reason: "\(keyName) takes the operators \(operators.map(\.rawValue).joined(separator: ", "))")
        }
        guard let value = fields["value"], !value.isNull else {
            throw ToolError.badArgument(name: name, reason: "a term needs a value")
        }
        return Term(
            key: key, predicateOperator: predicateOperator,
            operand: try operand(value, kind: key.kind, predicateOperator: predicateOperator, key: keyName, name: name))
    }

    private func operand(
        _ value: Value, kind: OperandKind, predicateOperator: PredicateOperator, key: String, name: String
    ) throws -> Operand {
        func fail(_ expected: String) -> ToolError {
            ToolError.badArgument(name: name, reason: "the value of \(key) must be \(expected)")
        }
        switch kind {
        case .text:
            if predicateOperator == .in {
                guard let items = value.arrayValue, !items.isEmpty, items.allSatisfy({ $0.stringValue != nil }) else {
                    throw fail("a non-empty array of text for the operator in")
                }
                return .texts(items.compactMap(\.stringValue))
            }
            guard let text = value.stringValue else { throw fail("text") }
            return .text(text)
        case .date:
            guard let text = value.stringValue else { throw fail("an ISO 8601 date") }
            return .date(try DateParsing.parse(text, argument: name, calendar: calendar))
        case .number:
            guard let number = value.doubleValue, number.isFinite else { throw fail("a number") }
            return .number(number)
        case .integer:
            guard let number = value.intValue else { throw fail("a whole number") }
            return .integer(number)
        case .flag:
            guard let flag = value.boolValue else { throw fail("true or false") }
            return .flag(flag)
        case .mediaType:
            let names = predicateOperator == .in ? value.arrayValue?.compactMap(\.stringValue) : value.stringValue.map { [$0] }
            guard let names, !names.isEmpty, names.allSatisfy(PhotoNames.mediaType.contains) else {
                throw fail("one of \(PhotoNames.mediaType.joined(separator: ", ")) (an array for the operator in)")
            }
            return .names(names)
        case .mediaSubtypes:
            let names = value.arrayValue?.compactMap(\.stringValue) ?? value.stringValue.map { [$0] }
            guard let names, !names.isEmpty, names.allSatisfy(PhotoNames.mediaSubtypes.contains) else {
                throw fail("names from \(PhotoNames.mediaSubtypes.joined(separator: ", "))")
            }
            return .names(names)
        }
    }

    public func sort<Key: QueryKey>(_ name: String, as: Key.Type) throws -> [SortKey<Key>] {
        guard let raw = given(name) else { return [] }
        guard let items = raw.arrayValue, items.allSatisfy({ $0.objectValue != nil }) else {
            throw ToolError.badArgument(name: name, reason: "an array of {key, ascending} objects was expected")
        }
        guard items.count <= Configuration.sortKeys else {
            throw ToolError.badArgument(name: name, reason: "at most \(Configuration.sortKeys) keys are accepted")
        }
        let keys = Key.allCases.map(\.rawValue)
        return try items.map { item in
            let fields = item.objectValue ?? [:]
            guard fields.keys.allSatisfy({ ["key", "ascending"].contains($0) }),
                let keyName = fields["key"]?.stringValue, let key = Key(rawValue: keyName)
            else {
                throw ToolError.badArgument(name: name, reason: "each entry is {key, ascending} with a key from \(keys.joined(separator: ", "))")
            }
            guard let ascending = fields["ascending"]?.boolValue ?? (fields["ascending"] == nil ? true : nil) else {
                throw ToolError.badArgument(name: name, reason: "ascending is true or false")
            }
            return SortKey(key: key, ascending: ascending)
        }
    }


    public func assetEdits() throws -> AssetEdits {
        var edits = AssetEdits()
        edits.creationDate = try optionalDate("creationDate")
        let location = try location("location")
        let clear = try bool("clearLocation")
        if location != nil, clear {
            throw ToolError.conflictingArguments("location and clearLocation=true cannot be given together.")
        }
        if let location { edits.location = .set(location) } else if clear { edits.location = .clear }
        edits.isFavorite = try optionalBool("isFavorite")
        if let raw = given("rating") {
            guard let rating = raw.intValue, (0...5).contains(rating) else {
                throw ToolError.badArgument(name: "rating", reason: "a whole number from 0 (unset) to 5 was expected")
            }
            edits.rating = rating
        }
        if let raw = values["caption"], !raw.isNull {
            let caption = try Self.text(raw, "caption")
            guard caption.count <= Configuration.captionWidth else {
                throw ToolError.badArgument(name: "caption", reason: "it is longer than \(Configuration.captionWidth) characters")
            }
            edits.caption = caption
        }
        edits.addKeywords = try strings("addKeyword", width: Configuration.keywordWidth)
        edits.removeKeywords = try strings("removeKeyword", width: Configuration.keywordWidth)
        guard edits.addKeywords.count <= Configuration.keywordCountRange.upperBound,
            edits.removeKeywords.count <= Configuration.keywordCountRange.upperBound
        else {
            throw ToolError.badArgument(name: "addKeyword", reason: "at most \(Configuration.keywordCountRange.upperBound) keywords per call")
        }
        edits.livePhotoVideoPlaybackEnabled = try optionalBool("setLivePhotoVideoPlaybackEnabled")
        return edits
    }

    public func albumEdit() throws -> AlbumEdit {
        var edit = AlbumEdit()
        edit.add = try identifiers("addAssets", required: false)
        edit.remove = try identifiers("removeAssets", required: false)
        guard edit.add.isEmpty || edit.remove.isEmpty else {
            throw ToolError.conflictingArguments("Give at most one of addAssets and removeAssets in one call.")
        }
        guard edit != AlbumEdit() else { throw ToolError.nothingToChange }
        return edit
    }

    public func folderEdit() throws -> FolderEdit {
        var edit = FolderEdit()
        edit.add = try identifiers("addChildCollections", required: false)
        edit.remove = try identifiers("removeChildCollections", required: false)
        if let fields = try object("insertChildCollections", allowed: ["identifiers", "indexes"]) {
            let argument = "insertChildCollections"
            edit.insert = .init(
                identifiers: try Self.identifierList(fields, argument: argument),
                indexes: try integers("indexes", in: fields, argument: argument))
        }
        if let fields = try object("replaceChildCollections", allowed: ["identifiers", "indexes"]) {
            let argument = "replaceChildCollections"
            edit.replace = .init(
                identifiers: try Self.identifierList(fields, argument: argument),
                indexes: try integers("indexes", in: fields, argument: argument))
        }
        if let fields = try object("moveChildCollections", allowed: ["fromIndexes", "toIndex"]) {
            let argument = "moveChildCollections"
            guard let toIndex = fields["toIndex"]?.intValue, toIndex >= 0 else {
                throw ToolError.badArgument(name: argument, reason: "toIndex must be a whole number of 0 or more")
            }
            edit.move = .init(fromIndexes: try integers("fromIndexes", in: fields, argument: argument), toIndex: toIndex)
        }
        let operations = [!edit.add.isEmpty, edit.insert != nil, !edit.remove.isEmpty, edit.replace != nil, edit.move != nil]
            .filter { $0 }.count
        guard operations > 0 else { throw ToolError.nothingToChange }
        guard operations <= 1 else {
            throw ToolError.conflictingArguments(
                "Give at most one of addChildCollections, insertChildCollections, removeChildCollections, replaceChildCollections and moveChildCollections in one call.")
        }
        return edit
    }

    private static func identifierList(_ fields: [String: Value], argument: String) throws -> [String] {
        guard let entries = fields["identifiers"]?.arrayValue, !entries.isEmpty,
            entries.allSatisfy({ $0.stringValue?.isEmpty == false }),
            Configuration.identifierRange.contains(entries.count)
        else {
            throw ToolError.badArgument(
                name: argument,
                reason: "identifiers must be \(Configuration.identifierRange.lowerBound) to \(Configuration.identifierRange.upperBound) identifiers")
        }
        return entries.compactMap(\.stringValue)
    }

    public func resources(downloads: DownloadsFolder) throws -> [ResourceInput] {
        guard let raw = given("resources") else { throw ToolError.missingArgument("resources") }
        guard let items = raw.arrayValue, items.allSatisfy({ $0.objectValue != nil }),
            Configuration.resourceCountRange.contains(items.count)
        else {
            throw ToolError.badArgument(
                name: "resources",
                reason: "\(Configuration.resourceCountRange.lowerBound) to \(Configuration.resourceCountRange.upperBound) {type, fileURL} objects were expected")
        }
        return try items.map { item in
            let fields = item.objectValue ?? [:]
            let allowed = ["type", "fileURL", "originalFilename", "contentType"]
            guard fields.keys.allSatisfy(allowed.contains) else {
                throw ToolError.badArgument(name: "resources", reason: "a resource has \(allowed.joined(separator: ", "))")
            }
            guard let type = fields["type"]?.stringValue else {
                throw ToolError.badArgument(name: "resources", reason: "a resource needs a type: \(PhotoNames.resourceType.joined(separator: ", "))")
            }
            _ = try Self.member(type, of: PhotoNames.resourceType, argument: "resources")
            guard let path = fields["fileURL"]?.stringValue else {
                throw ToolError.badArgument(name: "resources", reason: "a resource needs a fileURL, an absolute path")
            }
            let scoped = try downloads.resolve(path, argument: "resources")
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: scoped.path, isDirectory: &isDirectory), !isDirectory.boolValue
            else { throw ToolError.notARegularFile(scoped.path) }
            for key in ["originalFilename", "contentType"] {
                if let raw = fields[key], !raw.isNull, raw.stringValue == nil {
                    throw ToolError.badArgument(name: "resources", reason: "\(key) must be text")
                }
            }
            let filename = fields["originalFilename"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let filename, filename.isEmpty || filename.count > Configuration.filenameWidth || filename.contains("/") {
                throw ToolError.badArgument(name: "resources", reason: "originalFilename is a file name of at most \(Configuration.filenameWidth) characters, with no slash")
            }
            return ResourceInput(
                type: type, path: scoped.path, originalFilename: filename,
                contentType: fields["contentType"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }
}
