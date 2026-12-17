import Foundation
#if canImport(Security)
import Security
#endif

/// Persistence abstraction for Double Bottom configuration.
public protocol DoubleBottomStorage: AnyObject {
    func load() throws -> DoubleBottomConfig?
    func save(_ config: DoubleBottomConfig) throws
    func delete() throws
}

/// Thread-safe in-memory storage backed by JSON encoding, ideal for unit tests.
public final class InMemoryDoubleBottomStorage: DoubleBottomStorage {
    private let lock = NSLock()
    private var encodedData: Data?
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(initialConfig: DoubleBottomConfig? = nil) {
        if let initialConfig {
            self.encodedData = try? self.encoder.encode(initialConfig)
        }
    }

    public func load() throws -> DoubleBottomConfig? {
        self.lock.lock()
        defer { self.lock.unlock() }
        guard let encodedData else {
            return nil
        }
        return try self.decoder.decode(DoubleBottomConfig.self, from: encodedData)
    }

    public func save(_ config: DoubleBottomConfig) throws {
        self.lock.lock()
        defer { self.lock.unlock() }
        self.encodedData = try self.encoder.encode(config)
    }

    public func delete() throws {
        self.lock.lock()
        defer { self.lock.unlock() }
        self.encodedData = nil
    }
}

#if canImport(Security)
/// Keychain-backed storage for iOS/macOS production builds.
public final class KeychainDoubleBottomStorage: DoubleBottomStorage {
    private let service: String
    private let account: String
    private let accessGroup: String?
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(
        service: String = "org.swiftgram.double-bottom",
        account: String = "config.v1",
        accessGroup: String? = nil
    ) {
        self.service = service
        self.account = account
        self.accessGroup = accessGroup
    }

    private func baseQuery() -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: self.service,
            kSecAttrAccount as String: self.account
        ]
        if let accessGroup = self.accessGroup {
            query[kSecAttrAccessGroup as String] = accessGroup
        }
        return query
    }

    public func load() throws -> DoubleBottomConfig? {
        var query = self.baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess else {
            throw DoubleBottomError.storageFailure("Keychain read failed with OSStatus \(status)")
        }
        guard let data = item as? Data else {
            throw DoubleBottomError.storageFailure("Keychain item is not Data")
        }
        return try self.decoder.decode(DoubleBottomConfig.self, from: data)
    }

    public func save(_ config: DoubleBottomConfig) throws {
        let data = try self.encoder.encode(config)
        let query = self.baseQuery()

        let attributesToUpdate: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]

        let updateStatus = SecItemUpdate(query as CFDictionary, attributesToUpdate as CFDictionary)
        if updateStatus == errSecSuccess {
            return
        }
        if updateStatus != errSecItemNotFound {
            throw DoubleBottomError.storageFailure("Keychain update failed with OSStatus \(updateStatus)")
        }

        var addQuery = query
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly

        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        guard addStatus == errSecSuccess else {
            throw DoubleBottomError.storageFailure("Keychain write failed with OSStatus \(addStatus)")
        }
    }

    public func delete() throws {
        let status = SecItemDelete(self.baseQuery() as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw DoubleBottomError.storageFailure("Keychain delete failed with OSStatus \(status)")
        }
    }
}
#endif
