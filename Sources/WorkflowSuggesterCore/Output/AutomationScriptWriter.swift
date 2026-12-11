import Foundation

public enum AutomationScriptWriterError: Error, CustomStringConvertible {
    case noApplicationSupportDirectory

    public var description: String {
        "Could not resolve the user's Application Support directory."
    }
}

public struct AutomationScriptWriter: Sendable {
    private let outputDirectory: URL

    /// Exposed so the GUI can list/reveal previously-generated scripts — the CLI never
    /// needed this, it only ever writes.
    public var outputDirectoryURL: URL { outputDirectory }

    public init() throws {
        guard let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            throw AutomationScriptWriterError.noApplicationSupportDirectory
        }
        try self.init(outputDirectory: appSupport
            .appendingPathComponent("WorkflowSuggesterPro", isDirectory: true)
            .appendingPathComponent("GeneratedAutomations", isDirectory: true))
    }

    /// Injectable output directory — tests point this at a temp directory so they never
    /// touch the real ~/Library/Application Support/... tree.
    public init(outputDirectory: URL) throws {
        self.outputDirectory = outputDirectory
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
    }

    public func write(_ suggestions: [SuggestionResult], timestamp: Date) throws -> [URL] {
        let stamp = Self.timestampFormatter.string(from: timestamp)
        var writtenURLs: [URL] = []
        for (index, suggestion) in suggestions.enumerated() {
            let filename = "\(stamp)-\(index)-\(Self.slugify(suggestion.title)).sh"
            let fileURL = uniqueURL(for: filename)
            try Self.scriptContents(for: suggestion).write(to: fileURL, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: fileURL.path)
            writtenURLs.append(fileURL)
        }
        return writtenURLs
    }

    /// Two runs finishing in the same second would otherwise silently overwrite each
    /// other's same-index files — append a counter suffix instead.
    private func uniqueURL(for filename: String) -> URL {
        var candidate = outputDirectory.appendingPathComponent(filename)
        var counter = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            let base = filename.hasSuffix(".sh") ? String(filename.dropLast(3)) : filename
            candidate = outputDirectory.appendingPathComponent("\(base)-\(counter).sh")
            counter += 1
        }
        return candidate
    }

    /// First tokens the prompt contract (`WorkflowPromptFormatting.instruction`) allows in
    /// generated implementations, plus `echo` for harmless placeholders. Anything else is
    /// commented out for human review rather than written as a live command.
    private static let allowedFirstTokens: Set<String> = [
        "open", "cp", "rsync", "mkdir", "osascript", "shortcuts", "echo",
    ]

    private static let maxImplementationLines = 40
    private static let maxLineLength = 500
    private static let maxBlockedCommentLength = 200

    private static func scriptContents(for suggestion: SuggestionResult) -> String {
        // Comment lines stay commented: a cautious model's "# do X later" is reviewable
        // commentary, not a command — earlier versions uncommented it, which turned prose
        // into live shell. Non-comment lines must pass the first-token allow-list and a
        // length bound. Over-long implementations are commented out rather than written live.
        let rawLines = suggestion.implementation.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let body = rawLines.enumerated().map { index, line -> String in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if index >= maxImplementationLines {
                return blockedComment(trimmed.isEmpty ? "(extra line)" : trimmed)
            }
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { return trimmed }
            if trimmed.count > maxLineLength || !usesOnlyAllowedCommands(trimmed) {
                return blockedComment(trimmed)
            }
            return trimmed
        }
        .joined(separator: "\n")

        return """
        #!/bin/sh
        # \(suggestion.title)
        #
        # Rationale: \(suggestion.rationale)
        # Estimated savings: \(suggestion.savings)
        #
        # Review this script before running. WorkflowSuggester Pro does not execute it automatically.
        #
        \(body)
        """
    }

    /// Splits a line on shell command separators (`&&`, `||`, `;`, `|`) and requires every
    /// segment's first token to be allow-listed — so `echo ok && rm -rf ~` is blocked even
    /// though `echo` itself is allowed. A false positive (e.g. a `|` inside an osascript
    /// string) costs one commented line, which the review step can restore.
    private static func usesOnlyAllowedCommands(_ line: String) -> Bool {
        let segments = line
            .replacingOccurrences(of: "&&", with: ";")
            .replacingOccurrences(of: "||", with: ";")
            .split(whereSeparator: { $0 == ";" || $0 == "|" })
        return segments.allSatisfy { segment in
            guard let token = segment
                .trimmingCharacters(in: .whitespaces)
                .split(separator: " ", maxSplits: 1)
                .first
            else { return true }
            return allowedFirstTokens.contains(String(token))
        }
    }

    private static func blockedComment(_ line: String) -> String {
        let prefix = "# BLOCKED (review needed): "
        let room = max(0, maxBlockedCommentLength - prefix.count)
        let clipped = line.count > room ? String(line.prefix(room)) : line
        return prefix + clipped
    }

    private static func slugify(_ title: String) -> String {
        let allowed = CharacterSet.alphanumerics
        let dashed = title.lowercased().unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" }
        let collapsed = String(dashed).split(separator: "-", omittingEmptySubsequences: true).joined(separator: "-")
        return collapsed.isEmpty ? "automation" : collapsed
    }

    private static let timestampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        formatter.timeZone = TimeZone.current
        return formatter
    }()
}
