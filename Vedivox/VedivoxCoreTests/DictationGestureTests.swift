import XCTest

final class DictationGestureTests: XCTestCase {

    /// The toggle acts on release only, exactly as the hotkey always did.
    func testToggleActsOnRelease() {
        var gesture = DictationGesture()
        XCTAssertEqual(gesture.press(.toggle, at: 0, dictating: false), .none)
        XCTAssertEqual(gesture.release(at: 0.1), .toggle)
        XCTAssertEqual(gesture.press(.toggle, at: 5, dictating: true), .none)
        XCTAssertEqual(gesture.release(at: 5.1), .toggle)
    }

    /// Hold: press starts, release finishes — however short; a too-short clip
    /// is dropped later by the controller's own minimum.
    func testHoldStartsAndFinishes() {
        var gesture = DictationGesture()
        XCTAssertEqual(gesture.press(.hold, at: 0, dictating: false), .start)
        XCTAssertEqual(gesture.release(at: 3), .finish)
        XCTAssertEqual(gesture.press(.hold, at: 10, dictating: false), .start)
        XCTAssertEqual(gesture.release(at: 10.1), .finish)
    }

    /// Pressing hold during a dictation started elsewhere ends it on the press.
    func testHoldDuringDictationFinishesOnPress() {
        var gesture = DictationGesture()
        XCTAssertEqual(gesture.press(.hold, at: 0, dictating: true), .finish)
        XCTAssertEqual(gesture.release(at: 2), .none)
    }

    /// One key for both: a tap latches, the next press ends it; a hold is a walkie-talkie.
    func testDualTapLatchesHoldTalks() {
        var gesture = DictationGesture()
        XCTAssertEqual(gesture.press(.dual, at: 0, dictating: false), .start)
        XCTAssertEqual(gesture.release(at: 0.29), .none, "a tap keeps recording")
        XCTAssertEqual(gesture.press(.dual, at: 4, dictating: true), .finish)
        XCTAssertEqual(gesture.release(at: 4.05), .none)

        XCTAssertEqual(gesture.press(.dual, at: 10, dictating: false), .start)
        XCTAssertEqual(gesture.release(at: 10 + DictationGesture.tapLimit), .finish, "the limit itself is a hold")
    }

    /// Auto-repeat or a second key mid-hold does not restart anything.
    func testRepeatedPressIsIgnored() {
        var gesture = DictationGesture()
        XCTAssertEqual(gesture.press(.hold, at: 0, dictating: false), .start)
        XCTAssertEqual(gesture.press(.hold, at: 0.5, dictating: true), .none)
        XCTAssertEqual(gesture.release(at: 2), .finish)
        XCTAssertEqual(gesture.release(at: 2.1), .none, "a release without a press")
    }

    /// fn+F1, fn+←: the dictation the fn press started is dropped, the release does nothing.
    func testOtherKeyWhileHeldCancels() {
        var gesture = DictationGesture()
        XCTAssertEqual(gesture.press(.hold, at: 0, dictating: false), .start)
        XCTAssertEqual(gesture.otherKey(), .cancel)
        XCTAssertEqual(gesture.otherKey(), .none, "once")
        XCTAssertEqual(gesture.release(at: 1), .none)

        XCTAssertEqual(gesture.press(.toggle, at: 5, dictating: false), .none)
        XCTAssertEqual(gesture.otherKey(), .none, "nothing started yet")
        XCTAssertEqual(gesture.release(at: 5.2), .none, "fn was a modifier, not a toggle")

        XCTAssertEqual(gesture.otherKey(), .none, "no key held")
    }

    /// «Press 🌐 key to → Do Nothing» is 0; anything else, or unset, opens something.
    func testSystemUseOfFn() {
        XCTAssertFalse(DictationFnKey.systemUsesFn(0))
        XCTAssertTrue(DictationFnKey.systemUsesFn(2))
        XCTAssertTrue(DictationFnKey.systemUsesFn(nil))
    }
}
