import Foundation
import Testing

@testable import PhotosMCPCore

@Suite("Diagnostics")
struct DiagnosticsTests {

    @Test("An enum error is reported by case, never by its payload")
    func enumPayloadStaysOut() {
        #expect(Diagnostics.kind(of: ToolError.badDate(argument: "creationDate", value: "/Users/user/secret.txt")) == "ToolError.badDate")
        #expect(Diagnostics.kind(of: ToolError.assetNotFound("FAKE-ID")) == "ToolError.assetNotFound")
        #expect(Diagnostics.kind(of: ToolError.storeFailure("/Users/user/secret.txt")) == "ToolError.storeFailure")
    }

    @Test("A non-enum error is reduced to domain and code, dropping its description")
    func foundationErrorHasNoDescription() {
        let error = NSError(domain: "TestDomain", code: 7, userInfo: [NSLocalizedDescriptionKey: "could not open /Users/user/private.heic"])
        #expect(Diagnostics.kind(of: error) == "TestDomain#7")
    }

    @Test("A tool name that is not a plain identifier cannot reach the log")
    func toolNameIsSanitised() {
        #expect(Diagnostics.toolName(ToolCatalog.listName) == ToolCatalog.listName)
        #expect(Diagnostics.toolName("evil\nfatal forged line") == "invalid")
        #expect(Diagnostics.toolName("") == "invalid")
        #expect(Diagnostics.toolName(String(repeating: "a", count: 65)) == "invalid")
    }

    @Test("Every line names the process that wrote it")
    func lineCarriesProcessID() {
        #expect(Diagnostics.line("info", "started", processID: 4242).contains("[4242] started"))
    }
}
