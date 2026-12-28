import Foundation

/// The one judge-model edit of a policy file: patch only the `model` and `fallback_model`
/// values in `[judge]`, then reparse and compare every other field before returning bytes.
/// Anything shaped differently (dotted or inline judge tables) is refused rather than
/// guessed at, so a file this edit does not understand is never rewritten here.
public enum JudgePolicyEdit {
    /// Trims a typed selector and rejects blank segments, embedded whitespace, controls and
    /// a missing slash. The omp role `@judge` is its own valid selector.
    public static func cleanedSelector(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        guard !trimmed.unicodeScalars.contains(where: { $0.value <= 0x20 || $0.value == 0x7F }) else {
            return nil
        }
        if trimmed == "@judge" { return trimmed }
        let segments = trimmed.split(separator: "/", omittingEmptySubsequences: false)
        guard segments.count >= 2, segments.allSatisfy({ !$0.isEmpty }) else { return nil }
        return trimmed
    }

    /// The policy bytes with only the judge model choice changed, verified by reparse.
    public static func patch(
        data: Data, home: String, model: String, fallback: String?
    ) throws(PolicyError) -> Data {
        guard let model = cleanedSelector(model) else {
            throw PolicyError("model \(DisplayText.clean(model)) is not a provider/model selector")
        }
        var cleanedFallback: String?
        if let fallback {
            guard let value = cleanedSelector(fallback) else {
                throw PolicyError(
                    "fallback model \(DisplayText.clean(fallback)) is not a provider/model selector")
            }
            guard value != model else {
                throw PolicyError("fallback model must differ from the primary model")
            }
            cleanedFallback = value
        }
        let original = try Policy(data: data, home: home)
        guard let text = String(validating: data, as: UTF8.self) else {
            throw PolicyError("the file is not UTF-8 text")
        }
        var lines = text.components(separatedBy: "\n")
        let trailingNewline = lines.last == ""
        if trailingNewline { lines.removeLast() }
        var edited: [String]
        if let header = judgeHeaderLine(in: lines) {
            edited = try patchSection(lines, header: header, model: model, fallback: cleanedFallback)
        } else {
            try refuseEmbeddedJudge(in: lines)
            edited = appendSection(lines, model: model, fallback: cleanedFallback)
        }
        if trailingNewline { edited += [""] }
        let patchedData = Data(edited.joined(separator: "\n").utf8)
        let patched = try Policy(data: patchedData, home: home)
        guard patched.judge.model == model, patched.judge.fallbackModel == cleanedFallback,
            patched.judge.omp == original.judge.omp,
            patched.judge.timeoutSeconds == original.judge.timeoutSeconds,
            patched.statement == original.statement,
            patched.onUndecided == original.onUndecided,
            patched.sharedHosts == original.sharedHosts,
            patched.cutoffs == original.cutoffs,
            patched.block == original.block,
            patched.allow == original.allow,
            patched.about == original.about,
            patched.oldKeys == original.oldKeys
        else {
            throw PolicyError("the judge edit could not be verified; nothing was changed")
        }
        return patchedData
    }

    private static func judgeHeaderLine(in lines: [String]) -> Int? {
        for (index, line) in lines.enumerated() {
            let compact = line.filter { $0 != " " && $0 != "\t" }
            if compact == "[judge]" || compact == "[\"judge\"]" || compact == "['judge']" {
                return index
            }
        }
        return nil
    }

    private static func refuseEmbeddedJudge(in lines: [String]) throws(PolicyError) {
        for line in lines {
            if isTableHeader(line) { return }
            guard let assignment = parseAssignment(line) else { continue }
            if assignment.key == "judge" || assignment.key.hasPrefix("judge.") {
                throw PolicyError(
                    "the judge choice is written as a dotted or inline table; edit the policy in a terminal")
            }
        }
    }

    private static func appendSection(
        _ lines: [String], model: String, fallback: String?
    ) -> [String] {
        var result = lines
        if result.last?.trimmingCharacters(in: .whitespaces).isEmpty == false {
            result.append("")
        }
        result.append("[judge]")
        result.append("model = \(quoted(model))")
        if let fallback { result.append("fallback_model = \(quoted(fallback))") }
        return result
    }

