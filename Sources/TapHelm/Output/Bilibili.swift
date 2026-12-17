import Cocoa
import TapHelmCore

final class Bilibili {
    static let identifier = "com.bilibili.bilibiliPC"
    static var target: NSRunningApplication? {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
        return apps.count == 1 ? apps.first : nil
    }

    private let worker = DispatchQueue(label: "com.yunyingk.taphelm.accessibility")
    private var generation = 0
    private var pending = false
    private var release: (() -> Void)?

    func cancel() {
        generation += 1
        pending = false
        release?()
        release = nil
    }

    private static func read(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(element, key as CFString, &value)
        return value
    }

    private static func focusProblem(_ app: AXUIElement) -> String? {
        var focus: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &focus)
        if status == .noValue { return nil }
        guard status == .success, let focus,
              let role = read(focus as! AXUIElement, kAXRoleAttribute) as? String,
              ["AXWebArea", "AXWindow", "AXGroup", "AXButton", "AXVideo"].contains(role)
        else { return "请退出输入框或检查辅助功能权限" }
        return nil
    }

    private static func validate(_ pid: pid_t) -> String? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.15)
        AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        guard let windowRef = read(app, kAXFocusedWindowAttribute) else { return "请打开播放窗口" }
        let window = windowRef as! AXUIElement
        guard let title = read(window, kAXTitleAttribute) as? String, !title.isEmpty,
              !title.hasPrefix("哔哩哔哩 ("), read(window, kAXMinimizedAttribute) as? Bool == false
        else { return "请打开非最小化的播放窗口" }
        let editable = ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"]
        let deadline = ProcessInfo.processInfo.systemUptime + 0.8
        var stack = [window]
        var player = false
        var count = 0
        if let reason = focusProblem(app) { return reason }
        while let node = stack.popLast() {
            count += 1
            guard count <= 2400, ProcessInfo.processInfo.systemUptime < deadline,
                  let role = read(node, kAXRoleAttribute) as? String else { return "无法确认播放器焦点" }
            if editable.contains(role) {
                guard read(node, kAXFocusedAttribute) as? Bool == false else { return "请退出输入框" }
            }
            if role == "AXButton", read(node, kAXDescriptionAttribute) as? String == "播放/暂停" {
                player = true
            }
            var descendants: CFTypeRef?
            let status = AXUIElementCopyAttributeValue(node, kAXChildrenAttribute as CFString, &descendants)
            guard status == .success || status == .attributeUnsupported || status == .noValue
            else { return "播放窗口读取中断" }
            if let children = descendants as? [AXUIElement] {
                stack.append(contentsOf: children.reversed())
            }
        }
        guard player else { return "未找到播放控件" }
        guard let current = read(app, kAXFocusedWindowAttribute), CFEqual(current, windowRef)
        else { return "窗口已切换" }
        return focusProblem(app)
    }

    func send(_ button: Button, to app: NSRunningApplication, result: @escaping (String) -> Void) {
        guard !pending, release == nil else { result("上一键处理中"); return }
        let keys: [Button: CGKeyCode] = [.up: 33, .down: 30, .left: 123, .right: 124, .center: 49]
        guard let key = keys[button] else { return }
        let session = generation
        let pid = app.processIdentifier
        pending = true
        worker.async {
            let reason = Self.validate(pid)
            DispatchQueue.main.async {
                guard self.generation == session else { return }
                self.pending = false
                if let reason { result(reason); return }
                guard !app.isTerminated, Self.target == app, AXIsProcessTrusted(), CGPreflightPostEventAccess(),
                      let down = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: true),
                      let up = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: false)
                else { result("目标或权限已变化"); return }
                down.flags = []
                up.flags = []
                self.release = { if !app.isTerminated { up.postToPid(pid) } }
                down.postToPid(pid)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    guard self.generation == session else { return }
                    self.release?()
                    self.release = nil
                    result("已发送")
                }
            }
        }
    }
}
