import Foundation

/// The folder bookmark grants access only after the user chooses a location.
/// Coordinate the entire read/merge/write off the UI thread.
struct DriveFile {
    let folder: URL
    let baseline: URL
    enum Choice { case device, folder }
    struct Conflict: Error {
        let device: Archive
        let remote: Archive
    }

    struct Update {
        let archive: Archive
        let baselineData: Data?
    }

    func exchange(device: Archive, resolving: Conflict?, choice: Choice?) throws -> Update {
        let url = folder.appendingPathComponent("ShiftFree-sync.json")
        let manager = FileManager.default
        let base = manager.fileExists(atPath: baseline.path) ? try Archive.decode(Data(contentsOf: baseline)) : nil
        let local = ArchiveSync.portable(device)
        var coordination: NSError?
        var result: Result<Update, Error>?
        NSFileCoordinator().coordinate(writingItemAt: url, options: [], error: &coordination) { file in
            result = Result {
                let exists = manager.fileExists(atPath: file.path)
                guard exists || base == nil else { throw ArchiveSync.Failure.missing }
                var remote = Archive()
                if exists {
                    let info = try file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .ubiquitousItemHasUnresolvedConflictsKey])
                    guard info.ubiquitousItemHasUnresolvedConflicts != true,
                          NSFileVersion.unresolvedConflictVersionsOfItem(at: file)?.isEmpty != false else { throw ArchiveSync.Failure.versions }
                    guard info.isRegularFile == true, (info.fileSize ?? 0) <= 30_000_000 else { throw DataError.invalid }
                    remote = ArchiveSync.portable(try Archive.decode(Data(contentsOf: file)))
                }
                if exists, local == base, local == remote {
                    return Update(archive: device, baselineData: nil)
                }
                let merged: Archive
                if let choice, let resolving {
                    guard resolving.device == device && resolving.remote == remote else { throw ArchiveSync.Failure.changed }
                    merged = choice == .device ? local : remote
                } else {
                    do { merged = try ArchiveSync.merge(base: base ?? Archive(), local: local, remote: remote) }
                    catch { throw Conflict(device: device, remote: remote) }
                }
                let restored = try ArchiveSync.applying(merged, to: device)
                let data = try merged.encoded()
                guard data.count <= 30_000_000, try restored.encoded().count <= 30_000_000 else { throw DataError.invalid }
                if !exists || merged != remote { try data.write(to: file, options: .atomic) }
                return Update(archive: restored, baselineData: data)
            }
        }
        if let coordination { throw coordination }
        guard let result else { throw ArchiveSync.Failure.access }
        return try result.get()
    }
}
