import Foundation
import Testing

@testable import PhotosMCPCore

@Suite("Assets with the same sort key keep one order across pages")
struct PageOrderTests {

    private static let rows: [(date: Date?, identifier: String)] = [
        (Date(timeIntervalSince1970: 30), "d"), (Date(timeIntervalSince1970: 20), "c"),
        (Date(timeIntervalSince1970: 20), "a"), (Date(timeIntervalSince1970: 20), "b"),
        (Date(timeIntervalSince1970: 10), "e"), (nil, "g"), (nil, "f"),
    ]

    private static func page(offset: Int, limit: Int) -> [String] {
        PageOrder.indexes(
            count: rows.count, offset: offset, limit: limit, sortKey: { rows[$0].date },
            identifier: { rows[$0].identifier }
        ).map { rows[$0].identifier }
    }

    @Test("Pages of any size join into the same whole", arguments: 1...8)
    func pagesJoin(limit: Int) {
        let whole = ["d", "a", "b", "c", "e", "f", "g"]
        let joined = stride(from: 0, to: Self.rows.count, by: limit).flatMap { Self.page(offset: $0, limit: limit) }
        #expect(joined == whole)
        #expect(Self.page(offset: Self.rows.count, limit: limit).isEmpty)
    }

    @Test("A sort key of several values ties only when every value is equal")
    func compoundKeys() {
        let rows = [(["1", "x"], "b"), (["1", "x"], "a"), (["1", "y"], "c")]
        let ordered = PageOrder.indexes(
            count: 3, offset: 0, limit: 3, sortKey: { rows[$0].0 }, identifier: { rows[$0].1 })
        #expect(ordered.map { rows[$0].1 } == ["a", "b", "c"])
    }
}
