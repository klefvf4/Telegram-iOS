import Foundation

/// Controls how biometric authentication (Face ID / Touch ID) behaves when Double Bottom is configured.
public enum DoubleBottomBiometricsPolicy: Codable, Equatable, Sendable {
    /// Disable biometric unlock while Double Bottom is active so the user must enter a passcode.
    case disableWhenConfigured
    /// Biometric unlock opens a specific restricted profile instead of full access.
    case openRestrictedProfile(UUID)
    /// Biometric unlock grants full access (least strict).
    case openFullAccess
}

/// Controls how a Double Bottom profile filters accounts and chats.
public enum DoubleBottomFilterMode: String, Codable, Equatable, Sendable {
    /// Only explicitly listed accounts and chats are visible (allow-list).
    case allowList
    /// All accounts and chats are visible except those explicitly marked hidden (hide-list, Postufgram style).
    case hideList
}

/// A single Double Bottom profile bound to its own passcode and account/chat filter rules.
public struct DoubleBottomProfile: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var name: String
    public var passcodeHash: Data
    public var salt: Data
    public var filterMode: DoubleBottomFilterMode
    public var allowedAccountIds: Set<Int64>
    public var allowedChatIdsByAccount: [Int64: Set<Int64>]
    public var hiddenAccountIds: Set<Int64>
    public var hiddenChatIdsByAccount: [Int64: Set<Int64>]

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case passcodeHash
        case salt
        case filterMode
        case allowedAccountIds
        case allowedChatIdsByAccount
        case hiddenAccountIds
        case hiddenChatIdsByAccount
    }

    public init(
        id: UUID = UUID(),
        name: String,
        passcodeHash: Data,
        salt: Data,
        filterMode: DoubleBottomFilterMode = .allowList,
        allowedAccountIds: Set<Int64> = [],
        allowedChatIdsByAccount: [Int64: Set<Int64>] = [:],
        hiddenAccountIds: Set<Int64> = [],
        hiddenChatIdsByAccount: [Int64: Set<Int64>] = [:]
    ) {
        self.id = id
        self.name = name
        self.passcodeHash = passcodeHash
        self.salt = salt
        self.filterMode = filterMode
        self.allowedAccountIds = allowedAccountIds
        self.allowedChatIdsByAccount = allowedChatIdsByAccount
        self.hiddenAccountIds = hiddenAccountIds
        self.hiddenChatIdsByAccount = hiddenChatIdsByAccount
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(UUID.self, forKey: .id)
        self.name = try container.decode(String.self, forKey: .name)
        self.passcodeHash = try container.decode(Data.self, forKey: .passcodeHash)
        self.salt = try container.decode(Data.self, forKey: .salt)
        self.filterMode = try container.decodeIfPresent(DoubleBottomFilterMode.self, forKey: .filterMode) ?? .allowList
        self.allowedAccountIds = try container.decodeIfPresent(Set<Int64>.self, forKey: .allowedAccountIds) ?? []
        self.allowedChatIdsByAccount = try container.decodeIfPresent([Int64: Set<Int64>].self, forKey: .allowedChatIdsByAccount) ?? [:]
        self.hiddenAccountIds = try container.decodeIfPresent(Set<Int64>.self, forKey: .hiddenAccountIds) ?? []
        self.hiddenChatIdsByAccount = try container.decodeIfPresent([Int64: Set<Int64>].self, forKey: .hiddenChatIdsByAccount) ?? [:]
    }
}

/// Persisted Double Bottom configuration stored securely (e.g. in Keychain).
public struct DoubleBottomConfig: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public var version: Int
    public var isEnabled: Bool
    public var profiles: [DoubleBottomProfile]
    public var biometricsPolicy: DoubleBottomBiometricsPolicy

    public init(
        version: Int = DoubleBottomConfig.currentVersion,
        isEnabled: Bool = false,
        profiles: [DoubleBottomProfile] = [],
        biometricsPolicy: DoubleBottomBiometricsPolicy = .disableWhenConfigured
    ) {
        self.version = version
        self.isEnabled = isEnabled
        self.profiles = profiles
        self.biometricsPolicy = biometricsPolicy
    }

    public static let empty = DoubleBottomConfig()
}

/// Current in-memory access mode of the application session.
public enum DoubleBottomMode: Equatable, Sendable {
    case locked
    case fullAccess
    case restricted(DoubleBottomProfile)
}

/// Errors thrown during Double Bottom configuration or passcode management.
public enum DoubleBottomError: Error, Equatable, Sendable {
    case emptyPasscode
    case duplicatePasscode
    case matchesPrimaryPasscode
    case profileNotFound(UUID)
    case storageFailure(String)
}
