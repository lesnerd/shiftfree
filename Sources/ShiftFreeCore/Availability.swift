import Foundation

public struct Availability: Equatable, Sendable {
    public var nextShiftStart: Date?
    public var nextDayOff: LocalDay?
    /// Saturday that begins the current or next Saturday–Sunday with no shift and no leave.
    public var nextFreeWeekend: LocalDay?

    /// Looks forward one year from `day` in `timeZone`. A day is busy when a shift overlaps it or leave covers it.
    /// The free-weekend search can include the Saturday before `day` when `day` is Sunday.
    public static func lookup(shifts: [Shift], leave: [LeaveEntry], from day: LocalDay, timeZone: TimeZone, horizonDays: Int = 366) -> Availability {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        guard horizonDays > 0,
              let origin = calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day)),
              let horizonEnd = calendar.date(byAdding: .day, value: horizonDays, to: origin) else {
            return Availability(nextShiftStart: nil, nextDayOff: nil, nextFreeWeekend: nil)
        }
        let lookback = calendar.date(byAdding: .day, value: -1, to: origin) ?? origin
        let previous = LocalDay(lookback, calendar: calendar)
        let lastDay = LocalDay(calendar.date(byAdding: .day, value: horizonDays - 1, to: origin) ?? origin, calendar: calendar)
        var occupied = Set<LocalDay>()
        for shift in shifts where shift.isValid && shift.end > lookback && shift.start < horizonEnd {
            var cursor = max(shift.start, lookback)
            let limit = min(shift.end, horizonEnd)
            var steps = 0
            while cursor < limit && steps < horizonDays + 2 {
                occupied.insert(LocalDay(cursor, calendar: calendar))
                guard let next = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: cursor)), next > cursor else { break }
                cursor = next
                steps += 1
            }
        }
        for entry in leave where entry.isValid && entry.end >= previous && entry.start <= lastDay {
            var cursor = max(entry.start, previous)
            var steps = 0
            while cursor <= min(entry.end, lastDay) && steps < horizonDays + 2 {
                occupied.insert(cursor)
                guard let date = calendar.date(from: DateComponents(year: cursor.year, month: cursor.month, day: cursor.day)),
                      let nextDate = calendar.date(byAdding: .day, value: 1, to: date) else { break }
                let next = LocalDay(nextDate, calendar: calendar)
                if next <= cursor { break }
                cursor = next
                steps += 1
            }
        }
        let days = (0..<horizonDays).compactMap { offset in calendar.date(byAdding: .day, value: offset, to: origin).map { LocalDay($0, calendar: calendar) } }
        let nextShift = shifts.filter { $0.isValid && $0.end > origin && $0.start < horizonEnd }.min { $0.start < $1.start }?.start
        return Availability(nextShiftStart: nextShift, nextDayOff: days.first { !occupied.contains($0) }, nextFreeWeekend: freeWeekend(days: days, previous: previous, occupied: occupied, calendar: calendar, origin: origin))
    }

    private static func freeWeekend(days: [LocalDay], previous: LocalDay, occupied: Set<LocalDay>, calendar: Calendar, origin: Date) -> LocalDay? {
        let horizon = Set(days)
        let weekday = calendar.component(.weekday, from: origin)
        let saturdayOffset = weekday == 1 ? -1 : (7 - weekday) % 7
        guard var saturday = calendar.date(byAdding: .day, value: saturdayOffset, to: origin) else { return nil }
        for _ in 0..<54 {
            let sat = LocalDay(saturday, calendar: calendar)
            guard let sundayDate = calendar.date(byAdding: .day, value: 1, to: saturday) else { return nil }
            let sun = LocalDay(sundayDate, calendar: calendar)
            if (horizon.contains(sat) || sat == previous) && horizon.contains(sun) && !occupied.contains(sat) && !occupied.contains(sun) { return sat }
            if !horizon.contains(sun) { return nil }
            guard let next = calendar.date(byAdding: .day, value: 7, to: saturday) else { return nil }
            saturday = next
        }
        return nil
    }
}
