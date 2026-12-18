import Foundation

enum CollectionVerification {

    static func check(_ edit: CollectionEdit, before: [String], after: [String], noun: String) throws {
        func fail(_ detail: String) -> ToolError { .writeNotVerified(detail) }
        let present = Set(after)
        if !edit.add.isEmpty, let missing = edit.add.first(where: { !present.contains($0) }) {
            throw fail("\(ToolStandard.echo(missing)) is not in the \(noun)")
        }
        if !edit.remove.isEmpty, let kept = edit.remove.first(where: present.contains) {
            throw fail("\(ToolStandard.echo(kept)) is still in the \(noun)")
        }
        let known = Set(before)
        for list in [edit.insert, edit.replace].compactMap({ $0 }) {
            if let missing = list.identifiers.first(where: { !present.contains($0) }) {
                throw fail("\(ToolStandard.echo(missing)) is not in the \(noun)")
            }
        }
        let alreadyThere = [edit.insert, edit.replace].compactMap { $0 }.contains { $0.identifiers.contains(where: known.contains) }
        if alreadyThere { return }
        let expected = Self.expected(edit, before: before)
        guard after.count == expected.count else {
            throw fail("the \(noun) holds \(after.count) entries, expected \(expected.count)")
        }
        guard after == expected else {
            throw fail("the entries of the \(noun) are not in the expected order")
        }
    }

    static func expected(_ edit: CollectionEdit, before: [String]) -> [String] {
        var result = before
        if !edit.add.isEmpty {
            var known = Set(before)
            for identifier in edit.add where known.insert(identifier).inserted { result.append(identifier) }
        }
        if !edit.remove.isEmpty {
            let removed = Set(edit.remove)
            result.removeAll { removed.contains($0) }
        }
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
