import Foundation
import Testing
@testable import AutoHushApp
import AutoHushTestSupport

extension UpdateInstallerTests {
    // MARK: - What a quit left (K2-4)

    /// The folders noted in `scratch`'s preferences.
    private func noted(_ scratch: Scratch) -> [String] {
        (scratch.defaults.dictionary(forKey: UpdateInstaller.leftKey) ?? [:]).keys.sorted()
    }

    /// AutoHush quit since: what's noted is another process's.
    private func quit(_ scratch: Scratch) throws {
        let left = try #require(scratch.defaults.dictionary(forKey: UpdateInstaller.leftKey))
        scratch.defaults.set(left.mapValues { _ in 0 }, forKey: UpdateInstaller.leftKey)
    }

    @Test("the folder an update is prepared in is noted before its disk image opens, and no more once the folder is gone")
    func notesStaging() async throws {
        let scratch = try Scratch()
        let notedFirst = Locked<[Bool]>([])
        let failing = DiskImageTool(path: "/usr/bin/false", attachArguments: { [defaults = scratch.defaults] _, mountPoint in
            let folder = defaults.dictionary(forKey: UpdateInstaller.leftKey)?.keys.first
            notedFirst.append(folder.map { UpdateInstaller.resolvedPath(URL(filePath: $0)) + "/Volume" } == mountPoint)
            return []
        }, detachArguments: { _ in [] })
        await #expect(throws: UpdateInstallError.damaged) {
            try await installer(scratch, diskImageTools: [failing]).prepare(release(), image: nil, allowsConstrainedNetwork: true)
        }
        #expect(notedFirst.value == [true])
        #expect(scratch.mounts.stagingIsGone && noted(scratch).isEmpty)
    }

    @Test("a folder left by a quit is deleted at the next launch; one this AutoHush prepares an update in stays")
    func deletesLeftFolder() async throws {
        let scratch = try Scratch()
        let folder = scratch.folder.appending(path: "Staging")
        try FileManager.default.createDirectory(at: folder.appending(path: "Volume"), withIntermediateDirectories: true)
        installer(scratch).noteStaging(folder)
        await installer(scratch).putBackWhatWasLeft()
        #expect(FileManager.default.fileExists(atPath: folder.path) && noted(scratch) == [folder.path])

        try quit(scratch)
        await installer(scratch).putBackWhatWasLeft()
        #expect(!FileManager.default.fileExists(atPath: folder.path) && noted(scratch).isEmpty)
    }

    @Test("a folder left noted (its disk image couldn't be closed) stays so as another update is prepared: the next launch deletes it")
    func keepsEveryNote() async throws {
        let scratch = try Scratch()
        let left = scratch.folder.appending(path: "Left"), next = scratch.folder.appending(path: "Next")
        for folder in [left, next] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            installer(scratch).noteStaging(folder)
        }
        installer(scratch).removeStaging(next)
        #expect(noted(scratch) == [left.path])

        try quit(scratch)
        await installer(scratch).putBackWhatWasLeft()
        #expect(!FileManager.default.fileExists(atPath: left.path) && noted(scratch).isEmpty)
    }

    @Test("a disk image a quit left open is closed at the next launch, its folder deleted", .slow)
    func closesLeftImage() async throws {
        let fixture = try UpdateFixture.shared.get()
        let scratch = try Scratch()
        // Opens it and never closes it, as when AutoHush quits in between.
        let leaving = DiskImageTool(path: DiskImageTool.hdiutil.path, attachArguments: DiskImageTool.hdiutil.attachArguments,
                                    detachArguments: { _ in ["detach", "/nonexistent"] })
        let update = try await installer(scratch, requirement: fixture.requirement, serving: fixture.diskImage, diskImageTools: [leaving])
            .prepare(release(sha256: fixture.sha256), image: nil, allowsConstrainedNetwork: true)
        #expect(!scratch.mounts.stillMounted.isEmpty)

        // Not closed at that launch either: kept for the next one.
        try quit(scratch)
        await installer(scratch, diskImageTools: [leaving]).putBackWhatWasLeft()
        #expect(!scratch.mounts.stillMounted.isEmpty && noted(scratch) == [update.folder.path])

        await installer(scratch).putBackWhatWasLeft()
        #expect(scratch.mounts.stillMounted.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: update.folder.path) && noted(scratch).isEmpty)
    }
}
