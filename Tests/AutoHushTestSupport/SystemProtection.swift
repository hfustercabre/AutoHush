import Foundation

/// Whether System Integrity Protection is fully on. macOS holds a program to
/// its launch requirement (`CodeSigner`) fully only then, and most test
/// machines have it off.
package enum SystemProtection {
    package static let isOn: Bool = {
        // csr_get_active_config, in libSystem, has no header in the SDK:
        // it gives what's turned off, nothing when all of it is on.
        typealias Function = @convention(c) (UnsafeMutablePointer<UInt32>) -> Int32
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "csr_get_active_config") else { return false } // RTLD_DEFAULT
        var turnedOff: UInt32 = 0
        return unsafeBitCast(symbol, to: Function.self)(&turnedOff) == 0 && turnedOff == 0
    }()
}
