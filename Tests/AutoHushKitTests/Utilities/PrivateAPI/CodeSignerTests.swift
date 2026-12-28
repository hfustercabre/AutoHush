import Foundation
import Testing
@testable import AutoHushKit
import AutoHushTestSupport

@Suite("CodeSigner", .waitsTimeLimit)
struct CodeSignerTests {
    /// macOS holds a program to its requirement fully only with System
    /// Integrity Protection on (off in most test machines).
    private static let isProtected =
        ToolRun(URL(filePath: "/usr/bin/csrutil"), ["status"], timeout: 20).runBlocking().text.contains("status: enabled")

    @Test("a helper is asked for the app's team and its identifier with the helper's name; a build without a team asks for nothing")
    func own() {
        #expect(CodeSigner.signer(team: "TEAM123456", identifier: "com.example.App", adding: ".helper")
            == CodeSigner(team: "TEAM123456", identifier: "com.example.App.helper"))
        #expect(CodeSigner.signer(team: nil, identifier: "com.example.App", adding: "") == nil)
        #expect(CodeSigner.signer(team: "TEAM123456", identifier: nil, adding: "") == nil)
    }

    @Test("the kernel's answer is read after its 8 bytes, up to the zero; an empty one is none")
    func answer() {
        #expect(CodeSigner.text(in: [0, 0, 0, 0, 0, 0, 0, 11] + Array("AB1".utf8) + [0, 65, 0]) == "AB1")
        #expect(CodeSigner.text(in: [UInt8](repeating: 0, count: 64)) == nil)
        #expect(CodeSigner.text(in: []) == nil)
        // The test's own process: signed, so it has an identifier.
        #expect(CodeSigner.running(CodeSigner.Operation.identifier)?.isEmpty == false)
    }

    @Test("a script, or a program someone else signed, isn't started in place of AutoHush's own: it says nothing, as one that crashed",
          .enabled(if: isProtected))
    func othersAreNotRun() async throws {
        let signer = CodeSigner(team: "TEAM123456", identifier: "com.example.App.helper")
        let folder = TemporaryFolder("CodeSignerTests")
        let script = folder.appending(path: "helper")
        try Data("#!/bin/sh\necho hello\n".utf8).write(to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        for tool in [script, URL(filePath: "/bin/echo")] {
            let result = await ToolRun(tool, ["hello"], timeout: 20, signedBy: signer).run()
            #expect(!result.succeeded && result.output.isEmpty)
            #expect(await ToolRun(tool, ["hello"], timeout: 20).run().text == "hello\n") // unasked, it runs
        }
        withExtendedLifetime(folder) {}
    }
}
