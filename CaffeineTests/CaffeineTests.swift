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
            timer: TimerManager(defaults: defaults, now: { clock.now }),
            defaults: defaults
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
        var started: [SessionDuration?] = []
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

    // MARK: Pause while locked

    func testPauseReleasesAssertionAndResumeKeepsRemainingTime() {
        session.start(.oneHour)
        clock.advance(20 * 60)
        session.pause()
        XCTAssertFalse(session.isActive)
        XCTAssertTrue(session.isPaused)
        XCTAssertTrue(power.held.isEmpty)

        clock.advance(3 * 60 * 60) // locked for a long time: paused time doesn't count
        session.resume()
        XCTAssertTrue(session.isActive)
        XCTAssertFalse(session.isPaused)
        XCTAssertEqual(session.timer.remainingSeconds, 40 * 60)
        XCTAssertEqual(power.held.count, 1)
    }

    func testPauseAndResumeIndefinite() {
        session.start(.indefinite)
        session.pause()
        session.resume()
        XCTAssertTrue(session.isActive)
        XCTAssertNil(session.timer.remainingSeconds)
    }

    func testResumeDoesNothingIfNotPaused() {
        session.resume()
        XCTAssertFalse(session.isActive)
    }

    func testPauseDoesNothingIfOff() {
        session.pause()
        XCTAssertFalse(session.isPaused)
        session.resume()
        XCTAssertFalse(session.isActive)
    }

    func testStopWhilePausedCancelsResume() {
        session.start(.oneHour)
        session.pause()
        session.stop()
        session.resume()
        XCTAssertFalse(session.isActive)
    }

    func testResumeKeepsRememberedDuration() {
        session.start(.twoHours)
        session.pause()
        session.resume()
        XCTAssertEqual(session.timer.selectedDuration, .twoHours)
    }

    // MARK: Until a time

    func testStartUntilRunsToThatTimeWithoutChangingPreset() {
        session.start(.fifteenMinutes)
        session.start(until: clock.now.addingTimeInterval(90 * 60))
        XCTAssertEqual(session.timer.remainingSeconds, 90 * 60)
        XCTAssertNotNil(session.timer.customEndDate)
        XCTAssertEqual(session.timer.selectedDuration, .fifteenMinutes)
        XCTAssertEqual(power.held.count, 1)

        session.start(.oneHour)
        XCTAssertNil(session.timer.customEndDate)
    }

    func testUntilSurvivesPause() {
        session.start(until: clock.now.addingTimeInterval(60 * 60))
        session.pause()
        session.resume()
        XCTAssertNotNil(session.timer.customEndDate)
    }

    func testNextOccurrenceIsTodayIfAheadElseTomorrow() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 19, hour: 14, minute: 0))!

        let later = TimerManager.nextOccurrence(hour: 17, minute: 30, after: now, calendar: calendar)
        XCTAssertEqual(later.timeIntervalSince(now), 3.5 * 3600)

        let earlier = TimerManager.nextOccurrence(hour: 9, minute: 0, after: now, calendar: calendar)
        XCTAssertEqual(earlier.timeIntervalSince(now), 19 * 3600)
    }

    // MARK: Keep-awake mode

    func testDefaultModeKeepsDisplayOn() {
        session.start(.indefinite)
        XCTAssertEqual(power.held.values.first, kIOPMAssertionTypePreventUserIdleDisplaySleep as String)
    }

    func testSwitchingModeWhileActiveSwapsAssertion() {
        session.start(.indefinite)
        session.allowDisplaySleep = true
        XCTAssertEqual(power.held.count, 1)
        XCTAssertEqual(power.held.values.first, kIOPMAssertionTypePreventUserIdleSystemSleep as String)

        session.allowDisplaySleep = false
        XCTAssertEqual(power.held.count, 1)
        XCTAssertEqual(power.held.values.first, kIOPMAssertionTypePreventUserIdleDisplaySleep as String)
    }

    func testModeIsRememberedAndUsedForNextSession() {
        session.allowDisplaySleep = true
        let relaunched = CaffeineSession(caffeine: CaffeineManager(power: power), defaults: defaults)
        XCTAssertTrue(relaunched.allowDisplaySleep)
        relaunched.start(.indefinite)
        XCTAssertEqual(power.held.values.first, kIOPMAssertionTypePreventUserIdleSystemSleep as String)
        relaunched.stop()
    }

    func testRefusedModeSwitchKeepsOldAssertion() {
        session.start(.indefinite)
        power.shouldSucceed = false
        session.allowDisplaySleep = true
        XCTAssertFalse(session.allowDisplaySleep)
        XCTAssertEqual(power.held.values.first, kIOPMAssertionTypePreventUserIdleDisplaySleep as String)
    }
}

final class BatteryGuardTests: XCTestCase {
    func testFiresOnceWhenDroppingToThreshold() {
        var guardian = BatteryGuard(initial: BatteryState(onBattery: true, percent: 50))
        XCTAssertFalse(guardian.update(BatteryState(onBattery: true, percent: 21)))
        XCTAssertTrue(guardian.update(BatteryState(onBattery: true, percent: 20)))
        XCTAssertFalse(guardian.update(BatteryState(onBattery: true, percent: 19)))
    }

    func testNeverFiresOnMainsPower() {
        var guardian = BatteryGuard(initial: BatteryState(onBattery: false, percent: 50))
        XCTAssertFalse(guardian.update(BatteryState(onBattery: false, percent: 5)))
    }

