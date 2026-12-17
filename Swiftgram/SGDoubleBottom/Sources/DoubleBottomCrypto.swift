import Foundation
#if canImport(Security)
import Security
#endif

/// Pure-Swift RFC 6234 SHA-256 implementation so hashing works identically across iOS, macOS, and Linux.
public enum DoubleBottomSHA256 {
    private static let k: [UInt32] = [
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
        0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
        0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
        0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
        0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
        0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
        0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2
    ]

    @inline(__always)
    private static func rotr(_ x: UInt32, _ n: UInt32) -> UInt32 {
        (x >> n) | (x << (32 - n))
    }

    public static func hash(_ data: Data) -> Data {
        var bytes = [UInt8](data)
        let bitLength = UInt64(bytes.count) &* 8

        // Append 0x80 then pad with zeros until length ≡ 56 (mod 64)
        bytes.append(0x80)
        while (bytes.count % 64) != 56 {
            bytes.append(0x00)
        }

        // Append 64-bit big-endian length
        for shift in stride(from: 56, through: 0, by: -8) {
            bytes.append(UInt8((bitLength >> UInt64(shift)) & 0xff))
        }

        var h: [UInt32] = [
            0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
            0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
        ]

        var w = [UInt32](repeating: 0, count: 64)
        var offset = 0
        while offset < bytes.count {
            for i in 0..<16 {
                let base = offset + i * 4
                w[i] = (UInt32(bytes[base]) << 24)
                    | (UInt32(bytes[base + 1]) << 16)
                    | (UInt32(bytes[base + 2]) << 8)
                    | UInt32(bytes[base + 3])
            }
            for i in 16..<64 {
                let s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >> 3)
                let s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >> 10)
                w[i] = w[i - 16] &+ s0 &+ w[i - 7] &+ s1
            }

            var a = h[0]
            var b = h[1]
            var c = h[2]
            var d = h[3]
            var e = h[4]
            var f = h[5]
            var g = h[6]
            var hh = h[7]

            for i in 0..<64 {
                let s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25)
                let ch = (e & f) ^ ((~e) & g)
                let temp1 = hh &+ s1 &+ ch &+ k[i] &+ w[i]
                let s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22)
                let maj = (a & b) ^ (a & c) ^ (b & c)
                let temp2 = s0 &+ maj

                hh = g
                g = f
                f = e
                e = d &+ temp1
                d = c
                c = b
                b = a
                a = temp1 &+ temp2
            }

            h[0] = h[0] &+ a
            h[1] = h[1] &+ b
            h[2] = h[2] &+ c
            h[3] = h[3] &+ d
            h[4] = h[4] &+ e
            h[5] = h[5] &+ f
            h[6] = h[6] &+ g
            h[7] = h[7] &+ hh

            offset += 64
        }

        var digest = Data(capacity: 32)
        for word in h {
            digest.append(UInt8((word >> 24) & 0xff))
            digest.append(UInt8((word >> 16) & 0xff))
            digest.append(UInt8((word >> 8) & 0xff))
            digest.append(UInt8(word & 0xff))
        }
        return digest
    }
}

/// Pure-Swift HMAC-SHA256 implementation.
public enum DoubleBottomHMACSHA256 {
    private static let blockSize = 64

    public static func authenticate(key: Data, message: Data) -> Data {
        var keyBytes = [UInt8](key)
        if keyBytes.count > blockSize {
            keyBytes = [UInt8](DoubleBottomSHA256.hash(key))
        }
        if keyBytes.count < blockSize {
            keyBytes.append(contentsOf: repeatElement(0, count: blockSize - keyBytes.count))
        }

        var oKeyPad = [UInt8](repeating: 0, count: blockSize)
        var iKeyPad = [UInt8](repeating: 0, count: blockSize)
        for i in 0..<blockSize {
            oKeyPad[i] = keyBytes[i] ^ 0x5c
            iKeyPad[i] = keyBytes[i] ^ 0x36
        }

        var innerData = Data(iKeyPad)
        innerData.append(message)
        let innerHash = DoubleBottomSHA256.hash(innerData)

        var outerData = Data(oKeyPad)
        outerData.append(innerHash)
        return DoubleBottomSHA256.hash(outerData)
    }
}

