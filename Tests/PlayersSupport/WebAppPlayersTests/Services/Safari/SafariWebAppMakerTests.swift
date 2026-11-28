import Foundation
import Network
import Testing
@testable import AutoHushKit
@testable import WebAppPlayers
import AutoHushTestSupport

@Suite("Adding a web app", .waitsTimeLimit)
struct SafariWebAppMakerTests {
    @Test("what's typed becomes a web address, https added; anything else isn't one",
          arguments: [
            ("music.youtube.com", "https://music.youtube.com"),
            ("  https://open.spotify.com/ ", "https://open.spotify.com/"),
            ("http://localhost:8080/player", "http://localhost:8080/player"),
            ("music.amazon.es/?useHorizonte=true", "https://music.amazon.es/?useHorizonte=true"),
            ("deezer.com/en/?redirect=https://www.deezer.com", "https://deezer.com/en/?redirect=https://www.deezer.com"),
          ])
    func addresses(typed: String, expected: String) {
        #expect(WebAddress.url(from: typed)?.absoluteString == expected)
    }

    @Test("not web addresses", arguments: ["youtube music", "spotify", "ftp://files.example.com", "", "https://", ".com", "music."])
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
        let queue = DispatchQueue(label: "SafariWebAppMakerTests.listener")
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

    // MARK: - Making it

    private static let existing = SafariWebApp(bundleID: SafariWebApp.bundleIDPrefix + "YTM", name: "YT Music",
                                               url: URL(fileURLWithPath: "/Users/test/Applications/YT Music.app"),
                                               startURL: URL(string: "https://music.youtube.com/?source=pwa"))
    private static let made = SafariWebApp(bundleID: SafariWebApp.bundleIDPrefix + "NEW", name: "Qobuz",
                                           url: URL(fileURLWithPath: "/Users/test/Applications/Qobuz.app"),
                                           startURL: URL(string: "https://play.qobuz.com/"))

    private struct Setup {
        let safari = FakeSafari()
        let installed = Locked<[SafariWebApp]>([SafariWebAppMakerTests.existing])
        let steps = Locked<[WebAppMakingStep]>([])
        let checked = Locked<[URL]>([])
        var sameSite: @Sendable (SafariWebApp, URL) -> Bool = { $0.opens($1) }
        /// How many more looks a new app takes to be sealed.
        let unsealedLooks = Locked(0)
        let clock = ManualClock.webAppTests()
        /// The web apps a cancelled add quit and moved to the Trash.
        let discarded = Locked<[String]>([])
        var maker: SafariWebAppMaker {
            SafariWebAppMaker(
                safari: safari,
                webApps: { [installed] in installed.value },
                sameSite: sameSite,
                isSealed: { [unsealedLooks] _ in
                    unsealedLooks.withLock { looks in
                        defer { looks = max(0, looks - 1) }
                        return looks == 0
                    }
                },
                checkAnswers: { [checked] in checked.append($0) },
                discard: { [discarded] in discarded.append($0.bundleID) },
                sleep: { [clock] in clock.advance(by: $0) },
                clock: { [clock] in clock.now }
            )
        }

        /// Whether the user clicks Add to Dock (`false`: they cancel instead).
        let clicksAdd = Locked(true)
        let clicks = Locked(0)
        /// What happens as the user clicks Add to Dock, by the click's number.
        let onClick = Locked<(@Sendable (Int) -> Void)?>(nil)

        func make(_ address: String) async throws -> MadeWebApp {
            try await maker.makeWebApp(from: address, onStep: { [steps] in steps.append($0) },
                                       confirmAdd: { [clicksAdd, clicks, safari, onClick] in
                let click = clicks.withLock { $0 += 1; return $0 }
                safari.log.append("click Add to Dock")
                onClick.value?(click)
                return clicksAdd.value
            })
        }
    }

