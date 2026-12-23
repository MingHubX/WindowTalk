import SwiftUI
import AppKit
import ApplicationServices
import AVFoundation

final class MockHTTP: URLProtocol {
    static var status = 200
    static var chatBody: String?
    static var chatCalls = 0
    static let sample = #"{"choices":[{"message":{"content":"{\"segments\":[{\"emotion\":\"happy\",\"text\":\"好呀！\"},{\"emotion\":\"other\",\"text\":\"下次再聊。\"}],\"memory\":\"用户喜欢海。\"}"},"finish_reason":"stop"}]}"#
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        precondition(request.url?.host == "api.deepseek.com")
        precondition(request.value(forHTTPHeaderField: "Authorization") == "Bearer fake-only")
        let test = request.url!.path == "/models"
        precondition(test || request.url!.path == "/chat/completions")
        if !test { Self.chatCalls += 1 }
        let body = test ? #"{"data":[{"id":"deepseek-flash"}]}"# : (Self.chatBody ?? Self.sample)
        let response = HTTPURLResponse(url: request.url!, statusCode: Self.status, httpVersion: nil, headerFields: nil)!
        client!.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client!.urlProtocol(self, didLoad: Data(body.utf8))
        client!.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@main
struct Verify {
    @MainActor static func main() async throws {
        let _ = NSApplication.shared
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        let store = Store(url: base.appendingPathComponent("journal.json"))
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [MockHTTP.self]
        let api = DeepSeek(session: URLSession(configuration: cfg))
        var legacy = Journal()
        legacy.profile.voice = "unrecognized"
        legacy.profile.aloud = true
        legacy.remember("旧版记忆")
        try store.save(legacy)
        let missing = VoicePlayer(local: LocalSpeech(model: base, voices: base))
        let app = Session(store: store, api: api, readKey: false, speaker: missing)
        let ids = (1...6).map { String(format: "voice-%02d", $0) }
        precondition(VoicePreset.all.map(\.id) == ids && app.profile.voice == ids[0])
        precondition(app.journal.memories == legacy.memories && !app.profile.aloud && !app.canRead)
        app.journal.memories.removeAll()
        app.play(app.last)
        precondition(app.panel == .settings && app.voicePanel && !app.speaker.playing)
        app.panel = nil
        app.journal.profile.voice = ids[1]
        app.save()
        let reloaded = try store.load()
        precondition(reloaded.profile.voice == ids[1])
        let oldData = try JSONEncoder().encode(reloaded)
        var old = try JSONSerialization.jsonObject(with: oldData) as! [String:Any]
        var prefs = old["profile"] as! [String:Any]
        prefs.removeValue(forKey: "localAloud")
        prefs["aloud"] = false
        old["profile"] = prefs
        var updated = try JSONDecoder().decode(Journal.self, from: JSONSerialization.data(withJSONObject: old))
        precondition(updated.profile.aloud && updated.profile.voice == ids[1])
        updated.profile.aloud = false
        let reopened = try JSONDecoder().decode(Journal.self, from: JSONEncoder().encode(updated))
        precondition(!reopened.profile.aloud)
        let long = String(repeating: "中文，测试语音。", count: 43)
        let chunks = VoicePlayer.chunks([Line(emotion: .happy, text: long)])
        precondition(chunks.map(\.text).joined() == long && chunks.allSatisfy { $0.text.count <= 88 && $0.emotion == .happy })
        precondition(!missing.local.hasVoice("../bad"))
        try await testCompanion(api, store: Store(url: base.appendingPathComponent("companion.json")))
        try await testReplies(api, store: Store(url: base.appendingPathComponent("replies.json")))
        try await render(Panels(app: app, panel: .settings), 550, 502, "no-voices")
        app.voicePanel = false
        precondition(Store().url.path.hasSuffix("/WindowTalkOSS/journal.json"))
        precondition(ModelFiles.directory.path.contains("/WindowTalkOSS/Models/"))
        precondition(LocalSpeech().voices.path.contains("/WindowTalkOSS/Voices/"))
        for scene in ["day", "evening", "night"] { precondition(Art.scene(Date(), choice: scene) == scene) }
        try testSlots(base)
        print("PASS · isolated storage, scene selection, six generic slots, validation and non-overwrite")
        precondition(Art.faces.values.allSatisfy { $0.size == NSSize(width: 256, height: 256) })
        for mood in Emotion.allCases {
            app.active = Line(emotion: mood, text: "表情测试")
            precondition(app.face == mood)
        }
        app.active = nil
        precondition(app.face == .neutral)
        let gallery = LazyVGrid(columns: Array(repeating: GridItem(.fixed(144)), count: 5)) {
            ForEach(Emotion.allCases, id: \.self) { mood in
                VStack {
                    Art.portrait(mood, size: 138).clipShape(Circle())
                    Text(mood.rawValue)
                }
            }
        }
        try await render(gallery, 780, 360, "portraits")
        app.journal.profile.room = "day"
        for scene in ["day", "evening", "night"] {
            app.journal.profile.room = scene
            try await render(Room(app: app), 924, 700, scene)
        }
        app.journal.profile.room = "day"
        try await render(Panels(app: app, panel: .settings), 550, 502, "settings")
        app.key = "fake-only"
        try await api.check(key: app.key, model: app.profile.model)
        app.journal.profile.aloud = false
        app.draft = "你好"
        app.send()
        try await wait(app)
        precondition(app.journal.turns.count == 1 && app.last.map(\.emotion) == [.happy, .neutral])
        precondition(app.suggestion == "用户喜欢海。" && app.journal.memories.isEmpty)
        app.remember(app.suggestion!)
        app.stopVoice()
        let disk = try store.load()
        precondition(disk.memories.count == 1 && disk.turns.count == 1)
        let data = try Data(contentsOf: store.url)
        precondition(!String(decoding:data,as:UTF8.self).contains(app.key))
        for n in 1...45 { app.remember("第\(n)条") }
        for n in 1...12 { app.journal.turns.append(Turn(input:"第\(n)轮",lines:app.last)) }
        let request = try api.makeRequest(key: app.key, journal: app.journal, text: "最近如何？")
        let obj = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String:Any]
        let messages = obj["messages"] as! [[String:String]]
        precondition(messages.count == 22 && messages[1]["content"] == "第3轮")
        precondition(messages[0]["content"]!.contains("第45条") && !messages[0]["content"]!.contains("第5条"))
        MockHTTP.status = 401
        app.draft = "测试失败"
        app.send()
        try await wait(app)
        precondition(app.draft == "测试失败" && app.error.contains("密钥"))
        MockHTTP.status = 200
        app.send()
        app.cancel()
        try await Task.sleep(for: .milliseconds(80))
        precondition(app.journal.turns.count == 13 && app.draft == "测试失败")
        app.clear()
        precondition(app.journal.turns.isEmpty && app.journal.memories.count == 46)
        app.draft = "说点什么"
        app.journal.profile.room = "night"
        app.journal.turns = [Turn(input: "今天过得怎么样？", lines: [Line(emotion: .happy, text: String(repeating: "这是一段中文长回复，需要滚动查看后续的文字。", count: 15))])]
        try await render(Room(app: app), 700, 570, "small")
        precondition((try? DeepSeek.parse(Data("{}".utf8))) == nil)
        if CommandLine.arguments.contains("--live") {
            try await live(api: api, store: Store(url: base.appendingPathComponent("local.json")))
        }
        print("PASS · resources, mock API, memory consent, storage, context limits, errors, cancellation, clearing, decoding, window snapshots")
    }

