import Foundation
import XCTest
@testable import Cloy

final class CloyTests: XCTestCase {
    func testSSELineParsing() {
        let chunk = #"data: {"id":"1","choices":[{"delta":{"content":"Hello"}}]}"#
        XCTAssertEqual(GroqClient.parseSSELine(chunk), "Hello")
        XCTAssertEqual(GroqClient.parseSSELine("data: [DONE]"), "[DONE]")
        XCTAssertNil(GroqClient.parseSSELine("event: ping"))
        XCTAssertNil(GroqClient.parseSSELine(""))
    }

    func testErrorExtraction() {
        let raw = #"{"error":{"message":"Invalid API Key","type":"invalid_request_error"}}"#
        XCTAssertEqual(GroqClient.extractErrorMessage(from: raw), "Invalid API Key")
        XCTAssertNil(GroqClient.extractErrorMessage(from: "not json"))
    }

    func testWavEncodingHeader() {
        let samples: [Int16] = [0, 100, -100, 32767]
        let wav = AudioCaptureManager.encodeWAV(samples: samples, sampleRate: 16_000, channels: 1)
        XCTAssertEqual(wav.count, 44 + samples.count * 2)
        XCTAssertEqual(String(data: wav.prefix(4), encoding: .ascii), "RIFF")
        XCTAssertEqual(String(data: wav.subdata(in: 8..<12), encoding: .ascii), "WAVE")
    }

    @MainActor
    func testConfigSaveAndLoad() {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("cloy-test-\(UUID().uuidString)/config.json")
        let store = ConfigStore(fileURL: tempURL)

        var cfg = CloyConfig.default
        cfg.apiKey = "gsk_test_123"
        cfg.windowOpacity = 0.75
        store.save(cfg)

        let loaded = store.load()
        XCTAssertEqual(loaded.apiKey, "gsk_test_123")
        XCTAssertEqual(loaded.windowOpacity, 0.75)

        try? FileManager.default.removeItem(at: tempURL.deletingLastPathComponent())
    }
}
