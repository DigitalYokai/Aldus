import XCTest
import Observation
@testable import Reader

final class ReaderTests: XCTestCase {
    func testTokenizationAndParagraphs() {
        XCTAssertEqual(Tokenizer.tokenize("  Hello, world!\n\nNext line\ncontinues. "), [ReadingToken(text: "Hello,"), ReadingToken(text: "world!", paragraphEnd: true), ReadingToken(text: "Next"), ReadingToken(text: "line"), ReadingToken(text: "continues.")])
        XCTAssertTrue(Tokenizer.tokenize(" \n ").isEmpty)
    }
    func testORPUnicodeAndPunctuation() {
        for (word, expected) in [("a", "a"), ("(café!)", "a"), ("123456", "3"), ("abcdefghij", "d"), ("abcdefghijklmn", "e"), ("éclair", "l"), ("!!!", "!")] {
            XCTAssertEqual(ORP.index(in: word).map { String(word[$0]) }, expected)
        }
        XCTAssertNil(ORP.index(in: ""))
    }
    func testTimingPrecedence() {
        let config = TimingConfiguration()
        XCTAssertEqual(config.multiplier(for: .init(text: "a")), 0.8)
        XCTAssertEqual(config.multiplier(for: .init(text: "normal")), 1)
        XCTAssertEqual(config.multiplier(for: .init(text: "extraordinary")), 1.5)
        XCTAssertEqual(config.multiplier(for: .init(text: "extraordinary,")), 1.7)
        XCTAssertEqual(config.multiplier(for: .init(text: "word!\"")), 2.5)
        XCTAssertEqual(config.multiplier(for: .init(text: "word!", paragraphEnd: true)), 3.5)
        XCTAssertEqual(config.interval(for: .init(text: "normal"), wpm: 300), .milliseconds(200))
    }
    func testTouchZonesContinuousTransitionsAndHysteresis() {
        var zones = TouchZones(hysteresis: 10)
        XCTAssertEqual(zones.move(x: 150, width: 300), 1)
        XCTAssertNil(zones.move(x: 95, width: 300))
        XCTAssertEqual(zones.move(x: 89, width: 300), 0)
        XCTAssertNil(zones.move(x: 105, width: 300))
        XCTAssertEqual(zones.move(x: 111, width: 300), 1)
        XCTAssertEqual(zones.move(x: 250, width: 300), 2)
        XCTAssertEqual(zones.move(x: 10, width: 300), 0)
        zones.reset(); XCTAssertNil(zones.current)
        XCTAssertEqual(zones.move(x: 150, width: 300), 1)
    }
    func testHeldKeysOrderingRepeatReleaseAndReset() {
        var keys = HeldKeys()
        keys.press(49); keys.press(123); XCTAssertEqual(keys.active, 123)
        keys.press(49, repeat: true); XCTAssertEqual(keys.active, 123)
        keys.press(124); XCTAssertEqual(keys.active, 124)
        keys.release(124); XCTAssertEqual(keys.active, 123)
        keys.release(123); XCTAssertEqual(keys.active, 49)
        keys.reset(); XCTAssertNil(keys.active)
        keys.release(49); XCTAssertNil(keys.active)
    }
    @MainActor func testEngineBoundariesPauseAndRestart() async {
        let clock = TestClock(); let engine = ReadingEngine(clock: clock)
        engine.forward(); XCTAssertEqual(engine.state, .paused)
        engine.load("one two three")
        engine.forward(); await clock.waitForRegistrations(1)
        clock.advance(.seconds(1)); await clock.waitForRegistrations(2)
        XCTAssertEqual(engine.index, 1)
        engine.pause(); clock.advance(.seconds(10)); XCTAssertEqual(engine.index, 1)
        engine.rewind(); await clock.waitForRegistrations(3)
        clock.advance(.seconds(1)); await clock.waitForRegistrations(4); XCTAssertEqual(engine.index, 0)
        clock.advance(.seconds(1)); await waitForState(engine, .paused)
        engine.forward(); await clock.waitForRegistrations(5)
        clock.advance(.seconds(1)); await clock.waitForRegistrations(6)
        clock.advance(.seconds(1)); await clock.waitForRegistrations(7)
        clock.advance(.seconds(1)); await waitForState(engine, .completed)
        XCTAssertEqual(engine.index, 2)
        engine.pause(); XCTAssertEqual(engine.state, .completed)
        engine.forward(); XCTAssertEqual(engine.index, 0); XCTAssertEqual(engine.state, .reading); engine.pause()
    }
    @MainActor func testRewindUsesFixedRateAcrossTokenTypes() async {
        let clock = TestClock()
        var config = TimingConfiguration()
        config.rewindWPM = 400
        let engine = ReadingEngine(clock: clock, configuration: config)
        engine.load("start a extraordinary, word!\n\nend")
        engine.forward(); await clock.waitForRegistrations(1)
        for registration in 2...5 {
            clock.advance(.seconds(10))
            await clock.waitForRegistrations(registration)
        }
        XCTAssertEqual(engine.index, 4)
        engine.rewind(); await clock.waitForRegistrations(6)
        for registration in 6...10 {
            XCTAssertEqual(clock.lastDeadline, clock.now() + .milliseconds(150), "Rewind interval at index \(engine.index)")
            clock.advance(.milliseconds(150))
            if registration < 10 {
                await clock.waitForRegistrations(registration + 1)
                XCTAssertEqual(engine.index, 9 - registration)
            } else {
                await waitForState(engine, .paused)
                XCTAssertEqual(engine.index, 0)
            }
        }
    }
    @MainActor func testSpeedChangeCancelsOldWake() async {
        let clock = TestClock(); let engine = ReadingEngine(clock: clock)
        engine.load("normal another third"); engine.forward(); await clock.waitForRegistrations(1)
        engine.setWPM(600); await clock.waitForRegistrations(2)
        clock.advance(.milliseconds(100)); await clock.waitForRegistrations(3); XCTAssertEqual(engine.index, 1)
        clock.advance(.milliseconds(100)); await clock.waitForRegistrations(4); XCTAssertEqual(engine.index, 2)
        engine.pause(); XCTAssertEqual(engine.state, .paused)
        engine.setWPM(50); XCTAssertEqual(engine.wpm, 100)
        engine.setWPM(2000); XCTAssertEqual(engine.wpm, 1000)
    }
    @MainActor private func waitForState(_ engine: ReadingEngine, _ expected: ReadingEngine.State) async {
        while engine.state != expected {
            await withCheckedContinuation { continuation in
                withObservationTracking { _ = engine.state } onChange: { continuation.resume() }
            }
        }
    }

}

