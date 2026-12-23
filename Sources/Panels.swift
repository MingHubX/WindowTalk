import SwiftUI
import UniformTypeIdentifiers

struct Panels: View {
    @ObservedObject var app: Session
    let panel: Panel
    @State private var note = ""
    @State private var confirmClear = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(panel.title).font(.title2.bold())
                Spacer()
                Button("关闭") { app.panel = nil }.keyboardShortcut(.cancelAction)
            }.padding(20)
            Divider()
            switch panel {
            case .memory: memory
            case .history: history
            case .settings: Preferences(app: app)
            }
        }.frame(width: 550, height: 502)
    }

    var memory: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("只保存你确认的内容。聊天时会将最新 40 条记忆随消息发给 DeepSeek。")
                .foregroundStyle(.secondary)
            if let suggestion = app.suggestion {
                VStack(alignment: .leading, spacing: 8) {
                    Text("建议记住").font(.headline)
                    Text(suggestion).textSelection(.enabled)
                    HStack {
                        Button("记住") { app.remember(suggestion) }.buttonStyle(.borderedProminent)
                        Button("忽略") { app.suggestion = nil }
                    }
                }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
            }
            HStack {
                TextField("例如，我喜欢喝冰美式", text: $note).textFieldStyle(.roundedBorder)
                    .onSubmit { add() }
                Button("添加") { add() }.disabled(note.clean.isEmpty || note.count > 200)
            }
            if note.count > 200 { Text("请将记忆缩短到 200 字以内。").foregroundStyle(.red) }
            if app.journal.memories.isEmpty {
                ContentUnavailableView("还没有记忆", systemImage: "bookmark")
            } else {
                List(Array(app.journal.memories.reversed()), id: \.self) { item in
                    HStack {
                        Text(item).textSelection(.enabled)
                        Spacer()
                        Button("忘记") { app.journal.memories.removeAll { $0 == item }; app.save() }
                            .buttonStyle(.borderless)
                    }.padding(.vertical, 5)
                }.clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }.padding(20)
    }
    func add() {
        guard !note.clean.isEmpty, note.count <= 200 else { return }
        app.remember(note)
        note = ""
    }

    @ViewBuilder var history: some View {
        if app.journal.turns.isEmpty {
            ContentUnavailableView("还没有聊天记录", systemImage: "bubble.left.and.bubble.right",
                description: Text("完成一次对话后，记录会出现在这里。"))
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 17) {
                    ForEach(app.journal.turns.reversed()) { turn in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(turn.created.formatted(date: .abbreviated, time: .shortened))
                                    .foregroundStyle(.secondary).font(.caption)
                                Spacer()
                                Button("重播") { app.panel = nil; app.play(turn.lines) }
                                    .disabled(app.waiting)
                            }
                            if turn.proactive == true {
                                Label("主动消息", systemImage: "bubble.left.and.bubble.right").font(.caption).foregroundStyle(.secondary)
                            } else {
                                Text("我　" + turn.input).foregroundStyle(.secondary)
                            }
                            Text(turn.response).font(.body.weight(.medium)).lineSpacing(4)
                        }.textSelection(.enabled)
                        Divider()
                    }
                }.padding(20)
            }
            HStack {
                Text("仅保存在这台 Mac 上").foregroundStyle(.secondary)
                Spacer()
                Button("清空记录", role: .destructive) { confirmClear = true }
                    .disabled(app.waiting)
            }.padding(16)
            .alert("清空所有聊天记录？", isPresented: $confirmClear) {
                Button("取消", role: .cancel) {}
                Button("清空", role: .destructive) { app.clear() }
            } message: { Text("清空后无法恢复。已确认的长期记忆会保留。") }
        }
    }
}

struct Preferences: View {
    @ObservedObject var app: Session
    @State private var profile: Profile
    @State private var key: String
    @State private var companionship: CompanionSettings
    @State private var test = ""
    @State private var checking = false
    @State private var good = false
    @State private var tab = 0
    @State private var remove = false
    init(app: Session) {
        self.app = app
        _profile = State(initialValue: app.profile)
        _key = State(initialValue: app.key)
        _companionship = State(initialValue: app.profile.companion ?? CompanionSettings())
        _tab = State(initialValue: app.companionPanel ? 3 : (app.voicePanel ? 2 : 0))
    }

