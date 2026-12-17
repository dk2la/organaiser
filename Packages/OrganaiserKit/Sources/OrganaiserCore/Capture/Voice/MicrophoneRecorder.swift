#if canImport(AVFoundation)
import AVFoundation
import Foundation

/// The production `AudioRecorder`: the default microphone through `AVAudioEngine`, converted to
/// 16 kHz mono 16-bit PCM and handed out in ~100 ms chunks. Nothing is written to disk.
/// Not unit-tested (it needs a microphone); the Capture flow is tested with `FakeAudioRecorder`.
public final class MicrophoneRecorder: AudioRecorder, @unchecked Sendable {
    private let lock = NSLock()
    private var engine: AVAudioEngine?
    private var pump: PCMPump?

    public init() {}

    public func requestPermission() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: true
        case .notDetermined: await AVCaptureDevice.requestAccess(for: .audio)
        default: false
        }
    }

    public func start() async throws -> AsyncThrowingStream<Data, Error> {
        await stop()
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement)
        try session.setActive(true, options: .notifyOthersOnDeactivation)
        #endif
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let inputFormat = input.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0,
              let target = AVAudioFormat(
                commonFormat: .pcmFormatInt16,
                sampleRate: Double(AudioFormat.sampleRate),
                channels: 1,
                interleaved: true),
              let converter = AVAudioConverter(from: inputFormat, to: target)
        else { throw MicrophoneError.noMicrophone }

        let (stream, continuation) = AsyncThrowingStream<Data, Error>.makeStream()
        let pump = PCMPump(converter: converter, target: target, continuation: continuation)
        input.installTap(onBus: 0, bufferSize: 4_096, format: inputFormat, block: pump.tapBlock())
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            throw error
        }
        lock.withLock {
            self.engine = engine
            self.pump = pump
        }
        return stream
    }

    public func stop() async {
        let (engine, pump) = lock.withLock {
            defer { self.engine = nil; self.pump = nil }
            return (self.engine, self.pump)
        }
        guard let engine else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        pump?.finish()
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }
}

/// Why recording could not start.
public enum MicrophoneError: LocalizedError {
    case noMicrophone

    public var errorDescription: String? {
        switch self {
        case .noMicrophone: "No microphone was found."
        }
    }
}

/// Converts tap buffers on the audio thread and yields fixed-size PCM chunks.
private final class PCMPump: @unchecked Sendable {
    private let converter: AVAudioConverter
    private let target: AVAudioFormat
    private let continuation: AsyncThrowingStream<Data, Error>.Continuation
    private let lock = NSLock()
    private var pending = Data()

    init(
        converter: AVAudioConverter,
        target: AVAudioFormat,
        continuation: AsyncThrowingStream<Data, Error>.Continuation
    ) {
        self.converter = converter
        self.target = target
        self.continuation = continuation
    }

    /// Made outside any actor, so the tap may run on the real-time audio thread.
    func tapBlock() -> AVAudioNodeTapBlock {
        { [self] buffer, _ in convert(buffer) }
    }

    private func convert(_ buffer: AVAudioPCMBuffer) {
        let ratio = target.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 32
        guard let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return }
        let input = InputOnce(buffer)
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, inputStatus in
            input.next(inputStatus)
        }
        guard status != .error, output.frameLength > 0, let samples = output.int16ChannelData else { return }
        let bytes = Data(bytes: samples[0], count: Int(output.frameLength) * MemoryLayout<Int16>.size)
        let chunks: [Data] = lock.withLock {
            pending.append(bytes)
            var chunks: [Data] = []
            while pending.count >= AudioFormat.chunkBytes {
                chunks.append(Data(pending.prefix(AudioFormat.chunkBytes)))
                pending.removeFirst(AudioFormat.chunkBytes)
            }
            return chunks
        }
        for chunk in chunks { continuation.yield(chunk) }
    }

    /// Sends what is left and ends the stream.
    func finish() {
        let rest = lock.withLock {
            defer { pending = Data() }
            return pending
        }
        if !rest.isEmpty { continuation.yield(rest) }
        continuation.finish()
    }
}

/// Feeds one buffer to `AVAudioConverter`, then reports no more data for this call.
private final class InputOnce: @unchecked Sendable {
    private var buffer: AVAudioPCMBuffer?

    init(_ buffer: AVAudioPCMBuffer) {
        self.buffer = buffer
    }

    func next(_ status: UnsafeMutablePointer<AVAudioConverterInputStatus>) -> AVAudioBuffer? {
        guard let buffer else {
            status.pointee = .noDataNow
            return nil
        }
        self.buffer = nil
        status.pointee = .haveData
        return buffer
    }
}
#endif
