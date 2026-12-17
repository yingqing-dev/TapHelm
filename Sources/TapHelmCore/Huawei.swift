public enum Button: String, CaseIterable {
    case up = "▲ 历史返回", down = "▼ 下一条", left = "⏻ 后退", right = "M 前进", center = "● 播放 / 暂停"
}

public struct Huawei {
    private struct Stroke {
        let start: (Int, Int)
        let time: Double
        let id: UInt8
        var last: (Int, Int)
    }
    private var stroke: Stroke?
    public init() {}

    public mutating func read(_ bytes: [UInt8], at time: Double) -> Button? {
        guard bytes.count == 7, bytes[0] == 1 else {
            stroke = nil
            return nil
        }
        let point = (Int(bytes[3]) + Int(bytes[4]) * 256, Int(bytes[5]) + Int(bytes[6]) * 256)
        let flags = bytes[1], id = bytes[2]
        let valid = point.0 < 4096 && point.1 < 4096
        if valid && ((flags == 1 && id == 0) || (flags == 6 && id == 1)) {
            stroke = Stroke(start: point, time: time, id: id, last: point)
            return nil
        }
        defer { if flags != 7 { stroke = nil } }
        guard var current = stroke, id == current.id, (0...0.7).contains(time - current.time) else {
            stroke = nil
            return nil
        }
        if flags == 7 {
            current.last = point
            stroke = valid ? current : nil
            return nil
        }
        guard flags == 0 else { return nil }
        let horizontal = current.last.0 - current.start.0
        let vertical = current.last.1 - current.start.1
        if id == 0 {
            guard abs(current.start.0 - 2048) < 100, abs(current.start.1 - 2048) < 100,
                  abs(horizontal) < 100, abs(vertical) < 100 else { return nil }
            return .center
        }
        if abs(vertical) > 1000 && abs(horizontal) < 400 { return vertical > 0 ? .up : .down }
        if abs(horizontal) > 1000 && abs(vertical) < 400 { return horizontal > 0 ? .left : .right }
        return nil
    }
}

public struct RepeatGate {
    private var navigation: (button: Button, time: Double)?
    private var previous: [Button: Double] = [:]
    public init() {}

    public mutating func allow(_ button: Button, at time: Double) -> Bool {
        if button == .up || button == .down {
            if let navigation, navigation.button == button, time - navigation.time < 1.5 { return false }
            navigation = (button, time)
            return true
        }
        defer { previous[button] = time }
        return time - (previous[button] ?? -.infinity) >= (button == .center ? 0.18 : 0.75)
    }
}
