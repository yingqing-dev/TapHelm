import SwiftUI
import TapHelmCore
import IOKit.hid

final class Controller: ObservableObject {
    @Published var device = "等待华为自拍杆连接"
    @Published var connected = false
    @Published var ready = false
    @Published var enabled = false
    @Published var latest: TapHelmCore.Button?
    @Published var history: [String] = []
    @Published var trusted = false
    @Published var inputAllowed = false
    @Published var available = false
    private let input = RemoteInput()
    private let output = Bilibili()
    private var decoder = Huawei()
    private var gate = RepeatGate()
    private var bound: NSRunningApplication?
    private var started = ProcessInfo.processInfo.systemUptime
    private var timer: Timer?

    init() {
        input.connection = { [weak self] connected, status in
            guard let self else { return }
            self.reset()
            self.connected = connected
            self.device = status
        }
        input.report = { [weak self] bytes in self?.receive(bytes) }
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.suspend() }
        }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.refresh() }
        }
        DistributedNotificationCenter.default().addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in self?.suspend() }
        DistributedNotificationCenter.default().addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in self?.refresh() }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in self?.suspend() }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.check() }
    }

    func check() {
        trusted = AXIsProcessTrusted() && CGPreflightPostEventAccess()
        inputAllowed = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
        available = Bilibili.target != nil
        if enabled && (!trusted || bound?.isTerminated != false || bound != Bilibili.target) {
            pause()
            record("目标或权限变化，已暂停")
        }
    }

    func refresh() {
        check()
        input.start()
    }

    func suspend() {
        reset()
        input.stop()
    }

    func pause() {
        enabled = false
        bound = nil
        output.cancel()
        decoder = Huawei()
        gate = RepeatGate()
    }

    private func reset() {
        pause()
        ready = false
        latest = nil
    }

    func enable() {
        check()
        guard connected, ready, trusted, let target = Bilibili.target else { return }
        pause()
        bound = target
        enabled = true
        record("已锁定哔哩哔哩")
    }

    private func record(_ text: String) {
        let elapsed = ProcessInfo.processInfo.systemUptime - started
        history = Array(([String(format: "%.2fs  %@", elapsed, text)] + history).prefix(8))
    }

    private func receive(_ bytes: [UInt8]) {
        let time = ProcessInfo.processInfo.systemUptime
        if bytes.first == 3 {
            reset()
            device = "键盘模式 · 长按 M 约 3 秒"
            return
        }
        if bytes.first == 2 && bytes.count == 2 && [1,2].contains(bytes[1]) {
            record("原生音量 · 未转发")
        }
        guard let button = decoder.read(bytes, at: time) else { return }
        if !ready {
            ready = true
            device = "华为自拍杆 · 短视频模式"
        }
        latest = button
        let label = button.rawValue
        guard gate.allow(button, at: time) else { record("\(label) · 重复抑制"); return }
        guard enabled, let bound else { record("\(label) · 仅测试"); return }
        output.send(button, to: bound) { [weak self] result in self?.record("\(label) · \(result)") }
    }
}

struct Panel: View {
    @ObservedObject var model: Controller

    private func key(_ button: TapHelmCore.Button) -> some View {
        Text(button.rawValue)
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 9).padding(.vertical, 6)
            .background(model.latest == button ? Color.accentColor.opacity(0.24) : Color.secondary.opacity(0.09), in: Capsule())
    }

    private func privacy(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("轻舵", systemImage: "steeringwheel").font(.title2.bold())
                Spacer()
                Text(model.enabled ? "后台控制" : "仅测试").foregroundStyle(.secondary)
            }
            Label(model.device, systemImage: model.connected ? "checkmark.circle.fill" : "antenna.radiowaves.left.and.right")
                .foregroundStyle(model.connected ? Color.green : .secondary)
            Text(model.available ? "哔哩哔哩 · 追剧预设" : "等待打开哔哩哔哩客户端").font(.callout)
            Divider()
            VStack(spacing: 8) {
                key(.up)
                HStack { key(.left); key(.center); key(.right) }
                key(.down)
                Text("长按上下调系统音量 · 底色标记最近一键").font(.caption).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity)
            if !model.inputAllowed && !model.ready {
                SwiftUI.Button("收不到按键？检查输入监控…") {
                    if !IOHIDRequestAccess(kIOHIDRequestTypeListenEvent) { privacy("ListenEvent") }
                }
            }
            if !model.trusted {
                SwiftUI.Button("允许辅助功能以发送按键…") { privacy("Accessibility") }
            }
            HStack {
                SwiftUI.Button(model.enabled ? "暂停控制" : "开启后台控制") {
                    if model.enabled { model.pause() } else { model.enable() }
                }.buttonStyle(.borderedProminent)
                    .disabled(!model.enabled && !(model.ready && model.trusted && model.available))
                Spacer()
                SwiftUI.Button("重新检测") { model.suspend(); model.refresh() }
            }
            Divider()
            Text("最近输入").font(.headline)
            if model.history.isEmpty {
                Text("按一下中键。如果音量变化，请长按 M 切换模式。").font(.callout)
            }
            ForEach(Array(model.history.enumerated()), id: \.offset) { entry in
                Text(entry.element).font(.caption.monospacedDigit()).textSelection(.enabled)
            }
            HStack {
                Text("TapHelm · M1").foregroundStyle(.secondary)
                Spacer()
                SwiftUI.Button("退出") { NSApp.terminate(nil) }
            }
        }.padding(18).frame(width: 340).onAppear { model.check() }
    }
}

@main struct TapHelmApp: App {
    @StateObject private var controller = Controller()

    var body: some Scene {
        MenuBarExtra {
            Panel(model: controller)
        } label: {
            Image(systemName: controller.enabled ? "steeringwheel" : "steeringwheel.circle")
                .accessibilityLabel("轻舵")
        }.menuBarExtraStyle(.window)
    }
}
