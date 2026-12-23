import AppKit
import Foundation
import Testing
@testable import ScriptablePlayers
import AutoHushTestSupport
import PlayersTestSupport

@Suite("ScriptSetup", .appleEventCoercions)
struct ScriptSetupTests {
    private func dictionary(_ xml: String) throws -> ScriptingDictionary {
        try #require(ScriptingDictionary.parse(XMLDocument(xmlString: xml)))
    }

    /// Spotify's, cut down: pause and play in its own suite, player state, sound volume.
    private let spotify = """
        <dictionary><suite name="Spotify Suite" code="spfy">
          <command name="pause" code="spfyPaus"/><command name="play" code="spfyPlay"/>
          <command name="playpause" code="spfyPlPs"/>
          <class name="application" code="capp">
            <property name="player state" code="pPlS"/><property name="sound volume" code="pVol"/>
            <property name="current track" code="pTrk"/>
          </class>
          <enumeration name="ePlS" code="ePlS">
            <enumerator name="stopped" code="kPSS"/><enumerator name="playing" code="kPSP"/><enumerator name="paused" code="kPSp"/>
          </enumeration>
        </suite></dictionary>
        """

    /// VLC's, cut down: a play that toggles, a playing flag and a current time.
    private let vlc = """
        <dictionary><suite name="VLC suite" code="VLC ">
          <command name="play" code="VLC play"/><command name="stop" code="VLC stop"/>
          <class-extension extends="application">
            <property name="playing" code="Plng"/><property name="current time" code="pos "/>
          </class-extension>
        </suite></dictionary>
        """

    /// QuickTime Player's, cut down: play and pause act on a document, each with its own `playing`.
    private let quickTime = """
        <dictionary><suite name="QuickTime Player Suite" code="MVWR">
          <command name="play" code="MVWRplay"><direct-parameter type="document"/></command>
          <command name="pause" code="MVWRpaus"><direct-parameter type="document"/></command>
          <class-extension extends="document">
            <property name="playing" code="splg"/>
          </class-extension>
        </suite></dictionary>
        """

    @Test("an app with pause and play in its own suite and a player state: as Spotify's profile")
    func ownSuite() throws {
        let dictionary = try dictionary(spotify)
        #expect(dictionary.suite == "spfy")
        #expect(dictionary.fitsScriptablePlayer)
        let setup = try #require(ScriptSetup(dictionary: dictionary))
        #expect(setup == ScriptSetup(commands: .pauseAndPlay(pause: "spfyPaus", play: "spfyPlay"), state: .playerState, hasVolume: true))
    }