    @Test("a new website is opened in Safari, added to the Dock, and the new web app returned")
    func makesOne() async throws {
        let setup = Setup()
        setup.safari.onAdd = { [installed = setup.installed] in installed.append(Self.made) }
        let made = try await setup.make("play.qobuz.com")
        #expect(made == MadeWebApp(bundleID: Self.made.bundleID, name: "Qobuz", url: Self.made.url, alreadyThere: false))
        #expect(setup.checked.value == [URL(string: "https://play.qobuz.com")!])
        #expect(setup.safari.log.value == ["trusted", "front tab", "open https://play.qobuz.com", "wait", "page", "click Add to Dock", "page",
                                           "add https://play.qobuz.com", "close tab 1"])
        // Where Safari's dialog shows, then that it's gone: the window moves off it meanwhile.
        #expect(setup.steps.value == [.checked, .opened, .readyToAdd(site: "play.qobuz.com"), .adding,
                                      .dialog(frame: FakeSafari.dialogFrame), .dialog(frame: nil), .made(made)])
    }

    @Test("a site that asks something first on another of its hosts is waited for: added only once it shows, and the user clicks")
    func siteAsksFirst() async throws {
        let setup = Setup()
        setup.safari.pages.withLock {
            $0 = [URL(string: "https://consent.qobuz.com/m?continue=https://play.qobuz.com")!,
                  URL(string: "https://consent.qobuz.com/m?continue=https://play.qobuz.com")!,
                  URL(string: "https://play.qobuz.com/discover")!]
        }
        setup.safari.onAdd = { [installed = setup.installed] in installed.append(Self.made) }
        let start = setup.clock.now
        let made = try await setup.make("play.qobuz.com")
        #expect(setup.steps.value == [.checked, .opened, .siteAsks(shown: "consent.qobuz.com", site: "play.qobuz.com"),
                                      .readyToAdd(site: "play.qobuz.com"), .adding, .dialog(frame: FakeSafari.dialogFrame), .dialog(frame: nil), .made(made)])
        #expect(setup.clock.now.timeIntervalSince(start) >= 2 * SafariWebAppMaker.siteCheckInterval)
        #expect(setup.clicks.value == 1)
        #expect(setup.safari.log.value.last == "close tab 1") // the tab opened, which answering kept
    }

    @Test("a web app of another site, added to the Dock by the user meanwhile, isn't taken for this add's")
    func anotherSiteMeanwhile() async throws {
        let setup = Setup()
        let radio = SafariWebApp(bundleID: SafariWebApp.bundleIDPrefix + "RADIO", name: "Radio",
                                 url: URL(fileURLWithPath: "/Users/test/Applications/Radio.app"),
                                 startURL: URL(string: "https://radio.example.com/"))
        // The user adds another site in Safari while AutoHush waits at "Add to Dock".
        setup.onClick.withLock { $0 = { [installed = setup.installed] _ in installed.append(radio) } }
        setup.safari.onAdd = { [installed = setup.installed] in installed.append(Self.made) }
        let made = try await setup.make("play.qobuz.com")
        #expect(made.bundleID == Self.made.bundleID)
    }

    @Test("a new web app is the add's when its start page is the site as the add judges the page (a part of it, another country's) or a tested service's; one whose start page can't be read is taken, never trashed")
    func newWebAppOfTheSite() {
        let never: (SafariWebApp, URL) -> Bool = { _, _ in false }
        let qobuz = URL(string: "https://qobuz.com")!
        #expect(SafariWebAppMaker.isOfSite(Self.made, qobuz, unread: false, sameSite: never)) // play.qobuz.com
        #expect(!SafariWebAppMaker.isOfSite(Self.existing, qobuz, unread: true, sameSite: never)) // music.youtube.com
        #expect(SafariWebAppMaker.isOfSite(Self.existing, qobuz, unread: false, sameSite: { _, _ in true }))
        let unread = SafariWebApp(bundleID: SafariWebApp.bundleIDPrefix + "X", name: "X", url: URL(fileURLWithPath: "/Users/test/Applications/X.app"))
        #expect(SafariWebAppMaker.isOfSite(unread, qobuz, unread: true, sameSite: never))
        #expect(!SafariWebAppMaker.isOfSite(unread, qobuz, unread: false, sameSite: never))
    }

    @Test("nothing is added until the user clicks Add to Dock; cancelling instead adds nothing and closes the tab it opened")
    func waitsForTheClick() async throws {
        let setup = Setup()
        setup.clicksAdd.withLock { $0 = false }
        await #expect(throws: CancellationError.self) { try await setup.make("play.qobuz.com") }
        #expect(!setup.safari.log.value.contains { $0.hasPrefix("add ") })
        #expect(setup.safari.log.value.last == "close tab 1" && setup.discarded.value.isEmpty)
        #expect(setup.steps.value == [.checked, .opened, .readyToAdd(site: "play.qobuz.com")])
    }

    @Test("if Safari left the site by the time the user clicks, it waits for the site again")
    func leftBeforeTheClick() async throws {
        let setup = Setup()
        setup.safari.pages.withLock {
            $0 = [URL(string: "https://play.qobuz.com")!, URL(string: "https://accounts.qobuz.com/login")!,
                  URL(string: "https://accounts.qobuz.com/login")!, URL(string: "https://play.qobuz.com")!]
        }
        setup.safari.onAdd = { [installed = setup.installed] in installed.append(Self.made) }
        _ = try await setup.make("play.qobuz.com")
        #expect(setup.clicks.value == 2)
        #expect(setup.steps.value.contains(.siteAsks(shown: "accounts.qobuz.com", site: "play.qobuz.com")))
    }

    @Test("the site itself: the same host with or without www, a part of a bare address, another country's site; not another host of the domain",
          arguments: [
            ("https://music.youtube.com", "https://music.youtube.com/watch?v=1", true),
            ("https://deezer.com", "https://www.deezer.com/en/", true),
            ("https://tidal.com", "https://listen.tidal.com/", true),
            ("https://music.amazon.com", "https://music.amazon.es/", true),
            ("https://music.amazon.com", "https://music.amazon.co.uk/", true),
            ("https://music.youtube.com", "https://consent.youtube.com/m?continue=x", false),
            ("https://open.spotify.com", "https://accounts.spotify.com/login", false),
            ("https://music.youtube.com", "about:blank", true),
            ("https://play.qobuz.com", "https://play.qobuz.com.example.net/", false),
            ("https://music.amazon.com", "https://music.amazon.evil.co/", false),
            ("https://music.amazon.com", "https://music.amazon.com.br/", true),
            ("https://music.amazon.com", "https://music.amazon.co/", true),
            ("https://music.amazon.de", "https://music.amazon.com/", true),
            ("https://radio.example.com", "https://radio.example.cat/", true),
            ("https://music.amazon.com", "https://music.amazon.bad.co/", false),
            ("https://music.amazon.com", "https://music.amazon.org/", false),
            ("http://192.168.1.10", "http://192.168.1.20/", false),
          ])
    func sameSite(typed: String, shown: String, expected: Bool) {
        #expect(WebAddress.isSameSite(URL(string: shown)!, as: URL(string: typed)!) == expected)
    }

    @Test("a new web app is returned only once Safari has sealed it: macOS won't open it before")
    func waitsForSeal() async throws {
        let setup = Setup()
        setup.unsealedLooks.withLock { $0 = 3 }
        setup.safari.onAdd = { [installed = setup.installed] in installed.append(Self.made) }
        let start = setup.clock.now
        let made = try await setup.make("play.qobuz.com")
        #expect(made.bundleID == Self.made.bundleID)
        #expect(setup.clock.now.timeIntervalSince(start) == 3 * SafariWebAppMaker.pollInterval)
    }

    @Test("a bundle is sealed once it's signed, as Safari does last")
    func sealed() throws {
        let folder = TemporaryFolder("SafariWebAppMakerTests", create: false)
        let app = try TestAppBundle.make(in: folder.url, name: "Web", info: [
            "CFBundleIdentifier": SafariWebApp.bundleIDPrefix + "TEST", "CFBundleName": "Web", "LSTemplateApplication": true,
        ])
        #expect(!SafariWebApp.isSealed(at: app))

        let codesign = Process()
        codesign.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        codesign.arguments = ["--sign", "-", app.path]
        try codesign.run()
        codesign.waitUntilExit()
        try #require(codesign.terminationStatus == 0)
        #expect(SafariWebApp.isSealed(at: app))
        withExtendedLifetime(folder) {}
    }

    @Test("a website that already has a web app isn't added again")
    func alreadyThere() async throws {
        let setup = Setup()
        let made = try await setup.make("https://www.music.youtube.com/")
        #expect(made.alreadyThere)
        #expect(made.bundleID == Self.existing.bundleID)
        #expect(setup.safari.log.value.isEmpty)
        #expect(setup.steps.value == [.checked, .made(made)])
    }

    @Test("cancelled while Safari's dialog is open, it cancels the dialog: nothing is added, the tab it opened is closed")
    func cancelled() async throws {
        let setup = Setup()
        setup.safari.holdsDialog = true
        setup.safari.onAdd = { [installed = setup.installed] in installed.append(Self.made) }
        let task = Task { try await setup.make("play.qobuz.com") }
        defer { task.cancel() }
        await TestWait.until { setup.safari.log.value.contains("add https://play.qobuz.com") }
        try #require(setup.safari.log.value.contains("add https://play.qobuz.com"))
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(setup.safari.log.value.suffix(2) == ["cancel dialog", "close tab 1"])
        #expect(setup.installed.value == [Self.existing] && setup.discarded.value.isEmpty)
        #expect(setup.steps.value == [.checked, .opened, .readyToAdd(site: "play.qobuz.com"), .adding, .dialog(frame: FakeSafari.dialogFrame), .dialog(frame: nil)])
    }

    @Test("cancelled once Add was clicked in Safari's dialog: the web app Safari makes all the same is quit and moved to the Trash, its tab closed")
    func cancelledAfterAdd() async throws {
        let setup = Setup()
        setup.unsealedLooks.withLock { $0 = 1 } // not sealed at the first look: AutoHush waits for it
        let task = Locked<Task<MadeWebApp, any Error>?>(nil)
        setup.safari.onAdd = { [installed = setup.installed] in
            installed.append(Self.made)
            task.value?.cancel() // the window's Cancel, just after Add in Safari's dialog
        }
        task.withLock { $0 = Task { try await setup.make("play.qobuz.com") } }
        let made = try #require(task.value)
        await #expect(throws: CancellationError.self) { try await made.value }
        #expect(setup.discarded.value == [Self.made.bundleID])
        #expect(setup.safari.log.value.last == "close tab 1")
    }

    @Test("cancelled as Safari's dialog closes with Add, the web app sealed at once: still taken away, never returned (K4a-1 of 11-27)")
    func cancelledAsDialogCloses() async throws {
        let setup = Setup()
        let task = Locked<Task<MadeWebApp, any Error>?>(nil)
        setup.safari.onAdd = { [installed = setup.installed] in
            installed.append(Self.made)
            task.value?.cancel() // the window's Cancel, as the dialog closes
        }
        task.withLock { $0 = Task { try await setup.make("play.qobuz.com") } }
        let made = try #require(task.value)
        await #expect(throws: CancellationError.self) { try await made.value }
        #expect(setup.discarded.value == [Self.made.bundleID])
        #expect(!setup.steps.value.contains { if case .made = $0 { true } else { false } })
    }

    @Test("cancelled once Add was clicked, a web app of another site made meanwhile (another add, or by hand) is left alone")
    func cancelledLeavesOtherSites() async throws {
        let setup = Setup()
        let other = SafariWebApp(bundleID: SafariWebApp.bundleIDPrefix + "OTHER", name: "SoundCloud",
                                 url: URL(fileURLWithPath: "/Users/test/Applications/SoundCloud.app"),
                                 startURL: URL(string: "https://soundcloud.com/"))
        setup.unsealedLooks.withLock { $0 = 1 } // not sealed at the first look: AutoHush waits
        setup.safari.adds.withLock { $0 = [false] } // Cancel in Safari's dialog: nothing of this site comes
        let task = Locked<Task<MadeWebApp, any Error>?>(nil)
        setup.safari.onClosed = { [installed = setup.installed] in
            installed.append(other) // made meanwhile, another site
            task.value?.cancel()
        }
        task.withLock { $0 = Task { try await setup.make("play.qobuz.com") } }
        let made = try #require(task.value)
        await #expect(throws: CancellationError.self) { try await made.value }
        #expect(setup.discarded.value.isEmpty)
    }

    @Test("cancelled while Safari loads the page, the tab it opened for it is closed")
    func cancelledWhileLoading() async throws {
        let setup = Setup()
        setup.safari.holdsPage = true
        setup.safari.pages.withLock { $0 = [URL(string: "https://play.qobuz.com/")!] }
        let task = Task { try await setup.make("play.qobuz.com") }
        await TestWait.until { setup.safari.log.value.contains("wait") }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(setup.safari.log.value.last == "close tab 1")
    }

    @Test("another country's site of a tested service counts as the same: its web app is used")
    func sameService() async throws {
        var setup = Setup()
        let amazon = SafariWebApp(bundleID: SafariWebApp.bundleIDPrefix + "AMZ", name: "Amazon Music",
                                  url: URL(fileURLWithPath: "/Users/test/Applications/Amazon Music.app"),
                                  startURL: URL(string: "https://music.amazon.es/"))
        setup.installed.withLock { $0.append(amazon) }
        let tested = [TestedWebApp(name: "Amazon Music", address: "music.amazon.com", otherHosts: ["music.amazon.es"])]
        setup.sameSite = { TestedWebApp.sameSite($0, $1, tested: tested) }
        let made = try await setup.make("music.amazon.com")
        #expect(made.bundleID == amazon.bundleID)
        #expect(made.alreadyThere)
        #expect(setup.safari.log.value.isEmpty)
    }

    @Test("what isn't a web address is never looked up")
    func notAnAddress() async {
        let setup = Setup()
        await #expect(throws: WebAppMakingError.notAWebAddress) { try await setup.make("youtube music") }
        #expect(setup.checked.value.isEmpty)
        #expect(setup.safari.log.value.isEmpty)
    }

    @Test("without Accessibility, Safari isn't touched")
    func noAccessibility() async {
        let setup = Setup()
        setup.safari.trusted = false
        await #expect(throws: WebAppMakingError.accessibilityDenied) { try await setup.make("play.qobuz.com") }
        #expect(setup.safari.log.value == ["trusted"])
    }

    @Test("Safari not opening the address, not loading the page, or without its Add to Dock, is an error, each its own; the tab it opened is closed, so a try again leaves none (K4-3 of 11-11)")
    func safariFails() async {
        let notOpening = Setup()
        notOpening.safari.opens = false
        await #expect(throws: WebAppMakingError.browserFailed("Safari couldn't open https://play.qobuz.com")) {
            try await notOpening.make("play.qobuz.com")
        }
        let notLoading = Setup()
        notLoading.safari.loads = false
        notLoading.safari.pages.withLock { $0 = [URL(string: "https://play.qobuz.com/")!] }
        await #expect(throws: WebAppMakingError.browserFailed("the page didn't load in Safari")) { try await notLoading.make("play.qobuz.com") }
        #expect(notLoading.safari.log.value.prefix(4) == ["trusted", "front tab", "open https://play.qobuz.com", "wait"])
        #expect(notLoading.safari.log.value.last == "close tab 1")
        let noAddToDock = Setup()
        noAddToDock.safari.addsToDock = false
        await #expect(throws: WebAppMakingError.browserFailed("Safari's Add to Dock wasn't available")) {
            try await noAddToDock.make("play.qobuz.com")
        }
        #expect(noAddToDock.steps.value.suffix(2) == [.adding, .dialog(frame: nil)])
        #expect(noAddToDock.safari.log.value.last == "close tab 1")
    }

    @Test("a page that doesn't load, with the user's own tab of the site still in front, leaves that tab open: only a tab this add opened is closed (the diff review's R6)")
    func failedLoadSparesUsersTab() async {
        let setup = Setup()
        setup.safari.loads = false
        setup.safari.pages.withLock { $0 = [URL(string: "https://play.qobuz.com/")!] }
        setup.safari.frontTabPage.withLock { $0 = 0 } // the user's tab, still in front
        await #expect(throws: WebAppMakingError.browserFailed("the page didn't load in Safari")) { try await setup.make("play.qobuz.com") }
        #expect(!setup.safari.log.value.contains { $0.hasPrefix("close tab") })
    }

    @Test("a site that asks first, answered by going to the user's own tab of the site, then Add to Dock not available: only the tab this add opened is asked to close, left open while not in front, never the user's (W-3 of 1.4.2's review)")
    func failedAddSparesUsersTabGoneTo() async {
        let setup = Setup()
        setup.safari.pages.withLock {
            $0 = [URL(string: "https://consent.qobuz.com/m?continue=https://play.qobuz.com")!,
                  URL(string: "https://play.qobuz.com/discover")!]
        }
        setup.safari.addsToDock = false
        setup.safari.frontTabPage.withLock { $0 = 0 } // the user went to their own tab of the site
        await #expect(throws: WebAppMakingError.browserFailed("Safari's Add to Dock wasn't available")) {
            try await setup.make("play.qobuz.com")
        }
        // Only the opened tab asked to close, which Safari leaves open while it isn't in front.
        #expect(setup.safari.log.value.filter { $0.hasPrefix("close tab") || $0.hasPrefix("left tab") } == ["left tab 1"])
    }

    @Test("a failed add whose loaded page is the user's own tab (Safari left it in front) closes no tab (P-4 of 1.4.2's review)")
    func failedAddSparesUsersLoadedTab() async {
        let setup = Setup()
        setup.safari.pages.withLock { $0 = [URL(string: "https://play.qobuz.com/")!] }
        setup.safari.loadedPage = 0
        setup.safari.addsToDock = false
        await #expect(throws: WebAppMakingError.browserFailed("Safari's Add to Dock wasn't available")) {
            try await setup.make("play.qobuz.com")
        }
        #expect(!setup.safari.log.value.contains { $0.hasPrefix("close tab") })
    }

    @Test("while a site asks first, the user goes to another tab of theirs on the site (not the one in front before the add): a failed add asks only the tab it opened to close (left open, not in front), never that one (F2 of 1.4.2's review)")
    func failedAddSparesUsersOtherTab() async {
        let setup = Setup()
        setup.safari.pages.withLock {
            $0 = [URL(string: "https://consent.qobuz.com/m?continue=https://play.qobuz.com")!,
                  URL(string: "https://play.qobuz.com/discover")!]
        }
        setup.safari.addsToDock = false
        setup.safari.frontTabPage.withLock { $0 = 5 } // another tab of the user's, of the site
        await #expect(throws: WebAppMakingError.browserFailed("Safari's Add to Dock wasn't available")) {
            try await setup.make("play.qobuz.com")
        }
        #expect(setup.safari.log.value.filter { $0.hasPrefix("close tab") || $0.hasPrefix("left tab") } == ["left tab 1"])
    }

    @Test("the user's tab of the site, alone in its window before the add (no tab bar until the add's tab opens there), is still the user's: a page that doesn't load, or a failed add Safari left on that tab, closes no tab (C-1 of 1.4.3's review)",
          arguments: [true, false])
    func usersTabAloneSpared(_ loads: Bool) async {
        let setup = Setup()
        setup.safari.usersTabAlone = true
        setup.safari.pages.withLock { $0 = [URL(string: "https://play.qobuz.com/")!] }
        setup.safari.frontTabPage.withLock { $0 = 0 } // the user went back to their tab
        if loads {
            setup.safari.loadedPage = 0
            setup.safari.addsToDock = false
            await #expect(throws: WebAppMakingError.browserFailed("Safari's Add to Dock wasn't available")) {
                try await setup.make("play.qobuz.com")
            }
        } else {
            setup.safari.loads = false
            await #expect(throws: WebAppMakingError.browserFailed("the page didn't load in Safari")) { try await setup.make("play.qobuz.com") }
        }
        #expect(!setup.safari.log.value.contains { $0.hasPrefix("close tab") })
    }

    @Test("with the user's tab alone in its window before the add, a failed add still closes the tab it opened, in front (C-1 of 1.4.3's review: the user's tab read without a button never matches another by its window alone)")
    func usersTabAloneAddsTabClosed() async {
        let setup = Setup()
        setup.safari.usersTabAlone = true
        setup.safari.pages.withLock { $0 = [URL(string: "https://play.qobuz.com/")!] }
        setup.safari.addsToDock = false
        await #expect(throws: WebAppMakingError.browserFailed("Safari's Add to Dock wasn't available")) {
            try await setup.make("play.qobuz.com")
        }
        #expect(setup.safari.log.value.filter { $0.hasPrefix("close tab") || $0.hasPrefix("left tab") } == ["close tab 1"])
    }

    @Test("the user's tab of the site, alone in its window before the add, its page replaced (a link followed) while the add's page loads: cancelled or not loaded, no tab is closed, the add's left open too, as the two can't be told apart (C-5 of 1.4.4's review)",
          arguments: [0, 1], [false, true])
    func usersTabAloneReplacedPageSpared(front: Int, cancelled: Bool) async {
        let setup = Setup()
        setup.safari.usersTabAlone = true
        setup.safari.usersPageReplaced = true
        setup.safari.pages.withLock { $0 = [URL(string: "https://play.qobuz.com/")!] }
        setup.safari.frontTabPage.withLock { $0 = front } // 0: the user went back to their tab
        if cancelled {
            setup.safari.holdsPage = true
            let task = Task { try await setup.make("play.qobuz.com") }
            await TestWait.until { setup.safari.log.value.contains("wait") }
            task.cancel()
            await #expect(throws: CancellationError.self) { try await task.value }
        } else {
            setup.safari.loads = false
            await #expect(throws: WebAppMakingError.browserFailed("the page didn't load in Safari")) { try await setup.make("play.qobuz.com") }
        }
        #expect(!setup.safari.log.value.contains { $0.hasPrefix("close tab") })
    }

    @Test("Safari's dialog closed without adding: back to Add to Dock, whose next click opens it again")
    func closedWithoutAdding() async throws {
        let setup = Setup()
        setup.safari.adds.withLock { $0 = [false, true] }
        setup.safari.onAdd = { [installed = setup.installed] in installed.append(Self.made) }
        let start = setup.clock.now
        let made = try await setup.make("play.qobuz.com")
        #expect(setup.clicks.value == 2)
        #expect(setup.safari.log.value.filter { $0.hasPrefix("add ") }.count == 2)
        #expect(setup.steps.value == [.checked, .opened, .readyToAdd(site: "play.qobuz.com"), .adding, .dialog(frame: FakeSafari.dialogFrame), .dialog(frame: nil), .notAdded,
                                      .readyToAdd(site: "play.qobuz.com"), .adding, .dialog(frame: FakeSafari.dialogFrame), .dialog(frame: nil), .made(made)])
        #expect(setup.clock.now.timeIntervalSince(start) >= SafariWebAppMaker.appearTimeout)
    }

    @Test("a web app that comes after AutoHush stopped waiting is taken at the next Add to Dock: the dialog isn't opened again")
    func comesLate() async throws {
        let setup = Setup()
        setup.safari.adds.withLock { $0 = [false] }
        setup.onClick.withLock { onClick in
            onClick = { [installed = setup.installed] click in if click == 2 { installed.append(Self.made) } }
        }
        let made = try await setup.make("play.qobuz.com")
        #expect(made.bundleID == Self.made.bundleID)
        #expect(setup.safari.log.value.filter { $0.hasPrefix("add ") }.count == 1)
        #expect(setup.steps.value.suffix(3) == [.notAdded, .readyToAdd(site: "play.qobuz.com"), .made(made)])
    }

    @Test("a web app knows the website it opens, with or without www")
    func opens() {
        #expect(Self.existing.opens(URL(string: "https://music.youtube.com/watch?v=1")!))
        #expect(Self.existing.opens(URL(string: "https://www.music.youtube.com")!))
        #expect(!Self.existing.opens(URL(string: "https://youtube.com")!))
    }
}
