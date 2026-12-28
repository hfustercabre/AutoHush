import Foundation
// Private: no other file needs it, and the modules built on this one don't load it.
private import LightweightCodeRequirements

/// Who must have signed a program for AutoHush to start it: the developer
/// team and the identifier of its signature. For AutoHush's own programs
/// (its helper, and a fresh copy of itself), which macOS lets use AutoHush's
/// permissions: another program put in their place isn't started.
///
/// macOS checks it as it starts the program (`Process.launchRequirement`),
/// so nothing can be swapped between a check and the start; one that doesn't
/// match is killed before it runs any code. With System Integrity Protection
/// off, macOS lets some through (seen on macOS 27).
///
/// The running program's own team and identifier come from the kernel
/// (`csops`, which has no header in the SDK), not from the files on disk,
/// which another program could change. If a macOS update removes it, AutoHush
/// starts its programs without this check.
///
/// Check after every major macOS release.
package struct CodeSigner: Equatable, Sendable {
    let team: String
    let identifier: String

    package init(team: String, identifier: String) {
        self.team = team
        self.identifier = identifier
    }

    /// The running program's own, `suffix` added to its identifier
    /// (`Scripts/build-app.sh` signs a helper with the app's plus its name).
    /// `nil` in a build no team signed (ad hoc, or a certificate made on this
    /// Mac): there's no team to ask for, and its programs start unchecked.
    package static func own(adding suffix: String = "") -> CodeSigner? {
        signer(team: running(Operation.team), identifier: running(Operation.identifier), adding: suffix)
    }

    /// `own(adding:)`, by what the kernel answered.
    static func signer(team: String?, identifier: String?, adding suffix: String) -> CodeSigner? {
        guard let team, let identifier else { return nil }
        return CodeSigner(team: team, identifier: identifier + suffix)
    }

    /// Has macOS start `process` only if it's signed so. Call it before
    /// `process` runs.
    func require(of process: Process) throws {
        process.launchRequirement = try LaunchCodeRequirement.allOf {
            TeamIdentifier(team)
            SigningIdentifier(identifier)
        }
    }

    // MARK: - The kernel's answers

    /// `csops`' questions (CS_OPS_IDENTITY and CS_OPS_TEAMID in XNU's codesign.h).
    enum Operation {
        static let identifier: UInt32 = 11
        static let team: UInt32 = 14
    }

    private typealias Function = @convention(c) (pid_t, UInt32, UnsafeMutableRawPointer?, Int) -> Int32
    private static let function = PrivateSymbol.function("csops", as: Function.self)

    /// What the kernel holds for this process; `nil` when it holds none.
    static func running(_ operation: UInt32) -> String? {
        var answer = [UInt8](repeating: 0, count: 1024)
        guard let function, function(getpid(), operation, &answer, answer.count) == 0 else { return nil }
        return text(in: answer)
    }

    /// An answer's text: after 8 bytes (a type and a length), ended by a zero.
    static func text(in answer: [UInt8]) -> String? {
        let text = answer.dropFirst(8).prefix { $0 != 0 }
        return text.isEmpty ? nil : String(decoding: text, as: UTF8.self)
    }
}
