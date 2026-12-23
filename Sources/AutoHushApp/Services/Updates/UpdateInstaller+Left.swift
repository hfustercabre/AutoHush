import AutoHushKit
import Foundation

// UpdateInstaller: the folder an update is prepared in, noted until it's
// gone, so that the next launch cleans up after a quit in between (the disk
// image it left open is hidden from Finder, and stayed until a restart).
extension UpdateInstaller {
    /// The preferences' notes: each folder, and the AutoHush using it (its
    /// pid). One left with an image that couldn't be closed stays noted as
    /// another update is prepared.
    static let leftKey = "updateStagingFolders"

    /// Where the disk image opens in a staging folder.
    static func mountPoint(in folder: URL) -> URL {
        folder.appending(path: "Volume", directoryHint: .isDirectory)
    }

    /// Before anything is put in `folder`.
    func noteStaging(_ folder: URL) {
        staging.set(Int(getpid()), for: folder.path)
    }

    /// Deletes a staging folder, and its note with it. One with a disk image
    /// still open in it is left, noted, for the next launch: deleting it
    /// would fail, and the volume stay hidden there.
    func removeStaging(_ folder: URL) {
        guard !Self.isMounted(at: Self.resolvedPath(Self.mountPoint(in: folder))) else { return }
        try? FileManager.default.removeItem(at: folder)
        guard !FileManager.default.fileExists(atPath: folder.path) else { return }
        staging.set(nil, for: folder.path)
    }

    // Off the caller's actor, as `prepare`: closing an image can take seconds.
    @concurrent
    func putBackWhatWasLeft() async {
        for (path, pid) in staging.values() where pid as? Int != Int(getpid()) { // this one's: in use
            AutoHushLogger(category: "Updates").notice("AutoHush quit while it prepared an update: cleaning up after it")
            let folder = URL(filePath: path, directoryHint: .isDirectory)
            await detachIfMounted(Self.mountPoint(in: folder))
            removeStaging(folder)
        }
    }

    /// Closes the disk image open at `mountPoint`, if there's one.
    func detachIfMounted(_ mountPoint: URL) async {
        if Self.isMounted(at: Self.resolvedPath(mountPoint)) { await detach(mountPoint, openedWith: 0) }
    }
}
