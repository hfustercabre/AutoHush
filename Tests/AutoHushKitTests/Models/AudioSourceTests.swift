import Foundation
import Testing
@testable import AutoHushKit

@Suite("AudioSource")
struct AudioSourceTests {
    @Test("apps are sorted by name as people read it, ignoring case, then by ID; never by ID first")
    func sortedByName() {
        let apps = [
            AudioSource(id: "a.zoom", name: "zoom"),
            AudioSource(id: "z.apple", name: "Apple"),
            AudioSource(id: "m.apple", name: "apple"),
        ]
        #expect(apps.sortedByName().map(\.id) == ["m.apple", "z.apple", "a.zoom"])
    }
}
