@preconcurrency import AVFoundation
import CoreMedia
import Foundation
import ScreenCaptureKit

enum AudioCaptureError: LocalizedError {
    case permissionDenied
    case engineFailure(String)
    case emptyRecording

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Screen & System Audio permission required in System Settings."
        case .engineFailure(let detail):
            return "Audio unavailable: \(detail)"
        case .emptyRecording:
            return "No audio captured."
        }
    }
}

/// Thread-safe dual-channel sample storage (system audio + microphone) mixed into 16kHz mono PCM.
private final class DualAudioBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var systemSamples: [Int16] = []
    private var micSamples: [Int16] = []

    func clear(keepingCapacity: Bool = false) {
        lock.withLock {
            systemSamples.removeAll(keepingCapacity: keepingCapacity)
            micSamples.removeAll(keepingCapacity: keepingCapacity)
        }
    }

    func appendSystem(_ chunk: [Int16]) {
        lock.withLock {
            systemSamples.append(contentsOf: chunk)
        }
    }

    func appendMic(_ chunk: [Int16]) {
        lock.withLock {
            micSamples.append(contentsOf: chunk)
        }
    }

    func takeMixed() -> [Int16] {
        lock.withLock {
            let sys = systemSamples
            let mic = micSamples
            systemSamples.removeAll()
            micSamples.removeAll()

            if sys.isEmpty { return mic }
            if mic.isEmpty { return sys }

            let total = max(sys.count, mic.count)
            var mixed = [Int16](repeating: 0, count: total)
            for i in 0..<total {
                let s = i < sys.count ? Int32(sys[i]) : 0
                let m = i < mic.count ? Int32(mic[i]) : 0
                let sum = s + m
                mixed[i] = Int16(max(Int32(Int16.min), min(Int32(Int16.max), sum)))
            }
            return mixed
        }
    }
}

/// Receives audio CMSampleBuffers from ScreenCaptureKit and converts them to 16-bit PCM.
private final class SystemAudioStreamOutput: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private let buffer: DualAudioBuffer

    init(buffer: DualAudioBuffer) {
        self.buffer = buffer
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBufferRef: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, CMSampleBufferDataIsReady(sampleBufferRef) else { return }

        guard let formatDesc = CMSampleBufferGetFormatDescription(sampleBufferRef),
              let asbdPtr = CMAudioFormatDescriptionGetStreamBasicDescription(formatDesc) else {
            return
        }
        let asbd = asbdPtr.pointee

        var blockBuffer: CMBlockBuffer?
        var audioBufferList = AudioBufferList()
        let listSize = MemoryLayout<AudioBufferList>.size

        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBufferRef,
            bufferListSizeNeededOut: nil,
            bufferListOut: &audioBufferList,
            bufferListSize: listSize,
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment,
            blockBufferOut: &blockBuffer
        )

        guard status == noErr else { return }

        let mBuffer = audioBufferList.mBuffers
        guard let mData = mBuffer.mData, mBuffer.mDataByteSize > 0 else { return }

        let isFloat = (asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0
        let channels = max(1, Int(asbd.mChannelsPerFrame))

        if isFloat && asbd.mBitsPerChannel == 32 {
            let floatCount = Int(mBuffer.mDataByteSize) / MemoryLayout<Float32>.size
            let floats = mData.bindMemory(to: Float32.self, capacity: floatCount)
            var monoInt16: [Int16] = []
            monoInt16.reserveCapacity(floatCount / channels)

            var i = 0
            while i < floatCount {
                var sum: Float32 = 0
                let available = min(channels, floatCount - i)
                for c in 0..<available {
                    sum += floats[i + c]
                }
                let avg = sum / Float32(available)
                let clamped = max(-1.0, min(1.0, avg))
                monoInt16.append(Int16(clamped * 32767.0))
                i += channels
            }
            buffer.appendSystem(monoInt16)
        } else if !isFloat && asbd.mBitsPerChannel == 16 {
            let intCount = Int(mBuffer.mDataByteSize) / MemoryLayout<Int16>.size
            let ints = mData.bindMemory(to: Int16.self, capacity: intCount)
            if channels == 1 {
                buffer.appendSystem(Array(UnsafeBufferPointer(start: ints, count: intCount)))
            } else {
                var monoInt16: [Int16] = []
                monoInt16.reserveCapacity(intCount / channels)
                var i = 0
                while i < intCount {
                    monoInt16.append(ints[i])
                    i += channels
                }
                buffer.appendSystem(monoInt16)
            }
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        SilentLogger.log("System audio SCStream stopped: \(error.localizedDescription)")
    }
}

/// Captures BOTH system audio (Google Meet/Zoom) via ScreenCaptureKit AND your microphone
/// via AVAudioEngine (when already authorized), mixing them into 16kHz mono WAV in memory.
/// Never triggers unexpected OS permission popups mid-interview.
@MainActor
final class AudioCaptureManager {
    private var scStream: SCStream?
    private var streamOutput: SystemAudioStreamOutput?
    private var micEngine: AVAudioEngine?
    private let audioQueue = DispatchQueue(label: "com.cloy.systemaudio", qos: .userInitiated)
    private let buffer = DualAudioBuffer()
    private(set) var isRecording = false

    /// Only call from Settings so a permission prompt never appears mid-interview.
    static func requestMicPermissionFromSettings() {
        Task {
            _ = await AVCaptureDevice.requestAccess(for: .audio)
        }
    }

