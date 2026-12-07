import Foundation

/// Which process vends an Accessibility element. AutoHush presses only
/// elements of the process it reads (a player's menu bar, its web page,
/// the Now Playing panel's app): one another process hands out (a remote
/// view) isn't that one's, and is never pressed (X-2 of 1.4.12's review).
package enum ElementOwner {
    /// `elements` vended by `owner` (`pid` reads each one's); none when
    /// `owner` can't be read.
    package static func keep<Element>(_ elements: [Element], ownedBy owner: pid_t?,
                                      pid: (Element) -> pid_t?) -> [Element] {
        guard let owner else { return [] }
        return elements.filter { pid($0) == owner }
    }
}