    @MainActor static func testCompanion(_ api: DeepSeek, store: Store) async throws {
        let app = Session(store: store, api: api, readKey: false, speaker: VoicePlayer(local: LocalSpeech(model: store.url)))
        app.key = "fake-only"
        app.companion = Companion(session: app, readLid: { false })
        app.companionPanel = true
        precondition(app.profile.companion == nil)
        try await render(Panels(app: app, panel: .settings), 550, 502, "companion-empty")
        var options = CompanionSettings()
        let title = "PrivateFile_xyz 论文 - arXiv.org"
        let old = #"{"enabled":true,"allowed":[{"id":"private","name":"PrivateProgram_xyz"}],"minutes":15,"dailyLimit":3,"notifications":false,"readAloud":true}"#
        let migrated = try JSONDecoder().decode(CompanionSettings.self, from: Data(old.utf8))
        precondition(!migrated.enabled && migrated.delay == 60 && !migrated.notifications && migrated.readAloud)
        precondition(!options.enabled && options.delay == 60)
        options.enabled = true
        let persisted = try JSONEncoder().encode(options)
        let restored = try JSONDecoder().decode(CompanionSettings.self, from: persisted)
        precondition(restored == options && !String(decoding: persisted, as: UTF8.self).contains("allowed"))
        precondition(WindowReader.sample(pid: getpid()) == nil)
        precondition(ActivityKind.classify(title) == .papers)
        precondition(ActivityKind.classify("demo.swift — Xcode") == .coding)
        precondition(ActivityKind.classify("结果.xlsx") == .experiments)
        precondition(ActivityKind.classify("debug / app.py") == .debugging)
        for value in ["", "登录 - arXiv", "私人密码.md", "Incognito", "信用卡支付", "API KEY: foo.py"] {
            precondition(ActivityKind.classify(value) == nil)
        }
        var clock = AttentionClock()
        let sample = ActivitySample(window: AXUIElementCreateApplication(42), kind: .papers)
        for t in stride(from: 0, to: 60, by: 10) {
            precondition(clock.update(sample, uptime: Double(t), delay: options.delay) == nil)
        }
        let event = clock.update(sample, uptime: 60, delay: options.delay)!
        precondition(event.minutes == 1 && event.kind == .papers)
        precondition(clock.update(ActivitySample(window: AXUIElementCreateApplication(43), kind: .papers), uptime: 70, delay: options.delay) == nil)
        precondition(clock.update(sample, uptime: 80, delay: options.delay) == nil)
        precondition(clock.update(sample, uptime: 170, delay: options.delay) == nil)
        clock.reset()
        precondition(clock.sample == nil)
        let calls = MockHTTP.chatCalls
        try await app.requestCheckIn(event) { true }
        precondition(MockHTTP.chatCalls == calls)
        // A previous release could already have exhausted today's quota.
        var legacy = try JSONSerialization.jsonObject(with: JSONEncoder().encode(app.journal)) as! [String:Any]
        var profile = legacy["profile"] as! [String:Any]
        var previous = try JSONSerialization.jsonObject(with: persisted) as! [String:Any]
        previous["dailyLimit"] = 4
        profile["companion"] = previous
        legacy["profile"] = profile
        legacy["budget"] = ["lastRequest": Date().timeIntervalSinceReferenceDate, "count": 4]
        app.journal = try JSONDecoder().decode(Journal.self, from: JSONSerialization.data(withJSONObject: legacy))
        precondition(app.profile.companion == options)
        app.journal.profile.persona = "secretPersona_xyz"
        app.journal.memories = ["secretMemory_xyz"]
        let req = try api.checkInRequest(key: app.key, model: app.profile.model, context: event)
        let body = try JSONSerialization.jsonObject(with: req.httpBody!) as! [String:Any]
        let messages = body["messages"] as! [[String:String]]
        precondition(messages.count == 2 && messages.last?["content"] == "活动类别：阅读论文\n持续时间：约 1 分钟")
        let raw = String(decoding: req.httpBody!, as: UTF8.self)
        precondition(!raw.contains("_xyz") && !raw.contains("fake-only"))
        try await render(Panels(app: app, panel: .settings), 550, 502, "companion")
        app.draft = "写到一半"
        try await app.requestCheckIn(event) { true }
        precondition(MockHTTP.chatCalls == calls && app.draft == "写到一半")
        app.draft = ""
        MockHTTP.chatBody = #"{"choices":[{"message":{"content":"这篇文章最吸引你的是哪个想法呀？"},"finish_reason":"stop"}]}"#
        defer { MockHTTP.chatBody = nil }
        try await app.requestCheckIn(event) { true }
        let saved = try store.load()
        precondition(saved.turns.count == 1 && saved.turns[0].proactive == true && saved.turns[0].input.isEmpty)
        precondition(saved.turns[0].response.contains("文章") && app.suggestion == nil)
        let savedText = try String(contentsOf: store.url, encoding: .utf8)
        precondition(!savedText.contains("budget") && !savedText.contains("dailyLimit") && !savedText.contains("lastRequest"))
        precondition(!savedText.contains(title) && !savedText.contains("PrivateFile_xyz"))
        try await render(Panels(app: app, panel: .history), 550, 502, "checkin-history")
        try await render(Room(app: app), 700, 570, "checkin-home")
        let next = try api.makeRequest(key: app.key, journal: saved, text: "是它的实验。")
        let nextBody = try JSONSerialization.jsonObject(with: next.httpBody!) as! [String:Any]
        let history = nextBody["messages"] as! [[String:String]]
        precondition(history.map { $0["role"]! } == ["system","assistant","user"])
        try await app.requestCheckIn(event) { false }
        precondition(MockHTTP.chatCalls == calls+2 && app.journal.turns.count == 1)
        MockHTTP.status = 429
        do {
            try await app.requestCheckIn(event) { true }
            preconditionFailure("expected rate limit")
        } catch { precondition(app.journal.turns.count == 1 && app.draft.isEmpty && app.error.isEmpty) }
        MockHTTP.status = 200
        // Simulate 15 consecutive minutes at the production sampling rate.
        for t in stride(from: 0, through: 900, by: 10) {
            let next = clock.update(sample, uptime: Double(t), delay: options.delay)
            if t > 0 && t.isMultiple(of: 60) {
                precondition(next?.minutes == t / 60)
                try await app.requestCheckIn(next!) { true }
                precondition(clock.update(sample, uptime: Double(t), delay: options.delay) == nil)
            } else {
                precondition(next == nil)
            }
        }
        let repeated = try store.load()
        precondition(MockHTTP.chatCalls == calls+18 && repeated.turns.count == 16)
        precondition(repeated.turns.allSatisfy { $0.proactive == true && $0.input.isEmpty })
        try await testPower(app, event: event)
        print("PASS · focused window, privacy, migration, 15 consecutive minute triggers without quota or cooldown, stale responses, proactive history")
    }