    func testFiresWhenUnpluggedWhileAlreadyLow() {
        var guardian = BatteryGuard(initial: BatteryState(onBattery: false, percent: 10))
        XCTAssertTrue(guardian.update(BatteryState(onBattery: true, percent: 10)))
    }

    func testDoesNotFireIfAlreadyLowAtLaunch() {
        var guardian = BatteryGuard(initial: BatteryState(onBattery: true, percent: 15))
        XCTAssertFalse(guardian.update(BatteryState(onBattery: true, percent: 14)))
    }

    func testRearmsAfterCharging() {
        var guardian = BatteryGuard(initial: BatteryState(onBattery: true, percent: 15))
        _ = guardian.update(BatteryState(onBattery: false, percent: 30))
        XCTAssertTrue(guardian.update(BatteryState(onBattery: true, percent: 20)))
    }

    func testNoBatteryIsNeverLow() {
        let guardian = BatteryGuard(initial: nil)
        XCTAssertFalse(guardian.isLow)
    }
}

final class DefaultSettingsTests: XCTestCase {
    func testBatteryGuardIsOnByDefault() {
        let defaults = UserDefaults(suiteName: "CaffeineTests.\(UUID().uuidString)")!
        AppDelegate.registerDefaults(in: defaults)
        XCTAssertTrue(defaults.bool(forKey: AppDelegate.batteryGuardKey))
    }

    func testUserChoiceBeatsDefault() {
        let defaults = UserDefaults(suiteName: "CaffeineTests.\(UUID().uuidString)")!
        defaults.set(false, forKey: AppDelegate.batteryGuardKey)
        AppDelegate.registerDefaults(in: defaults)
        XCTAssertFalse(defaults.bool(forKey: AppDelegate.batteryGuardKey))
    }
}

/// Regression tests for "the popover's switch always looks off".
///
/// Cause: clicking a menu bar icon doesn't make Caffeine the active app, and AppKit draws a
/// standard switch in an inactive app without its accent colour, so "on" looked grey. A test
/// host is never the active app either, so capturing the real popover here reproduces it.
// CGWindowListCreateImage is deprecated, but its replacement (ScreenCaptureKit) needs screen
// recording permission and an async setup. Marking the class keeps the warning out of builds.
@available(macOS, deprecated: 14.0, message: "Uses CGWindowListCreateImage to capture the popover")
final class PopoverTests: XCTestCase {
    private var window: NSWindow!
    private var anchor: NSView!

    override func setUp() {
        window = NSWindow(contentRect: NSRect(x: 200, y: 600, width: 300, height: 60),
                          styleMask: [.titled], backing: .buffered, defer: false)
        window.orderFront(nil)
        anchor = NSView(frame: NSRect(x: 140, y: 20, width: 20, height: 20))
        window.contentView!.addSubview(anchor)
    }

    override func tearDown() {
        window.close()
    }

    private func spin(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    private func waitUntil(timeout: TimeInterval = 3, _ condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() && Date() < deadline { spin(0.05) }
    }

    /// Opens the real popover, captures it through the window server, and returns the highest
    /// colour saturation in the header's right-hand side, where the switch sits.
    private func headerSwitchSaturation(sessionActive: Bool) throws -> CGFloat {
        let session = CaffeineSession(
            caffeine: CaffeineManager(power: FakePowerAssertion()),
            timer: TimerManager(defaults: UserDefaults(suiteName: "CaffeineTests.\(UUID().uuidString)")!)
        )
        if sessionActive { session.start(.indefinite) }
        let manager = MenuBarManager(session: session)
        manager.showPopover(relativeTo: anchor)
        waitUntil { manager.popover.isShown }
        spin(0.4) // let the opening animation finish before capturing
        defer {
            manager.popover.performClose(nil)
            waitUntil { !manager.popover.isShown }
        }

        let content = try XCTUnwrap(manager.popover.contentViewController?.view)
        let popoverWindow = try XCTUnwrap(content.window)
        let image = try XCTUnwrap(CGWindowListCreateImage(
            .null, .optionIncludingWindow, CGWindowID(popoverWindow.windowNumber),
            [.boundsIgnoreFraming, .bestResolution]
        ))
        // The header row: right-hand 90pt of the content, top 50pt.
        let contentRect = content.convert(content.bounds, to: nil)
        let header = NSRect(x: contentRect.maxX - 90, y: contentRect.maxY - 50, width: 90, height: 50)
        let scale = CGFloat(image.width) / popoverWindow.frame.width
        let crop = CGRect(x: header.minX * scale, y: (popoverWindow.frame.height - header.maxY) * scale,
                          width: header.width * scale, height: header.height * scale)
        let rep = NSBitmapImageRep(cgImage: try XCTUnwrap(image.cropping(to: crop)))
        var maxSaturation: CGFloat = 0
        for x in stride(from: 0, to: rep.pixelsWide, by: 2) {
            for y in stride(from: 0, to: rep.pixelsHigh, by: 2) {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB),
                      c.alphaComponent > 0.5, c.brightnessComponent > 0.3 else { continue }
                maxSaturation = max(maxSaturation, c.saturationComponent)
            }
        }
        return maxSaturation
    }

    func testSwitchLooksOnWhenSessionIsActiveEvenWhileAppIsInactive() throws {
        XCTAssertFalse(NSApp.isActive, "this test relies on the app being inactive, like a real popover")
        XCTAssertGreaterThan(try headerSwitchSaturation(sessionActive: true), 0.4, "on must be drawn in colour")
    }

    func testSwitchLooksOffWhenSessionIsOff() throws {
        XCTAssertLessThan(try headerSwitchSaturation(sessionActive: false), 0.2, "off must be grey")
    }
}
