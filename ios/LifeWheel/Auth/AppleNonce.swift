import CryptoKit
import Foundation
import Security

/// Nonce for native Sign in with Apple. Apple receives the SHA-256 hash (in the request);
/// Supabase receives the raw value (with the ID token) and checks that the two match.
enum AppleNonce {
    static func random(length: Int = 32) -> String {
        let charset = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz-._")
        var bytes = [UInt8](repeating: 0, count: length)
        let status = SecRandomCopyBytes(kSecRandomDefault, length, &bytes)
        if status != errSecSuccess {
            // Extremely unlikely; fall back to the system random generator.
            return String((0..<length).map { _ in charset.randomElement()! })
        }
        return String(bytes.map { charset[Int($0) % charset.count] })
    }

    static func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
