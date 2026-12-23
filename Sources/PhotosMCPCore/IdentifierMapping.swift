import Foundation

public struct IdentifierMapping: Sendable, Equatable {
    public var requested: String
    public var object: LibraryObject?
    public var matches: [LibraryObject]
    public var cloudIdentifier: String?
    public var failure: FailureRecord?

    public init(
        requested: String, object: LibraryObject? = nil, matches: [LibraryObject] = [],
        cloudIdentifier: String? = nil, failure: FailureRecord? = nil
    ) {
        self.requested = requested
        self.object = object
        self.matches = matches
        self.cloudIdentifier = cloudIdentifier
        self.failure = failure
    }

    public static let notVisible = FailureRecord(domain: "apple-photos-mcp", code: 0, name: "notVisible")
    static let notAnArchivalString = FailureRecord(domain: "apple-photos-mcp", code: 0, name: "notAnArchivalString")
    static let identifierNotFound = FailureRecord(domain: "PHPhotosErrorDomain", code: 3201, name: "identifierNotFound")
    static let severalMatches = FailureRecord(domain: "PHPhotosErrorDomain", code: 3202, name: "multipleIdentifiersFound")

    static func mappings(
        forLocalIdentifiers identifiers: [String], fetched: [String: LibraryObject],
        cloudIdentifiers: ([String]) -> [String: Result<String, FailureRecord>]
    ) -> [IdentifierMapping] {
        let mapped = cloudIdentifiers(identifiers.filter { fetched[$0] != nil })
        return identifiers.map { identifier in
            guard let object = fetched[identifier] else {
                return IdentifierMapping(requested: identifier, failure: notVisible)
            }
            switch mapped[identifier] {
            case .success(let cloud)?:
                return IdentifierMapping(requested: identifier, object: object, cloudIdentifier: cloud)
            case .failure(let failure)?:
                return IdentifierMapping(requested: identifier, object: object, failure: failure)
            case nil:
                return IdentifierMapping(requested: identifier, object: object, failure: identifierNotFound)
            }
        }
    }

    static func mapping(
        forCloudIdentifier identifier: String, candidates: Result<[String], FailureRecord>, fetched: [String: LibraryObject]
    ) -> IdentifierMapping {
        let matches: [LibraryObject]
        switch candidates {
        case .success(let identifiers): matches = identifiers.compactMap { fetched[$0] }
        case .failure(let failure): return IdentifierMapping(requested: identifier, failure: failure)
        }
        switch matches.count {
        case 0: return IdentifierMapping(requested: identifier, failure: notVisible)
        case 1: return IdentifierMapping(requested: identifier, object: matches[0], cloudIdentifier: identifier)
        default:
            return IdentifierMapping(
                requested: identifier, matches: matches, cloudIdentifier: identifier, failure: severalMatches)
        }
    }
}
