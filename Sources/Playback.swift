import AVFoundation
import Foundation

private struct SpeechRequest: Encodable, Hashable {
    let text: String
    let voice: String
}

// One pipe per helper. Keep the blocking I/O away from the UI and serialize requests.
private final class Worker: @unchecked Sendable {
    let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    private let queue = DispatchQueue(label: "WindowTalkOSS.voice.pipe")

    init(local: LocalSpeech) throws {
        process.executableURL = local.executable.absoluteURL
        process.arguments = [local.model.path, local.voices.path]
        process.environment = ProcessInfo.processInfo.environment.filter {
            ["HOME", "TMPDIR", "PATH", "LANG", "USER"].contains($0.key)
        }
        process.standardInput = input
        process.standardOutput = output
        process.standardError = ProcessInfo.processInfo.environment["WINDOWTALK_DEBUG_VOICE"] == "1" ? FileHandle.standardError : FileHandle.nullDevice
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        try process.run()
        if ProcessInfo.processInfo.environment["WINDOWTALK_DEBUG_VOICE"] == "1" {
            NSLog("Started %@ pid %d model %@", local.executable.path, process.processIdentifier, local.model.path)
        }
    }
    func terminate() {
        if process.isRunning { process.terminate() }
    }
    private func read(_ count: Int) throws -> Data {
        var result = Data()
        while result.count < count {
            guard let bytes = try output.fileHandleForReading.read(upToCount: count - result.count),
                  !bytes.isEmpty else {
                if ProcessInfo.processInfo.environment["WINDOWTALK_DEBUG_VOICE"] == "1" {
                    NSLog("Worker closed. running: %d",process.isRunning ? 1 : 0)
                    if !process.isRunning { NSLog("Status %d", process.terminationStatus) }
                }
                throw Problem("MLX 引擎已退出，请检查可用内存及模型文件。")
            }
            result.append(bytes)
        }
        return result
    }
    // The helper sends length-prefixed PCM WAV chunks. 0 ends a sentence, UInt32.max signals failure.
    func render(_ request: SpeechRequest) -> AsyncThrowingStream<Data, Error> {
        AsyncThrowingStream { continuation in
            queue.async { [self] in
                do {
                    var message = try JSONEncoder().encode(request)
                    message.append(10)
                    try input.fileHandleForWriting.write(contentsOf: message)
                    var total = 0
                    while true {
                        let header = try read(4)
                        let length = Int(UInt32(littleEndian: header.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }))
                        if length == 0 && total > 0 { break }
                        guard (46...100_000).contains(length), length % 2 == 0, total + length <= 4_000_000
                        else { throw Problem("本地语音生成失败，请重试。") }
                        total += length
                        continuation.yield(try read(length))
                    }
                    continuation.finish()
                } catch { continuation.finish(throwing: error) }
            }
        }
    }
}

// One continuous audio graph per reply. Queue buffers on the same sample timeline.
@MainActor
private final class StreamOutput {
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 24000, channels: 1)!
    private(set) var pending = 0
    private(set) var started = false
    var rendered: Bool {
        guard let time = node.lastRenderTime, let pos = node.playerTime(forNodeTime: time) else { return false }
        return pos.sampleTime > 0
    }

    init(rate: Float, muted: Bool) throws {
        engine.attach(node)
        if rate == 1 {
            engine.connect(node, to: engine.mainMixerNode, format: format)
        } else {
            let pitch = AVAudioUnitTimePitch()
            pitch.rate = rate
            engine.attach(pitch)
            engine.connect(node, to: pitch, format: format)
            engine.connect(pitch, to: engine.mainMixerNode, format: format)
        }
        if muted { engine.mainMixerNode.outputVolume = 0 }
        engine.prepare()
        try engine.start()
    }

    func append(_ wave: Data) throws {
        // VoiceEngine.wave always emits mono 24 kHz signed 16-bit PCM and a 44-byte header.
        let count = (wave.count - 44) / 2
        guard count > 0, wave.starts(with: "RIFF".utf8),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
              let samples = buffer.floatChannelData?[0] else { throw Problem("无法解码本地音频。") }
        buffer.frameLength = AVAudioFrameCount(count)
        wave.withUnsafeBytes { raw in
            for i in 0..<count {
                samples[i] = Float(raw.loadUnaligned(fromByteOffset: 44 + 2*i, as: Int16.self)) / 32768
            }
        }
        pending += 1
        node.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in self?.pending -= 1 }
        }
    }

    func start() throws {
        guard !started, pending > 0 else { return }
        guard engine.isRunning else { throw Problem("请检查音频输出设备。") }
        node.play()
        started = true
    }

    func drain() async throws {
        var remaining = 11000
        while pending > 0 {
            guard engine.isRunning && node.isPlaying && remaining > 0 else { throw Problem("音频输出已中断。") }
            try await Task.sleep(for: .milliseconds(10))
            remaining -= 1
        }
    }

    func stop() { node.stop(); engine.stop() }
}

@MainActor
final class VoicePlayer: ObservableObject {
    let local: LocalSpeech
    private var worker: Worker?
    private var timeout: Task<Void, Never>?
    private var idle: Task<Void, Never>?
    private var rendering = false
    private var run: Task<Void, Never>?
    private var generation = UUID()
    private var output: StreamOutput?
    private var cache: [(request: SpeechRequest, chunks: [Data], bytes: Int)] = []
    private let muted: Bool
    var hasRenderedAudio: Bool { output?.rendered == true }
    var onChunk: ((Data) -> Void)?
    private(set) var underruns = 0
    @Published private(set) var previewID: String?
    @Published private(set) var loading = false
    @Published private(set) var playing = false
    @Published private(set) var issue = ""

