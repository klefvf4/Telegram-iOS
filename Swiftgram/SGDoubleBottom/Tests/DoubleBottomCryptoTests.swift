import XCTest
@testable import SGDoubleBottom

final class DoubleBottomCryptoTests: XCTestCase {
    private func hexString(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }

    func testSHA256KnownVectors() {
        XCTAssertEqual(
            hexString(DoubleBottomSHA256.hash(Data())),
            "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
        )
        XCTAssertEqual(
            hexString(DoubleBottomSHA256.hash(Data("abc".utf8))),
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        )
        XCTAssertEqual(
            hexString(DoubleBottomSHA256.hash(Data("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq".utf8))),
            "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1"
        )
    }

    func testHMACSHA256RFC4231Vectors() {
        // Test Case 1
        let key1 = Data(repeating: 0x0b, count: 20)
        let data1 = Data("Hi There".utf8)
        XCTAssertEqual(
            hexString(DoubleBottomHMACSHA256.authenticate(key: key1, message: data1)),
            "b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7"
        )

        // Test Case 2
        let key2 = Data("Jefe".utf8)
        let data2 = Data("what do ya want for nothing?".utf8)
        XCTAssertEqual(
            hexString(DoubleBottomHMACSHA256.authenticate(key: key2, message: data2)),
            "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843"
        )
    }

    func testPBKDF2HMACSHA256Vectors() {
        let password = Data("password".utf8)
        let salt = Data("salt".utf8)

        let derived1 = DoubleBottomPBKDF2.deriveKey(
            password: password,
            salt: salt,
            iterations: 1,
            keyLength: 32
        )
        XCTAssertEqual(
            hexString(derived1),
            "120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b"
        )

        let derived2 = DoubleBottomPBKDF2.deriveKey(
            password: password,
            salt: salt,
            iterations: 2,
            keyLength: 32
        )
        XCTAssertEqual(
            hexString(derived2),
            "ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43"
        )
    }

    func testHasherVerifyAndSaltUniqueness() {
        let hasher = PBKDF2PasscodeHasher(iterations: 1_000, keyLength: 32)
        let saltA = hasher.generateSalt(length: 16)
        let saltB = hasher.generateSalt(length: 16)

        XCTAssertEqual(saltA.count, 16)
        XCTAssertNotEqual(saltA, saltB)

        let hash = hasher.hash(passcode: "1112", salt: saltA)
        XCTAssertTrue(hasher.verify(passcode: "1112", salt: saltA, expectedHash: hash))
        XCTAssertFalse(hasher.verify(passcode: "1111", salt: saltA, expectedHash: hash))
        XCTAssertFalse(hasher.verify(passcode: "1112", salt: saltB, expectedHash: hash))
    }

    func testConstantTimeEquals() {
        let a = Data([1, 2, 3, 4])
        let b = Data([1, 2, 3, 4])
        let c = Data([1, 2, 3, 5])
        let d = Data([1, 2, 3])

        XCTAssertTrue(constantTimeEquals(a, b))
        XCTAssertFalse(constantTimeEquals(a, c))
        XCTAssertFalse(constantTimeEquals(a, d))
    }
}
