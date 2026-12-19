import IOKit.pwr_mgt
import XCTest
@testable import Caffeine

/// Records assertions instead of creating real ones.
final class FakePowerAssertion: PowerAssertion {
    var shouldSucceed = true
    private(set) var held: [IOPMAssertionID: String] = [:]
    private var nextID: IOPMAssertionID = 1

    func create(type: String, name: String) -> IOPMAssertionID? {
        guard shouldSucceed else { return nil }
        let id = nextID
        nextID += 1
        held[id] = type
        return id
    }

    func release(_ id: IOPMAssertionID) {
        held[id] = nil
    }
}

/// A clock the test moves by hand.
final class FakeClock {
    var now = Date(timeIntervalSince1970: 1_000_000)
    func advance(_ seconds: TimeInterval) { now += seconds }
}

final class CaffeineSessionTests: XCTestCase {
    private var power: FakePowerAssertion!
    private var clock: FakeClock!
    private var defaults: UserDefaults!
    private var session: CaffeineSession!

    override func setUp() {
        power = FakePowerAssertion()
        clock = FakeClock()
        defaults = UserDefaults(suiteName: "CaffeineTests.\(UUID().uuidString)")!
        let clock = self.clock!
        session = CaffeineSession(
            caffeine: CaffeineManager(power: power),
            timer: TimerManager(defaults: defaults, now: { clock.now })
        )
    }

    override func tearDown() {
        session.stop()
    }

    func testStartHoldsOneAssertionAndStartsTimer() {
        XCTAssertTrue(session.start(.fifteenMinutes))
        XCTAssertTrue(session.isActive)
        XCTAssertEqual(power.held.count, 1)
        XCTAssertEqual(session.timer.remainingSeconds, 15 * 60)
    }

    func testRestartingDoesNotLeakAssertions() {
        session.start(.fifteenMinutes)
        session.start(.oneHour)
        XCTAssertEqual(power.held.count, 1)
        XCTAssertEqual(session.timer.remainingSeconds, 60 * 60)
    }

    func testStopReleasesAssertionAndClearsTimer() {
        session.start(.oneHour)
        session.stop()
        XCTAssertFalse(session.isActive)
        XCTAssertTrue(power.held.isEmpty)
        XCTAssertNil(session.timer.remainingSeconds)
    }

    func testRefusedAssertionLeavesSessionOffWithNoTimer() {
        power.shouldSucceed = false
        XCTAssertFalse(session.start(.oneHour))
        XCTAssertFalse(session.isActive)
        XCTAssertNil(session.timer.remainingSeconds)
    }

    func testToggle() {
        session.toggle()
        XCTAssertTrue(session.isActive)
        session.toggle()
        XCTAssertFalse(session.isActive)
        XCTAssertTrue(power.held.isEmpty)
    }

    func testStartWithoutDurationUsesLastPicked() {
        session.start(.twoHours)
        session.stop()
        session.start()
        XCTAssertEqual(session.timer.selectedDuration, .twoHours)
    }

    func testLastPickedDurationSurvivesRelaunch() {
        session.start(.thirtyMinutes)
        let relaunched = TimerManager(defaults: defaults)
        XCTAssertEqual(relaunched.selectedDuration, .thirtyMinutes)
    }

    func testIndefiniteHasNoCountdown() {
        session.start(.indefinite)
        XCTAssertTrue(session.isActive)
        XCTAssertNil(session.timer.remainingSeconds)
    }

    func testExpiryStopsSessionAndCallsBack() {
        var expired = false
        session.onExpiry = { expired = true }
        session.start(.fifteenMinutes)

        clock.advance(10 * 60)
        session.timer.tick()
        XCTAssertTrue(session.isActive)
        XCTAssertEqual(session.timer.remainingSeconds, 5 * 60)

        clock.advance(5 * 60)
        session.timer.tick()
        XCTAssertTrue(expired)
        XCTAssertFalse(session.isActive)
        XCTAssertTrue(power.held.isEmpty)
    }

    func testCountdownUsesWallClockNotTickCount() {
        // Simulates the Mac sleeping for an hour mid-session: one tick on wake must expire it.
        var expired = false
        session.onExpiry = { expired = true }
        session.start(.thirtyMinutes)
        clock.advance(60 * 60)
        session.timer.tick()
        XCTAssertTrue(expired)
    }

    func testFormattedRemaining() {
        let timer = session.timer
        timer.remainingSeconds = 59
        XCTAssertEqual(timer.formattedRemaining, "0:59")
        timer.remainingSeconds = 3600 + 61
        XCTAssertEqual(timer.formattedRemaining, "1:01:01")
    }

    func testMenuBarRemaining() {
        let timer = session.timer
        timer.remainingSeconds = 3600
        XCTAssertEqual(timer.menuBarRemaining, "60:00")
        timer.remainingSeconds = 3601
        XCTAssertEqual(timer.menuBarRemaining, "1h 01m")
        timer.remainingSeconds = 2 * 3600 - 30
        XCTAssertEqual(timer.menuBarRemaining, "2h 00m")
        timer.remainingSeconds = 5 * 3600
        XCTAssertEqual(timer.menuBarRemaining, "5h 00m")
        timer.remainingSeconds = 65
        XCTAssertEqual(timer.menuBarRemaining, "1:05")
        timer.remainingSeconds = nil
        XCTAssertNil(timer.menuBarRemaining)
    }

    func testSpokenRemainingRoundsUpToMinutes() {
        let timer = session.timer
        timer.remainingSeconds = 3600 + 4 * 60 + 1
        XCTAssertEqual(timer.spokenRemaining, "1 hour, 5 minutes")
        timer.remainingSeconds = 30
        XCTAssertEqual(timer.spokenRemaining, "30 seconds")
    }

    func testOnStartReportsDuration() {
        var started: [SessionDuration] = []
        session.onStart = { started.append($0) }
        session.start(.oneHour)
        session.stop()
        session.start()
        XCTAssertEqual(started, [.oneHour, .oneHour])
    }

    func testOnStartNotCalledWhenAssertionRefused() {
        var called = false
        session.onStart = { _ in called = true }
        power.shouldSucceed = false
        session.start(.oneHour)
        XCTAssertFalse(called)
    }
}