    init(local: LocalSpeech = LocalSpeech(), muted: Bool = false) {
        self.local = local
        self.muted = muted
    }

    func clearCache() { cache.removeAll() }

    private func scheduleUnload() {
        idle?.cancel()
        idle = Task { [weak self] in
            try? await Task.sleep(for: .seconds(180))
            if !Task.isCancelled { self?.unload() }
        }
    }

    // Overlap model loading with the network request. Never send the user's input to the helper.
    func preload() {
        guard !rendering, local.engineReady else { return }
        if worker?.process.isRunning != true { worker = try? Worker(local: local) }
        scheduleUnload()
    }

    func unload() {
        worker?.terminate()
        worker = nil
        idle?.cancel()
        timeout?.cancel()
        rendering = false
    }

    func stop() {
        generation = UUID()
        run?.cancel()
        run = nil
        if rendering { unload() }
        output?.stop()
        output = nil
        previewID = nil
        loading = false
        playing = false
        issue = ""
    }

    func preview(_ preset: VoicePreset, rate: Float) {
        if previewID == preset.id { stop(); return }
        stop()
        var profile = Profile()
        profile.voice = preset.id
        profile.rate = rate
        play([Line(emotion: .neutral, text: "你回来啦！忙了一天，先坐下来喝口水吧。")], profile: profile)
        previewID = preset.id
    }

    private func frames(for request: SpeechRequest, id: UUID) throws -> AsyncThrowingStream<Data, Error> {
        if let hit = cache.last(where: { $0.request == request }) {
            return AsyncThrowingStream { continuation in
                for data in hit.chunks { continuation.yield(data) }
                continuation.finish()
            }
        }
        guard local.canRead(request.voice) else { throw Problem("本地语音模型或音色文件缺失，请检查声音设置。") }
        idle?.cancel()
        if worker?.process.isRunning != true { worker = try Worker(local: local) }
        guard let worker else { throw Problem("无法启动本地语音引擎。") }
        rendering = true
        timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(120))
            if !Task.isCancelled, self?.generation == id { self?.unload() }
        }
        return worker.render(request)
    }

    private func complete(_ request: SpeechRequest, chunks: [Data]) {
        guard rendering else { return }
        rendering = false
        timeout?.cancel()
        scheduleUnload()
        // In-memory only. Never cache partial or cancelled sentences.
        cache.append((request, chunks, chunks.reduce(0) { $0 + $1.count }))
        while cache.count > 32 || cache.reduce(0, { $0 + $1.bytes }) > 8_000_000 { cache.removeFirst() }
    }

    // Limit the acoustic context, preferring punctuation as a split point.
    static func chunks(_ lines: [Line]) -> [Line] {
        var result = [Line]()
        for line in lines {
            var tail = line.text[...]
            while !tail.isEmpty {
                let leading = tail.prefix(88)
                var end = leading.endIndex
                if end != tail.endIndex, let pivot = leading.lastIndex(where: { "，。！？、；,!?;\n".contains($0) }),
                   leading.distance(from: leading.startIndex, to: pivot) > 30 {
                    end = leading.index(after: pivot)
                }
                let value = String(tail[..<end]).clean
                if !value.isEmpty { result.append(Line(emotion: line.emotion, text: value)) }
                tail = tail[end...]
            }
        }
        return result
    }
    func play(_ input: [Line], profile: Profile, show: @escaping (Line) -> Void = { _ in },
              finish: @escaping (String?) -> Void = { _ in }) {
        stop()
        let lines = Self.chunks(input)
        guard let first = lines.first else { return }
        let id = generation
        playing = true
        loading = true
        show(first)
        run = Task {
            do {
                try Task.checkCancellation()
                let rate = min(1.25, max(0.75, profile.rate / 0.48))
                let sink = try StreamOutput(rate: rate, muted: muted)
                output = sink
                // Cap lookahead at one sentence, and switch the face as each sentence starts.
                underruns = 0
                let requests = lines.map { SpeechRequest(text: $0.text, voice: profile.voice) }
                var stream = try frames(for: requests[0], id: id)
                for (index, line) in lines.enumerated() {
                    try Task.checkCancellation()
                    guard id == generation else { return }
                    if index > 0 { show(line) }
                    loading = true
                    var chunks = [Data]()
                    for try await frame in stream {
                        try Task.checkCancellation()
                        guard generation == id else { return }
                        if !chunks.isEmpty && sink.pending == 0 { underruns += 1 }
                        try sink.append(frame)
                        chunks.append(frame)
                        onChunk?(frame)
                        // Leave a small cushion for variable GPU load. Full-precision fallback
                        // can run slower than playback, so it waits for the first sentence.
                        if local.accelerated && sink.pending >= 2 {
                            try sink.start()
                            loading = false
                        }
                    }
                    try Task.checkCancellation()
                    guard id == generation, !chunks.isEmpty else { throw Problem("没有收到语音。") }
                    complete(requests[index], chunks: chunks)
                    try sink.start()
                    loading = false
                    if index+1 < lines.count {
                        stream = try frames(for: requests[index+1], id: id)
                    }
                    try await sink.drain()
                }
                guard generation == id else { return }
                stop()
                finish(nil)
            } catch {
                guard generation == id else { return }
                stop()
                issue = error.localizedDescription
                finish(issue)
            }
        }
    }
}