    var body: some View {
        VStack(spacing: 12) {
            Picker("选项", selection: $tab) {
                Text("DeepSeek").tag(0)
                Text("角色设定").tag(1)
                Text("声音").tag(2)
                Text("主动陪伴").tag(3)
            }.labelsHidden().pickerStyle(.segmented)
            Group {
                switch tab {
                case 0: connection
                case 1: character
                case 2: VoiceSettings(profile: $profile, engine: app.speaker)
                default: CompanionSettingsView(options: $companionship, companion: app.companion, canSpeak: profile.aloud && app.canRead)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            if !test.isEmpty {
                Text(test).font(.callout).foregroundStyle(good ? Color.green : .red).lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Spacer()
                Button("保存设置") {
                    if !app.key.isEmpty && key.clean.isEmpty {
                        remove = true
                    } else { save() }
                }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
                    .disabled(checking || profile.name.clean.isEmpty || profile.greeting.clean.isEmpty || profile.persona.clean.isEmpty)
            }
        }
        .padding(20)
        .alert("移除已保存的密钥？", isPresented: $remove) {
            Button("取消", role: .cancel) {}
            Button("移除", role: .destructive) { save() }
        }
        .onChange(of: key) { test = "" }
        .onChange(of: tab) { test = "" }
        .onChange(of: profile.model) { test = "" }
    }

    var connection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("DeepSeek API Key").font(.headline)
                Spacer()
                Link("获取密钥 ↗", destination: URL(string: "https://platform.deepseek.com/api_keys")!)
            }
            HStack {
                SecureField("粘贴 API Key", text: $key).textFieldStyle(.roundedBorder)
                Button(checking ? "检查中…" : "测试连接") { check() }.disabled(key.clean.isEmpty || checking)
                if !key.isEmpty {
                    Button("清除") { key = "" }.disabled(checking)
                }
            }
            Picker("对话模型", selection: $profile.model) {
                ForEach(DeepSeek.models, id: \.self) { name in Text(name).tag(name) }
            }
            Divider()
            Label("密钥保存在 macOS 钥匙串", systemImage: "lock.shield").font(.headline)
            Text("测试连接只查询可用模型。发送消息时，角色设定、最近 10 轮对话、最新 40 条已确认的记忆和本次输入会发给 DeepSeek，按账号的 API 用量计费。")
                .foregroundStyle(.secondary).lineSpacing(4)
            Text("聊天记录和记忆以明文保存在本机。清空密钥后点击保存，便可将其从钥匙串移除。")
                .foregroundStyle(.secondary).lineSpacing(3)
        }.padding(.top, 6)
    }

    var character: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("名字").font(.headline)
            TextField("名字", text: $profile.name).textFieldStyle(.roundedBorder)
            Text("欢迎语").font(.headline)
            TextField("首次聊天时显示", text: $profile.greeting).textFieldStyle(.roundedBorder)
            Text("性格和说话方式").font(.headline)
            TextEditor(text: $profile.persona).font(.body).padding(5)
                .background(.background, in: RoundedRectangle(cornerRadius: 8))
            Text("修改后沿用当前对话与记忆。").font(.caption).foregroundStyle(.secondary)
        }
    }
    func check() {
        let k = key.clean, m = profile.model
        checking = true
        test = ""
        Task {
            defer { checking = false }
            do {
                try await app.api.check(key: k, model: m)
                guard k == key.clean, m == profile.model else { return }
                test = "连接成功，已找到 \(m)。请保存设置。"
                good = true
            } catch {
                guard k == key.clean, m == profile.model else { return }
                test = error.localizedDescription
                good = false
            }
        }
    }
    func save() {
        do {
            if !app.key.isEmpty && key.clean.isEmpty { companionship.enabled = false }
            if companionship.enabled && key.clean.isEmpty {
                throw Problem("开启主动陪伴前，请先配置 DeepSeek。")
            }
            if !key.clean.isEmpty { _ = try app.api.request("models", key: key) }
            if key.clean != app.key {
                try Keychain.deepSeek.save(key.clean)
                app.key = key.clean
            }
            profile.name = String(profile.name.clean.prefix(20))
            profile.persona = String(profile.persona.clean.prefix(2000))
            profile.greeting = String(profile.greeting.clean.prefix(250))
            let previous = app.profile.companion ?? CompanionSettings()
            profile.companion = companionship
            if !app.speaker.local.canRead(profile.voice) { profile.aloud = false }
            app.journal.profile = profile
            app.save()
            app.error = ""
            app.panel = nil
            app.companion.reconfigure(previous: previous)
        } catch { good = false; test = error.localizedDescription }
    }
}

