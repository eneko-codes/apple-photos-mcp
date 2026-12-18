import Foundation

enum PageOrder {

    static func indexes<Key: Equatable>(
        count: Int, offset: Int, limit: Int, sortKey: (Int) -> Key, identifier: (Int) -> String
    ) -> [Int] {
        guard offset < count else { return [] }
        let end = min(offset + limit, count)
        var first = offset
        while first > 0, sortKey(first - 1) == sortKey(offset) { first -= 1 }
        var last = end
        while last < count, sortKey(last) == sortKey(end - 1) { last += 1 }

        var ordered: [Int] = []
        var start = first
        while start < last {
            var next = start + 1
            while next < last, sortKey(next) == sortKey(start) { next += 1 }
            ordered += (start..<next).sorted { identifier($0) < identifier($1) }
            start = next
        }
        return Array(ordered[(offset - first)..<(end - first)])
    }
}
