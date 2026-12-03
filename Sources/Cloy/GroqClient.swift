import Foundation

enum GroqError: LocalizedError, Equatable {
    case missingAPIKey
    case invalidURL
    case httpError(statusCode: Int, message: String)
    case networkFailure(String)
    case decodingFailure

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "Add your Groq API key in Settings (gear icon)."
        case .invalidURL:
            return "Invalid Groq endpoint URL."
        case .httpError(let code, let message):
            if code == 401 {
                return "Invalid Groq API key (401)."
            } else if code == 429 {
                return "Groq rate limit reached (429). Retrying later."
            }
            return "Groq API error (\(code)): \(message)"
        case .networkFailure(let detail):
            return "Network issue: \(detail)"
        case .decodingFailure:
            return "Unexpected response format from Groq."
        }
    }
}

struct ChatMessage: Identifiable, Equatable, Sendable {
    enum Role: String, Sendable {
        case system
        case user
        case assistant
    }

    let id: UUID
    let role: Role
    var content: String
    var hasImage: Bool

    init(id: UUID = UUID(), role: Role, content: String, hasImage: Bool = false) {
        self.id = id
        self.role = role
        self.content = content
        self.hasImage = hasImage
    }
}

/// Async client for Groq Chat Completions (streaming text + vision) and Whisper transcriptions.
final class GroqClient: Sendable {
    private let session: URLSession
    private let baseURL = "https://api.groq.com/openai/v1"

    init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 30
            config.timeoutIntervalForResource = 120
            config.waitsForConnectivity = false
            self.session = URLSession(configuration: config)
        }
    }

    /// Streams assistant text deltas from Groq `/chat/completions`.
    func streamChat(
        messages: [ChatMessage],
        imageData: Data? = nil,
        config: CloyConfig
    ) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let apiKey = config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !apiKey.isEmpty else {
                        throw GroqError.missingAPIKey
                    }

                    guard let url = URL(string: "\(baseURL)/chat/completions") else {
                        throw GroqError.invalidURL
                    }

                    let model = imageData != nil ? config.visionModel : config.textModel
                    let payload = buildChatPayload(
                        messages: messages,
                        imageData: imageData,
                        model: model,
                        config: config
                    )

                    var request = URLRequest(url: url)
                    request.httpMethod = "POST"
                    request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    request.httpBody = try JSONSerialization.data(withJSONObject: payload)

                    let (bytes, response) = try await session.bytes(for: request)
                    guard let httpResponse = response as? HTTPURLResponse else {
                        throw GroqError.decodingFailure
                    }

                    if !(200...299).contains(httpResponse.statusCode) {
                        var errorBody = ""
                        for try await line in bytes.lines {
                            errorBody += line
                            if errorBody.count > 500 { break }
                        }
                        let msg = Self.extractErrorMessage(from: errorBody) ?? "Request failed"
                        throw GroqError.httpError(statusCode: httpResponse.statusCode, message: msg)
                    }

                    for try await line in bytes.lines {
                        if Task.isCancelled { break }
                        if let delta = Self.parseSSELine(line) {
                            if delta == "[DONE]" {
                                break
                            }
                            if !delta.isEmpty {
                                continuation.yield(delta)
                            }
                        }
                    }

                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch let error as GroqError {
                    SilentLogger.log("GroqError: \(error.localizedDescription)")
                    continuation.finish(throwing: error)
                } catch {
                    SilentLogger.log("Groq stream failure: \(error.localizedDescription)")
                    continuation.finish(throwing: GroqError.networkFailure(error.localizedDescription))
                }
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    /// Transcribes WAV/M4A audio bytes using Groq Whisper (`/audio/transcriptions`).
    func transcribeAudio(audioData: Data, filename: String = "audio.wav", config: CloyConfig) async throws -> String {
        let apiKey = config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !apiKey.isEmpty else {
            throw GroqError.missingAPIKey
        }
        guard let url = URL(string: "\(baseURL)/audio/transcriptions") else {
            throw GroqError.invalidURL
        }

        let boundary = "Boundary-\(UUID().uuidString)"
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        var body = Data()
        func appendField(name: String, value: String) {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".data(using: .utf8)!)
            body.append("\(value)\r\n".data(using: .utf8)!)
        }

        appendField(name: "model", value: config.whisperModel)
        appendField(name: "response_format", value: "json")
        appendField(name: "temperature", value: "0")

        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"file\"; filename=\"\(filename)\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: audio/wav\r\n\r\n".data(using: .utf8)!)
        body.append(audioData)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)

        request.httpBody = body

        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw GroqError.decodingFailure
        }

        if !(200...299).contains(httpResponse.statusCode) {
            let raw = String(data: data, encoding: .utf8) ?? "Transcription failed"
            let msg = Self.extractErrorMessage(from: raw) ?? raw
            throw GroqError.httpError(statusCode: httpResponse.statusCode, message: msg)
        }

        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let text = json["text"] as? String {
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        throw GroqError.decodingFailure
    }

    private func buildChatPayload(
        messages: [ChatMessage],
        imageData: Data?,
        model: String,
        config: CloyConfig
    ) -> [String: Any] {
        var apiMessages: [[String: Any]] = []

        if !config.systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            apiMessages.append([
                "role": "system",
                "content": config.systemPrompt
            ])
        }

        for (index, msg) in messages.enumerated() {
            let isLastUser = (index == messages.count - 1) && (msg.role == .user)
            if isLastUser, let imageData {
                let b64 = imageData.base64EncodedString()
                let contentParts: [[String: Any]] = [
                    ["type": "text", "text": msg.content],
                    [
                        "type": "image_url",
                        "image_url": ["url": "data:image/jpeg;base64,\(b64)"]
                    ]
                ]
                apiMessages.append([
                    "role": msg.role.rawValue,
                    "content": contentParts
                ])
            } else {
                apiMessages.append([
                    "role": msg.role.rawValue,
                    "content": msg.content
                ])
            }
        }

        return [
            "model": model,
            "messages": apiMessages,
            "temperature": config.temperature,
            "max_tokens": config.maxTokens,
            "stream": true
        ]
    }

    /// Parses a single SSE `data: ...` line. Returns `"[DONE]"` on stream end, or content delta.
    static func parseSSELine(_ line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("data:") else { return nil }
        let payload = trimmed.dropFirst(5).trimmingCharacters(in: .whitespaces)
        if payload == "[DONE]" {
            return "[DONE]"
        }
        guard let data = payload.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let first = choices.first,
              let delta = first["delta"] as? [String: Any],
              let content = delta["content"] as? String else {
            return nil
        }
        return content
    }

    static func extractErrorMessage(from raw: String) -> String? {
        guard let data = raw.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let error = json["error"] as? [String: Any],
              let message = error["message"] as? String else {
            return nil
        }
        return message
    }
}
