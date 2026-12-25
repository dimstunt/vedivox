import XCTest

final class MicStallDiagnosticsTests: XCTestCase {
    func testLapsAddUpToTheRebuild() {
        let start = ContinuousClock.now
        var laps = LapTimes(at: start)
        laps.lap("stop", at: start + .milliseconds(20))
        laps.lap("open", at: start + .milliseconds(3270))
        laps.lap("start", at: start + .milliseconds(3310))
        XCTAssertEqual(laps.line, "3310 ms: stop 20, open 3250, start 40")
    }

    func testMicUsersAreSaidOnceAndASlowAnswerAlways() {
        let quick = Duration.milliseconds(5)
        XCTAssertEqual(MicUsers.line(users: [], known: nil, answeredIn: quick), "Mic also used by: none")
        XCTAssertNil(MicUsers.line(users: ["com.example.call"], known: ["com.example.call"], answeredIn: quick))
        XCTAssertEqual(
            MicUsers.line(users: ["com.example.call"], known: [], answeredIn: quick), "Mic also used by: com.example.call"
        )
        XCTAssertEqual(
            MicUsers.line(users: [], known: [], answeredIn: .milliseconds(3200)),
            "Mic also used by: none; Core Audio answered in 3200 ms"
        )
    }
}