    @MainActor static func testPower(_ app: Session, event: CheckIn) async throws {
        print("IOKit · lid closed=\(LidMonitor.shared.isClosed()), observing=\(LidMonitor.shared.observing)")
        var closed = true
        let companion = Companion(session: app, readLid: { closed })
        app.companion = companion
        let calls = MockHTTP.chatCalls
        let turns = app.journal.turns.count
        // Launch with an external display and the lid already closed. No workspace sleep event.
        companion.start()
        precondition(companion.checkInToken == nil && companion.status.contains("合盖"))
        try await app.requestCheckIn(event) { true }
        closed = false
        companion.refreshLid()
        let first = companion.checkInToken!
        closed = true
        companion.refreshLid()
        precondition(companion.checkInToken == nil)
        companion.systemChanged(.systemSleep, active: true)
        companion.systemChanged(.displaySleep, active: true)
        companion.systemChanged(.locked, active: true)
        closed = false
        companion.refreshLid()
        companion.systemChanged(.displaySleep, active: false)
        companion.systemChanged(.locked, active: false)
        try await app.requestCheckIn(event) { true }
        precondition(companion.checkInToken == nil)
        companion.systemChanged(.systemSleep, active: false)
        precondition(companion.checkInToken != nil && companion.checkInToken != first)
        companion.systemChanged(.displaySleep, active: true)
        companion.systemChanged(.systemSleep, active: false)
        precondition(companion.checkInToken == nil)
        closed = true
        companion.systemChanged(.displaySleep, active: false)
        precondition(companion.checkInToken == nil && MockHTTP.chatCalls == calls)
        closed = false
        companion.refreshLid()
        companion.stop() // Continue without the polling task or any OS notification side effects.
        // Block a request and drop an in-flight response even before the lid notification arrives.
        closed = true
        try await app.requestCheckIn(event) { true }
        precondition(MockHTTP.chatCalls == calls)
        closed = false
        try await app.requestCheckIn(event) { closed = true; return true }
        closed = false
        try await app.requestCheckIn(event) {
            companion.systemChanged(.systemSleep, active: true)
            companion.systemChanged(.systemSleep, active: false)
            return true
        }
        precondition(MockHTTP.chatCalls == calls + 2 && app.journal.turns.count == turns)
        let saved = try app.store.load()
        precondition(saved.turns.count == turns && companion.unreadCount == 0)
        try await app.requestCheckIn(event) { true }
        precondition(app.journal.turns.count == turns + 1)
        print("PASS · closed lid on launch, external display, mixed sleep/lock events, missed signal, stale responses and resume")
    }

