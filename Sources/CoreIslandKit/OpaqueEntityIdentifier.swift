import Foundation

public enum OpaqueEntityIdentifier {
    /// Produces a semantic UES noun coordinate from opaque entropy. The bytes
    /// carry no name, email, hardware serial, or other identifying content.
    public static func make(namespace: String, entropy: [UInt8]) -> String {
        precondition(!namespace.isEmpty)
        precondition(entropy.count >= 16)
        return "\(namespace).id.h" + entropy.map { String(format: "%02x", $0) }.joined()
    }

    public static func generate(namespace: String) -> String {
        var generator = SystemRandomNumberGenerator()
        let entropy = (0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
        return make(namespace: namespace, entropy: entropy)
    }
}
