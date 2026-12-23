import AppKit
import ApplicationServices
import UserNotifications

struct CompanionSettings: Codable, Equatable {
    var enabled = false
    var minutes = 1
    var notifications = true
    var readAloud = false

    // The previous opt-in covered only a list of apps. Never expand it on upgrade.
    private enum CodingKeys: String, CodingKey {
        case enabled = "focusedWindowEnabled"
        case minutes, notifications, readAloud
    }
    init() {}
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        if let consent = try values.decodeIfPresent(Bool.self, forKey: .enabled) {
            enabled = consent
            minutes = try values.decode(Int.self, forKey: .minutes)
        }
        notifications = try values.decode(Bool.self, forKey: .notifications)
        readAloud = try values.decode(Bool.self, forKey: .readAloud)
    }

    var delay: TimeInterval { Double(min(60, max(1, minutes))) * 60 }
}

// Only a finite category can cross the title reader's boundary.
enum ActivityKind: String, CaseIterable {
    case papers = "阅读论文"
    case reading = "阅读资料"
    case writing = "写作编辑"
    case coding = "编写代码"
    case debugging = "排查程序问题"
    case experiments = "整理实验或数据"
    case slides = "制作演示文稿"
    case designing = "设计创作"
    case browsing = "浏览网页"
    case watching = "观看视频"
    case general = "专注使用应用"

    static func classify(_ title: String) -> ActivityKind? {
        let value = title.clean.lowercased()
        guard !value.isEmpty else { return nil }
        func has(_ words: [String]) -> Bool { words.contains { value.contains($0) } }
        if has(["无痕","隐私浏览","隐身","无迹浏览","私密浏览","inprivate","incognito","private browsing","private window",
                "登录","登陆","密码","钥匙串","验证码","口令","密钥","银行","支付","付款","转账","钱包","账单",
                "病历","诊断报告","password","sign in","log in","login","checkout","banking","api key",
                "secret","access token","keychain","payment","credit card",".env","id_rsa","sk-"]) { return nil }
        if has(["报错","调试","traceback","debug","exception","error:","构建失败"]) { return .debugging }
        if has(["arxiv","论文","文献","scholar","pubmed","ieee xplore","openreview","知网","zotero"]) { return .papers }
        if has([".ipynb",".xlsx",".csv","实验结果","数据分析","tensorboard","jupyter","wandb","训练日志"]) { return .experiments }
        if has([".ppt",".key ","幻灯片","演示文稿","keynote","powerpoint"]) { return .slides }
        if has([".pdf","文档中心","documentation","阅读器","教程"]) { return .reading }
        if has([".md ",".doc",".tex","写作","草稿","笔记","overleaf"]) || value.hasSuffix(".md") { return .writing }
        if has([".swift",".py",".js",".tsx",".ts ",".java",".cpp",".html",".rs ",".go ",".vue","github","gitlab","代码"]) { return .coding }
        if has(["figma","photoshop","画布","原型设计","illustrator"]) { return .designing }
        if has(["bilibili","哔哩哔哩","youtube","视频播放"]) { return .watching }
        if has(["xcode","visual studio code","pycharm","intellij","codex","sublime text"]) { return .coding }
        if has(["excel","numbers"]) { return .experiments }
        if has(["obsidian","word 文档","typora","textedit","notion"]) { return .writing }
        if has(["safari","google chrome","firefox","microsoft edge"]) { return .browsing }
        return .general
    }
}

struct ActivitySample: Equatable {
    // AX element equality tracks a window even when its title changes. No title is retained.
    let window: AXUIElement
    let kind: ActivityKind
}

struct CheckIn {
    let kind: ActivityKind
    let minutes: Int
}

struct AttentionClock {
    private(set) var sample: ActivitySample?
    private var started: TimeInterval = 0
    private var cycleStart: TimeInterval = 0
    private var lastTick: TimeInterval = 0
    mutating func reset() { self = AttentionClock() }

    // Uptime avoids clock adjustments. Never count long gaps, e.g. after sleep or App Nap.
    mutating func update(_ current: ActivitySample, uptime: TimeInterval, delay: TimeInterval) -> CheckIn? {
        if sample != current || uptime < lastTick || uptime - lastTick > 35 {
            sample = current
            started = uptime
            cycleStart = uptime
        }
        lastTick = uptime
        guard uptime - cycleStart >= delay else { return nil }
        // Start counting again immediately. The activity duration spans all cycles.
        cycleStart = uptime
        return CheckIn(kind: current.kind, minutes: max(1, Int((uptime - started) / 60)))
    }
    func minutesLeft(at uptime: TimeInterval, delay: TimeInterval) -> Int {
        max(1, Int(ceil((delay - (uptime - cycleStart)) / 60)))
    }
}

