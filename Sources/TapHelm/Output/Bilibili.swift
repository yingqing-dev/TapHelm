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
    private var seen = Set<String>()

    private struct Page {
        var title = ""
        var window: AXUIElement?
        var next = false
        var collection = false
        var position: String?
        var back = false
        var cards: [(String, AXUIElement)] = []
    }

    func cancel() {
        generation += 1
        pending = false
        seen.removeAll()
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

    private static func cardTitle(_ node: AXUIElement, children: [AXUIElement]) -> String? {
        guard children.count == 7,
              read(children[3], kAXRoleAttribute) as? String == "AXImage",
              read(children[4], kAXRoleAttribute) as? String == "AXStaticText",
              read(children[5], kAXRoleAttribute) as? String == "AXImage",
              read(children[6], kAXRoleAttribute) as? String == "AXStaticText",
              let label = read(children[1], kAXChildrenAttribute) as? [AXUIElement], label.count == 1,
              let title = read(label[0], kAXValueAttribute) as? String,
              read(node, kAXEnabledAttribute) as? Bool == true else { return nil }
        var actions: CFArray?
        guard AXUIElementCopyActionNames(node, &actions) == .success,
              (actions as? [String])?.contains(kAXPressAction) == true else { return nil }
        return title
    }

    private static func validate(_ pid: pid_t, page: inout Page, navigation: Bool) -> String? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.15)
        AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        guard let windowRef = read(app, kAXFocusedWindowAttribute) else { return "请打开播放窗口" }
        let window = windowRef as! AXUIElement
        guard let title = read(window, kAXTitleAttribute) as? String, !title.isEmpty,
              !title.hasPrefix("哔哩哔哩 ("), read(window, kAXMinimizedAttribute) as? Bool == false
        else { return "请打开非最小化的播放窗口" }
        page.title = title
        page.window = window
        let editable = ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"]
        let deadline = ProcessInfo.processInfo.systemUptime + 0.8
        var stack = [window]
        var player = false
        var documentTitle: String?
        var count = 0
        if let reason = focusProblem(app) { return reason }
        while let node = stack.popLast() {
            count += 1
            guard count <= 2400, ProcessInfo.processInfo.systemUptime < deadline,
                  let role = read(node, kAXRoleAttribute) as? String else { return "无法确认播放器焦点" }
            if editable.contains(role) {
                guard read(node, kAXFocusedAttribute) as? Bool == false else { return "请退出输入框" }
            }
            if role == "AXWebArea" && documentTitle == nil {
                documentTitle = read(node, kAXTitleAttribute) as? String
            }
            if role == "AXButton" {
                let description = read(node, kAXDescriptionAttribute) as? String
                if description == "播放/暂停" { player = true }
                if description == "下一个" && read(node, kAXEnabledAttribute) as? Bool == true { page.next = true }
                if read(node, kAXTitleAttribute) as? String == "订阅合集" { page.collection = true }
            }
            if navigation && role == "AXGroup",
               (read(node, kAXDescriptionAttribute) as? String)?.hasPrefix("历史，前一个") == true {
                page.back = true
            }
            if navigation && role == "AXStaticText", let text = read(node, kAXValueAttribute) as? String,
               text.range(of: #"^\([0-9]+/[0-9]+\)$"#, options: .regularExpression) != nil {
                page.position = text
            }
            var descendants: CFTypeRef?
            let status = AXUIElementCopyAttributeValue(node, kAXChildrenAttribute as CFString, &descendants)
            guard status == .success || status == .attributeUnsupported || status == .noValue
            else { return "播放窗口读取中断" }
            if let children = descendants as? [AXUIElement] {
                if navigation && role == "AXGroup", let title = cardTitle(node, children: children) {
                    page.cards.append((title, node))
                }
                stack.append(contentsOf: children.reversed())
            }
        }
        guard player else { return "未找到播放控件" }
        if navigation && documentTitle != title { return "页面更新中，请稍后再试" }
        guard let current = read(app, kAXFocusedWindowAttribute), CFEqual(current, windowRef),
              read(window, kAXTitleAttribute) as? String == title
        else { return "窗口已切换" }
        return focusProblem(app)
    }

    func send(_ button: Button, to app: NSRunningApplication, result: @escaping (String) -> Void) {
        guard !pending, release == nil else { result("上一键处理中"); return }
        let keys: [Button: CGKeyCode] = [.up: 43, .down: 30, .left: 123, .right: 124, .center: 49]
        guard let key = keys[button] else { return }
        let session = generation
        let pid = app.processIdentifier
        pending = true
        worker.async {
            var page = Page()
            let reason = Self.validate(pid, page: &page, navigation: button == .up || button == .down)
            DispatchQueue.main.async { [page] in
                guard self.generation == session else { return }
                self.pending = false
                if let reason { result(reason); return }
                guard !app.isTerminated, Self.target == app, AXIsProcessTrusted(), CGPreflightPostEventAccess()
                else { result("目标或权限已变化"); return }
                if self.seen.count >= 100 { self.seen.removeAll() }
                self.seen.insert(page.title)
                if button == .up && !page.back { result("未找到历史返回"); return }
                if button == .down {
                    switch VideoNavigation.route(hasNext: page.next, position: page.position, hasCollection: page.collection) {
                    case .unavailable: result("合集状态不明确"); return
                    case .next: break
                    case .recommendation:
                        guard let card = page.cards.first(where: { VideoNavigation.eligible($0.0, seen: self.seen) })
                        else { result("未找到可用推荐"); return }
                        guard let window = page.window, Self.read(window, kAXTitleAttribute) as? String == page.title,
                              let children = Self.read(card.1, kAXChildrenAttribute) as? [AXUIElement],
                              Self.cardTitle(card.1, children: children) == card.0,
                              AXUIElementPerformAction(card.1, kAXPressAction as CFString) == .success
                        else { result("推荐已变化或不可用"); return }
                        self.seen.insert(card.0)
                        result("已请求打开推荐")
                        return
                    }
                }
                guard let down = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: true),
                      let up = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: false)
                else { result("目标或权限已变化"); return }
                down.flags = button == .up ? .maskShift : []
                up.flags = down.flags
                self.release = { if !app.isTerminated { up.postToPid(pid) } }
                down.postToPid(pid)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    guard self.generation == session else { return }
                    self.release?()
                    self.release = nil
                    result(button == .up ? "已请求返回历史" : "已发送")
                }
            }
        }
    }
}
