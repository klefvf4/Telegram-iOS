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

/// A single Double Bottom profile bound to its own passcode and whitelist of accounts/chats.
public struct DoubleBottomProfile: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var name: String
    public var passcodeHash: Data
    public var salt: Data
    public var allowedAccountIds: Set<Int64>
    public var allowedChatIdsByAccount: [Int64: Set<Int64>]

    public init(
        id: UUID = UUID(),
        name: String,
        passcodeHash: Data,
        salt: Data,
        allowedAccountIds: Set<Int64>,
        allowedChatIdsByAccount: [Int64: Set<Int64>]
    ) {
        self.id = id
        self.name = name
        self.passcodeHash = passcodeHash
        self.salt = salt
        self.allowedAccountIds = allowedAccountIds
        self.allowedChatIdsByAccount = allowedChatIdsByAccount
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