extension DeepSeek {
    func checkInRequest(key: String, model: String, context: CheckIn) throws -> URLRequest {
        var req = try request("chat/completions", key: key)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 25
        let system = """
        你是温柔、自然的中文聊天伙伴。用户正在忙，想偶尔收到你主动发来的短消息。
        你只知道推测的活动类别和大致时长。结合场景给一个具体小建议，或问一个容易回答的小问题。
        不要编造具体内容、进度、身体状态，不要说你看到了屏幕，不要要求用户提供隐私信息。
        说一两句简体中文，不超过 55 字。直接说话，不用标题、时间播报、表情符号、链接或标签。
        """
        let contextText = "活动类别：\(context.kind.rawValue)\n持续时间：约 \(context.minutes) 分钟"
        let body: [String: Any] = [
            "model": model, "stream": false, "thinking": ["type":"disabled"], "max_tokens": 180,
            "messages": [["role":"system","content":system], ["role":"user","content":contextText]]
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        return req
    }

    func checkIn(key: String, model: String, context: CheckIn) async throws -> Line {
        let req = try checkInRequest(key: key, model: model, context: context)
        let text = try Self.parse(await send(req)).lines.map(\.text).joined().clean
        guard (2...110).contains(text.count), !text.contains("://") else { throw ReplyError.malformed }
        return Line(emotion: .happy, text: text)
    }
}

enum WindowReader {
    static func askForAccess() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    static func sample(pid: pid_t) -> ActivitySample? {
        guard pid > 0, pid != getpid(), AXIsProcessTrusted() else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.4)
        func focusedWindow() -> AXUIElement? {
            var active: CFTypeRef?
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(app, kAXFrontmostAttribute as CFString, &active) == .success,
                  active as? Bool == true,
                  AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &value) == .success,
                  let window = value, CFGetTypeID(window) == AXUIElementGetTypeID() else { return nil }
            return (window as! AXUIElement)
        }
        var owner: pid_t = 0
        guard let focused = focusedWindow(), AXUIElementGetPid(focused, &owner) == .success,
              owner == pid else { return nil }
        AXUIElementSetMessagingTimeout(focused, 0.4)
        var title: CFTypeRef?
        guard AXUIElementCopyAttributeValue(focused, kAXTitleAttribute as CFString, &title) == .success,
              let text = title as? String, let kind = ActivityKind.classify(text),
              let current = focusedWindow(), CFEqual(current, focused) else { return nil }
        return ActivitySample(window: focused, kind: kind)
    }
}

@MainActor
final class Companion: ObservableObject {
    @Published private(set) var status = "主动陪伴已关闭"
    @Published private(set) var pauseUntil: Date?
    @Published private(set) var lastIssue = ""
    @Published private(set) var unreadCount = 0
    @Published private(set) var accessibility = false
    @Published private(set) var notificationAllowed = false
    private weak var session: Session?
    private var loop: Task<Void, Never>?
    private var clock = AttentionClock()
    private var token = UUID()
    enum Interruption { case systemSleep, displaySleep, locked }
    private var interruptions: Set<Interruption> = []
    private let readLid: () -> Bool
    private var lidClosed = false
    // Invalidate responses even if a sleep/wake cycle completes while awaiting the API.
    var checkInToken: UUID? {
        guard interruptions.isEmpty, !lidClosed, !readLid() else { return nil }
        return token
    }
    private var visible = false
    private static let notificationID = "windowtalk.oss.companion"
    private var settings: CompanionSettings { session?.profile.companion ?? CompanionSettings() }

    init(session: Session, readLid: @escaping () -> Bool = { LidMonitor.shared.isClosed() }) {
        self.session = session
        self.readLid = readLid
    }
    deinit { loop?.cancel() }

    func refreshAccess(requestNotification: Bool = false) {
        guard visible, Bundle.main.bundleIdentifier != nil else { return }
        accessibility = AXIsProcessTrusted()
        Task {
            let center = UNUserNotificationCenter.current()
            if requestNotification {
                _ = try? await center.requestAuthorization(options: [.alert])
            }
            let access = await center.notificationSettings()
            notificationAllowed = access.authorizationStatus == .authorized || access.authorizationStatus == .provisional
        }
    }

