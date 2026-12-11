import Foundation

enum CloudJSONExtraction {
    /// Cloud models are asked to respond with only a JSON array, but they don't always
    /// obey — strip markdown fences and extract the first balanced `[...]` block.
    static func parseSuggestions(from text: String) throws -> [SuggestionResult] {
        let normalized = stripMarkdownCodeFences(from: text)
        guard let jsonSlice = extractJSONArray(from: normalized) else {
            throw LLMProviderError.invalidResponse("No JSON array found in model output: \(text.prefix(200))")
        }

        if let parsed = decodeSuggestions(from: jsonSlice) {
            return parsed
        }
        // #region agent log
        DebugSessionLog.write(
            hypothesisId: "A-C-D",
            location: "CloudJSONExtraction.parseSuggestions",
            message: "strict decode failed",
            data: [
                "jsonPrefix": String(jsonSlice.prefix(400)),
                "firstObjectKeys": firstObjectKeys(in: jsonSlice),
                "textPrefix": String(text.prefix(200)),
            ]
        )
        // #endregion
        // On-device models copy `tell application "Cursor"` into a JSON string and drop the
        // backslashes. That is the "Unexpected character 'C'" (or 'F' for Finder) failure.
        let repaired = repairUnescapedQuotes(in: jsonSlice)
        guard repaired != jsonSlice, let parsed = decodeSuggestions(from: repaired) else {
            let data = Data(jsonSlice.utf8)
            return try JSONDecoder().decode([CloudSuggestionResult].self, from: data).map { $0.toSuggestionResult() }
        }
        return parsed
    }

    private static func firstObjectKeys(in json: String) -> String {
        guard let data = json.data(using: .utf8),
              let array = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              let first = array.first else {
            return "not-an-array-of-objects"
        }
        return first.keys.sorted().joined(separator: ",")
    }

    private static func decodeSuggestions(from json: String) -> [SuggestionResult]? {
        guard let data = json.data(using: .utf8),
              let cloudResults = try? JSONDecoder().decode([CloudSuggestionResult].self, from: data) else {
            return nil
        }
        return cloudResults.map { $0.toSuggestionResult() }
    }

    /// A `"` ends a JSON string only when the next non-space character is a structural
    /// token (`:`, `,`, `}`, `]`). Any other quote is content and gets a backslash.
    /// Raw newlines inside a string are escaped the same way.
    static func repairUnescapedQuotes(in json: String) -> String {
        let characters = Array(json)
        var repaired = ""
        repaired.reserveCapacity(characters.count + 8)
        var inString = false
        var escaped = false

        for index in characters.indices {
            let character = characters[index]
            if escaped {
                repaired.append(character)
                escaped = false
                continue
            }
            if character == "\\" {
                repaired.append(character)
                if inString { escaped = true }
                continue
            }
            if character == "\"" {
                if !inString {
                    inString = true
                    repaired.append(character)
                } else if quoteClosesString(characters, at: index) {
                    inString = false
                    repaired.append(character)
                } else {
                    repaired.append("\\\"")
                }
                continue
            }
            if inString, character == "\n" || character == "\r" {
                repaired.append("\\n")
                continue
            }
            repaired.append(character)
        }
        return repaired
    }

    private static func quoteClosesString(_ characters: [Character], at index: Int) -> Bool {
        var next = characters.index(after: index)
        while next < characters.endIndex, characters[next].isWhitespace {
            next = characters.index(after: next)
        }
        guard next < characters.endIndex else { return true }
        switch characters[next] {
        case ":", ",", "}", "]":
            return true
        default:
            return false
        }
    }

    static func isJSONParseFailure(_ error: Error) -> Bool {
        if error is DecodingError { return true }
        if case LLMProviderError.invalidResponse = error { return true }
        return false
    }

    private static func stripMarkdownCodeFences(from text: String) -> String {
        var result = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if result.hasPrefix("```") {
            result = String(result.drop(while: { $0 != "\n" }).dropFirst())
            if let closingFence = result.range(of: "\n```", options: .backwards) {
                result = String(result[..<closingFence.lowerBound])
            }
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func extractJSONArray(from text: String) -> String? {
        guard let start = text.firstIndex(of: "[") else { return nil }

        var depth = 0
        var inString = false
        var escaped = false

        for index in text.indices[start...] {
            let character = text[index]
            if escaped {
                escaped = false
                continue
            }
            if inString {
                if character == "\\" {
                    escaped = true
                } else if character == "\"" {
                    inString = false
                }
                continue
            }

            switch character {
            case "\"":
                inString = true
            case "[":
                depth += 1
            case "]":
                depth -= 1
                if depth == 0 {
                    return String(text[start...index])
                }
            default:
                break
            }
        }

        return nil
    }
}
