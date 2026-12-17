import TapHelmCore

@main struct HuaweiTests {
    static func main() {
        let tests = HuaweiTests()
        tests.testCapturedReports()
        tests.testBrokenSequences()
        tests.testRepeatBurstAndEpisodeBoundary()
        tests.testNavigation()
        print("Passed: five gestures, duplicate releases, invalid frames, timeouts and repeat limits")
    }

    func testNavigation() {
        precondition(VideoNavigation.route(hasNext: true, position: "(8/9)", hasCollection: true) == .next)
        precondition(VideoNavigation.route(hasNext: false, position: "(9/9)", hasCollection: true) == .recommendation)
        precondition(VideoNavigation.route(hasNext: false, position: nil, hasCollection: false) == .recommendation)
        precondition(VideoNavigation.route(hasNext: false, position: "(8/9)", hasCollection: true) == .unavailable)
        precondition(VideoNavigation.route(hasNext: false, position: nil, hasCollection: true) == .unavailable)
        precondition(VideoNavigation.route(hasNext: true, position: "(10/9)", hasCollection: true) == .unavailable)
        precondition(!VideoNavigation.eligible("已看过", seen: ["已看过"]))
        precondition(!VideoNavigation.eligible("广告 · 示例", seen: []))
        precondition(VideoNavigation.eligible("新视频", seen: []))
        print("Passed: collection boundaries, standalone recommendations and exclusions")
    }

    func testCapturedReports() {
        let cases: [(Button, [[UInt8]])] = [
            (.center, [[1,1,0,255,7,255,7],[1,0,0,255,7,255,7]]),
            (.up, [[1,6,1,255,7,112,2],[1,7,1,27,8,188,11],[1,0,1,35,8,100,14]]),
            (.down, [[1,6,1,255,7,52,12],[1,7,1,227,7,232,2],[1,0,1,219,7,64,0]]),
            (.left, [[1,6,1,88,2,156,4],[1,7,1,72,13,128,4],[1,0,1,104,16,120,4]]),
            (.right, [[1,6,1,32,13,156,4],[1,7,1,48,2,128,4],[1,0,1,16,255,120,4]])
        ]
        var decoder = Huawei()
        for (button, frames) in cases {
            precondition(frames.enumerated().compactMap { decoder.read($0.element, at: Double($0.offset)*0.02) } == [button])
            precondition(decoder.read(frames.last!, at: 0.1) == nil)
        }
    }

    func testBrokenSequences() {
        var decoder = Huawei()
        let start: [UInt8] = [1,1,0,255,7,255,7]
        let end: [UInt8] = [1,0,0,255,7,255,7]
        for bad in [[], [2,2], [3,0], [1,0,1,0,0,0,0]] as [[UInt8]] {
            precondition(decoder.read(start, at: 0) == nil)
            precondition(decoder.read(bad, at: 0.1) == nil)
            precondition(decoder.read(end, at: 0.2) == nil)
        }
        precondition(decoder.read(start, at: 0) == nil)
        precondition(decoder.read(end, at: 1) == nil)
    }

    func testRepeatBurstAndEpisodeBoundary() {
        var gate = RepeatGate()
        precondition(gate.allow(.up, at: 0))
        precondition(!gate.allow(.up, at: 0.1))
        precondition(gate.allow(.down, at: 0.2))
        precondition(gate.allow(.up, at: 0.3))
        precondition(!gate.allow(.up, at: 1.7))
        precondition(gate.allow(.up, at: 1.8))
        precondition(gate.allow(.right, at: 2))
        for index in 1...25 { precondition(!gate.allow(.right, at: 2 + Double(index)*0.5)) }
        precondition(gate.allow(.right, at: 16))
    }
}