/// Pure-Swift PBKDF2-HMAC-SHA256 key derivation (RFC 2898 / RFC 8018).
public enum DoubleBottomPBKDF2 {
    public static func deriveKey(
        password: Data,
        salt: Data,
        iterations: Int,
        keyLength: Int
    ) -> Data {
        precondition(iterations > 0, "PBKDF2 iterations must be positive")
        precondition(keyLength > 0, "PBKDF2 keyLength must be positive")

        let hashLength = 32
        let blockCount = (keyLength + hashLength - 1) / hashLength
        var derived = Data(capacity: blockCount * hashLength)

        for blockIndex in 1...blockCount {
            var blockSalt = Data(capacity: salt.count + 4)
            blockSalt.append(salt)
            let beIndex = UInt32(blockIndex)
            blockSalt.append(UInt8((beIndex >> 24) & 0xff))
            blockSalt.append(UInt8((beIndex >> 16) & 0xff))
            blockSalt.append(UInt8((beIndex >> 8) & 0xff))
            blockSalt.append(UInt8(beIndex & 0xff))

            var u = [UInt8](DoubleBottomHMACSHA256.authenticate(key: password, message: blockSalt))
            var t = u

            if iterations > 1 {
                for _ in 2...iterations {
                    u = [UInt8](DoubleBottomHMACSHA256.authenticate(key: password, message: Data(u)))
                    for j in 0..<hashLength {
                        t[j] ^= u[j]
                    }
                }
            }
            derived.append(contentsOf: t)
        }

        return derived.prefix(keyLength)
    }
}

/// Constant-time comparison to prevent timing side-channel leaks when comparing passcode hashes.
public func constantTimeEquals(_ lhs: Data, _ rhs: Data) -> Bool {
    guard lhs.count == rhs.count else {
        return false
    }
    var diff: UInt8 = 0
    for (a, b) in zip(lhs, rhs) {
        diff |= (a ^ b)
    }
    return diff == 0
}

/// Abstraction for hashing and verifying Double Bottom passcodes.
public protocol DoubleBottomPasscodeHasher: Sendable {
    func generateSalt(length: Int) -> Data
    func hash(passcode: String, salt: Data) -> Data
    func verify(passcode: String, salt: Data, expectedHash: Data) -> Bool
}

/// Default PBKDF2-HMAC-SHA256 passcode hasher.
public struct PBKDF2PasscodeHasher: DoubleBottomPasscodeHasher {
    public let iterations: Int
    public let keyLength: Int

    public init(iterations: Int = 100_000, keyLength: Int = 32) {
        self.iterations = max(1, iterations)
        self.keyLength = max(16, keyLength)
    }

    public func generateSalt(length: Int = 16) -> Data {
        let count = max(8, length)
        var bytes = [UInt8](repeating: 0, count: count)
        #if canImport(Security)
        let status = SecRandomCopyBytes(kSecRandomDefault, count, &bytes)
        if status == errSecSuccess {
            return Data(bytes)
        }
        #endif
        var rng = SystemRandomNumberGenerator()
        for i in 0..<count {
            bytes[i] = UInt8.random(in: UInt8.min...UInt8.max, using: &rng)
        }
        return Data(bytes)
    }

    public func hash(passcode: String, salt: Data) -> Data {
        let passwordData = Data(passcode.utf8)
        return DoubleBottomPBKDF2.deriveKey(
            password: passwordData,
            salt: salt,
            iterations: self.iterations,
            keyLength: self.keyLength
        )
    }

    public func verify(passcode: String, salt: Data, expectedHash: Data) -> Bool {
        let candidate = self.hash(passcode: passcode, salt: salt)
        return constantTimeEquals(candidate, expectedHash)
    }
}
