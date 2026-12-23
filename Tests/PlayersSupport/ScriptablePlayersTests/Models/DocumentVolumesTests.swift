import Testing
@testable import ScriptablePlayers

@Suite("DocumentVolumes")
struct DocumentVolumesTests {
    @Test("each document's share of the app's volume: its own exactly at the first one's, never above full")
    func shares() throws {
        var volumes = try #require(DocumentVolumes([("A", 0.804), ("B", 0.3)], pid: 1))
        #expect(volumes.firstVolume == 80)
        #expect(volumes.value(of: "A", at: 80) == 0.804)
        #expect(volumes.value(of: "B", at: 80) == 0.3)
        #expect(abs(volumes.value(of: "B", at: 40) - 0.15) < 0.0001)
        #expect(volumes.value(of: "A", at: 100) == 1)
        #expect(volumes.value(of: "C", at: 40) == 0.4) // not known: the app's volume
        volumes.noteJoined("B", volume: 1)
        #expect(volumes.own["B"] == 0.3) // known already: its own stays
    }

    @Test("a fade is under way from a volume set until the first one's own is set back")
    func fading() throws {
        var volumes = try #require(DocumentVolumes([("A", 0.8)], pid: 1))
        #expect(!volumes.isFading)
        volumes.noteSet(30)
        #expect(volumes.isFading)
        volumes.noteSet(80)
        #expect(!volumes.isFading)
    }

    @Test("the first one silent has no share to follow: each is set as the app's volume; none open, none noted")
    func silentFirst() throws {
        let volumes = try #require(DocumentVolumes([("A", 0), ("B", 0.3)], pid: 1))
        #expect(volumes.value(of: "B", at: 0) == 0.3)
        #expect(volumes.value(of: "B", at: 50) == 0.5)
        #expect(DocumentVolumes([], pid: 1) == nil)
    }
}
