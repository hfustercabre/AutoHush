import AppKit
import Foundation

// ScriptedAppPlayer: its Apple events, from the codes its dictionary gave
// as text ("spfyPaus", "docu"), as AutoHush's ScriptablePlayer builds its own.
// Player Check sends its events with these too, so a check's AppleScript is
// AutoHush's.
extension ScriptedAppPlayer {
    typealias Code = ScriptablePlayer.Code

    /// A code read from a dictionary at run time as a number ("spfy" →
    /// 0x73706679): `fourCharCode` takes only literals. 0 when it isn't
    /// one (`codeBytes`).
    package static func code(_ text: String) -> OSType {
        number(codeBytes(text) ?? [])
    }

    /// A dictionary's code as its `count` bytes (4; a command's 8, its
    /// suite's then its own), as an .sdef writes one: "0x" and their hex
    /// digits ("0x73706679"), else text in Mac Roman ("spfy"). `nil` when
    /// it's neither, or another length.
    static func codeBytes(_ text: String, count: Int = 4) -> [UInt8]? {
        let digits = text.dropFirst(2)
        if text.hasPrefix("0x"), digits.count == count * 2, digits.allSatisfy({ $0.isASCII && $0.isHexDigit }),
           let value = UInt64(digits, radix: 16) {
            return (0..<count).reversed().map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }
        }
        guard let bytes = text.data(using: .macOSRoman), bytes.count == count else { return nil }
        return Array(bytes)
    }

    /// Bytes as a number, the first the highest.
    private static func number(_ bytes: some Sequence<UInt8>) -> OSType {
        bytes.reduce(0) { ($0 << 8) | OSType($1) }
    }

    /// The command `code` (suite, then command: "spfyPaus"), told which
    /// document to act on when `target` names one.
    package static func makeCommandEvent(_ code: String, to target: NSAppleEventDescriptor? = nil,
                                 processIdentifier pid: pid_t) -> NSAppleEventDescriptor {
        // Split by bytes, not characters: it may be written in hex.
        let bytes = codeBytes(code, count: 8) ?? []
        let event = ScriptablePlayer.makeCommandEvent(suite: number(bytes.prefix(4)), number(bytes.dropFirst(4)),
                                                      processIdentifier: pid)
        if let target { event.setParam(target, forKeyword: Code.directObject) }
        return event
    }

    /// `get` of what `specifier` names (a document's property).
    package static func makeGetDataEvent(_ specifier: NSAppleEventDescriptor, processIdentifier pid: pid_t) -> NSAppleEventDescriptor {
        ScriptablePlayer.makeGetDataEvent(specifier, processIdentifier: pid)
    }

    /// `set` of what `specifier` names (a document's property) to `value`.
    static func makeSetDataEvent(_ specifier: NSAppleEventDescriptor, to value: NSAppleEventDescriptor,
                                 processIdentifier pid: pid_t) -> NSAppleEventDescriptor {
        ScriptablePlayer.makeSetDataEvent(specifier, to: value, processIdentifier: pid)
    }

    /// The object specifier for the app's documents of class `documentClass`:
    /// the one named `name`, else the one at `index` (1: the front one, as
    /// AppleScript's "document 1"), else every one (both nil).
    package static func documentSpecifier(_ documentClass: String, named name: String? = nil, index: Int? = nil) -> NSAppleEventDescriptor {
        let record = NSAppleEventDescriptor.record()
        let specifier = record.coerce(toDescriptorType: Code.objectSpecifier) ?? record
        specifier.setDescriptor(NSAppleEventDescriptor(typeCode: code(documentClass)), forKeyword: Code.desiredClass)
        specifier.setDescriptor(NSAppleEventDescriptor.null(), forKeyword: Code.container)
        if let name {
            specifier.setDescriptor(NSAppleEventDescriptor(enumCode: code("name")), forKeyword: Code.keyForm)
            specifier.setDescriptor(NSAppleEventDescriptor(string: name), forKeyword: Code.keyData)
        } else if let index {
            specifier.setDescriptor(NSAppleEventDescriptor(enumCode: code("indx")), forKeyword: Code.keyForm)
            specifier.setDescriptor(NSAppleEventDescriptor(int32: Int32(index)), forKeyword: Code.keyData)
        } else {
            specifier.setDescriptor(NSAppleEventDescriptor(enumCode: code("indx")), forKeyword: Code.keyForm)
            var all = code("all ")
            specifier.setDescriptor(NSAppleEventDescriptor(descriptorType: code("abso"), bytes: &all, length: 4)!, forKeyword: Code.keyData)
        }
        return specifier
    }

    /// The object specifier for the property `property` of `container`.
    package static func propertySpecifier(_ property: String, of container: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        ScriptablePlayer.propertySpecifier(code(property), of: container)
    }
}
