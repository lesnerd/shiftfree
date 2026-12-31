import Foundation

enum ArchiveSync {
    enum Failure: LocalizedError {
        case conflict, missing, changed, versions, access
        var errorDescription: String? {
            switch self {
            case .conflict: return String(localized: "Conflicting edits. Export a backup before choosing a copy.")
            case .missing: return String(localized: "The sync file is missing. Check iCloud Drive or reconnect the folder to start again.")
            case .changed: return String(localized: "Data changed during sync. Will retry automatically.")
            case .versions: return String(localized: "iCloud has conflicting file versions. Resolve them in Files before syncing.")
            case .access: return String(localized: "Cannot access the folder. Choose it again in Files.")
            }
        }
    }

    static func portable(_ archive: Archive) -> Archive {
        var result = archive
        result.clock = nil
        for i in result.jobs.indices {
            for j in result.jobs[i].workplaces.indices {
                result.jobs[i].workplaces[j].remindOnArrival = false
                result.jobs[i].workplaces[j].remindOnDeparture = false
            }
        }
        return result
    }

    static func applying(_ portableArchive: Archive, to device: Archive) throws -> Archive {
        var result = portable(portableArchive)
        result.clock = device.clock
        let sites = Dictionary(uniqueKeysWithValues: device.jobs.flatMap(\.workplaces).map { ($0.id, $0) })
        for i in result.jobs.indices {
            for j in result.jobs[i].workplaces.indices {
                let site = result.jobs[i].workplaces[j]
                guard let old = sites[site.id], old.latitude == site.latitude, old.longitude == site.longitude else { continue }
                result.jobs[i].workplaces[j].remindOnArrival = old.remindOnArrival
                result.jobs[i].workplaces[j].remindOnDeparture = old.remindOnDeparture
            }
        }
        return try result.validated()
    }

    /// A change or deletion wins over an unchanged copy. Two different edits
    /// to the same record require a decision, regardless of device clock skew.
    static func merge(base: Archive, local: Archive, remote: Archive) throws -> Archive {
        func combine<T: Identifiable & Equatable>(_ before: [T], _ here: [T], _ there: [T]) throws -> [T] {
            let original = Dictionary(uniqueKeysWithValues: before.map { ($0.id, $0) })
            let left = Dictionary(uniqueKeysWithValues: here.map { ($0.id, $0) })
            let right = Dictionary(uniqueKeysWithValues: there.map { ($0.id, $0) })
            var result: [T] = []
            for id in there.map(\.id) + here.map(\.id).filter({ right[$0] == nil }) {
                let a = left[id], b = right[id], old = original[id]
                if a != b && a != old && b != old { throw Failure.conflict }
                if let value = a == old ? b : a { result.append(value) }
            }
            return result
        }
        var result = Archive()
        result.jobs = try combine(base.jobs, local.jobs, remote.jobs)
        result.shifts = try combine(base.shifts, local.shifts, remote.shifts)
        result.leave = try combine(base.leave, local.leave, remote.leave)
        result.templates = try combine(base.templates, local.templates, remote.templates)
        result.payslips = try combine(base.payslips, local.payslips, remote.payslips)
        do { return try result.validated() } catch { throw Failure.conflict }
    }
}
