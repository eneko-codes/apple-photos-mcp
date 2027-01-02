import Foundation

public struct NameDifference: Sendable, Equatable {
    public var position: Int
    public var expected: String
    public var present: String

    public init(position: Int, expected: String, present: String) {
        self.position = position
        self.expected = expected
        self.present = present
    }
}

public enum ToolError: Error, Equatable {
    case notAuthorized(PhotoAuthorization)
    case missingArgument(String)
    case badArgument(name: String, reason: String)
    case unknownTool(String)
    case unknownArguments([String], allowed: [String])
    case badDate(argument: String, value: String)
    case assetNotFound(String)
    case assetsNotFound([String])
    case collectionNotFound(kind: String, identifier: String)
    case confirmationRequired(action: String)
    case nothingToChange
    case editNotAllowed(operation: String, identifiers: [String])
    case conflictingArguments(String)
    case outsideChosenFolders(refusal: String)
    case nameMismatch(kind: String, expected: String, present: String)
    case namesMismatch(kind: String, differing: [NameDifference], total: Int)
    case expectedNamesCount(kind: String, expected: Int, given: Int)
    case noImage(String)
    case notARegularFile(String)
    case unsupportedResources([String])
    case resourceNotFound(type: String, available: [String])
    case notRenderable(contentType: String, supported: [String])
    case storeFailure(String)
    case photosFailure(domain: String, code: Int, name: String?)
    case timedOut(seconds: Int, writes: Bool)
    case writeNotVerified(String)
    case imageTooLarge(bytes: Int)
    case noFolderChosen
    case chosenFolderUnavailable(path: String)
    case aliasNotFollowed(FinderAlias.Problem)

    public var message: String {
        switch self {
        case .notAuthorized(let status):
            return Self.authorizationMessage(status)

        case .missingArgument(let name):
            return "Missing required argument '\(name)'."

        case .badArgument(let name, let reason):
            return "Argument '\(name)' is not valid: \(reason)"

        case .unknownTool(let name):
            return "'\(ToolStandard.echo(name))' is not a tool of this server."

        case .unknownArguments(let names, let allowed):
            let shown = names.prefix(3).map { "'\(ToolStandard.echo($0))'" }.joined(separator: ", ")
            let more = names.count > 3 ? " and \(names.count - 3) more" : ""
            let list = allowed.isEmpty ? "none" : allowed.joined(separator: ", ")
            return "Not an argument of this tool: \(shown)\(more). Allowed: \(list)."

        case .badDate(let argument, let value):
            return """
                Argument '\(argument)' is not an ISO 8601 date this server accepts: '\(ToolStandard.echo(value))'

                Use one of:
                \(DateParsing.acceptedForms)
                """

        case .assetNotFound(let identifier):
            return """
                No asset with localIdentifier '\(ToolStandard.echo(identifier))' is visible to this server.

                It may be hidden, deleted, outside a limited selection or from another library; this server does not tell which. Identifiers change when a library is rebuilt or restored. Find the asset again with photos_list.
                """

        case .assetsNotFound(let identifiers):
            let shown = identifiers.prefix(5).map { "'\(ToolStandard.echo($0))'" }.joined(separator: ", ")
            let more = identifiers.count > 5 ? " and \(identifiers.count - 5) more" : ""
            return """
                No asset is visible to this server for \(shown)\(more). Nothing was changed.

                Each may be hidden, deleted, outside a limited selection or from another library; this server does not tell which. Find the assets again with photos_list.
                """

        case .collectionNotFound(let kind, let identifier):
            return """
                No \(kind) with localIdentifier '\(ToolStandard.echo(identifier))' exists.

                photos_list_albums and photos_list_folders list them with their localIdentifier.
                """

        case .confirmationRequired(let action):
            return """
                \(action) requires confirm=true.

                Call again with confirm=true only if that is meant.
                """

        case .nothingToChange:
            return "No property to change was given. A property left out stays as it is."

        case .editNotAllowed(let operation, let identifiers):
            let shown = identifiers.prefix(5).map { "'\(ToolStandard.echo($0))'" }.joined(separator: ", ")
            let more = identifiers.count > 5 ? " and \(identifiers.count - 5) more" : ""
            return """
                Photos does not allow the edit operation '\(operation)' on \(shown)\(more) (canPerformEditOperation is false), and a request it does not allow raises an exception. Nothing was changed.

                Shared and iTunes-synced assets, smart albums and the root folder cannot be edited. photos_get and the list tools report allowedEditOperations.
                """

        case .conflictingArguments(let detail):
            return detail

        case .outsideChosenFolders(let refusal):
            return refusal

        case .nameMismatch(let kind, let expected, let present):
            let whole =
                present.count > ToolStandard.echoWidth
                ? "the name is cut here at \(ToolStandard.echoWidth) characters, so pass the whole one from a result that shows the object"
                : "pass the name shown here"
            return """
                The \(kind) is named '\(ToolStandard.echo(present))', not '\(ToolStandard.echo(expected))'. Nothing was changed.

                expected_name is compared ignoring letter case and surrounding spaces, and is the name exactly as a result shows it. If the identifier is the one meant, \(whole); if not, look for the right object again.
                """

        case .namesMismatch(let kind, let differing, let total):
            let shown = differing.prefix(3).map {
                "#\($0.position + 1) is named '\(ToolStandard.echo($0.present))', not '\(ToolStandard.echo($0.expected))'"
            }.joined(separator: "; ")
            let more = differing.count > 3 ? " and \(differing.count - 3) more differ" : ""
            return """
                \(differing.count) of \(total) \(kind)s are not named as expected: \(shown)\(more). Nothing was changed.

                expected_names holds one name for each identifier, in the same order, compared ignoring letter case and surrounding spaces. Pass the names as a result shows them, or look for the right objects again.
                """

        case .expectedNamesCount(let kind, let expected, let given):
            return """
                \(given) expected_names were given for \(expected) \(kind)s. Nothing was changed.

                Pass one name for each identifier, in the same order.
                """

        case .noImage(let detail):
            return detail

        case .notARegularFile(let path):
            return "'\(ToolStandard.echo(path))' is not a regular file this server can read."

        case .unsupportedResources(let types):
            return """
                Photos does not support the combination of resource types \(types.joined(separator: ", ")) \
                (PHAssetCreationRequest.supportsAssetResourceTypes is false). Nothing was imported.

                A photo takes photo; a video takes video; a Live Photo takes photo and pairedVideo.
                """

        case .resourceNotFound(let type, let available):
            return """
                The asset has no resource of type '\(type)'.

                Its resources: \(available.isEmpty ? "none" : available.joined(separator: ", ")). photos_get lists them.
                """

        case .notRenderable(let contentType, let supported):
            return """
                The rendered file is \(contentType), which Photos does not accept as the rendered output of this edit.

                Accepted: \(supported.joined(separator: ", ")).
                """

        case .storeFailure(let detail):
            let shown =
                detail.count > Configuration.storeFailureWidth
                ? String(detail.prefix(Configuration.storeFailureWidth)) + "…" : detail
            return "Photos returned an error: \(shown)"

        case .photosFailure(let domain, let code, let name):
            let kind = name.map { " (\($0))" } ?? ""
            let hint =
                switch name {
                case "networkAccessRequired": " The content is only in iCloud: pass isNetworkAccessAllowed=true to download it."
                case "persistentChangeTokenExpired": " Photos no longer holds that change token: call without changeToken for the current one."
                default: ""
                }
            return "Photos reported an error: \(ToolStandard.echo(domain)) error \(code)\(kind).\(hint)"

        case .timedOut(let seconds, let writes):
            let tail =
                writes
                ? """
                A change already sent to Photos may still be applied, for instance when someone answers a system dialog later. Look before repeating it: photos_get or photos_list for assets, photos_list_albums or photos_list_folders for albums and folders, the folder chosen last for an export.
                """
                : "Nothing was changed. Photos may be waiting on an iCloud download or on a consent dialog."
            return "The call did not finish within \(seconds) seconds and was abandoned. \(tail)"

        case .writeNotVerified(let detail):
            return """
                Photos reported success, but reading the library back does not show the change: \(detail)

                Look at the current state with photos_list or photos_get before repeating it.
                """

        case .imageTooLarge(let bytes):
            return """
                The image is \(bytes) bytes even at the lowest quality, above the \(Configuration.imageByteLimit) a result may carry. Ask for a smaller targetSize.
                """

        case .aliasNotFollowed(let problem):
            return FinderAlias.explanation(of: problem, chooser: "photos" + ChosenFolders.toolSuffix)

        case .noFolderChosen:
            return ChosenFolders.noneChosen(prefix: "photos")

        case .chosenFolderUnavailable(let path):
            return """
                '\(ToolStandard.echo(path))', the folder the person chose last, cannot be written, so nothing was saved. Call \
                photos_choose_folder so that the person can choose another, then repeat this call.
                """
        }
    }