struct VoiceSettings: View {
    @Binding var profile: Profile
    @ObservedObject var engine: VoicePlayer
    @State private var importIssue = ""
    @State private var installed = Set<String>()
    private var ready: Bool { engine.local.canRead(profile.voice) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("中文音色").font(.headline)
                Spacer()
                Label(ready ? (engine.local.accelerated ? "本地朗读 · 流式加速" : "本地朗读 · 离线可用") : "本地语音未就绪",
                      systemImage: ready ? "checkmark.circle.fill" : "exclamationmark.circle")
                    .font(.callout).foregroundStyle(ready ? Color.green : .orange)
            }
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(VoicePreset.all) { item in
                    card(item)
                }
            }
            HStack(spacing: 10) {
                Toggle("自动朗读", isOn: $profile.aloud).toggleStyle(.switch).controlSize(.small).disabled(!ready)
                Spacer(minLength: 18)
                Text("语速")
                Slider(value: $profile.rate, in: 0.36...0.60, step: 0.024).frame(width: 156)
                Text(String(format: "%.2f×", profile.rate / 0.48)).monospacedDigit()
            }
            HStack {
                Button("打开模型目录") { reveal(ModelFiles.directory.deletingLastPathComponent()) }
                Button("打开音色目录") { reveal(engine.local.voices) }
                Spacer()
                Text("仅导入有权使用的中文音色").font(.caption).foregroundStyle(.secondary)
            }
            if !importIssue.isEmpty || !engine.issue.isEmpty {
                Text(importIssue.isEmpty ? engine.issue : importIssue).font(.callout).foregroundStyle(.red).lineLimit(2)
            } else if !ready {
                Text(engine.local.engineReady ? "请导入并选择兼容的音色文件。" : "未检测到 Qwen3-TTS Base 模型，仍可文字聊天。安装后请重启。")
                    .font(.callout).foregroundStyle(.orange)
            } else {
                Text("试听和朗读均在本机完成，首次使用需要加载模型。")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }.padding(.top, 4)
        .onAppear { refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
        .onDisappear { if engine.previewID != nil { engine.stop() } }
    }

    private func refresh() {
        installed = Set(VoicePreset.all.map(\.id).filter { engine.local.hasVoice($0) })
    }
    private func reveal(_ url: URL) {
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            NSWorkspace.shared.open(url)
        } catch { importIssue = error.localizedDescription }
    }
    private func install(_ item: VoicePreset) {
        let panel = NSOpenPanel()
        panel.title = "导入已授权的中文音色参数"
        panel.message = "文件将复制到开源版的本地目录，仅在本机使用。"
        panel.prompt = "导入"
        panel.allowedContentTypes = [UTType(filenameExtension: "safetensors") ?? .data]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try engine.local.install(url, as: item.id)
            engine.stop()
            engine.unload()
            engine.clearCache()
            importIssue = ""
            refresh()
            profile.voice = item.id
        } catch { importIssue = error.localizedDescription }
    }

    func card(_ item: VoicePreset) -> some View {
        let selected = installed.contains(item.id) && profile.voice == item.id
        let previewing = engine.previewID == item.id
        let border = RoundedRectangle(cornerRadius: 11, style: .continuous)
        return HStack(spacing: 8) {
            Button {
                if engine.previewID != nil && !previewing { engine.stop() }
                profile.voice = item.id
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.title3).foregroundStyle(selected ? Color.accentColor : Color.secondary)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.name).font(.body.weight(.semibold))
                        Text(installed.contains(item.id) ? "本机已导入" : "空位").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }.frame(height: 58).contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(!installed.contains(item.id)).accessibilityValue(selected ? "已选中" : "未选中")
            if !installed.contains(item.id) {
                Button("导入…") { install(item) }.buttonStyle(.borderless)
            } else {
                Button { engine.preview(item, rate: profile.rate) } label: {
                    Label(previewing ? (engine.loading ? "取消" : "停止") : "试听",
                          systemImage: previewing ? "stop.fill" : "play.fill").font(.callout)
                }.buttonStyle(.borderless).disabled(!engine.local.canRead(item.id))
                    .accessibilityLabel((previewing ? "停止试听" : "试听") + item.name)
            }
        }
        .padding(.horizontal, 13)
        .background(selected ? Color.accentColor.opacity(0.09) : Color(nsColor: .controlBackgroundColor), in: border)
        .overlay(border.stroke(selected ? Color.accentColor : Color.secondary.opacity(0.2), lineWidth: selected ? 1.4 : 1))
    }
}

