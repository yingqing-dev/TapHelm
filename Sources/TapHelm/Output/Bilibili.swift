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
        let deadline = ProcessInfo.processInfo.systemUptime + 0.45
        var stack = [window]
        var player = false
        var focusKnown = false
        var inputs = 0
        var count = 0
        if let focus = read(app, kAXFocusedUIElementAttribute) {
            guard let role = read(focus as! AXUIElement, kAXRoleAttribute) as? String,
                  ["AXWebArea", "AXWindow", "AXGroup", "AXButton", "AXVideo"].contains(role)
            else { return "请退出输入框" }
            focusKnown = true
        }
        while let node = stack.popLast() {
            count += 1
            guard count <= 2400, ProcessInfo.processInfo.systemUptime < deadline,
                  let role = read(node, kAXRoleAttribute) as? String else { return "无法确认播放器焦点" }
            if editable.contains(role) {
                guard read(node, kAXFocusedAttribute) as? Bool == false else { return "请退出输入框" }
                inputs += 1
            }
            if role == "AXButton", read(node, kAXDescriptionAttribute) as? String == "播放/暂停" {
                player = true
                if focusKnown { break }
            }
            if let children = read(node, kAXChildrenAttribute) as? [AXUIElement] {
                stack.append(contentsOf: children.reversed())
            }
        }
        guard player else { return "未找到播放控件" }
        guard focusKnown || inputs > 0 else { return "无法确认输入焦点，请先点击视频" }
        guard let current = read(app, kAXFocusedWindowAttribute), CFEqual(current, windowRef)
        else { return "窗口已切换" }
        return nil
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
