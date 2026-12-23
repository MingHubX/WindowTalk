import SwiftUI

enum Panel: String, Identifiable {
    case settings, history, memory
    var id: String { rawValue }
    var title: String {
        switch self {
        case .settings: return "设置"
        case .history: return "聊天记录"
        case .memory: return "长期记忆"
        }
    }
}

@MainActor
final class Session: ObservableObject {
    @Published var journal = Journal()
    @Published var draft = ""
    @Published var panel: Panel?
    var voicePanel = false
    var companionPanel = false
    lazy var companion = Companion(session: self)
    @Published var error = "" {
        didSet { retryInput = nil }
    }
    private var retryInput: String?
    var canRetryAsText: Bool { retryInput == draft.clean && !waiting && !recording }
    @Published var warning = ""
    @Published var suggestion: String?
    @Published var waiting = false
    @Published var recording = false
    @Published var active: Line?
    @Published var key = ""
    var canRead: Bool { speaker.local.canRead(profile.voice) }
    @Published var pending = ""
    var profile: Profile { journal.profile }
    let store: Store
    let api: DeepSeek
    let speaker: VoicePlayer
    let dictation = Dictation()
    private var writable = true
    private var network: Task<Void, Never>?
    private var ticket = UUID()
    private var playback: Task<Void, Never>?
    private var audioTicket = UUID()
    private var readingCheckIn = false
    var face: Emotion {
        if waiting { return .thinking }
        if let active { return active.emotion }
        if !error.isEmpty { return .troubled }
        return journal.turns.last?.lines.last?.emotion ?? .neutral
    }
    var last: [Line] { journal.turns.last?.lines ?? [Line(emotion: .neutral, text: profile.greeting)] }

    init(store: Store = Store(), api: DeepSeek = DeepSeek(), readKey: Bool = true, speaker: VoicePlayer? = nil) {
        self.speaker = speaker ?? VoicePlayer()
        self.store = store
        self.api = api
        do { journal = try store.load() }
        catch {
            writable = false
            warning = "无法读取本机记录。为保留原文件，本次更改不会写入磁盘。"
        }
        journal.profile.voice = VoicePreset.selected(profile.voice)
        if readKey {
            do { key = try Keychain.deepSeek.load() }
            catch { self.error = error.localizedDescription }
        }
        if !canRead { journal.profile.aloud = false }
    }

    func save() {
        guard writable else { return }
        do { try store.save(journal); warning = "" }
        catch { warning = "本机保存失败，请检查磁盘空间与目录权限。" }
    }

    func requestCheckIn(_ context: CheckIn, stillRelevant: () async -> Bool) async throws {
        guard let options = profile.companion, options.enabled, let token = companion.checkInToken,
              context.minutes >= Int(options.delay / 60), !key.isEmpty, writable, warning.isEmpty,
              panel == nil, draft.clean.isEmpty, !waiting, !recording, active == nil, !speaker.playing else { return }
        try Task.checkCancellation()
        let line = try await api.checkIn(key: key, model: profile.model, context: context)
        guard !Task.isCancelled, await stillRelevant(), !Task.isCancelled,
              companion.checkInToken == token, profile.companion == options,
              draft.clean.isEmpty, panel == nil, !waiting, !recording, active == nil, !speaker.playing else { return }
        journal.turns.append(Turn(input: "", lines: [line], proactive: true))
        save()
        companion.announce(line)
    }

    func open(_ which: Panel, voice: Bool = false, companionship: Bool = false) {
        companionPanel = companionship
        companion.markRead()
        voicePanel = voice
        stopMic()
        stopVoice()
        panel = which
        companion.resetForChat()
    }
    func remember(_ text: String) {
        journal.remember(text)
        if suggestion == text { suggestion = nil }
        save()
    }
    func clear() {
        cancel()
        stopMic()
        stopVoice()
        companion.markRead()
        companion.resetForChat()
        speaker.clearCache()
        journal.turns.removeAll()
        suggestion = nil
        error = ""
        save()
    }
    func send(plain: Bool = false) {
        guard !plain || canRetryAsText else { return }
        guard !waiting, !draft.clean.isEmpty else { return }
        stopMic()
        guard !key.isEmpty else { open(.settings); return }
        guard draft.clean.count <= 2000 else { error = "每次最多发送 2000 字。"; return }
        stopVoice()
        if profile.aloud && canRead { speaker.preload() }
        let input = draft.clean
        pending = input
        draft = ""
        error = ""
        waiting = true
        companion.markRead()
        companion.resetForChat()
        let id = UUID()
        ticket = id
        network = Task {
            do {
                let reply = try await api.reply(key: key, journal: journal, text: input, plain: plain)
                guard id == ticket else { return }
                journal.turns.append(Turn(input: input, lines: reply.lines))
                if let note = reply.suggestion, !journal.memories.contains(note) { suggestion = note }
                save()
                waiting = false
                pending = ""
                if panel == nil { play(reply.lines, aloud: profile.aloud) }
            } catch {
                guard id == ticket else { return }
                waiting = false
                pending = ""
                draft = input
                self.error = error.localizedDescription
                if !plain, let problem = error as? ReplyError, problem.canRetryAsText {
                    retryInput = input
                }
            }
        }
    }
    func cancel() {
        ticket = UUID()
        network?.cancel()
        if waiting { draft = pending }
        pending = ""
        waiting = false
    }
    func stopCheckInVoice() {
        if readingCheckIn { stopVoice() }
    }
    func stopVoice() {
        readingCheckIn = false
        audioTicket = UUID()
        playback?.cancel()
        speaker.stop()
        active = nil
    }
    func play(_ lines: [Line], aloud: Bool = true, proactive: Bool = false) {
        stopMic()
        stopVoice()
        if aloud {
            guard canRead else { open(.settings, voice: true); return }
            error = ""
            readingCheckIn = proactive
            speaker.play(lines, profile: profile, show: { [weak self] line in
                self?.active = line
            }, finish: { [weak self] message in
                self?.readingCheckIn = false
                self?.active = nil
                if let message { self?.error = message }
            })
            return
        }
        let id = audioTicket
        func advance(_ index: Int) {
            guard id == audioTicket else { return }
            guard index < lines.count else { active = nil; return }
            let line = lines[index]
            active = line
            playback = Task {
                try? await Task.sleep(for: .milliseconds(min(7500, 950 + 135 * line.text.count)))
                if !Task.isCancelled { advance(index + 1) }
            }
        }
        advance(0)
    }
    func stopMic() {
        dictation.stop()
        recording = false
    }
    func mic() {
        if recording { stopMic(); return }
        stopVoice()
        let prefix = draft
        recording = true
        error = ""
        Task { [self] in
            do {
                try await dictation.start(update: { [weak self] in self?.draft = prefix + $0 },
                    end: { [weak self] message in
                        self?.recording = false
                        if let message { self?.error = message }
                    })
            } catch { recording = false; self.error = error.localizedDescription }
        }
    }
}
