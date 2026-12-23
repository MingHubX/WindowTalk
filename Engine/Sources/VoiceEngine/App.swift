import Foundation
import Darwin
import MLX
import MLXAudioCore
import MLXAudioTTS

// Only this helper loads Metal and the MLX model. No network, API credentials or conversation history.
struct Request: Decodable {
    let text: String
    let voice: String
}

extension Data {
    mutating func le<T: FixedWidthInteger>(_ number: T) {
        Swift.withUnsafeBytes(of: number.littleEndian) { append(contentsOf: $0) }
    }
}

@main
struct VoiceEngine {
    static func wave(_ samples: [Float], rate: Int) -> Data {
        let length = UInt32(samples.count * 2)
        var out = Data("RIFF".utf8)
        out.le(length + 36)
        out.append(contentsOf: "WAVEfmt ".utf8)
        out.le(UInt32(16))
        out.le(UInt16(1))
        out.le(UInt16(1))
        out.le(UInt32(rate))
        out.le(UInt32(rate * 2))
        out.le(UInt16(2))
        out.le(UInt16(16))
        out.append(contentsOf: "data".utf8)
        out.le(length)
        samples.map { Int16((max(-1, min(1, $0)) * 32767).rounded()).littleEndian }
            .withUnsafeBytes { out.append(contentsOf: $0) }
        return out
    }

    typealias Voice = Qwen3TTSModel.Qwen3TTSReferenceConditioning
    static let ids = (1...6).map { String(format: "voice-%02d", $0) }

    static func loadVoice(_ id: String, _ folder: URL) throws -> Voice {
        let file = folder.appendingPathComponent(id + ".safetensors")
        guard ids.contains(id) else { throw CocoaError(.fileReadCorruptFile) }
        let info = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true,
              let size = info.fileSize, size > 8, size <= 32 * 1024 * 1024 else { throw CocoaError(.fileReadCorruptFile) }
        let (arrays, metadata) = try MLX.loadArraysAndMetadata(url: file)
        guard metadata["language"] == "2055",
              let speaker = arrays["speaker"], speaker.size == 2048,
              let speech = arrays["speech"], speech.ndim == 3, speech.dim(0) == 1, speech.dim(1) == 16,
              let text = arrays["text"], text.ndim == 2, text.dim(0) == 1
        else { throw CocoaError(.fileReadCorruptFile) }
        return Voice(speakerEmbedding: speaker, referenceSpeechCodes: speech, referenceTextTokenIDs: text,
                     resolvedLanguage: "chinese", codecLanguageID: 2055)
    }

    static func main() async throws {
        let args = CommandLine.arguments
        if args.count == 2, args[1] == "--self-test" {
            let vector = MLXArray([Float(1), 2, 3])
            guard (vector + vector).asArray(Float.self) == [2, 4, 6] else { exit(1) }
            print("PASS · MLX vector addition")
            return
        }
        guard args.count == 3 else { exit(64) }
        let channel = FileHandle(fileDescriptor: dup(STDOUT_FILENO), closeOnDealloc: true)
        dup2(STDERR_FILENO, STDOUT_FILENO)
        let directory = URL(fileURLWithPath: args[1], isDirectory: true)
        let folder = URL(fileURLWithPath: args[2], isDirectory: true)
        let model = try await Qwen3TTSModel.fromModelDirectory(directory)
        var voices: [String: Voice] = [:]
        while let line = readLine() {
            do {
                let req = try JSONDecoder().decode(Request.self, from: Data(line.utf8))
                let voice = try voices[req.voice] ?? loadVoice(req.voice, folder)
                voices[req.voice] = voice
                var params = model.defaultGenerationParameters
                params.maxTokens = min(780, max(90, req.text.count * 8 + 45))
                params.temperature = 0.65
                params.topK = 40
                var voiced = false
                let stream = model.generateStream(text: req.text, conditioning: voice,
                    generationParameters: params, streamingInterval: 0.48)
                for try await event in stream {
                    guard case .audio(let chunk) = event else { continue }
                    let samples = chunk.asArray(Float.self)
                    guard samples.allSatisfy({ $0.isFinite }) else { throw CocoaError(.fileReadCorruptFile) }
                    if samples.isEmpty { continue }
                    voiced = voiced || samples.contains(where: { abs($0) > 0.001 })
                    let data = wave(samples, rate: model.sampleRate)
                    var header = Data()
                    header.le(UInt32(data.count))
                    try channel.write(contentsOf: header)
                    try channel.write(contentsOf: data)
                }
                guard voiced else { throw CocoaError(.fileReadCorruptFile) }
                try channel.write(contentsOf: Data(repeating: 0, count: 4))
            } catch {
                try channel.write(contentsOf: Data(repeating: 255, count: 4))
            }
        }
    }
}
