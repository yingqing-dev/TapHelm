import Cocoa
let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.bilibili.bilibiliPC").first!
let root = AXUIElementCreateApplication(app.processIdentifier)
func attr(_ node: AXUIElement, _ key: String) -> AnyObject? {
    var value: CFTypeRef?
    AXUIElementCopyAttributeValue(node, key as CFString, &value)
    return value
}
let args = CommandLine.arguments
let workspace = NSWorkspace.shared
func front() -> String { workspace.frontmostApplication?.localizedName ?? "-" }
print("front", front())
if args.count > 1 && args[1] == "key" && !app.isActive {
    let code = UInt16(args[2])!
    _ = workspace.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { _ in print("activated",front()) }
    for down in [true,false] {
        let event = CGEvent(keyboardEventSource:nil,virtualKey:code,keyDown:down)!
        event.flags = args.count > 3 ? .maskShift : []
        event.postToPid(app.processIdentifier)
        usleep(50000)
    }
    RunLoop.current.run(until: Date().addingTimeInterval(2))
    print("after",front())
}
var count = 0
func dumpNode(_ node: AXUIElement, _ depth: Int) {
    if depth > 40 || count > 1800 { return }
    count += 1
    let text = ["AXTitle","AXDescription","AXValue"].compactMap { attr(node,$0) as? String }.joined(separator:" ")
    if !text.isEmpty || depth < 3 { print(count,attr(node,"AXRole") ?? "",text.prefix(85)) }
    if args.count > 2 && args[1] == "press" && text.trimmingCharacters(in:.whitespaces) == args[2] {
        print(AXUIElementPerformAction(node,"AXPress" as CFString).rawValue)
        exit(0)
    }
    for child in attr(node,"AXChildren") as? [AXUIElement] ?? [] { dumpNode(child,depth+1) }
}
AXUIElementSetAttributeValue(root,"AXManualAccessibility" as CFString,kCFBooleanTrue)
for window in attr(root,"AXWindows") as? [AXUIElement] ?? [] { dumpNode(window,0) }
