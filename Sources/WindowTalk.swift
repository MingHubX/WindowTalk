import SwiftUI
import UserNotifications

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = self
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                             didReceive response: UNNotificationResponse,
                                             withCompletionHandler completionHandler: @escaping () -> Void) {
        Task { @MainActor in
            Self.showWindow()
            completionHandler()
        }
    }

    static func showWindow() {
        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.windows.first(where: { $0.canBecomeMain && $0.title == "窗语开源版" }) {
            window.deminiaturize(nil)
            window.makeKeyAndOrderFront(nil)
        }
    }
}

@main
struct WindowTalkOSS: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var app = Session()
    private var workspace: NotificationCenter { NSWorkspace.shared.notificationCenter }

    var body: some Scene {
        Window("窗语开源版", id: "main") {
            Room(app: app)
                .environment(\.locale, Locale(identifier: "zh_CN"))
                .onAppear { app.companion.start() }
                .onDisappear {
                    app.companion.stop()
                    app.cancel(); app.stopMic(); app.stopVoice(); app.speaker.unload()
                }
                .onReceive(workspace.publisher(for: NSWorkspace.didActivateApplicationNotification)) { _ in
                    app.companion.focusChanged()
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    app.companion.markRead()
                }
                .onReceive(workspace.publisher(for: NSWorkspace.willSleepNotification)) { _ in
                    app.companion.systemChanged(.systemSleep, active: true)
                }
                .onReceive(workspace.publisher(for: NSWorkspace.didWakeNotification)) { _ in
                    app.companion.systemChanged(.systemSleep, active: false)
                }
                .onReceive(NotificationCenter.default.publisher(for: LidMonitor.powerChanged)) { _ in
                    app.companion.refreshLid()
                }
                .onReceive(workspace.publisher(for: NSWorkspace.screensDidSleepNotification)) { _ in
                    app.companion.systemChanged(.displaySleep, active: true)
                }
                .onReceive(workspace.publisher(for: NSWorkspace.screensDidWakeNotification)) { _ in
                    app.companion.systemChanged(.displaySleep, active: false)
                }
                .onReceive(DistributedNotificationCenter.default().publisher(for: .init("com.apple.screenIsLocked"))) { _ in
                    app.companion.systemChanged(.locked, active: true)
                }
                .onReceive(DistributedNotificationCenter.default().publisher(for: .init("com.apple.screenIsUnlocked"))) { _ in
                    app.companion.systemChanged(.locked, active: false)
                }
        }
        .defaultSize(width: 924, height: 700)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("设置…") { app.open(.settings) }.keyboardShortcut(",")
            }
            CommandMenu("对话") {
                Button("聊天记录") { app.open(.history) }.keyboardShortcut("h", modifiers: [.command, .shift])
                Button("长期记忆") { app.open(.memory) }.keyboardShortcut("m", modifiers: [.command, .shift])
                Button("主动陪伴…") { app.open(.settings, companionship: true) }
                Button("朗读最后一条") { app.play(app.last) }.keyboardShortcut("r").disabled(app.waiting || app.panel != nil)
            }
        }
        MenuBarExtra("窗语开源版 · 主动陪伴", systemImage: "bubble.left.and.bubble.right.fill",
                     isInserted: Binding(get: { app.profile.companion?.enabled == true }, set: { _ in })) {
            CompanionMenu(app: app, companion: app.companion)
        }
    }
}

struct CompanionMenu: View {
    @ObservedObject var app: Session
    @ObservedObject var companion: Companion
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Text("窗语开源版 · 主动陪伴")
        Text(companion.status)
        if companion.unreadCount > 0 {
            Text("\(companion.unreadCount) 条未读消息")
        }
        if !companion.lastIssue.isEmpty { Text(companion.lastIssue) }
        Divider()
        Button("打开窗语开源版") {
            openWindow(id: "main")
            AppDelegate.showWindow()
        }
        Button(companion.pauseUntil == nil ? "暂停一小时" : "恢复主动陪伴") {
            companion.pause(companion.pauseUntil == nil)
        }
        Button("关闭主动陪伴") {
            let previous = app.profile.companion ?? CompanionSettings()
            app.journal.profile.companion?.enabled = false
            app.save()
            app.companion.reconfigure(previous: previous)
        }.disabled(app.panel == .settings)
    }
}
