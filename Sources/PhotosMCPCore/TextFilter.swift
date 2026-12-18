import Foundation

public enum TextFilter {

    public static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    public static func matches(query: String, caption: String?, keywords: [String], originalFilename: String?) -> Bool {
        let needle = folded(query)
        let fields = [caption, originalFilename].compactMap { $0 } + keywords
        return fields.contains { folded($0).contains(needle) }
    }
}

public struct TextSearchResult: Sendable, Equatable {
    public enum Stop: Sendable, Equatable {
        case end, enough, ceiling, time
    }

    public var rows: [AssetRecord]
    public var matches: Int
    public var examined: Int
    public var stop: Stop
    public var lastExaminedDate: Date?

    public init(rows: [AssetRecord], matches: Int, examined: Int, stop: Stop, lastExaminedDate: Date?) {
        self.rows = rows
        self.matches = matches
        self.examined = examined
        self.stop = stop
        self.lastExaminedDate = lastExaminedDate
    }
}

enum TextScan {

    static func run(
        order: [Int], total: Int, offset: Int, limit: Int, deadline: ContinuousClock.Instant,
        now: () -> ContinuousClock.Instant = { ContinuousClock.now },
        examine: (Int) -> (matches: Bool, date: Date?), record: (Int) -> AssetRecord
    ) -> TextSearchResult {
        var rows: [AssetRecord] = []
        var matches = 0
        var examined = 0
        var last: Date?
        var stop = TextSearchResult.Stop.end
        for index in order {
            if matches > offset + limit {
                stop = .enough
                break
            }
            if now() >= deadline {
                stop = .time
                break
            }
            let outcome = examine(index)
            examined += 1
            last = outcome.date
            guard outcome.matches else { continue }
            matches += 1
            if matches > offset && rows.count < limit { rows.append(record(index)) }
        }
        if stop == .end, matches > offset + limit { stop = .enough }
        if stop == .end, examined < total { stop = .ceiling }
        return TextSearchResult(rows: rows, matches: matches, examined: examined, stop: stop, lastExaminedDate: last)
    }
}
