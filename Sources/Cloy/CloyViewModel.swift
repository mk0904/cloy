import AppKit
import Foundation
import SwiftUI

@MainActor
final class CloyViewModel: ObservableObject {
    @Published var config: CloyConfig
    @Published var messages: [ChatMessage] = []
    @Published var inputText: String = ""
    @Published var isStreaming: Bool = false
    @Published var isRecordingAudio: Bool = false
    @Published var isTranscribing: Bool = false
    @Published var showSettings: Bool = false
    @Published var inlineNotice: String?
    @Published var copiedMessageID: UUID?

    private let client = GroqClient()
    private let audioManager = AudioCaptureManager()
    private var streamTask: Task<Void, Never>?
    private var noticeTask: Task<Void, Never>?

    init() {
        self.config = ConfigStore.shared.load()
        if self.config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            self.showSettings = true
        }
    }

    func saveConfig() {
        ConfigStore.shared.save(config)
        showNotice("Settings saved.")
    }

    func showNotice(_ message: String, durationSeconds: UInt64 = 4) {
        noticeTask?.cancel()
        inlineNotice = message
        noticeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: durationSeconds * 1_000_000_000)
            guard !Task.isCancelled else { return }
            self?.inlineNotice = nil
        }
    }

    func sendCurrentInput() {
        let trimmed = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        inputText = ""
        sendPrompt(trimmed)
    }

    func sendPrompt(_ prompt: String, imageData: Data? = nil) {
        streamTask?.cancel()
        inlineNotice = nil

        let userMsg = ChatMessage(role: .user, content: prompt, hasImage: imageData != nil)
        messages.append(userMsg)

        let assistantID = UUID()
        messages.append(ChatMessage(id: assistantID, role: .assistant, content: ""))
        isStreaming = true

        let snapshotMessages = Array(messages.dropLast())
        let currentConfig = config

        streamTask = Task { [weak self] in
            guard let self else { return }
            do {
                let stream = client.streamChat(
                    messages: snapshotMessages,
                    imageData: imageData,
                    config: currentConfig
                )
                for try await delta in stream {
                    if Task.isCancelled { break }
                    if let idx = self.messages.firstIndex(where: { $0.id == assistantID }) {
                        self.messages[idx].content += delta
                    }
                }
                if let idx = self.messages.firstIndex(where: { $0.id == assistantID }),
                   self.messages[idx].content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    self.messages.remove(at: idx)
                }
            } catch {
                if let idx = self.messages.firstIndex(where: { $0.id == assistantID }),
                   self.messages[idx].content.isEmpty {
                    self.messages.remove(at: idx)
                }
                self.showNotice(error.localizedDescription, durationSeconds: 5)
            }
            self.isStreaming = false
        }
    }

    func stopStreaming() {
        streamTask?.cancel()
        streamTask = nil
        isStreaming = false
    }

    func captureScreenAndAsk(
        prompt: String = "Analyze what is on my screen and provide a concise, direct solution or answer."
    ) {
        Task { [weak self] in
            guard let self else { return }
            do {
                let jpegData = try await ScreenCaptureManager.captureMainDisplayJPEG()
                self.sendPrompt(prompt, imageData: jpegData)
            } catch {
                self.showNotice(error.localizedDescription, durationSeconds: 5)
            }
        }
    }

    func askClipboard() {
        guard let clip = NSPasteboard.general.string(forType: .string)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !clip.isEmpty else {
            showNotice("Clipboard is empty.")
            return
        }
        sendPrompt("Help me with this:\n\n\(clip)")
    }

    func toggleAudioRecording() {
        if isRecordingAudio {
            stopAudioAndAsk()
        } else {
            startAudioRecording()
        }
    }

    private func startAudioRecording() {
        Task { [weak self] in
            guard let self else { return }
            do {
                try await audioManager.startRecording()
                self.isRecordingAudio = true
                self.showNotice("Listening to Meet/system audio… press ⌘⇧A again to answer.", durationSeconds: 3)
            } catch {
                self.isRecordingAudio = false
                self.showNotice(error.localizedDescription, durationSeconds: 5)
            }
        }
    }

    private func stopAudioAndAsk() {
        isRecordingAudio = false
        isTranscribing = true
        let currentConfig = config

        Task { [weak self] in
            guard let self else { return }
            defer { self.isTranscribing = false }
            do {
                let wavData = try await audioManager.stopRecordingAndBuildWAV()
                let transcript = try await client.transcribeAudio(audioData: wavData, config: currentConfig)
                guard !transcript.isEmpty else {
                    self.showNotice("No speech detected.")
                    return
                }
                self.sendPrompt("Respond concisely to this spoken question/context:\n\n\"\(transcript)\"")
            } catch {
                self.showNotice(error.localizedDescription, durationSeconds: 5)
            }
        }
    }

    func clearConversation() {
        stopStreaming()
        audioManager.cancelRecording()
        isRecordingAudio = false
        isTranscribing = false
        messages.removeAll()
        inlineNotice = nil
    }

    func copyMessage(_ msg: ChatMessage) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(msg.content, forType: .string)
        copiedMessageID = msg.id
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            if self?.copiedMessageID == msg.id {
                self?.copiedMessageID = nil
            }
        }
    }
}
