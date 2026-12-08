import Foundation
import Network
import Testing
@testable import AutoHushKit
import AutoHushTestSupport

@Suite("WebAddress", .waitsTimeLimit)
struct WebAddressTests {
    @Test("what's typed becomes a web address, https added; anything else isn't one",
          arguments: [
            ("music.example.com", "https://music.example.com"),
            ("  https://open.example.com/ ", "https://open.example.com/"),
            ("http://localhost:8080/player", "http://localhost:8080/player"),
            ("music.example.es/?beta=true", "https://music.example.es/?beta=true"),
            ("example.com/en/?redirect=https://www.example.com", "https://example.com/en/?redirect=https://www.example.com"),
          ])
    func addresses(typed: String, expected: String) {
        #expect(WebAddress.url(from: typed)?.absoluteString == expected)
    }

    @Test("not web addresses", arguments: ["example music", "example", "ftp://files.example.com", "", "https://", ".com", "music."])
    func notAddresses(typed: String) {
        #expect(WebAddress.url(from: typed) == nil)
    }

    // MARK: - Asking the site

    /// `host`'s site at an address of the asking test's own, so tests that
    /// run at once keep their answers apart (`session`).
    private static func site(_ host: String) -> URL { URL(string: "https://\(host)/?test=\(UUID().uuidString)")! }

    /// A session where `url` answers each HTTP method with `answers`.
    private static func session(_ answers: [String: Int], for url: URL) -> URLSession {
        StubURLProtocol.answers.withLock { $0[url] = answers }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    @Test("any answer but “not found” means the site is there; a refused HEAD is asked again with GET")
    func answers() async throws {
        let url = Self.site("music.example.com")
        try await WebAddress.checkAnswers(url, session: Self.session(["HEAD": 200], for: url))
        try await WebAddress.checkAnswers(url, session: Self.session(["HEAD": 403], for: url))
        try await WebAddress.checkAnswers(url, session: Self.session(["HEAD": 405, "GET": 200], for: url))
        await #expect(throws: WebAppMakingError.pageNotFound(host: "music.example.com")) {
            try await WebAddress.checkAnswers(url, session: Self.session(["HEAD": 404], for: url))
        }
        await #expect(throws: WebAppMakingError.noAnswer(host: "music.example.com")) {
            try await WebAddress.checkAnswers(url, session: Self.session([:], for: url)) // no answer at all
        }
    }

    @Test("an http site, which App Transport Security keeps AutoHush from asking, answers when a connection to it opens (2026-10-19)")
    func plainHTTP() async throws {
        let url = URL(string: "http://radio.example.org:8000/live")!
        let tried = Locked<[URL]>([])
        let session = Self.session([:], for: url) // never asked
        try await WebAddress.checkAnswers(url, session: session, connects: { tried.append($0); return true })
        #expect(tried.value == [url])
        await #expect(throws: WebAppMakingError.noAnswer(host: "radio.example.org")) {
            try await WebAddress.checkAnswers(url, session: session, connects: { _ in false })
        }
        // https is asked as ever, without a connection check.
        let https = Self.site("music.example.com")
        try await WebAddress.checkAnswers(https, session: Self.session(["HEAD": 200], for: https),
                                          connects: { tried.append($0); return false })
        #expect(tried.value == [url])
    }

    @Test("an https site that sends AutoHush to http has answered: the redirect isn't followed, and App Transport Security's refusal counts as an answer")
    func redirectToHTTP() async throws {
        let toHTTP = URLRequest(url: URL(string: "http://radio.example.org/")!)
        let toHTTPS = URLRequest(url: URL(string: "https://www.example.com/")!)
        #expect(WebAddress.StopsAtPlainHTTP.follows(toHTTP) == nil)
        #expect(WebAddress.StopsAtPlainHTTP.follows(toHTTPS) == toHTTPS)
        let url = Self.site("radio.example.org")
        try await WebAddress.checkAnswers(url, session: Self.session(["HEAD": 301], for: url))
        try await WebAddress.checkAnswers(url, session: Self.session(["HEAD": URLError.appTransportSecurityRequiresSecureConnection.rawValue],
                                                                     for: url))
        await #expect(throws: WebAppMakingError.noAnswer(host: "radio.example.org")) {
            try await WebAddress.checkAnswers(url, session: Self.session(["HEAD": URLError.cannotConnectToHost.rawValue], for: url))
        }
    }

    @Test("a connection to an http site's host and port: open while something listens there, refused once nothing does")
    func connection() async throws {
        let listener = try NWListener(using: .tcp, on: .any)
        let queue = DispatchQueue(label: "WebAddressTests.listener")
        let port = Locked<UInt16?>(nil)
        let cancelled = Locked(false)
        listener.newConnectionHandler = { $0.cancel() }
        listener.stateUpdateHandler = { [port, cancelled] state in
            switch state {
            case .ready: port.withLock { $0 = listener.port?.rawValue }
            case .cancelled: cancelled.withLock { $0 = true }
            default: break
            }
        }
        listener.start(queue: queue)
        await TestWait.until { port.value != nil }
        let listening = try #require(port.value)
        let site = URL(string: "http://localhost:\(listening)/")!
        #expect(await WebAddress.connects(to: site, timeout: 5))
        listener.cancel()
        await TestWait.until { cancelled.value }
        #expect(await WebAddress.connects(to: site, timeout: 5) == false)
    }
}
