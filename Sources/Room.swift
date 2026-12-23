import SwiftUI
import AppKit

enum Art {
    static let root = Bundle.main.resourceURL!
    static func read(_ subpath: String) -> NSImage {
        NSImage(contentsOf: root.appendingPathComponent(subpath)) ?? NSImage()
    }
    static let faces = Dictionary(uniqueKeysWithValues: Emotion.allCases.map { ($0, read("Faces/" + $0.rawValue + ".png")) })
    static func portrait(_ face: Emotion, size: CGFloat) -> Portrait {
        let image = faces[face]!
        switch face {
        case .sad, .sleepy:
            return Portrait(image: image, size: size, centerX: 0.42, topInset: 0.20)
        case .angry:
            return Portrait(image: image, size: size, centerX: 0.44, topInset: 0.06)
        default:
            return Portrait(image: image, size: size)
        }
    }
    static func scene(_ date: Date, choice: String) -> String {
        if ["day", "evening", "night"].contains(choice) { return choice }
        switch Calendar.current.component(.hour, from: date) {
        case 6..<16: return "day"
        case 16..<19: return "evening"
        default: return "night"
        }
    }
}

let ink = Color(red: 0.12, green: 0.20, blue: 0.33)
let ocean = Color(red: 0.16, green: 0.37, blue: 0.64)
let rooms = [("auto","跟随时间","clock"),("day","白昼","sun.max"),("evening","黄昏","sunset"),("night","夜晚","moon.stars")]

extension View {
    func porcelain<S: InsettableShape>(_ shape: S, opacity: Double = 0.86) -> some View {
        self.background(.white.opacity(opacity), in: shape)
            
            .shadow(color: ink.opacity(0.09), radius: 14, y: 5)
    }
}

struct Round: View {
    let icon: String
    let label: String
    var tint: Color = ink
    let perform: () -> Void
    var body: some View {
        Button(action: perform) {
            Image(systemName: icon).font(.system(size: 17, weight: .medium))
                .foregroundStyle(tint).frame(width: 38, height: 38).contentShape(Circle())
        }.buttonStyle(.plain).help(label).accessibilityLabel(label)
    }
}

struct Room: View {
    @ObservedObject var app: Session
    @FocusState private var typing: Bool
    @Environment(\.scenePhase) private var phase