    func start() {
        visible = true
        refreshAccess()
        restart()
    }
    func stop() {
        visible = false
        restart()
        markRead()
    }
    func reconfigure(previous: CompanionSettings) {
        if !settings.enabled { pauseUntil = nil; markRead() }
        lastIssue = ""
        if visible {
            refreshAccess(requestNotification: settings.enabled && settings.notifications &&
                          (!previous.enabled || !previous.notifications))
            restart()
        }
    }
    func markRead() {
        guard unreadCount > 0 else { return }
        unreadCount = 0
        NSApp.dockTile.badgeLabel = nil
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [Self.notificationID])
    }
    func pause(_ paused: Bool) {
        pauseUntil = paused ? Date().addingTimeInterval(3600) : nil
        restart()
    }
    func systemChanged(_ reason: Interruption, active: Bool) {
        if active { interruptions.insert(reason) }
        else { interruptions.remove(reason) }
        restart()
    }
    func refreshLid() {
        guard visible, settings.enabled, readLid() != lidClosed else { return }
        restart()
    }
    private func silenceCheckIns() {
        session?.stopCheckInVoice()
        guard Bundle.main.bundleIdentifier != nil else { return }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.notificationID])
    }
    func focusChanged() {
        guard settings.enabled, visible else { return }
        if NSApp.isActive { markRead() }
        restart()
    }
    func resetForChat() {
        guard visible && settings.enabled else { return }
        restart()
    }
    private func restart() {
        token = UUID()
        loop?.cancel()
        loop = nil
        clock.reset()
        guard visible, settings.enabled else { status = "主动陪伴已关闭"; return }
        guard interruptions.isEmpty else {
            status = "锁屏或休眠中"
            silenceCheckIns()
            return
        }
        lidClosed = readLid()
        if lidClosed {
            status = "已合盖，暂停主动消息"
            silenceCheckIns()
        }
        let id = token
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard self != nil else { return }
                await self?.tick(id)
                try? await Task.sleep(for: .seconds(10))
            }
        }
    }

    private func eligible() -> Bool {
        guard let app = session else { return false }
        return visible && checkInToken != nil && settings.enabled && !app.key.isEmpty &&
            app.draft.clean.isEmpty && !app.recording && !app.waiting && app.panel == nil &&
            app.active == nil && !app.speaker.playing && app.error.isEmpty && app.warning.isEmpty &&
            !NSApp.isActive
    }
    private func current(_ policy: CompanionSettings) async -> ActivitySample? {
        guard eligible(), AXIsProcessTrusted(),
              let foreground = NSWorkspace.shared.frontmostApplication,
              let event = CGEventType(rawValue: UInt32.max),
              CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: event) < 180
        else { return nil }
        let pid = foreground.processIdentifier
        let sample = await Task.detached(priority: .utility) {
            WindowReader.sample(pid: pid)
        }.value
        guard !Task.isCancelled, let sample, eligible(), settings == policy,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return nil }
        return sample
    }

    private func tick(_ id: UUID) async {
        guard let app = session, token == id else { return }
        // Poll as a fallback if a power notification was missed.
        refreshLid()
        guard id == token, !lidClosed else { return }
        let policy = settings
        let now = Date()
        if let until = pauseUntil {
            if until > now { status = "已暂停至 " + until.formatted(date: .omitted, time: .shortened); return }
            pauseUntil = nil
        }
        guard !app.key.isEmpty else { status = "等待配置 DeepSeek"; return }
        accessibility = AXIsProcessTrusted()
        guard accessibility else { status = "等待辅助功能授权"; clock.reset(); return }
        let sample = await current(policy)
        guard token == id, !Task.isCancelled else { return }
        guard let sample else { clock.reset(); status = "等待可读取的当前窗口"; return }
        let uptime = ProcessInfo.processInfo.systemUptime
        guard let context = clock.update(sample, uptime: uptime, delay: policy.delay) else {
            status = "\(sample.kind.rawValue) · 约 \(clock.minutesLeft(at: uptime, delay: policy.delay)) 分钟后可问候"
            return
        }
        status = "正在准备一条问候"
        lastIssue = ""
        do {
            try await app.requestCheckIn(context) { [weak self] in
                guard let self, self.token == id, !Task.isCancelled else { return false }
                let latest = await self.current(policy)
                return self.token == id && latest == sample
            }
        } catch {
            if token == id && !Task.isCancelled {
                lastIssue = (error as? Problem)?.errorDescription ?? "主动消息未送达，请检查网络和 DeepSeek 设置。"
            }
        }
    }

    func announce(_ line: Line) {
        guard visible, checkInToken != nil, let app = session else { return }
        unreadCount += 1
        status = "已发送主动消息"
        NSApp.dockTile.badgeLabel = String(unreadCount)
        if settings.notifications && notificationAllowed {
            let content = UNMutableNotificationContent()
            content.title = app.profile.name
            content.body = line.text
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: Self.notificationID,
                content: content, trigger: nil)) { _ in }
        }
        if settings.readAloud && app.profile.aloud && app.canRead { app.play([line], proactive: true) }
    }
}