    @Test("an app with only a play that toggles, and a playing flag: toggled from the opposite state; with a playpause and no state, by its other signs")
    func toggles() throws {
        let setup = try #require(ScriptSetup(dictionary: dictionary(vlc)))
        #expect(setup.commands == .toggle("VLC play"))
        #expect(setup.state == .playingFlag(property: "Plng", currentTime: "pos "))
        #expect(!setup.actsOnDocuments)
        #expect(!setup.hasVolume)
        let stateless = try #require(ScriptSetup(dictionary: dictionary("""
            <dictionary><suite name="Jukebox" code="juke"><command name="playpause" code="jukeTogl"/></suite></dictionary>
            """)))
        #expect(stateless.commands == .toggle("jukeTogl"))
        #expect(stateless.state == nil)
    }

    @Test("an app whose play and pause act on a document, each with its own playing: by its documents")
    func documents() throws {
        let dictionary = try dictionary(quickTime)
        #expect(dictionary.playsDocuments)
        #expect(dictionary.documentClass == "docu")
        let setup = try #require(ScriptSetup(dictionary: dictionary))
        #expect(setup.commands == .pauseAndPlay(pause: "MVWRpaus", play: "MVWRplay"))
        #expect(setup.actsOnDocuments)
        #expect(setup.state == .documents(documentClass: "docu", playing: "splg"))
    }

    @Test("two commands or properties of the same name: the same one each time, by code, whatever a dictionary's order")
    func sameNamesByCode() throws {
        let twoSuites = """
            <dictionary><suite name="One" code="aaaa"><command name="play" code="aaaaTogl"/>
              <class-extension extends="application"><property name="playing" code="aPlg"/><property name="current time" code="aTim"/>
              <property name="name of current item" code="aNam"/></class-extension></suite>
            <suite name="Two" code="zzzz"><command name="play" code="zzzzTogl"/>
              <class-extension extends="application"><property name="playing" code="zPlg"/><property name="current time" code="zTim"/>
              <property name="name of current item" code="zNam"/></class-extension></suite></dictionary>
            """
        // Each read kept, so each dictionary keeps an order of its own (Swift's
        // differs from one dictionary to the next).
        let reads = try (0..<50).map { _ in try dictionary(twoSuites) }
        let setups = reads.compactMap(ScriptSetup.init(dictionary:))
        #expect(setups.count == reads.count)
        #expect(setups.allSatisfy { $0.commands == .toggle("aaaaTogl") })
        #expect(setups.allSatisfy { $0.state == .playingFlag(property: "aPlg", currentTime: "aTim") })
        #expect(reads.allSatisfy { $0.currentItemName == "aNam" })
    }

    /// An app in `folder` holding `files` (name: text) in its resources, its Info.plist naming `named`.
    private func app(_ name: String, in folder: URL, named: String? = nil, files: [String: String]) throws -> URL {
        let info = ["CFBundleIdentifier": "com.example.\(name.lowercased())", "OSAScriptingDefinition": named].compactMapValues { $0 }
        return try TestAppBundle.make(in: folder, name: name, info: info, resources: files)
    }

    @Test("an app's dictionary is read from its bundle: the .sdef its Info.plist names")
    func readFromBundle() throws {
        let folder = TemporaryFolder("ScriptSetupTests", create: false)
        // Named without its extension, as many apps name it; the other .sdef isn't read.
        let spotifyApp = try app("Spotify", in: folder.url, named: "Spotify", files: ["Spotify.sdef": spotify, "Other.sdef": vlc])
        let named = ScriptingDictionary.read(appAt: spotifyApp, isRunning: false)
        #expect(named?.suite == "spfy")
        #expect(named.map { $0.hasState && $0.namesItsSong } == true)
        withExtendedLifetime(folder) {}
    }

    @Test("an app's dictionary, none named, is the first in its resources that has one")
    func firstInResources() throws {
        let folder = TemporaryFolder("ScriptSetupTests", create: false)
        let itemNamed = vlc.replacingOccurrences(of: "</class-extension>", with: "<property name=\"name of current item\" code=\"nmci\"/></class-extension>")
        let vlcApp = try app("VLC", in: folder.url, files: ["A.sdef": "<dictionary/>", "B.sdef": itemNamed])
        let found = ScriptingDictionary.read(appAt: vlcApp, isRunning: false)
        #expect(found?.hasState == true) // from its `playing` flag
        #expect(found?.currentItemName == "nmci" && found?.namesItsSong == true)
        withExtendedLifetime(folder) {}
    }

    @Test("an app with only old .scriptSuite files is asked for its dictionary only while it runs")
    func oldScriptSuites() throws {
        let folder = TemporaryFolder("ScriptSetupTests", create: false)
        // Only the running app could say, so nothing is read; running, it's
        // asked, and gives nothing either (there's no program to ask).
        let old = try app("Old", in: folder.url, files: ["Old.scriptSuite": "{}"])
        #expect(ScriptingDictionary.isInBundle(at: old))
        #expect(ScriptingDictionary.read(appAt: old, isRunning: false) == nil)
        #expect(ScriptingDictionary.read(appAt: old, isRunning: true) == nil)
        withExtendedLifetime(folder) {}
    }

    @Test("a running app with only old .scriptSuite files gives its dictionary itself, asked at most for a while; never one that isn't running (R-1 of 12-23)")
    func askedOfTheRunningApp() throws {
        let folder = TemporaryFolder("ScriptSetupTests", create: false)
        let old = try app("Old", in: folder.url, files: ["Old.scriptSuite": "{}"])
        let asked = Locked([URL]())
        let given = Data(spotify.utf8)
        let answers: @Sendable (URL) -> Data? = { url in
            asked.append(url)
            return given
        }
        #expect(ScriptingDictionary.read(appAt: old, isRunning: false, timeout: 10, ask: answers) == nil)
        #expect(asked.value.isEmpty)
        #expect(ScriptingDictionary.read(appAt: old, isRunning: true, timeout: 10, ask: answers)?.suite == "spfy")
        #expect(asked.value == [old])
        // One that never answers reads as having none, after the timeout.
        let end = DispatchSemaphore(value: 0)
        defer { end.signal() }
        #expect(ScriptingDictionary.read(appAt: old, isRunning: true, timeout: 0.05) { _ in
            end.wait()
            return given
        } == nil)
        withExtendedLifetime(folder) {}
    }

    @Test("macOS gives a system app's dictionary, without the developer tools' sdef (R-1 of 12-23)")
    func givenByMacOS() throws {
        let finder = URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")
        let document = try XMLDocument(data: #require(ScriptingDictionary.definition(ofAppAt: finder)), options: [.nodeLoadExternalEntitiesNever])
        #expect(ScriptingDictionary.parse(document)?.commands.isEmpty == false)
    }

    @Test("its state is read where AutoHush reads it: player state only with its three values, else its playing flag, else none; also without commands")
    func stateAsAutoHushReadsIt() throws {
        // A player state of its own values, and a playing flag: the flag.
        let ownValues = try dictionary("""
            <dictionary><suite name="Jukebox" code="juke">
              <command name="pause" code="jukePaus"/><command name="play" code="jukePlay"/>
              <class name="application" code="capp">
                <property name="player state" code="pPlS"/><property name="playing" code="jPlg"/>
              </class>
              <enumeration name="eSta" code="eSta"><enumerator name="spinning" code="jSpn"/></enumeration>
            </suite></dictionary>
            """)
        #expect(ownValues.hasPlayerState && !ownValues.hasStateValues)
        #expect(ScriptSetup.State(dictionary: ownValues) == .playingFlag(property: "jPlg", currentTime: nil))
        #expect(ScriptSetup(dictionary: ownValues)?.state == .playingFlag(property: "jPlg", currentTime: nil))
        #expect(ownValues.hasState)
        // Its own values only: no state AutoHush can read, so none for Player Check either.
        let unreadable = try dictionary("""
            <dictionary><suite name="Jukebox" code="juke">
              <command name="playpause" code="jukeTogl"/>
              <class name="application" code="capp"><property name="player state" code="pPlS"/></class>
              <enumeration name="eSta" code="eSta"><enumerator name="spinning" code="jSpn"/></enumeration>
            </suite></dictionary>
            """)
        #expect(ScriptSetup.State(dictionary: unreadable) == nil)
        #expect(ScriptSetup(dictionary: unreadable)?.state == nil)
        #expect(!unreadable.hasState)
        // A state, and no command: read all the same.
        let stateOnly = try dictionary(spotify.replacingOccurrences(of: #"<command name="pause" code="spfyPaus"/><command name="play" code="spfyPlay"/>"#, with: "")
            .replacingOccurrences(of: #"<command name="playpause" code="spfyPlPs"/>"#, with: ""))
        #expect(ScriptSetup(dictionary: stateOnly) == nil)
        #expect(ScriptSetup.State(dictionary: stateOnly) == .playerState)
    }

    @Test("an app with no play or pause can't be scripted")
    func nothingToPress() throws {
        let dictionary = try dictionary("""
            <dictionary><suite name="Standard" code="core"><command name="open" code="aevtodoc"/></suite></dictionary>
            """)
        #expect(ScriptSetup(dictionary: dictionary) == nil)
    }

    @Test("a setup is kept as it was found")
    func kept() throws {
        let setup = try #require(ScriptSetup(dictionary: dictionary(quickTime)))
        let decoded = try JSONDecoder().decode(ScriptSetup.self, from: JSONEncoder().encode(setup))
        #expect(decoded == setup)
    }

    @Test("its events: the codes read as text, sent to a document when they act on one")
    func events() {
        #expect(ScriptedAppPlayer.code("spfy") == fourCharCode("spfy"))
        let pause = ScriptedAppPlayer.makeCommandEvent("spfyPaus", processIdentifier: 4242)
        #expect(pause.eventClass == fourCharCode("spfy"))
        #expect(pause.eventID == fourCharCode("Paus"))
        #expect(pause.paramDescriptor(forKeyword: ScriptablePlayer.Code.directObject) == nil)

        let named = ScriptedAppPlayer.documentSpecifier("docu", named: "Song.m4a")
        let play = ScriptedAppPlayer.makeCommandEvent("MVWRplay", to: named, processIdentifier: 4242)
        let target = play.paramDescriptor(forKeyword: ScriptablePlayer.Code.directObject)
        #expect(target?.forKeyword(ScriptablePlayer.Code.keyData)?.stringValue == "Song.m4a")
        #expect(target?.forKeyword(ScriptablePlayer.Code.desiredClass)?.typeCodeValue == fourCharCode("docu"))
        let every = ScriptedAppPlayer.documentSpecifier("docu")
        #expect(every.forKeyword(ScriptablePlayer.Code.keyData)?.descriptorType == fourCharCode("abso"))
        // "document 1", the front one, as Player Check plays one when it paused none.
        let front = ScriptedAppPlayer.documentSpecifier("docu", index: 1)
        #expect(front.forKeyword(ScriptablePlayer.Code.keyForm)?.enumCodeValue == fourCharCode("indx"))
        #expect(front.forKeyword(ScriptablePlayer.Code.keyData)?.int32Value == 1)
        #expect(front.forKeyword(ScriptablePlayer.Code.desiredClass)?.typeCodeValue == fourCharCode("docu"))
    }

    @Test("a code is read as an .sdef writes it: \"0x\" and hex digits, else text in Mac Roman; another length is no code")
    func codesAsWritten() {
        #expect(ScriptedAppPlayer.code("0x73706679") == fourCharCode("spfy"))
        #expect(ScriptedAppPlayer.code("ƒpfy") == 0xC470_6679) // ƒ is 0xC4 in Mac Roman
        #expect(ScriptedAppPlayer.code("0x12") == fourCharCode("0x12")) // too short for hex: text
        for notOne in ["spf", "spfyP", "0x737066", "0x7370667G", "日本語x", ""] {
            #expect(ScriptedAppPlayer.code(notOne) == 0, "\(notOne)")
        }
        // A command's 8 bytes, split as bytes: its suite's 4, then its own 4.
        let hex = ScriptedAppPlayer.makeCommandEvent("0x7370667950617573", processIdentifier: 4242)
        #expect(hex.eventClass == fourCharCode("spfy") && hex.eventID == fourCharCode("Paus"))
        let roman = ScriptedAppPlayer.makeCommandEvent("ƒpfyPaus", processIdentifier: 4242)
        #expect(roman.eventClass == 0xC470_6679 && roman.eventID == fourCharCode("Paus"))
    }

    @Test("a dictionary whose codes are written in hex or Mac Roman reads as one in plain text: its suite found by bytes, a code of another length left out")
    func dictionaryCodesAsWritten() throws {
        // Spotify's, its codes in hex.
        let hex = try dictionary("""
            <dictionary><suite name="Spotify Suite" code="0x73706679">
              <command name="pause" code="0x7370667950617573"/><command name="play" code="0x73706679506C6179"/>
              <class name="application" code="0x63617070">
                <property name="player state" code="0x70506C53"/><property name="sound volume" code="0x70566F6C"/>
              </class>
              <enumeration name="ePlS" code="0x65506C53">
                <enumerator name="stopped" code="0x6B505353"/><enumerator name="playing" code="0x6B505350"/>
                <enumerator name="paused" code="0x6B505370"/>
              </enumeration>
            </suite></dictionary>
            """)
        #expect(hex.suite == "spfy" && hex.fitsScriptablePlayer)
        #expect(ScriptSetup(dictionary: hex)
            == ScriptSetup(commands: .pauseAndPlay(pause: "spfyPaus", play: "spfyPlay"), state: .playerState, hasVolume: true))
        // QuickTime Player's, its play and pause in hex: still told which document.
        let documents = try dictionary(quickTime.replacingOccurrences(of: #""MVWRplay""#, with: #""0x4D565752706C6179""#)
            .replacingOccurrences(of: #""MVWRpaus""#, with: #""0x4D56575270617573""#))
        #expect(ScriptSetup(dictionary: documents)?.actsOnDocuments == true)
        #expect(ScriptSetup(dictionary: documents)?.state == .documents(documentClass: "docu", playing: "splg"))

        let roman = try dictionary("""
            <dictionary><suite name="Jukebox" code="ƒuke">
              <command name="pause" code="ƒukePaus"/><command name="play" code="ƒukePlay"/><command name="stop" code="ƒukeStp"/>
            </suite></dictionary>
            """)
        #expect(roman.suite == "ƒuke")
        #expect(roman.commands["ƒukeStp"] == nil) // 7 bytes: no code
        #expect(ScriptSetup(dictionary: roman)?.commands == .pauseAndPlay(pause: "ƒukePaus", play: "ƒukePlay"))
        #expect(ScriptedAppPlayer.makeCommandEvent("ƒukePaus", processIdentifier: 4242).eventClass == 0xC475_6B65)

        // A suite whose bytes hold a line break: two bytes, one character.
        let lineBreak = try dictionary("""
            <dictionary><suite name="Odd" code="0x610D0A62">
              <command name="pause" code="0x610D0A6250617573"/><command name="play" code="0x610D0A62506C6179"/>
            </suite></dictionary>
            """)
        #expect(lineBreak.suite == "a\r\nb")
        #expect(ScriptSetup(dictionary: lineBreak)?.commands == .pauseAndPlay(pause: "a\r\nbPaus", play: "a\r\nbPlay"))
        let pause = ScriptedAppPlayer.makeCommandEvent("a\r\nbPaus", processIdentifier: 4242)
        #expect(pause.eventClass == 0x610D_0A62 && pause.eventID == fourCharCode("Paus"))
    }
}