    var body: some View {
        GeometryReader { proxy in
            let small = proxy.size.height < 660
            VStack(spacing: 0) {
                header
                Spacer(minLength: 10)
                portrait(size: min(206, max(118, proxy.size.height * 0.268)))
                bubble(maxHeight: small ? 82 : 124)
                    .padding(.top, 22)
                Spacer(minLength: 12)
                VStack(spacing: 12) {
                    status
                    input
                }.frame(maxWidth: 660)
            }
            .padding(.horizontal, 28)
            .padding(.top, 18)
            .padding(.bottom, small ? 20 : 32)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                TimelineView(.periodic(from: .now, by: 60)) { tick in
                    let scene = Art.scene(tick.date, choice: app.profile.room)
                    BayView(scene: scene)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                }.ignoresSafeArea()
            }
        }
        .foregroundStyle(ink)
        .frame(minWidth: 700, minHeight: 570)
        .sheet(item: $app.panel, onDismiss: { typing = true }) { panel in
            Panels(app: app, panel: panel).foregroundStyle(.primary)
        }
        .onChange(of: phase) { _, new in if new != .active && app.recording { app.stopMic() } }
        .onChange(of: app.waiting) { _, busy in if !busy { typing = true } }
        .onExitCommand {
            if app.waiting { app.cancel() } else if app.recording { app.stopMic() } else { app.stopVoice() }
        }
    }

    private var header: some View {
        HStack {
            Menu {
                ForEach(rooms, id: \.0) { item in
                    Button {
                        app.journal.profile.room = item.0
                        app.save()
                    } label: {
                        Label(item.1, systemImage: app.profile.room == item.0 ? "checkmark" : item.2)
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: rooms.first { $0.0 == app.profile.room }?.2 ?? "clock")
                    Text(rooms.first { $0.0 == app.profile.room }?.1 ?? "跟随时间")
                    Image(systemName: "chevron.down").font(.caption2.bold())
                }.font(.system(size: 13, weight: .medium)).padding(.horizontal, 16).frame(height: 40)
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .padding(.horizontal, 14).frame(height: 40).porcelain(Capsule())
                .help("切换窗景")
            Spacer()
            HStack(spacing: 4) {
                Round(icon: app.profile.companion?.enabled == true ? "bubble.left.and.bubble.right.fill" : "bubble.left.and.bubble.right",
                      label: "主动陪伴") { app.open(.settings, companionship: true) }
                Round(icon: "waveform", label: "音色与试听") { app.open(.settings, voice: true) }
                Round(icon: "clock.arrow.circlepath", label: "聊天记录") { app.open(.history) }
                Round(icon: app.suggestion == nil ? "bookmark" : "bookmark.fill", label: "长期记忆") { app.open(.memory) }
                Divider().frame(height: 16).padding(.horizontal, 3)
                Round(icon: "slider.horizontal.3", label: "设置") { app.open(.settings) }
            }.padding(.horizontal, 6).padding(.vertical, 2).porcelain(Capsule())
        }
    }

    private func portrait(size: CGFloat) -> some View {
        VStack(spacing: 15) {
            ZStack {
                Circle().fill(.white.opacity(0.22)).padding(-11)
                    .overlay(Circle().stroke(.white.opacity(0.65)).padding(-11))
                Art.portrait(app.face, size: size)
                    .clipShape(Circle()).id(app.face)
                    .transition(.opacity)
            }
            .frame(width: size, height: size)
            .overlay(Circle().stroke(.white, lineWidth: 4))
            .shadow(color: ink.opacity(0.18), radius: 22, y: 8)
            .animation(.easeInOut(duration: 0.24), value: app.face)
            .accessibilityLabel("角色头像")
            HStack(spacing: 7) {
                Circle().fill(app.waiting ? Color.orange : Color(red: 0.15, green: 0.65, blue: 0.51))
                    .frame(width: 7, height: 7)
                Text(app.profile.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                PlaybackBadge(engine: app.speaker)
            }.padding(.horizontal, 14).frame(height: 30).porcelain(Capsule())
        }
    }

    private func bubble(maxHeight: CGFloat) -> some View {
        HStack(alignment: .center, spacing: 14) {
            if app.waiting {
                ProgressView().controlSize(.small)
                Text("正在想怎么回答你…").font(.system(size: 16))
            } else {
                let text = app.active?.text ?? app.last.map(\.text).joined()
                ViewThatFits(in: .vertical) {
                    words(text).fixedSize(horizontal: false, vertical: true)
                    ScrollView { words(text).frame(maxWidth: .infinity) }.id(text)
                }.frame(maxHeight: maxHeight).fixedSize(horizontal: false, vertical: true)
                Round(icon: app.active != nil ? "stop.fill" : "speaker.wave.2",
                      label: app.active != nil ? "停止播放" : "朗读", tint: ocean) {
                    if app.active != nil { app.stopVoice() }
                    else { app.play(app.last) }
                }.background(ocean.opacity(0.08), in: Circle())
            }
        }
        .padding(.leading, 25).padding(.trailing, app.waiting ? 25 : 14).padding(.vertical, 14)
        .porcelain(RoundedRectangle(cornerRadius: 24, style: .continuous), opacity: 0.93)
        .frame(maxWidth: 560)
    }
    private func words(_ value: String) -> some View {
        Text(value).font(.system(size: 18, weight: .medium)).lineSpacing(6).textSelection(.enabled)
    }

    @ViewBuilder private var status: some View {
        if !app.warning.isEmpty || !app.error.isEmpty {
            HStack {
                Text(app.warning.isEmpty ? app.error : app.warning).lineLimit(2).foregroundStyle(.red)
                if app.warning.isEmpty {
                    if app.canRetryAsText {
                        Button("用纯文本重试") { app.send(plain: true) }
                            .help("重新发送当前消息，可能产生一次新的 API 费用")
                    }
                    Button("关闭") { app.error = "" }
                }
            }.padding(10).porcelain(RoundedRectangle(cornerRadius: 16))
        } else if app.recording {
            Text("正在听写普通话，点停止后可以编辑文字").padding(10).porcelain(Capsule())
        } else if app.key.isEmpty {
            Button { app.open(.settings) } label: {
                Label("连接 DeepSeek，开始聊天", systemImage: "key.horizontal")
                    .font(.system(size: 13, weight: .semibold)).padding(.horizontal, 17).padding(.vertical, 10)
                    .foregroundStyle(.white).background(ocean, in: Capsule())
            }.buttonStyle(.plain)
        } else if let suggestion = app.suggestion {
            HStack {
                Image(systemName: "bookmark")
                Text("要记住吗？" + suggestion).lineLimit(1).help(suggestion)
                Button("查看") { app.open(.memory) }
                Button("忽略") { app.suggestion = nil }
            }.padding(10).porcelain(Capsule())
        } else if let last = app.journal.turns.last, !app.waiting {
            Button { app.open(.history) } label: {
                HStack {
                    Image(systemName: "text.bubble")
                    Text(last.proactive == true ? "主动消息 · 查看对话" : last.input).lineLimit(1)
                }.padding(.horizontal, 15).padding(.vertical, 8).porcelain(Capsule())
            }.buttonStyle(.plain).help("查看对话")
        }
    }
    private var input: some View {
        HStack(spacing: 10) {
            Round(icon: app.profile.aloud ? "speaker.wave.2.fill" : "speaker.slash.fill",
                  label: app.profile.aloud ? "关闭自动朗读" : "开启自动朗读", tint: ocean) {
                guard app.canRead else { app.open(.settings, voice: true); return }
                app.journal.profile.aloud.toggle()
                app.stopVoice()
                app.save()
            }
            Divider().frame(height: 22)
            TextField("", text: $app.draft,
                      prompt: Text(app.waiting ? String(app.pending.prefix(40)) : "和\(app.profile.name)说点什么…").foregroundColor(ink.opacity(0.55)),
                      axis: .vertical)
                .focused($typing).font(.system(size: 16)).lineLimit(1...3).textFieldStyle(.plain)
                .disabled(app.waiting || app.recording)
                .onAppear { typing = true }
                .onSubmit { app.send() }
                .onKeyPress(.return, phases: .down) { press in
                    guard press.modifiers.isEmpty, !app.draft.clean.isEmpty else { return .ignored }
                    app.send()
                    return .handled
                }
            Round(icon: app.recording ? "stop.circle.fill" : "mic", label: app.recording ? "结束听写" : "普通话听写",
                  tint: app.recording ? .red : ocean) { app.mic() }.disabled(app.waiting)
            Button {
                if app.waiting { app.cancel() } else { app.send() }
            } label: {
                Image(systemName: app.waiting ? "stop.fill" : "arrow.up")
                    .font(.system(size: 19, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 43, height: 43)
                    .background(ocean.opacity(app.draft.clean.isEmpty && !app.waiting ? 0.50 : 1), in: Circle())
            }.buttonStyle(.plain).disabled(!app.waiting && app.draft.clean.isEmpty)
                .accessibilityLabel(app.waiting ? "取消请求" : "发送").help(app.waiting ? "取消请求" : "发送")
        }
        .padding(.horizontal, 12).padding(.vertical, 11)
        .porcelain(RoundedRectangle(cornerRadius: 32, style: .continuous), opacity: 0.95)
    }
}

struct PlaybackBadge: View {
    @ObservedObject var engine: VoicePlayer
    var body: some View {
        if engine.playing {
            if engine.loading {
                ProgressView().controlSize(.mini)
            } else { Image(systemName: "waveform").foregroundStyle(ocean) }
        }
    }
}