struct CompanionSettingsView: View {
    @Binding var options: CompanionSettings
    @ObservedObject var companion: Companion
    let canSpeak: Bool
    @State private var showExample = false

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Toggle("主动陪伴", isOn: $options.enabled).toggleStyle(.switch).controlSize(.small).font(.headline)
                Spacer()
                Button("查看示例") { showExample = true }
                    .popover(isPresented: $showExample) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("一次问候会怎么发生？").font(.headline)
                            Text("例如，当前窗口标题里有「论文」。")
                            Text("发给 DeepSeek 的活动信息").font(.caption).foregroundStyle(.secondary)
                            Text("阅读论文 · 约 \(options.minutes) 分钟").font(.body.bold())
                            Text("小夏可能会说").font(.caption).foregroundStyle(.secondary)
                            Text("读到哪一段啦？要不要试着用一句话讲讲作者最想解决的问题？")
                            Divider()
                            Text("仅为示例，不会读取实际窗口或调用 API。").font(.caption).foregroundStyle(.secondary)
                        }.frame(width: 275, alignment: .leading).padding(16)
                    }
            }
            VStack(alignment: .leading, spacing: 6) {
                Label("跟随当前窗口", systemImage: "macwindow").font(.headline)
                Text("只读取当前聚焦窗口的标题。合盖、锁屏或睡眠时自动暂停，恢复使用后重新计时。")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(12)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
            Text("在本机判断活动类别，只把类别和时长发给 DeepSeek，按用量计费。不截图，不上传标题、网址或应用名。")
                .font(.callout).lineSpacing(2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 14) {
                Picker("连续使用满", selection: $options.minutes) {
                    ForEach([1,5,10,15,30,45,60], id: \.self) { value in
                        Text("\(value) 分钟").tag(value)
                    }
                }.fixedSize()
                Text("就发一条消息，未读时也会继续发送。")
                    .foregroundStyle(.secondary).font(.callout)
            }
            HStack {
                Toggle("系统通知", isOn: $options.notifications)
                Toggle("朗读主动消息", isOn: $options.readAloud).disabled(!canSpeak)
            }
            Divider()
            HStack {
                Label(companion.accessibility ? "已允许读取标题" : "读取标题需要辅助功能权限",
                      systemImage: companion.accessibility ? "checkmark.circle.fill" : "lock.shield")
                    .font(.callout)
                Spacer()
                if !companion.accessibility {
                    Button("请求授权") { WindowReader.askForAccess() }
                }
                Button("刷新") { companion.refreshAccess() }
            }
            Text("辅助功能权限范围较广。可随时在「系统设置 → 隐私与安全性」中撤销。")
                .foregroundStyle(.secondary).font(.caption)
            Text(footnote).foregroundStyle(.secondary).font(.caption).lineLimit(2)
        }
        .onAppear { companion.refreshAccess() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            companion.refreshAccess()
        }
    }

    private var footnote: String {
        if !companion.lastIssue.isEmpty { return companion.lastIssue }
        if options.enabled && options.notifications && !companion.notificationAllowed {
            return "保存后请允许通知。未授权时，可在窗语开源版和程序坞查看新消息。"
        }
        return "保存后生效。开启期间，菜单栏可查看状态、暂停或关闭陪伴。"
    }
}
