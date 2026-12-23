import Foundation
import CryptoKit

struct VoicePreset: Identifiable {
    let id: String
    let name: String
    static func selected(_ id: String) -> String {
        all.first(where: { $0.id == id })?.id ?? all[0].id
    }
    static let all = (1...6).map { number in
        let suffix = String(format: "%02d", number)
        return VoicePreset(id: "voice-" + suffix, name: "音色 " + suffix)
    }
}

struct ModelFiles: Decodable, Sendable {
    struct Item: Decodable, Sendable {
        let name: String
        let bytes: Int64
        let sha256: String
    }
    let files: [Item]
    let base: String
    static let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("WindowTalkOSS/Models/Qwen3-TTS-1.7B-Base", isDirectory: true)
    static func bundled(_ name: String) -> ModelFiles? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }
    var total: Int64 { files.reduce(0) { $0 + $1.bytes } }
    static func size(_ file: URL) -> Int64 {
        let info = try? FileManager.default.attributesOfItem(atPath: file.path)
        return info?[.size] as? Int64 ?? 0
    }
    func installed(at root: URL) -> Bool {
        !files.isEmpty && files.allSatisfy { Self.size(root.appendingPathComponent($0.name)) == $0.bytes }
    }
    static func verify(_ file: URL, item: Item) throws -> Bool {
        guard size(file) == item.bytes else { return false }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let data = try handle.read(upToCount: 4 * 1024 * 1024), !data.isEmpty {
            try Task.checkCancellation()
            hasher.update(data: data)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined() == item.sha256
    }

}

struct LocalSpeech {
    let model: URL
    let voices: URL
    let executable: URL
    let manifest: ModelFiles?

    static let fastDirectory = ModelFiles.directory.deletingLastPathComponent()
        .appendingPathComponent("Qwen3-TTS-1.7B-Base-Q4", isDirectory: true)
    var accelerated: Bool { model == Self.fastDirectory }

    init(model: URL? = nil,
         voices: URL = ModelFiles.directory.deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Voices/Qwen3-1.7B", isDirectory: true),
         executable: URL = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/VoiceEngine"),
         manifest: ModelFiles? = nil) {
        if model == nil, let fast = ModelFiles.bundled("ModelQ4"), fast.installed(at: Self.fastDirectory) {
            self.model = Self.fastDirectory
            self.manifest = fast
        } else {
            self.model = model ?? ModelFiles.directory
            self.manifest = manifest ?? ModelFiles.bundled("Model")
        }
        self.voices = voices
        self.executable = executable
    }

    var engineReady: Bool {
        FileManager.default.isExecutableFile(atPath: executable.path) && manifest?.installed(at: model) == true
    }
    // A slot is a local filename, never an arbitrary path provided by a profile.
    private func file(for id: String) -> URL? {
        guard VoicePreset.all.contains(where: { $0.id == id }) else { return nil }
        return voices.appendingPathComponent(id + ".safetensors")
    }
    static func compatible(_ source: URL) -> Bool {
        let url = URL(fileURLWithPath: source.path)
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              values.isRegularFile == true, values.isSymbolicLink != true, let size = values.fileSize,
              size > 8, size <= 32 * 1024 * 1024, let input = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? input.close() }
        guard let prefix = try? input.read(upToCount: 8), prefix.count == 8 else { return false }
        let length = prefix.withUnsafeBytes { UInt64(littleEndian: $0.loadUnaligned(as: UInt64.self)) }
        guard length > 0, length <= 65536, length < size - 8,
              let data = try? input.read(upToCount: Int(length)), data.count == Int(length),
              let header = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let metadata = header["__metadata__"] as? [String: String],
              metadata["language"] == "2055" else { return false }
        let payload = size - 8 - Int(length)
        var spans: [Range<Int>] = []
        for key in ["speaker", "speech", "text"] {
            guard let tensor = header[key] as? [String: Any],
                  let dims = tensor["shape"] as? [Int], !dims.isEmpty, dims.count <= 3,
                  let type = tensor["dtype"] as? String,
                  let width = ["F16": 2, "F32": 4, "BF16": 2, "I32": 4, "I64": 8, "U32": 4][type],
                  (key == "speaker") == (type.contains("F")),
                  let offsets = tensor["data_offsets"] as? [Int], offsets.count == 2,
                  offsets[0] >= 0, offsets[1] <= payload, offsets[0] < offsets[1] else { return false }
            if key == "text" && (dims.count != 2 || dims[0] != 1) { return false }
            if key == "speech" && (dims.count != 3 || dims[0] != 1 || dims[1] != 16) { return false }
            if key == "speaker" && dims != [2048] && dims != [1, 2048] && dims != [1, 1, 2048] { return false }
            var bytes = width
            for dim in dims {
                guard dim > 0, dim <= payload / bytes else { return false }
                bytes *= dim
            }
            let span = offsets[0]..<offsets[1]
            guard bytes == span.count, !spans.contains(where: { $0.overlaps(span) }) else { return false }
            spans.append(span)
        }
        return true
    }
    func hasVoice(_ id: String) -> Bool {
        guard let url = file(for: id) else { return false }
        return Self.compatible(url)
    }
    func install(_ source: URL, as id: String) throws {
        guard let dest = file(for: id), Self.compatible(source) else {
            throw Problem("请选择兼容的中文音色参数文件（.safetensors）。")
        }
        let fm = FileManager.default
        try fm.createDirectory(at: voices, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard !fm.fileExists(atPath: dest.path) else { throw Problem("这个位置已有文件，请选择空位。") }
        try fm.copyItem(at: source, to: dest)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: dest.path)
    }
    func canRead(_ id: String) -> Bool { engineReady && hasVoice(id) }
}
