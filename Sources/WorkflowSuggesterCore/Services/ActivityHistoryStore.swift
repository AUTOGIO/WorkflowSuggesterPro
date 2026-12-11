import Foundation

public enum ActivityHistoryStoreError: Error, CustomStringConvertible {
    case noApplicationSupportDirectory

    public var description: String {
        "Could not resolve the user's Application Support directory."
    }
}

/// JSONL activity history under Application Support. Tests inject a temporary directory.
public struct ActivityHistoryStore: Sendable {
    public let directory: URL
    public let fileURL: URL

    public init() throws {
        guard let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            throw ActivityHistoryStoreError.noApplicationSupportDirectory
        }
        try self.init(directory: appSupport
            .appendingPathComponent("WorkflowSuggesterPro", isDirectory: true)
            .appendingPathComponent("ActivityHistory", isDirectory: true))
    }

    public init(directory: URL) throws {
        self.directory = directory
        self.fileURL = directory.appendingPathComponent("events.jsonl")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    public func append(_ events: [ActivityEvent]) throws {
        guard !events.isEmpty else { return }
        let text = try events.map { try encodeLine($0) }.joined()
        if FileManager.default.fileExists(atPath: fileURL.path) {
            let handle = try FileHandle(forWritingTo: fileURL)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(text.utf8))
        } else {
            try Data(text.utf8).write(to: fileURL, options: .atomic)
        }
    }

    /// Events that overlap `since` (the interval ends after `since`).
    public func load(since: Date) throws -> [ActivityEvent] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return [] }
        let raw = try String(contentsOf: fileURL, encoding: .utf8)
        return raw.split(separator: "\n", omittingEmptySubsequences: true).compactMap { line in
            guard let event = Self.decodeLine(String(line)) else { return nil }
            return event.timestamp.addingTimeInterval(event.duration) > since ? event : nil
        }
    }

    private static func decodeLine(_ line: String) -> ActivityEvent? {
        guard let data = line.data(using: .utf8) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(ActivityEvent.self, from: data)
    }

    /// Rewrites the file so only events overlapping `since` remain. Retention follows lookback.
    public func prune(keepingEventsSince since: Date) throws {
        let kept = try load(since: since)
        let text = try kept.map { try encodeLine($0) }.joined()
        try Data(text.utf8).write(to: fileURL, options: .atomic)
    }

    private func encodeLine(_ event: ActivityEvent) throws -> String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(event)
        return String(decoding: data, as: UTF8.self) + "\n"
    }
}
