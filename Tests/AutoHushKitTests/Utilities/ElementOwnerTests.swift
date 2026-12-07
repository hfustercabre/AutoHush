import Foundation
import Testing
@testable import AutoHushKit

@Suite("ElementOwner")
struct ElementOwnerTests {
    @Test("only the elements the owner vends are kept; none when the owner can't be read (X-2 of 1.4.12's review)")
    func keepsOnlyTheOwners() {
        let owners: [String: pid_t] = ["a": 7, "b": 99, "c": 7]
        #expect(ElementOwner.keep(["a", "b", "c", "d"], ownedBy: 7, pid: { owners[$0] }) == ["a", "c"])
        #expect(ElementOwner.keep(["a", "b"], ownedBy: nil, pid: { owners[$0] }).isEmpty)
        #expect(ElementOwner.keep(["d"], ownedBy: 7, pid: { owners[$0] }).isEmpty) // unread: not kept
    }
}
