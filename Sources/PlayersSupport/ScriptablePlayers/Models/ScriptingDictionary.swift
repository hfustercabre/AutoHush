import AppKit
import Carbon
import Foundation
import os
import AutoHushKit

/// An app's AppleScript dictionary, as Player Check reads it: its commands,
/// the application's properties, its enumerators, and how it acts on its
/// documents. What a player set up from a check is controlled with
/// (`ScriptSetup`), for an app without a profile of its own.
package struct ScriptingDictionary: Equatable, Sendable {
    /// Each command's name by its code ("spfyPaus": "pause").
    package var commands: [String: String] = [:]
    /// The application's own properties, by code: an app's state is read
    /// there only (QuickTime Player's `playing` is each document's).
    package var properties: [String: String] = [:]
    var enumerators: Set<String> = []
    /// The commands that must be told which document to act on (QuickTime
    /// Player's play and pause: "play document 1"), by code.
    var documentCommands: Set<String> = []
    /// The document class's code, and its `playing` property's (QuickTime
    /// Player: "docu", "play").
    var documentClass: String?
    var documentPlaying: String?

    init() {}

    /// The app's own suite, which holds both pause and play ("spfy").
    package var suite: String? {
        // By bytes: a command's code is its suite's 4, then its own 4.
        func suites(holding event: String) -> Set<String> {
            Set(commands.keys.compactMap { code -> String? in
                guard let bytes = ScriptedAppPlayer.codeBytes(code, count: 8),
                      bytes.suffix(4).elementsEqual(event.utf8) else { return nil }
                return String(bytes: bytes.prefix(4), encoding: .macOSRoman)
            })
        }
        return suites(holding: "Paus").intersection(suites(holding: "Play")).sorted().first
    }
    /// A `player state` (pPlS), as Spotify's and Music's.
    package var hasPlayerState: Bool { properties["pPlS"] != nil }
    /// `player state`'s values: stopped, playing, paused.
    package var hasStateValues: Bool { enumerators.isSuperset(of: ["kPSS", "kPSP", "kPSp"]) }
    /// Played and paused through its documents, each with its own `playing`
    /// (QuickTime Player): it plays while one does.
    package var playsDocuments: Bool {
        documentClass != nil && documentPlaying != nil
            && ["pause", "play"].allSatisfy { commandCode($0).map(documentCommands.contains) == true }
    }
    /// Whether its state can be read by script, as AutoHush reads it
    /// (`ScriptSetup.State`): `player state` with its three values, a
    /// `playing` flag, or its documents'.
    package var hasState: Bool { ScriptSetup.State(dictionary: self) != nil }
    /// A `sound volume` (pVol), 0–100, so it can fade.
    package var hasVolume: Bool { properties["pVol"] != nil }
    /// A `current track` (pTrk) with a name: what it plays, by script.
    package var hasCurrentTrack: Bool { properties["pTrk"] != nil }
    /// Else a property of its own naming it (VLC's `name of current item`).
    package var currentItemName: String? { propertyCode(named: "name of current item") }
    /// Whether it says by script what it plays.
    package var namesItsSong: Bool { hasCurrentTrack || currentItemName != nil }
    /// What a `ScriptablePlayerProfile` needs: pause and play in its own
    /// suite, and `player state` with its three values.
    package var fitsScriptablePlayer: Bool { suite != nil && hasPlayerState && hasStateValues }

    /// A command's code ("spfyPaus") by its name: the app's own suite's
    /// first, as ScriptablePlayers sends it.
    func commandCode(_ name: String) -> String? {
        let codes = commands.filter { $0.value.lowercased() == name.lowercased() }.keys.sorted()
        return codes.first { $0.hasPrefix(suite ?? "????") } ?? codes.first
    }

    /// A property's code by its name: the first in order when two share it,
    /// so it's the same each time (a dictionary's order isn't).
    func propertyCode(named name: String) -> String? {
        properties.filter { $0.value == name }.keys.min()
    }

    // MARK: - Reading it

    /// How long a running app may take to give its dictionary.
    static let askTimeout: TimeInterval = 10

    /// The dictionary of the app at `url`: the .sdef its Info.plist names,
    /// else one in its resources, read as it is; else, while the app runs
    /// (asked for it, macOS would open it, and AutoHush never launches an
    /// app), as macOS makes one from its aete or old .scriptSuite files
    /// (`definition(ofAppAt:)`). `nil` when it has none.
    package static func read(appAt url: URL, isRunning: Bool) -> ScriptingDictionary? {
        read(appAt: url, isRunning: isRunning, timeout: askTimeout, ask: definition(ofAppAt:))
    }

    /// `read(appAt:isRunning:)`, waiting `timeout` for `ask`, which gives a
    /// running app's dictionary: tests stand in for them.
    static func read(appAt url: URL, isRunning: Bool, timeout: TimeInterval,
                     ask: @escaping @Sendable (URL) -> Data?) -> ScriptingDictionary? {
        let bundle = Bundle(url: url)
        let named = (bundle?.object(forInfoDictionaryKey: "OSAScriptingDefinition") as? String).flatMap { name in
            bundle?.url(forResource: name, withExtension: nil)
                ?? bundle?.url(forResource: (name as NSString).deletingPathExtension, withExtension: "sdef")
        }
        let resources = url.appendingPathComponent("Contents/Resources")
        let inResources = ((try? FileManager.default.contentsOfDirectory(atPath: resources.path)) ?? [])
            .filter { $0.hasSuffix(".sdef") }.sorted().map { resources.appendingPathComponent($0) }
        for file in [named].compactMap({ $0 }) + inResources {
            if let document = try? XMLDocument(contentsOf: file, options: [.nodeLoadExternalEntitiesNever]),
               let found = parse(document) {
                return found
            }
        }
        guard isRunning else { return nil }
        // Asked of the running app, which may be busy: at most `timeout`,
        // then it reads as having no dictionary (its answer, if it comes, is
        // dropped). A thread of its own, as the call can't be cut short.
        let answer = OSAllocatedUnfairLock<Data?>(initialState: nil), answered = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInitiated).async {
            let data = ask(url)
            answer.withLock { $0 = data }
            answered.signal()
        }
        guard answered.wait(timeout: .now() + timeout) == .success, let data = answer.withLock({ $0 }),
              let document = try? XMLDocument(data: data, options: [.nodeLoadExternalEntitiesNever]) else { return nil }
        return parse(document)
    }

    /// The dictionary macOS gives for the app at `url`, as .sdef XML: what
    /// the `sdef` tool prints, without the tool, a stub that shows macOS's
    /// "install the command line developer tools" window on a Mac without
    /// them (R-1 of the 2026-12-23 full check).
    static func definition(ofAppAt url: URL) -> Data? {
        var data: Unmanaged<CFData>?
        guard OSACopyScriptingDefinitionFromURL(url as CFURL, 0, &data) == noErr else { return nil }
        return data?.takeRetainedValue() as Data?
    }

    /// Whether the bundle carries a dictionary: an .sdef (named by its
    /// Info.plist, or in its resources) or the older .scriptSuite files
    /// (VLC's). Without one, only the running app could give one.
    package static func isInBundle(at url: URL) -> Bool {
        if Bundle(url: url)?.object(forInfoDictionaryKey: "OSAScriptingDefinition") != nil { return true }
        let resources = (try? FileManager.default.contentsOfDirectory(atPath: url.appendingPathComponent("Contents/Resources").path)) ?? []
        return resources.contains { $0.hasSuffix(".sdef") || $0.hasSuffix(".scriptSuite") }
    }

    /// A code as an .sdef writes it, `count` bytes long, as its text in Mac
    /// Roman ("0x73706679": "spfy"), so it reads the same however it's
    /// written; `nil` when it isn't one (`ScriptedAppPlayer.codeBytes`).
    static func code(_ written: String, count: Int = 4) -> String? {
        ScriptedAppPlayer.codeBytes(written, count: count).flatMap { String(bytes: $0, encoding: .macOSRoman) }
    }

    /// The commands, properties and enumerators of a dictionary's XML; `nil`
    /// with neither commands nor properties. A code that isn't one is left out.
    static func parse(_ document: XMLDocument) -> ScriptingDictionary? {
        var dictionary = ScriptingDictionary()
        func attributes(_ xpath: String, count: Int = 4) -> [(code: String, name: String)] {
            ((try? document.nodes(forXPath: xpath)) ?? []).compactMap { node in
                guard let element = node as? XMLElement,
                      let code = element.attribute(forName: "code")?.stringValue.flatMap({ Self.code($0, count: count) })
                else { return nil }
                return (code, element.attribute(forName: "name")?.stringValue ?? "")
            }
        }
        for (code, name) in attributes("//command", count: 8) { dictionary.commands[code] = name }
        for (code, name) in attributes("//class[@name='application']/property | //class-extension[@extends='application']/property") {
            dictionary.properties[code] = name
        }
        dictionary.enumerators = Set(attributes("//enumerator").map(\.code))
        // A command whose direct parameter, not optional, is a document.
        for node in (try? document.nodes(forXPath: "//command[direct-parameter]")) ?? [] {
            guard let command = node as? XMLElement,
                  let code = command.attribute(forName: "code")?.stringValue.flatMap({ Self.code($0, count: 8) }),
                  let parameter = command.elements(forName: "direct-parameter").first,
                  parameter.attribute(forName: "optional")?.stringValue != "yes" else { continue }
            let types = [parameter.attribute(forName: "type")?.stringValue]
                + parameter.elements(forName: "type").map { $0.attribute(forName: "type")?.stringValue }
            if types.contains("document") { dictionary.documentCommands.insert(code) }
        }
        // An .sdef read as it is may only extend `document` (QuickTime Player's):
        // the class comes from Cocoa's standard suite, which it includes, as "docu".
        dictionary.documentClass = attributes("//class[@name='document']").first?.code
            ?? (((try? document.nodes(forXPath: "//class-extension[@extends='document']")) ?? []).isEmpty ? nil : "docu")
        dictionary.documentPlaying = attributes("//class[@name='document']/property[@name='playing']"
            + " | //class-extension[@extends='document']/property[@name='playing']").first?.code
        return dictionary.commands.isEmpty && dictionary.properties.isEmpty ? nil : dictionary
    }
}
