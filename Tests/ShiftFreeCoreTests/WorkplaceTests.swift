import XCTest
#if SWIFT_PACKAGE
@testable import ShiftFreeCore
#endif

final class WorkplaceTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_050_400)
    private let place = Workplace(latitude: 32.08, longitude: 34.78, name: "Main entrance")

    private func scheduled() -> Archive {
        var job = Job(name: "Clinic", timeZone: "UTC")
        job.workplaces = [place]
        job.workplaces[0].remindOnArrival = true
        var archive = Archive()
        archive.jobs = [job, Job(name: "Office")]
        archive.shifts = [Shift(jobID: job.id, start: start, end: start.addingTimeInterval(8 * 3600))]
        return archive
    }

    func testOptionalLocationAndPrivateSnapshot() throws {
        let archive = scheduled()
        let restored = try Archive.decode(archive.encoded())
        XCTAssertEqual(restored, archive)
        XCTAssertNil(restored.jobs[1].workplaces.first)
        XCTAssertNil(archive.widgetSnapshot(now: start).jobs[0].workplaces.first)
        let request = try JSONDecoder().decode(AgentRequest.self, from: Data(#"{"name":"jobs","arguments":{}}"#.utf8))
        guard case .reply(let data) = try request.prepare(archive) else { return XCTFail() }
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("Main entrance"))
    }

    func testInvalidOrAmbiguousWorkplacesAreRejected() throws {
        var archive = scheduled()
        archive.jobs[1].workplaces = [place]
        XCTAssertThrowsError(try archive.encoded())
        for (lat, lon) in [(90.01, 0.0), (0.0, -180.1), (Double.nan, 0.0)] {
            archive.jobs[1].workplaces = [Workplace(latitude: lat, longitude: lon)]
            XCTAssertThrowsError(try archive.validated())
        }
    }

    func testArrivalWindowAndNextPlan() {
        var archive = scheduled()
        let shift = archive.shifts[0]
        XCTAssertNil(archive.arrivalShift(at: place.id, now: start.addingTimeInterval(-3601)))
        XCTAssertEqual(archive.arrivalShift(at: place.id, now: start.addingTimeInterval(-3600)), shift)
        XCTAssertEqual(archive.arrivalShift(at: place.id, now: shift.end.addingTimeInterval(-1)), shift)
        XCTAssertNil(archive.arrivalShift(at: place.id, now: shift.end))
        XCTAssertTrue(archive.workplacesToMonitor(at: shift.end).isEmpty)
        let next = Shift(jobID: shift.jobID, start: shift.end, end: shift.end.addingTimeInterval(3600))
        archive.shifts.insert(next, at: 0)
        XCTAssertEqual(archive.arrivalShift(at: place.id, now: shift.end.addingTimeInterval(-30)), shift)
        XCTAssertEqual(archive.arrivalShift(at: place.id, now: shift.end), next)
    }

    func testMonitoringLimitOnlyCountsEnabledLocations() throws {
        var archive = Archive()
        for index in 0...Workplace.monitoringLimit {
            var job = Job(name: "Job \(index)")
            job.workplaces = [Workplace(latitude: 1, longitude: Double(index))]
            job.workplaces[0].remindOnArrival = index != 0
            archive.jobs.append(job)
        }
        XCTAssertNoThrow(try archive.validated())
        archive.jobs[0].workplaces[0].remindOnArrival = true
        XCTAssertThrowsError(try archive.validated())
    }

    func testRequiresEnabledCurrentLocationAndMatchingSchedule() throws {
        var archive = scheduled()
        XCTAssertEqual(archive.workplacesToMonitor(at: start), [try XCTUnwrap(archive.jobs[0].workplaces.first)])
        archive.jobs[0].workplaces[0].remindOnArrival = false
        XCTAssertTrue(archive.workplacesToMonitor(at: start).isEmpty)
        XCTAssertNil(archive.arrivalShift(at: place.id, now: start))
        archive.jobs[0].workplaces = [Workplace(latitude: 0, longitude: 1)]
        archive.jobs[0].workplaces[0].remindOnArrival = true
        XCTAssertNil(archive.arrivalShift(at: place.id, now: start))
        archive = scheduled()
        archive.shifts[0].jobID = archive.jobs[1].id
        XCTAssertTrue(archive.workplacesToMonitor(at: start).isEmpty)
        XCTAssertNil(archive.arrivalShift(at: place.id, now: start))
        archive.shifts = []
        XCTAssertNil(archive.arrivalShift(at: place.id, now: start))
    }

    func testSuppressWhileAnyTimerRunsOrAfterClockOut() throws {
        var archive = scheduled()
        for job in archive.jobs {
            try archive.clockIn(jobID: job.id, at: start)
            XCTAssertNil(archive.arrivalShift(at: place.id, now: start))
            archive.clock = nil
        }
        try archive.clockIn(jobID: archive.jobs[0].id, at: start)
        try archive.clockOut(at: start.addingTimeInterval(3600), replacing: archive.shifts.first)
        XCTAssertTrue(archive.workplacesToMonitor(at: start).isEmpty)
        XCTAssertNil(archive.arrivalShift(at: place.id, now: start))
    }

    func testMultipleSitesAndDepartureAfterScheduledEnd() throws {
        var archive = scheduled()
        var branch = Workplace(latitude: 30, longitude: 35, name: "Branch")
        branch.remindOnArrival = true
        branch.remindOnDeparture = true
        branch.arrivalMinutes = 15
        archive.jobs[0].workplaces.append(branch)
        archive.shifts[0].workplaceID = branch.id
        let shift = archive.shifts[0]
        XCTAssertEqual(archive.workplacesToMonitor(at: start), [branch])
        XCTAssertNil(archive.arrivalShift(at: place.id, now: start))
        XCTAssertNil(archive.arrivalShift(at: branch.id, now: start.addingTimeInterval(-901)))
        XCTAssertEqual(archive.arrivalShift(at: branch.id, now: start.addingTimeInterval(-900)), shift)
        XCTAssertNil(archive.departureClock(at: branch.id))
        try archive.clockIn(jobID: shift.jobID, at: start)
        XCTAssertEqual(archive.departureClock(at: branch.id)?.startedAt, start)
        XCTAssertNil(archive.departureClock(at: place.id))
        XCTAssertEqual(archive.workplacesToMonitor(at: shift.end), [branch])
        try archive.startClockBreak(at: start.addingTimeInterval(60))
        XCTAssertNil(archive.departureClock(at: branch.id))
        try archive.endClockBreak(at: start.addingTimeInterval(120))
        XCTAssertNotNil(archive.departureClock(at: branch.id))
        let actual = try archive.clockOut(at: shift.end, replacing: shift)
        XCTAssertEqual(actual.workplaceID, branch.id)
        XCTAssertNil(archive.departureClock(at: branch.id))
        XCTAssertTrue(archive.workplacesToMonitor(at: shift.end).isEmpty)
    }

    func testSiteReferencesSurviveCopiesAndCleanUpOnRemoval() throws {
        var archive = scheduled()
        archive.shifts[0].workplaceID = place.id
        let shift = archive.shifts[0]
        archive.templates = [ShiftTemplate(name: "Night", example: shift)]
        XCTAssertEqual(archive.copies(of: [shift], movedByDays: 7).first?.workplaceID, place.id)
        XCTAssertEqual(archive.templates[0].shift(on: LocalDay(start), timeZone: .gmt)?.workplaceID, place.id)
        var invalid = archive
        invalid.shifts[0].jobID = invalid.jobs[1].id
        XCTAssertThrowsError(try invalid.validated())
        try archive.clockIn(jobID: shift.jobID, at: start)
        var job = archive.jobs[0]
        job.workplaces = []
        archive.updateJob(job)
        XCTAssertNil(archive.shifts[0].workplaceID)
        XCTAssertNil(archive.templates[0].example.workplaceID)
        XCTAssertNil(archive.clock?.workplaceID)
        XCTAssertNoThrow(try archive.validated())
    }

    func testCommuteOverridesGlobalLeadAndUsesBuffer() throws {
        var archive = scheduled()
        archive.jobs[0].workplaces[0].commuteMinutes = 35
        archive.jobs[0].workplaces[0].bufferMinutes = 10
        func alerts() -> [ShiftAlert] {
            ShiftAlert.upcoming(in: archive, now: start.addingTimeInterval(-7200), wake: nil, leave: 15, begin: false, finish: false)
        }
        XCTAssertEqual(alerts().map(\.date), [start.addingTimeInterval(-2700)])
        archive.jobs[0].workplaces[0].commuteMinutes = nil
        XCTAssertEqual(alerts().map(\.date), [start.addingTimeInterval(-900)])
        archive.jobs[0].workplaces[0].snoozeMinutes = -1
        XCTAssertThrowsError(try archive.validated())
        archive.jobs[0].workplaces[0].snoozeMinutes = 10
        archive.jobs[0].workplaces[0].radius = 2
        XCTAssertThrowsError(try archive.validated())
    }

    func testRecoveryRejectsStaleOrFutureTimesAndBreaks() throws {
        var archive = scheduled()
        let plan = archive.shifts[0]
        let now = start.addingTimeInterval(900)
        XCTAssertNil(archive.missedStart(for: plan.jobID, now: start.addingTimeInterval(299)))
        XCTAssertEqual(archive.missedStart(for: plan.jobID, now: now), plan)
        XCTAssertNil(archive.missedStart(for: plan.jobID, now: plan.end))
        XCTAssertThrowsError(try archive.recoverStart(for: plan, at: now.addingTimeInterval(60), now: now, expectedClock: nil))
        try archive.recoverStart(for: plan, at: start.addingTimeInterval(360), now: now, expectedClock: nil)
        XCTAssertEqual(archive.clock?.startedAt, start.addingTimeInterval(360))
        XCTAssertThrowsError(try archive.recoverStart(for: plan, at: start, now: now, expectedClock: nil))
        let late = archive.clock
        try archive.recoverStart(for: plan, at: start, now: now, expectedClock: late)
        XCTAssertEqual(archive.clock?.startedAt, start)
        archive.clock = late
        try archive.startClockBreak(at: now)
        XCTAssertNil(archive.missedStart(for: plan.jobID, now: now))
        XCTAssertThrowsError(try archive.recoverStart(for: plan, at: start, now: now, expectedClock: late))
    }

    func testSnoozeExpiresWithShiftAndChangesWhenClockStarts() throws {
        var archive = scheduled()
        archive.jobs[0].workplaces[0].remindOnDeparture = true
        let event = try XCTUnwrap(archive.workplaceEvent(at: place.id, now: start))
        XCTAssertTrue(event.canSnooze(minutes: 10, now: start))
        XCTAssertFalse(event.canSnooze(minutes: 10, now: archive.shifts[0].end.addingTimeInterval(-600)))
        try archive.clockIn(jobID: archive.jobs[0].id, at: start)
        let exit = try XCTUnwrap(archive.workplaceEvent(at: place.id, now: start))
        XCTAssertNotEqual(event.token, exit.token)
        XCTAssertEqual(exit, .departure(try XCTUnwrap(archive.clock)))
        XCTAssertEqual(try Archive.decode(archive.encoded()).workplaceEvent(at: place.id, now: start)?.token, exit.token)
    }

    func testSingleWorkplaceBackupMigration() throws {
        let old = scheduled().jobs[0]
        var data = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as? [String: Any])
        data.removeValue(forKey: "workplaces")
        data["workplace"] = ["id": place.id.uuidString, "latitude": place.latitude, "longitude": place.longitude,
                             "name": place.name, "remindOnArrival": true]
        let migrated = try JSONDecoder().decode(Job.self, from: JSONSerialization.data(withJSONObject: data))
        XCTAssertEqual(old, migrated)
    }
}
