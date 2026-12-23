import Foundation

enum CollectionVerification {

    static func check(_ edit: AlbumEdit, before: [String], after: [String]) throws {
        let kept = edit.remove.isEmpty ? before : []
        try checkMembers(after, added: kept + edit.add, removed: edit.remove, noun: "album")
    }

    static func check(_ edit: FolderEdit, before: [String], after: [String]) throws {
        let placed = (edit.insert?.identifiers ?? []) + (edit.replace?.identifiers ?? [])
        try checkMembers(after, added: edit.add + placed, removed: edit.remove, noun: "folder")
        guard Set(before).isDisjoint(with: placed) else { return }
        let expected = expected(edit, before: before)
        guard after.count == expected.count else {
            throw ToolError.writeNotVerified("\(after.count) entries of the folder are listed, expected \(expected.count)")
        }
        guard after == expected else {
            throw ToolError.writeNotVerified("the entries of the folder are not in the expected order")
        }
    }

    private static func checkMembers(_ after: [String], added: [String], removed: [String], noun: String) throws {
        let present = Set(after)
        if let missing = added.first(where: { !present.contains($0) }) {
            throw ToolError.writeNotVerified("\(ToolStandard.echo(missing)) is not listed in the \(noun)")
        }
        if let kept = removed.first(where: present.contains) {
            throw ToolError.writeNotVerified("\(ToolStandard.echo(kept)) is still listed in the \(noun)")
        }
    }

    static func expected(_ edit: FolderEdit, before: [String]) -> [String] {
        var known = Set(before)
        let removed = Set(edit.remove)
        var result = (before + edit.add.filter { known.insert($0).inserted }).filter { !removed.contains($0) }
        if let insert = edit.insert {
            for (identifier, index) in zip(insert.identifiers, insert.indexes).sorted(by: { $0.1 < $1.1 }) {
                result.insert(identifier, at: min(index, result.count))
            }
        }
        if let replace = edit.replace {
            for (identifier, index) in zip(replace.identifiers, replace.indexes) where index < result.count {
                result[index] = identifier
            }
        }
        if let move = edit.move {
            let from = move.fromIndexes.sorted().filter { $0 < before.count }
            let moved = from.map { before[$0] }
            let fromSet = Set(from)
            let remaining = before.enumerated().filter { !fromSet.contains($0.offset) }.map(\.element)
            let target = min(move.toIndex, remaining.count)
            result = Array(remaining[..<target]) + moved + Array(remaining[target...])
        }
        return result
    }
}
