import Foundation
import Testing
@testable import AutoHushApp
import AutoHushTestSupport

@Suite("RelaunchWaiter", .waitsTimeLimit)
struct RelaunchWaiterTests {
    @Test("after an update, AutoHush opens again once it has quit, once, and not at all when the relaunch is cancelled")
    func openAfterExit() async throws {
        let folder = TemporaryFolder("RelaunchWaiterTests")
        let opened = folder.appending(path: "opened.txt"), opener = folder.appending(path: "open.sh")
        try "#!/bin/sh\necho \"$1\" >> \"\(opened.path)\"\n".write(to: opener, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: opener.path)
        func openedApps() -> String? { try? String(contentsOf: opened, encoding: .utf8) }
        /// A process standing for AutoHush, until it's ended.
        func running() throws -> Process {
            let process = Process()
            process.executableURL = URL(filePath: "/bin/sleep")
            process.arguments = ["30"]
            try process.run()
            return process
        }
        /// Whether the loop with `pid` is gone: nothing more can open then.
        func gone(_ pid: pid_t) -> Bool { kill(pid, 0) != 0 }
        let app = URL(filePath: "/Applications/AutoHush.app")
        // The loop looks every 0.02 s here: 0.1 s is five looks.
        let look = 0.02, fiveLooks = Duration.milliseconds(100)
        let autoHush = try running()
        let first = try RelaunchWaiter.openAfterExit(app, waitingFor: autoHush.processIdentifier, opener: opener, lookingEvery: look)
        try await Task.sleep(for: fiveLooks)
        #expect(openedApps() == nil && !gone(first.waiter)) // still running
        autoHush.terminate()
        autoHush.waitUntilExit()
        await TestWait.until { gone(first.waiter) }
        #expect(openedApps() == app.path + "\n") // once

        let again = try running()
        let cancelled = try RelaunchWaiter.openAfterExit(app, waitingFor: again.processIdentifier, opener: opener, lookingEvery: look)
        cancelled.cancel()
        again.terminate()
        again.waitUntilExit()
        await TestWait.until { gone(cancelled.waiter) }
        #expect(openedApps() == app.path + "\n") // not again
        withExtendedLifetime(folder) {}
    }

    @Test("nothing of AutoHush's environment or input reaches the loop's shell or what it opens: whoever opened AutoHush chose it, and a shell can run what a variable says")
    func environment() async throws {
        let folder = TemporaryFolder("RelaunchWaiterTests")
        let written = folder.appending(path: "environment.txt"), opener = folder.appending(path: "open.sh")
        // Its variables, and which device its input is (`stat` with no file).
        try "#!/bin/sh\n/usr/bin/env > \"\(written.path)\"\n/usr/bin/stat -f INPUT=%r >> \"\(written.path)\"\n".write(to: opener, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: opener.path)
        // No process has this pid: the loop opens at once.
        let loop = try RelaunchWaiter.openAfterExit(URL(filePath: "/Applications/AutoHush.app"), waitingFor: pid_t.max, opener: opener)
        await TestWait.until { kill(loop.waiter, 0) != 0 }
        let lines = try String(contentsOf: written, encoding: .utf8).split(separator: "\n")
        #expect(lines.contains("PATH=/usr/bin:/bin"))
        var null = stat()
        #expect(stat("/dev/null", &null) == 0 && lines.contains("INPUT=\(null.st_rdev)"))
        // The rest are the shells' own.
        let names = Set(lines.map { String($0.prefix { $0 != "=" }) })
        #expect(names.isSubset(of: ["PATH", "PWD", "SHLVL", "_", "OLDPWD", "INPUT", "__CF_USER_TEXT_ENCODING"]))
        #expect(ProcessInfo.processInfo.environment["HOME"] != nil && !names.contains("HOME"))
        withExtendedLifetime(folder) {}
    }
}
