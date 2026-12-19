import XCTest
#if SWIFT_PACKAGE
@testable import ShiftFreeCore
#endif

final class AdPolicyTests: XCTestCase {
    private let now = Date(timeIntervalSinceReferenceDate: 1_000_000)

    func testCombinedCapSurvivesRelaunchAndRollsOffIndividually() throws {
        for openFirst in [true, false] {
            var policy = AdPolicy(firstUse: now.addingTimeInterval(-86_400))
            if openFirst { policy.recordOpen(now: now) } else { policy.record(now: now) }
            let second = now.addingTimeInterval(1_800)
            XCTAssertFalse(policy.allowsOpen(now: second.addingTimeInterval(-1), consent: true))
            XCTAssertFalse(policy.eligible(now: second.addingTimeInterval(-1), consent: true, completedReport: true))
            if openFirst {
                XCTAssertTrue(policy.eligible(now: second, consent: true, completedReport: true))
                policy.record(now: second)
            } else {
                XCTAssertTrue(policy.allowsOpen(now: second, consent: true))
                policy.recordOpen(now: second)
            }
            policy = try JSONDecoder().decode(AdPolicy.self, from: JSONEncoder().encode(policy))
            for offset in [14_400.0, 16_200, 86_399] {
                let later = now.addingTimeInterval(offset)
                XCTAssertFalse(policy.allowsOpen(now: later, consent: true))
                XCTAssertFalse(policy.eligible(now: later, consent: true, completedReport: true))
            }
            let next = now.addingTimeInterval(86_400)
            XCTAssertTrue(policy.allowsOpen(now: next, consent: true))
            XCTAssertTrue(policy.eligible(now: next, consent: true, completedReport: true))
        }
    }

    func testLegacyHistoryAndClockRollback() throws {
        let data = Data(#"{"firstUse":0,"impressions":[990000,999999]}"#.utf8)
        let policy = try JSONDecoder().decode(AdPolicy.self, from: data)
        XCTAssertFalse(policy.allowsOpen(now: now.addingTimeInterval(20_000), consent: true))
        XCTAssertFalse(policy.eligible(now: now.addingTimeInterval(-100), consent: true, completedReport: true))
    }

    func testShiftBoundariesAndRunningBreak() throws {
        var archive = Archive()
        let job = Job(name: "Work")
        archive.jobs = [job]
        let end = now.addingTimeInterval(3_600)
        archive.shifts = [Shift(jobID: job.id, start: now, end: end)]
        let before = now.addingTimeInterval(-1)
        XCTAssertEqual(archive.nextShiftBoundary(after: before), now)
        XCTAssertFalse(archive.protectsShift(at: before))
        XCTAssertTrue(archive.protectsShift(at: now))
        XCTAssertEqual(archive.nextShiftBoundary(after: now), end)
        XCTAssertFalse(archive.protectsShift(at: end))
        archive.shifts[0].clocked = true
        XCTAssertFalse(archive.protectsShift(at: now))
        try archive.clockIn(jobID: job.id, at: now)
        XCTAssertTrue(archive.protectsShift(at: end))
        try archive.startClockBreak(at: end)
        let restored = try Archive.decode(archive.encoded())
        XCTAssertTrue(restored.protectsShift(at: end.addingTimeInterval(120)))
        XCTAssertNil(restored.nextShiftBoundary(after: now))
    }

    func testConsentFailuresBackOffAndSuccessfulUpdateStopsRetries() {
        var recovery = ConsentRecovery()
        var instant = now
        for delay in [30.0, 120, 600, 600] {
            XCTAssertTrue(recovery.canAttempt(at: instant))
            recovery.failed(at: instant)
            instant.addTimeInterval(delay)
            XCTAssertFalse(recovery.canAttempt(at: instant.addingTimeInterval(-1)))
        }
        XCTAssertTrue(recovery.canAttempt(at: instant))
        recovery.complete()
        XCTAssertFalse(recovery.canAttempt(at: instant.addingTimeInterval(86_400)))
    }

    func testCacheExpiryRollbackAndConsumption() throws {
        for lifetime in [3_500.0, 14_400] {
            var cache = AdCache<Int>(lifetime: lifetime)
            for age in [-1.0, lifetime, lifetime + 1, lifetime - 1] {
                let token = try XCTUnwrap(cache.begin(at: now))
                XCTAssertNil(cache.begin(at: now))
                cache.finish(token, ad: 42, at: now)
                XCTAssertNil(cache.begin(at: now))
                let instant = now.addingTimeInterval(age)
                XCTAssertEqual(cache.take(at: instant), age == lifetime - 1 ? 42 : nil)
                XCTAssertNil(cache.take(at: instant))
            }
        }
    }

    func testExpiredEntryCanBeReplacedAndLateLoadsAreIgnored() throws {
        var cache = AdCache<Int>(lifetime: 3_500)
        let first = try XCTUnwrap(cache.begin(at: now))
        cache.finish(first, ad: 1, at: now)
        let later = now.addingTimeInterval(3_500)
        let old = try XCTUnwrap(cache.begin(at: later))
        cache.invalidate()
        let current = try XCTUnwrap(cache.begin(at: later))
        cache.finish(old, ad: 2, at: later)
        XCTAssertNil(cache.take(at: later))
        cache.finish(current, ad: 3, at: later)
        cache.finish(old, ad: nil, at: later)
        XCTAssertEqual(cache.take(at: later), 3)
        let failure = try XCTUnwrap(cache.begin(at: later))
        cache.finish(failure, ad: nil, at: later)
        XCTAssertNil(cache.begin(at: later.addingTimeInterval(59)))
        XCTAssertNotNil(cache.begin(at: later.addingTimeInterval(60)))
    }
}
