import Foundation

/// The volumes of the documents one fade changes together (the movies an
/// app like QuickTime Player plays at once), each with its own: AutoHush's
/// volume is the first one's, and each of the others follows it in
/// proportion, so none ends at the first one's.
struct DocumentVolumes: Equatable {
    /// The process they're open in: opened again, the app starts afresh.
    let pid: pid_t
    /// The document whose volume was read as the app's, and that volume, 0–100.
    let first: String
    let firstVolume: Int
    /// Each document's own volume (0–1), by name, as it was before the fade.
    private(set) var own: [String: Double]
    /// The volume last set; `nil` before the first.
    private(set) var last: Int?

    /// `volumes`: each document's own now, in order; `nil` for none.
    init?(_ volumes: [(name: String, volume: Double)], pid: pid_t) {
        guard let first = volumes.first else { return nil }
        self.pid = pid
        self.first = first.name
        firstVolume = Self.number(first.volume)
        own = Dictionary(volumes.map { ($0.name, $0.volume) }, uniquingKeysWith: { first, _ in first })
    }

    /// Whether they're away from their own volumes now: read then, they
    /// would be taken for the user's.
    var isFading: Bool { last != nil && last != firstVolume }

    /// Notes the volume being set, before it is.
    mutating func noteSet(_ volume: Int) { last = volume }

    /// Notes a document that joined during the fade, at its own volume still.
    mutating func noteJoined(_ name: String, volume: Double) {
        if own[name] == nil { own[name] = volume }
    }

    /// What `name`'s volume (0–1) is with the app's at `volume`: its own
    /// share of it, and exactly its own once it's back.
    func value(of name: String, at volume: Int) -> Double {
        guard let own = own[name] else { return Double(volume) / 100 }
        if volume == firstVolume { return own }
        return firstVolume > 0 ? min(own * Double(volume) / Double(firstVolume), 1) : Double(volume) / 100
    }

    /// A document's volume (0–1) as AutoHush's 0–100.
    static func number(_ volume: Double) -> Int { Int((min(max(volume, 0), 1) * 100).rounded()) }
}
