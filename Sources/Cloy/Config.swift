import Foundation

/// Silent, fail-safe file logger. Never prints alerts or interrupts UI.
enum SilentLogger {
    private static let queue = DispatchQueue(label: "com.cloy.logger", qos: .utility)

    static var logFileURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return appSupport.appendingPathComponent("Cloy/cloy.log")
    }

    static func log(_ message: String) {
        queue.async {
            let timestamp = ISO8601DateFormatter().string(from: Date())
            let line = "[\(timestamp)] \(message)\n"
            let url = logFileURL
            let dir = url.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            if let data = line.data(using: .utf8) {
                if FileManager.default.fileExists(atPath: url.path) {
                    if let handle = try? FileHandle(forWritingTo: url) {
                        defer { try? handle.close() }
                        _ = try? handle.seekToEnd()
                        try? handle.write(contentsOf: data)
                    }
                } else {
                    try? data.write(to: url, options: .atomic)
                }
            }
        }
    }
}

/// Persistent user configuration stored in Application Support.
struct CloyConfig: Codable, Equatable, Sendable {
    var apiKey: String
    var textModel: String
    var visionModel: String
    var whisperModel: String
    var systemPrompt: String
    var windowOpacity: Double
    var temperature: Double
    var maxTokens: Int

    static let defaultSystemPrompt = """
    You are a crisp, high-signal technical interview assistant.
    - For DSA questions: Always write code in Python. Provide:
      1) Concise problem/intuition summary (1-2 lines).
      2) Brute-Force approach: brief idea, Time & Space complexity, clean Python code (minimal comments).
      3) Optimal approach: brief idea, Time & Space complexity, clean Python code (minimal comments).
    - For Development & System Design (SDE/SDSE) questions: Give crisp, to-the-point answers and always include concrete examples.
    - Always wrap code in fenced markdown blocks with language tags (e.g. ```python). No filler.
    """

    static let `default` = CloyConfig(
        apiKey: "",
        textModel: "openai/gpt-oss-120b",
        visionModel: "qwen/qwen3.8-27b",
        whisperModel: "whisper-large-v3-turbo",
        systemPrompt: defaultSystemPrompt,
        windowOpacity: 0.92,
        temperature: 0.3,
        maxTokens: 1024
    )

    static let availableTextModels: [String] = [
        "openai/gpt-oss-120b",
        "openai/gpt-oss-20b",
        "qwen/qwen3.8-27b",
        "qwen/qwen3.6-27b"
    ]

    static let availableVisionModels: [String] = [
        "qwen/qwen3.8-27b",
        "qwen/qwen3.6-27b"
    ]
}

@MainActor
final class ConfigStore {
    static let shared = ConfigStore()

    private let fileURL: URL

    init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.fileURL = appSupport.appendingPathComponent("Cloy/config.json")
        }
    }

    func load() -> CloyConfig {
        var config = CloyConfig.default
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode(CloyConfig.self, from: data) {
            config = decoded
        }

        // Fall back to GROQ_API_KEY environment variable if saved key is empty
        if config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let envKey = ProcessInfo.processInfo.environment["GROQ_API_KEY"],
           !envKey.isEmpty {
            config.apiKey = envKey
        }
        return config
    }

    func save(_ config: CloyConfig) {
        do {
            let dir = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(config)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            SilentLogger.log("Failed to save config: \(error.localizedDescription)")
        }
    }
}
