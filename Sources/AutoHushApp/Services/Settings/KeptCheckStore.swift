import Foundation

/// Where the last finished check is kept: AutoHush's preferences.
struct KeptCheckStore {
    static let key = "lastFinishedCheck"
    var defaults: UserDefaults = .standard

    /// The kept check, unless it's older than `maxAge`: then it's forgotten.
    func load(now: Date = Date()) -> KeptCheck? {
        guard let data = defaults.data(forKey: Self.key),
              let kept = try? JSONDecoder().decode(KeptCheck.self, from: data) else { return nil }
        guard now.timeIntervalSince(kept.at) < KeptCheck.maxAge else {
            forget()
            return nil
        }
        return kept
    }

    func save(_ kept: KeptCheck) {
        guard let data = try? JSONEncoder().encode(kept) else { return }
        defaults.set(data, forKey: Self.key)
    }

    func forget() {
        defaults.removeObject(forKey: Self.key)
    }
}