final class TestClock: ReadingClock, @unchecked Sendable {
    private let lock = NSLock()
    private var instant: Duration = .zero
    private var waiters: [(Duration, CheckedContinuation<Void, Error>)] = []
    private var registrations = 0
    private var recordedDeadline: Duration = .zero
    var lastDeadline: Duration { lock.withLock { recordedDeadline } }
    private var registrationWaiters: [(Int, CheckedContinuation<Void, Never>)] = []
    func now() -> Duration { lock.withLock { instant } }
    func sleep(until deadline: Duration) async throws {
        try await withCheckedThrowingContinuation { continuation in
            let ready: [CheckedContinuation<Void, Never>] = lock.withLock {
                registrations += 1
                recordedDeadline = deadline
                if deadline <= instant { continuation.resume() } else { waiters.append((deadline, continuation)) }
                let ready = registrationWaiters.filter { $0.0 <= registrations }.map(\.1)
                registrationWaiters.removeAll { $0.0 <= registrations }
                return ready
            }
            ready.forEach { $0.resume() }
        }
    }
    func waitForRegistrations(_ count: Int) async {
        await withCheckedContinuation { continuation in
            lock.withLock {
                if registrations >= count { continuation.resume() }
                else { registrationWaiters.append((count, continuation)) }
            }
        }
    }
    func advance(_ duration: Duration) {
        let ready: [CheckedContinuation<Void, Error>] = lock.withLock {
            instant += duration
            let ready = waiters.filter { $0.0 <= instant }.map(\.1)
            waiters.removeAll { $0.0 <= instant }
            return ready
        }
        ready.forEach { $0.resume() }
    }
}