    private static func patchSection(
        _ lines: [String], header: Int, model: String, fallback: String?
    ) throws(PolicyError) -> [String] {
        var end = lines.count
        for index in (header + 1)..<lines.count where isTableHeader(lines[index]) {
            end = index
            break
        }
        var result = Array(lines[0...header])
        var modelIndex: Int?
        var sawFallback = false
        for line in lines[(header + 1)..<end] {
            guard let assignment = parseAssignment(line) else {
                result.append(line)
                continue
            }
            switch assignment.key {
            case "model":
                result.append(replacedValue(line, assignment: assignment, value: model))
                modelIndex = result.count - 1
            case "fallback_model":
                sawFallback = true
                if let fallback {
                    result.append(replacedValue(line, assignment: assignment, value: fallback))
                }
            default:
                result.append(line)
            }
        }
        if let modelIndex {
            if let fallback, !sawFallback {
                result.insert("fallback_model = \(quoted(fallback))", at: modelIndex + 1)
            }
        } else {
            result.insert("model = \(quoted(model))", at: header + 1)
            if let fallback, !sawFallback {
                result.insert("fallback_model = \(quoted(fallback))", at: header + 2)
            }
        }
        result.append(contentsOf: lines[end...])
        return result
    }

    private struct Assignment {
        var key: String
        /// Index just past the value token (a quoted string), for keeping any comment.
        var valueEnd: String.Index
    }

    /// Parses `key = "value"` lines with a bare or quoted key and a quoted string value.
    /// Returns nil for anything else (comments, a non-string value, no assignment).
    private static func parseAssignment(_ line: String) -> Assignment? {
        var index = line.startIndex
        index = skipSpaces(in: line, from: index)
        guard index < line.endIndex else { return nil }
        let key: String
        if line[index] == "\"" || line[index] == "'" {
            let quote = line[index]
            let start = line.index(after: index)
            guard let close = line[start...].firstIndex(of: quote) else { return nil }
            key = String(line[start..<close])
            index = line.index(after: close)
        } else {
            var end = index
            while end < line.endIndex,
                line[end].isLetter || line[end].isNumber || line[end] == "_" || line[end] == "-"
                    || line[end] == "."
            {
                end = line.index(after: end)
            }
            guard end > index else { return nil }
            key = String(line[index..<end])
            index = end
        }
        index = skipSpaces(in: line, from: index)
        guard index < line.endIndex, line[index] == "=" else { return nil }
        index = line.index(after: index)
        index = skipSpaces(in: line, from: index)
        guard index < line.endIndex, line[index] == "\"" || line[index] == "'" else { return nil }
        let quote = line[index]
        var cursor = line.index(after: index)
        if quote == "\"" {
            while cursor < line.endIndex {
                if line[cursor] == "\\" {
                    cursor = line.index(after: cursor)
                    if cursor < line.endIndex { cursor = line.index(after: cursor) }
                    continue
                }
                if line[cursor] == "\"" { break }
                cursor = line.index(after: cursor)
            }
        } else {
            while cursor < line.endIndex, line[cursor] != "'" {
                cursor = line.index(after: cursor)
            }
        }
        guard cursor < line.endIndex else { return nil }
        return Assignment(key: key, valueEnd: line.index(after: cursor))
    }

    private static func replacedValue(
        _ line: String, assignment: Assignment, value: String
    ) -> String {
        var index = line.startIndex
        index = skipSpaces(in: line, from: index)
        // Re-find the opening quote, keeping the key and equals side byte-identical.
        var cursor = index
        if line[cursor] == "\"" || line[cursor] == "'" {
            let quote = line[cursor]
            cursor = line.index(after: cursor)
            while cursor < line.endIndex, line[cursor] != quote { cursor = line.index(after: cursor) }
            cursor = line.index(after: cursor)
        } else {
            while cursor < line.endIndex, line[cursor] != "=" { cursor = line.index(after: cursor) }
        }
        guard let equals = line[cursor...].firstIndex(of: "=") else { return line }
        var valueIndex = line.index(after: equals)
        valueIndex = skipSpaces(in: line, from: valueIndex)
        return String(line[..<valueIndex]) + quoted(value) + String(line[assignment.valueEnd...])
    }

    private static func isTableHeader(_ line: String) -> Bool {
        line.trimmingCharacters(in: .whitespaces).hasPrefix("[")
    }

    private static func skipSpaces(in line: String, from index: String.Index) -> String.Index {
        var cursor = index
        while cursor < line.endIndex, line[cursor] == " " || line[cursor] == "\t" {
            cursor = line.index(after: cursor)
        }
        return cursor
    }

    private static func quoted(_ value: String) -> String {
        "\""
            + value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            + "\""
    }
}