    @MainActor static func testReplies(_ api: DeepSeek, store: Store) async throws {
        func envelope(_ content: Any, _ reason: String = "stop") throws -> Data {
            try JSONSerialization.data(withJSONObject: ["choices":[[
                "message":["content":content, "reasoning_content":"不应显示的推理"],
                "finish_reason":reason
            ]]])
        }
        let fence = "```"
        let examples = [
            "  你好呀！\n",
            #"{"reply":"你好呀！"}"#,
            #"{"text":"你好呀！","emotion":"unknown"}"#,
            #"{"segments":["你好呀！"],"memory":false}"#,
            #"{"segments":[null,{"text":"你好呀！","emotion":3}],"memory":[]}"#,
            #"[{"text":"你好呀！"}]"#,
            "\(fence)json\n{\"segments\":[{\"text\":\"你好呀！\"}]}\n\(fence)"
        ]
        for example in examples {
            let result = try DeepSeek.parse(envelope(example))
            precondition(result.lines == [Line(emotion: .neutral, text: "你好呀！")] && result.suggestion == nil)
        }
        let invalid: [(Any, String, ReplyError)] = [
            (NSNull(), "stop", .empty), ("   ", "stop", .empty), ("", "content_filter", .filtered),
            ("半句", "length", .truncated), ("未完成", "insufficient_system_resource", .interrupted),
            (#"{"segments":[{"text":"被截"#, "stop", .malformed),
            (#"{"segments":[],"memory":"不能展示"}"#, "stop", .malformed),
            (#"{"memory":"不能展示"}"#, "stop", .malformed)
        ]
        for (body, reason, expected) in invalid {
            do {
                _ = try DeepSeek.parse(envelope(body, reason))
                preconditionFailure("Unexpectedly accepted invalid reply")
            } catch let error as ReplyError { precondition(error == expected) }
        }
        var history = Journal()
        history.turns = [Turn(input: "早", lines: [Line(emotion: .happy, text: "早上好！")])]
        for plain in [false, true] {
            let req = try api.makeRequest(key: "fake-only", journal: history, text: "你好", plain: plain)
            let obj = try JSONSerialization.jsonObject(with: req.httpBody!) as! [String:Any]
            let messages = obj["messages"] as! [[String:String]]
            precondition((obj["response_format"] as? [String:String])?["type"] == "text")
            precondition(messages[0]["content"]!.contains("segments") == !plain)
            precondition(messages[2]["content"]!.contains("segments") == !plain)
            precondition(messages.last?["content"] == "你好")
        }
        let app = Session(store: store, api: api, readKey: false, speaker: VoicePlayer(local: LocalSpeech(model: store.url)))
        app.key = "fake-only"
        let initial = MockHTTP.chatCalls
        defer { MockHTTP.chatBody = nil; app.stopVoice() }
        MockHTTP.chatBody = String(decoding: try envelope("     "), as: UTF8.self)
        app.draft = "你好"
        app.send()
        try await wait(app)
        precondition(app.draft == "你好" && app.canRetryAsText && app.error.contains("正文"))
        precondition(app.journal.turns.isEmpty && MockHTTP.chatCalls == initial + 1)
        try await render(Room(app: app), 700, 570, "retry")
        app.draft = "新消息"
        precondition(!app.canRetryAsText)
        app.draft = "你好"
        MockHTTP.chatBody = String(decoding: try envelope("你好呀！"), as: UTF8.self)
        app.send(plain: true)
        try await wait(app)
        let saved = try store.load()
        precondition(saved.turns.count == 1 && saved.turns[0].input == "你好" && saved.turns[0].response == "你好呀！")
        precondition(app.error.isEmpty && !app.canRetryAsText && MockHTTP.chatCalls == initial + 2)
        try await render(Room(app: app), 700, 570, "recovered")
        print("PASS · reply variants, blank and truncated contents, filters, context, manual retry and exactly one saved turn")
    }

    static func testSlots(_ root: URL) throws {
        let dir = root.appendingPathComponent("slots")
        let local = LocalSpeech(model: root, voices: dir)
        let source = root.appendingPathComponent("test.safetensors")
        // A minimal structural fixture, never submitted to a speech engine.
        let json = #"{"__metadata__":{"language":"2055"},"speaker":{"shape":[1,2048],"dtype":"F32","data_offsets":[0,8192]},"speech":{"shape":[1,16,1],"dtype":"I32","data_offsets":[8192,8256]},"text":{"shape":[1,1],"dtype":"I32","data_offsets":[8256,8260]}}"#
        var bytes = withUnsafeBytes(of: UInt64(json.utf8.count).littleEndian) { Data($0) }
        bytes.append(Data(json.utf8))
        try bytes.write(to: source)
        precondition(!LocalSpeech.compatible(source))
        bytes.append(Data(repeating: 0, count: 8260))
        var wrongLanguage = bytes
        let offset = wrongLanguage.range(of: Data("2055".utf8))!
        wrongLanguage.replaceSubrange(offset, with: Data("2056".utf8))
        try wrongLanguage.write(to: source)
        precondition(!LocalSpeech.compatible(source))
        try bytes.write(to: source)
        precondition(LocalSpeech.compatible(source))
        precondition((try? local.install(source, as: "../bad")) == nil)
        try local.install(source, as: "voice-03")
        precondition(local.hasVoice("voice-03") && !local.hasVoice("voice-01"))
        precondition((try? local.install(source, as: "voice-03")) == nil)
        try FileManager.default.createSymbolicLink(at: dir.appendingPathComponent("voice-01.safetensors"), withDestinationURL: source)
        precondition(!local.hasVoice("voice-01"))
    }

    @MainActor static func live(api: DeepSeek, store: Store) async throws {
        let tool = URL(fileURLWithPath: "dist/窗语开源版.app/Contents/Helpers/VoiceEngine")
        let local = LocalSpeech(executable: tool)
        guard let manifest = local.manifest, local.engineReady else { throw Problem("本机缺少模型或引擎。") }
        for item in manifest.files {
            let valid = try ModelFiles.verify(local.model.appendingPathComponent(item.name), item: item)
            precondition(valid, item.name)
        }
        print("PASS · all model files, bytes", manifest.total)
        let engine = VoicePlayer(local: local, muted: true)
        print("Accelerated:",local.accelerated)
        var audioFrames = [Data]()
        engine.onChunk = { audioFrames.append($0) }
        defer { engine.stop(); engine.unload() }
        let available = VoicePreset.all.filter { local.canRead($0.id) }
        guard let selected = available.last else { throw Problem("请先导入至少一套有权使用的音色。") }
        let app = Session(store: store, api: api, readKey: false, speaker: engine)
        app.journal.profile.voice = selected.id
        app.journal.profile.aloud = true
        precondition(app.canRead)
        app.voicePanel = true
        for voice in available {
            audioFrames = []
            engine.preview(voice, rate: 0.48)
            for _ in 0..<3000 where engine.playing && !engine.hasRenderedAudio {
                try await Task.sleep(for: .milliseconds(40))
            }
            guard engine.hasRenderedAudio, !audioFrames.isEmpty else { throw Problem("试听失败 " + engine.issue) }
            engine.stop()
            precondition(!engine.playing && engine.previewID == nil)
            let when = Date()
            var profile = app.profile
            profile.voice = voice.id
            audioFrames = []
            engine.play([Line(emotion: .neutral, text: "早上好，今天想去哪里散步呀？")], profile: profile)
            var started: Double?
            var countAtStart = 0
            for _ in 0..<6000 where engine.playing {
                if started == nil && engine.hasRenderedAudio {
                    started = Date().timeIntervalSince(when)
                    countAtStart = audioFrames.count
                }
                try await Task.sleep(for: .milliseconds(15))
            }
            guard let first = started, !engine.playing, engine.issue.isEmpty, !audioFrames.isEmpty
                else { throw Problem("播放失败 " + engine.issue) }
            var data = Data(audioFrames[0].prefix(44))
            for part in audioFrames { data.append(part.dropFirst(44)) }
            let count = data.count
            withUnsafeBytes(of: UInt32(count-8).littleEndian) { data.replaceSubrange(4..<8, with: $0) }
            withUnsafeBytes(of: UInt32(count-44).littleEndian) { data.replaceSubrange(40..<44, with: $0) }
            let audio = try AVAudioPlayer(data: data)
            precondition(audio.duration > 1 && audio.duration < 12)
            print("PASS",voice.name, String(format:"first render %.3fs, audio %.2fs, total %.2fs",first,audio.duration,Date().timeIntervalSince(when)), "frames",countAtStart,"/",audioFrames.count,"underruns",engine.underruns)
            fflush(stdout)
        }
        engine.unload()
        audioFrames = []
        let replay = Date()
        engine.play([Line(emotion: .neutral, text: "早上好，今天想去哪里散步呀？")], profile: app.profile)
        for _ in 0..<150 where !engine.hasRenderedAudio { try await Task.sleep(for: .milliseconds(10)) }
        precondition(engine.hasRenderedAudio && !audioFrames.isEmpty)
        print("Cached replay first render",Date().timeIntervalSince(replay))
        engine.stop()
        engine.clearCache()
        audioFrames = []
        app.journal.profile.rate = 0.552
        app.key = "fake-only"
        app.draft = "你好"
        let start = MockHTTP.chatCalls
        app.send()
        try await wait(app)
        for _ in 0..<1500 where engine.playing { try await Task.sleep(for: .milliseconds(100)) }
        precondition(MockHTTP.chatCalls == start + 1 && !audioFrames.isEmpty && app.error.isEmpty && app.active == nil && !engine.playing)
        engine.clearCache()
        app.play(app.last)
        try await Task.sleep(for: .milliseconds(60))
        app.stopVoice()
        try await Task.sleep(for: .milliseconds(250))
        precondition(!engine.playing && !engine.loading && app.active == nil && app.error.isEmpty)
        try await render(Panels(app: app, panel: .settings), 550, 502, "local-voices")
        print("PASS · mock DeepSeek → automatic local speech, two segments, muted playback and interruption")
    }

    @MainActor static func wait(_ app: Session) async throws {
        for _ in 0..<100 where app.waiting { try await Task.sleep(for: .milliseconds(20)) }
        precondition(!app.waiting)
    }
    @MainActor static func render<V: View>(_ view: V, _ w: CGFloat, _ h: CGFloat, _ name: String) async throws {
        let rect = NSRect(x: 0, y: 0, width: w, height: h)
        let host = NSHostingView(rootView: view.environment(\.locale, Locale(identifier: "zh_CN")).frame(width: w, height: h).background(Color(nsColor: .windowBackgroundColor)))
        let window = NSWindow(contentRect: rect, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.display()
        try await Task.sleep(for: .milliseconds(250))
        host.layoutSubtreeIfNeeded()
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(w), pixelsHigh: Int(h), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        host.cacheDisplay(in: rect, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: ".build/" + name + ".png"))
        window.close()
    }
}
