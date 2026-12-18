import Foundation

public enum Naming {

    public static func asset(_ record: AssetRecord, calendar: Calendar) -> String {
        let filename = record.originalFilename.flatMap { $0.isEmpty ? nil : $0 } ?? "unnamed \(record.mediaType)"
        var parts = [filename, date(record.creationDate, calendar: calendar)]
        if let caption = record.caption.map(singleLine), !caption.isEmpty {
            let shown = caption.count > Configuration.nameCaptionWidth
                ? String(caption.prefix(Configuration.nameCaptionWidth)) + "…" : caption
            parts.append("caption: \(shown)")
        }
        return parts.joined(separator: ", ")
    }

    public static func collection(_ record: CollectionRecord) -> String {
        if let path = record.path, !path.isEmpty { return path }
        if let title = record.localizedTitle, !title.isEmpty { return title }
        if record.collectionListSubtype == "rootFolder" { return "top level" }
        return record.kind == CollectionRecord.collectionListKind ? "untitled folder" : "untitled album"
    }

    public static func matches(_ expected: String, _ present: String) -> Bool {
        let trimmed = { (text: String) in text.trimmingCharacters(in: .whitespacesAndNewlines) }
        return trimmed(expected).caseInsensitiveCompare(trimmed(present)) == .orderedSame
    }

    static func date(_ date: Date?, calendar: Calendar) -> String {
        guard let date else { return "no date" }
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return String(
            format: "%04d-%02d-%02d %02d:%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0, parts.hour ?? 0,
            parts.minute ?? 0)
    }

    private static func singleLine(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
    }

    public static func object(_ record: AssetRecord, calendar: Calendar) -> TouchedObject {
        TouchedObject(name: asset(record, calendar: calendar), identifier: record.localIdentifier)
    }

    public static func object(_ record: CollectionRecord) -> TouchedObject {
        TouchedObject(name: collection(record), identifier: record.localIdentifier)
    }
}
