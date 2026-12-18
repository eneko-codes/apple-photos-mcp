import Foundation

public enum DateParsing {

    public static let acceptedForms = """
        - 2026-08-12                  midnight starting that day, local time
        - 2026-08-12T09:00            local time
        - 2026-08-12T09:00:00+02:00   explicit offset
        """

    public static func parse(_ raw: String, argument: String, calendar: Calendar) throws -> Date {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let refusal = ToolError.badDate(argument: argument, value: text)

        if let components = dayComponents(text) {
            guard let day = calendar.date(from: components), exists(components, as: day, calendar: calendar)
            else { throw refusal }
            return calendar.startOfDay(for: day)
        }
        if let components = localComponents(text) {
            guard let moment = calendar.date(from: components),
                exists(components, as: moment, calendar: calendar)
            else { throw refusal }
            return moment
        }
        guard let last = text.last, last.isNumber || last == "Z", let separator = text.firstIndex(of: "T"),
            let day = dayComponents(String(text[..<separator])), existsInGregorian(day)
        else { throw refusal }
        for options: ISO8601DateFormatter.Options in [
            [.withInternetDateTime], [.withInternetDateTime, .withFractionalSeconds],
        ] {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = options
            if let moment = formatter.date(from: text) { return moment }
        }
        throw refusal
    }

    private static func exists(_ asked: DateComponents, as date: Date, calendar: Calendar) -> Bool {
        let found = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return found.year == asked.year && found.month == asked.month && found.day == asked.day
            && (found.hour ?? 0) == (asked.hour ?? 0) && (found.minute ?? 0) == (asked.minute ?? 0)
            && (found.second ?? 0) == (asked.second ?? 0)
    }

    private static func existsInGregorian(_ day: DateComponents) -> Bool {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = TimeZone(identifier: "UTC") ?? gregorian.timeZone
        guard let date = gregorian.date(from: day) else { return false }
        return exists(day, as: date, calendar: gregorian)
    }

    private static func dayComponents(_ text: String) -> DateComponents? {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
            let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
            (1...12).contains(month), (1...31).contains(day)
        else { return nil }
        return DateComponents(year: year, month: month, day: day)
    }

    private static func localComponents(_ text: String) -> DateComponents? {
        let halves = text.split(separator: "T", omittingEmptySubsequences: false)
        guard halves.count == 2, var day = dayComponents(String(halves[0])) else { return nil }
        let time = halves[1]
        guard !time.contains("Z"), !time.contains("+"), !time.contains("-") else { return nil }
        let pieces = time.split(separator: ":")
        guard (2...3).contains(pieces.count), pieces.allSatisfy({ $0.count == 2 }),
            let hour = Int(pieces[0]), let minute = Int(pieces[1]), (0...23).contains(hour),
            (0...59).contains(minute)
        else { return nil }
        let second = pieces.count == 3 ? Int(pieces[2]) : 0
        guard let second, (0...59).contains(second) else { return nil }
        day.hour = hour
        day.minute = minute
        day.second = second
        return day
    }
}
