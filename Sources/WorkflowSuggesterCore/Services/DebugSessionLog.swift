import Foundation

public enum DebugSessionLog {
    private static let logURL = URL(fileURLWithPath: "/Users/macairm4/Library/CloudStorage/GoogleDrive-cadastros.online1979@gmail.com/My Drive/Desktop_Antigo/_WorkflowSuggesterApp/.cursor/debug-93c147.log")

    public static func write(hypothesisId: String, location: String, message: String, data: [String: String]) {
        let payload: [String: Any] = [
            "sessionId": "93c147",
            "hypothesisId": hypothesisId,
            "location": location,
            "message": message,
            "data": data,
            "timestamp": Int(Date().timeIntervalSince1970 * 1000),
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: payload),
              var line = String(data: body, encoding: .utf8) else { return }
        line.append("\n")
        let bytes = Data(line.utf8)
        if FileManager.default.fileExists(atPath: logURL.path),
           let handle = try? FileHandle(forWritingTo: logURL) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: bytes)
        } else {
            try? bytes.write(to: logURL)
        }
    }
}