    func startRecording() async throws {
        guard !isRecording else { return }

        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch let error as NSError {
            SilentLogger.log("Audio SCShareableContent failed: [\(error.domain):\(error.code)] \(error.localizedDescription)")
            throw AudioCaptureError.permissionDenied
        }

        guard let display = content.displays.first else {
            throw AudioCaptureError.engineFailure("No display found")
        }

        let filter = SCContentFilter(display: display, excludingApplications: [], exceptingWindows: [])

        let config = SCStreamConfiguration()
        config.capturesAudio = true
        config.excludesCurrentProcessAudio = true
        config.sampleRate = 16_000
        config.channelCount = 1
        config.width = 2
        config.height = 2
        config.minimumFrameInterval = CMTime(value: 1, timescale: 1)

        buffer.clear(keepingCapacity: true)
        let output = SystemAudioStreamOutput(buffer: buffer)
        let stream = SCStream(filter: filter, configuration: config, delegate: output)

        do {
            try stream.addStreamOutput(output, type: .audio, sampleHandlerQueue: audioQueue)
            try await stream.startCapture()
            self.streamOutput = output
            self.scStream = stream
            self.isRecording = true
        } catch {
            SilentLogger.log("SCStream startCapture failed: \(error.localizedDescription)")
            throw AudioCaptureError.engineFailure(error.localizedDescription)
        }

        // Also capture user's mic silently if already authorized (never trigger a popup mid-call)
        if AVCaptureDevice.authorizationStatus(for: .audio) == .authorized {
            startMicSilently()
        }
    }

    private func startMicSilently() {
        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        let inputFormat = inputNode.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else { return }

        guard let targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: 16_000,
            channels: 1,
            interleaved: true
        ), let converter = AVAudioConverter(from: inputFormat, to: targetFormat) else {
            return
        }

        inputNode.installTap(onBus: 0, bufferSize: 4096, format: inputFormat) { [buffer] pcmBuffer, _ in
            let ratio = targetFormat.sampleRate / inputFormat.sampleRate
            let frameCapacity = AVAudioFrameCount(Double(pcmBuffer.frameLength) * ratio) + 16
            guard let converted = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: frameCapacity) else {
                return
            }

            var error: NSError?
            var consumed = false
            converter.convert(to: converted, error: &error) { _, outStatus in
                if consumed {
                    outStatus.pointee = .noDataNow
                    return nil
                }
                consumed = true
                outStatus.pointee = .haveData
                return pcmBuffer
            }

            guard error == nil, let channelData = converted.int16ChannelData?[0] else { return }
            let count = Int(converted.frameLength)
            buffer.appendMic(Array(UnsafeBufferPointer(start: channelData, count: count)))
        }

        do {
            try engine.start()
            self.micEngine = engine
        } catch {
            inputNode.removeTap(onBus: 0)
            SilentLogger.log("Mic AVAudioEngine failed silently: \(error.localizedDescription)")
        }
    }

    func stopRecordingAndBuildWAV() async throws -> Data {
        if let scStream {
            try? await scStream.stopCapture()
        }
        scStream = nil
        streamOutput = nil

        if let micEngine {
            micEngine.inputNode.removeTap(onBus: 0)
            micEngine.stop()
        }
        micEngine = nil
        isRecording = false

        let samples = buffer.takeMixed()
        guard !samples.isEmpty else {
            throw AudioCaptureError.emptyRecording
        }

        return Self.encodeWAV(samples: samples, sampleRate: 16_000, channels: 1)
    }

    func cancelRecording() {
        let stream = scStream
        scStream = nil
        streamOutput = nil

        if let micEngine {
            micEngine.inputNode.removeTap(onBus: 0)
            micEngine.stop()
        }
        micEngine = nil
        isRecording = false
        buffer.clear()

        if let stream {
            Task {
                try? await stream.stopCapture()
            }
        }
    }

    /// Encodes 16-bit PCM mono samples into a standard RIFF/WAVE Data buffer.
    static func encodeWAV(samples: [Int16], sampleRate: UInt32, channels: UInt16) -> Data {
        let bitsPerSample: UInt16 = 16
        let byteRate = sampleRate * UInt32(channels) * UInt32(bitsPerSample / 8)
        let blockAlign = channels * (bitsPerSample / 8)
        let dataSize = UInt32(samples.count * MemoryLayout<Int16>.size)
        let chunkSize = 36 + dataSize

        var data = Data(capacity: Int(44 + dataSize))
        data.append("RIFF".data(using: .ascii)!)
        data.append(withUnsafeBytes(of: chunkSize.littleEndian) { Data($0) })
        data.append("WAVE".data(using: .ascii)!)
        data.append("fmt ".data(using: .ascii)!)
        data.append(withUnsafeBytes(of: UInt32(16).littleEndian) { Data($0) })
        data.append(withUnsafeBytes(of: UInt16(1).littleEndian) { Data($0) }) // PCM
        data.append(withUnsafeBytes(of: channels.littleEndian) { Data($0) })
        data.append(withUnsafeBytes(of: sampleRate.littleEndian) { Data($0) })
        data.append(withUnsafeBytes(of: byteRate.littleEndian) { Data($0) })
        data.append(withUnsafeBytes(of: blockAlign.littleEndian) { Data($0) })
        data.append(withUnsafeBytes(of: bitsPerSample.littleEndian) { Data($0) })
        data.append("data".data(using: .ascii)!)
        data.append(withUnsafeBytes(of: dataSize.littleEndian) { Data($0) })
        samples.withUnsafeBytes { raw in
            data.append(contentsOf: raw)
        }
        return data
    }
}