    public static func photosFailure(_ error: any Error) -> ToolError {
        let bridged = error as NSError
        return .photosFailure(domain: bridged.domain, code: bridged.code, name: photosErrorName(bridged))
    }

    public static func photosErrorName(_ error: NSError) -> String? {
        guard error.domain == "PHPhotosErrorDomain" else { return nil }
        let names: [Int: String] = [
            -1: "internalError", 3072: "userCancelled", 3114: "libraryVolumeOffline",
            3142: "relinquishingLibraryBundleToWriter", 3143: "switchingSystemPhotoLibrary",
            3164: "networkAccessRequired", 3169: "networkError", 3201: "identifierNotFound",
            3202: "multipleIdentifiersFound", 3300: "changeNotSupported",
            3301: "operationInterrupted", 3302: "invalidResource", 3303: "missingResource",
            3305: "notEnoughSpace", 3306: "requestNotSupportedForAsset", 3307: "limitExceeded",
            3310: "accessRestricted", 3311: "accessUserDenied", 5423: "libraryInFileProviderSyncRoot",
            3105: "persistentChangeTokenExpired", 3210: "persistentChangeDetailsUnavailable",
        ]
        return names[error.code]
    }

    static func authorizationMessage(_ status: PhotoAuthorization) -> String {
        switch status {
        case .authorized:
            return "Photos access granted (full library)."

        case .limited:
            return """
                Photos access is granted for a LIMITED SELECTION, not the whole library.

                Only the assets picked in that selection are visible, and Photos does not allow user albums to be changed with it.

                Widen it in System Settings → Privacy & Security → Photos → "apple-photos-mcp" → Full Access.
                """

        case .notDetermined:
            return """
                No Photos access: macOS has not asked yet, or asked and got no answer.

                The first call to any tool but photos_status and photos_choose_folder asks for it, and macOS shows the consent dialog. photos_status never asks.
                """

        case .denied:
            return """
                No Photos access: it is denied.

                Grant it in System Settings → Privacy & Security → Photos → enable "apple-photos-mcp", then restart Claude: the permission is resolved when the process starts.

                The grant covers the whole library, and reading and changing it.
                """

        case .restricted:
            return """
                No Photos access: restricted by a system policy (parental controls or a device management profile).

                This cannot be granted from System Settings; the policy imposing it has to be lifted.
                """
        }
    }
}
