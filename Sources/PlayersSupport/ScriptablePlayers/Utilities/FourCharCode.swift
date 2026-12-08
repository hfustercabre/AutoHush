import Foundation

/// Converts a four-character string such as `"core"` to its `OSType` value.
package func fourCharCode(_ string: StaticString) -> OSType {
    precondition(string.utf8CodeUnitCount == 4, "four-char codes have exactly four bytes")
    return string.withUTF8Buffer { bytes in
        bytes.reduce(0) { ($0 << 8) | OSType($1) }
    }
}
