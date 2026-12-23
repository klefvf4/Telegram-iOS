import Foundation
import UIKit
import SwiftSignalKit
import TelegramCore
import AccountContext
import SGDoubleBottom

func presentDoubleBottomSettings(context: AccountContext) {
    let controller = SGDoubleBottomSettingsViewController(context: context)
    let navigationController = UINavigationController(rootViewController: controller)
    presentTopViewController(navigationController)
}

private func peerDisplayTitle(_ peer: EnginePeer) -> String {
    switch peer {
    case let .user(user):
        let parts = [user.firstName, user.lastName].compactMap { $0 }.filter { !$0.isEmpty }
        if !parts.isEmpty {
            return parts.joined(separator: " ")
        }
        return user.addressName ?? "User \(peer.id.toInt64())"
    case let .legacyGroup(group):
        return group.title
    case let .channel(channel):
        return channel.title
    case let .community(community):
        return community.title
    case .secretChat:
        return "Secret Chat \(peer.id.toInt64())"
    }
}

private func presentTopViewController(_ controller: UIViewController) {
    let keyWindow = UIApplication.shared.connectedScenes
        .compactMap { $0 as? UIWindowScene }
        .flatMap { $0.windows }
        .first { $0.isKeyWindow }
    var top = keyWindow?.rootViewController
    while let presented = top?.presentedViewController {
        top = presented
    }
    top?.present(controller, animated: true)
}

private final class SGDoubleBottomSettingsViewController: UITableViewController {
    private let context: AccountContext
    private let accountsDisposable = MetaDisposable()
    private var accounts: [AccountWithInfo] = []

    init(context: AccountContext) {
        self.context = context
        super.init(style: .insetGrouped)
        self.title = "Double Bottom"
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        self.accountsDisposable.dispose()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .done,
            target: self,
            action: #selector(self.donePressed)
        )
        self.loadAccounts()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        self.tableView.reloadData()
    }

    private func loadAccounts() {
        let signal = self.context.sharedContext.activeAccountsWithInfo
            |> take(1)
            |> deliverOnMainQueue
        self.accountsDisposable.set(signal.start(next: { [weak self] _, accounts in
            self?.accounts = accounts
            self?.tableView.reloadData()
        }))
    }

    @objc private func donePressed() {
        self.dismiss(animated: true)
    }

    private var activeProfile: DoubleBottomProfile? {
        DoubleBottomSessionManager.shared.currentConfig.profiles.first
    }

    override func numberOfSections(in tableView: UITableView) -> Int {
        return self.activeProfile != nil ? 4 : 3
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0:
            return "Passcode & Status"
        case 1:
            return "Hide Accounts (when decoy code entered)"
        case 2:
            return "Hide Chats by Account"
        default:
            return nil
        }
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        if section == 0 {
            return "Unlocking with your primary passcode shows everything. Unlocking with the decoy passcode hides all checked accounts and chats."
        }
        return nil
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0:
            return 2
        case 1:
            return max(1, self.accounts.count)
        case 2:
            return max(1, self.accounts.count)
        case 3:
            return 1
        default:
            return 0
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let config = DoubleBottomSessionManager.shared.currentConfig
        let profile = self.activeProfile

        switch indexPath.section {
        case 0:
            if indexPath.row == 0 {
                let cell = tableView.dequeueReusableCell(withIdentifier: "ToggleCell")
                    ?? UITableViewCell(style: .default, reuseIdentifier: "ToggleCell")
                cell.textLabel?.text = "Enable Double Bottom"
                cell.selectionStyle = .none
                let toggle = UISwitch()
                toggle.isOn = config.isEnabled && profile != nil
                toggle.addTarget(self, action: #selector(self.enableSwitchChanged(_:)), for: .valueChanged)
                cell.accessoryView = toggle
                return cell
            } else {
                let cell = tableView.dequeueReusableCell(withIdentifier: "ValueCell")
                    ?? UITableViewCell(style: .value1, reuseIdentifier: "ValueCell")
                cell.textLabel?.text = "Decoy Passcode"
                cell.detailTextLabel?.text = profile != nil ? "Set" : "Not set"
                cell.accessoryType = .disclosureIndicator
                return cell
            }
        case 1:
            let cell = tableView.dequeueReusableCell(withIdentifier: "AccountCheckCell")
                ?? UITableViewCell(style: .subtitle, reuseIdentifier: "AccountCheckCell")
            guard indexPath.row < self.accounts.count else {
                cell.textLabel?.text = "Loading accounts..."
                cell.detailTextLabel?.text = nil
                cell.accessoryType = .none
                cell.selectionStyle = .none
                return cell
            }
            let accountInfo = self.accounts[indexPath.row]
            let accountId = accountInfo.account.peerId.toInt64()
            let isHidden = profile?.hiddenAccountIds.contains(accountId) ?? false
            cell.textLabel?.text = peerDisplayTitle(accountInfo.peer)
            cell.detailTextLabel?.text = isHidden ? "Hidden under decoy passcode" : "Visible"
            cell.accessoryType = isHidden ? .checkmark : .none
            cell.selectionStyle = .default
            return cell
        case 2:
            let cell = tableView.dequeueReusableCell(withIdentifier: "AccountChatsCell")
                ?? UITableViewCell(style: .value1, reuseIdentifier: "AccountChatsCell")
            guard indexPath.row < self.accounts.count else {
                cell.textLabel?.text = "Loading accounts..."
                cell.detailTextLabel?.text = nil
                cell.accessoryType = .none
                cell.selectionStyle = .none
                return cell
            }
            let accountInfo = self.accounts[indexPath.row]
            let accountId = accountInfo.account.peerId.toInt64()
            let hiddenCount = profile?.hiddenChatIdsByAccount[accountId]?.count ?? 0
            cell.textLabel?.text = peerDisplayTitle(accountInfo.peer)
            cell.detailTextLabel?.text = hiddenCount > 0 ? "\(hiddenCount) hidden" : "None"
            cell.accessoryType = .disclosureIndicator
            cell.selectionStyle = .default
            return cell
        default:
            let cell = tableView.dequeueReusableCell(withIdentifier: "DangerCell")
                ?? UITableViewCell(style: .default, reuseIdentifier: "DangerCell")
            cell.textLabel?.text = "Remove Double Bottom"
            cell.textLabel?.textColor = .systemRed
            cell.textLabel?.textAlignment = .center
            return cell
        }
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)

        switch indexPath.section {
        case 0:
            if indexPath.row == 1 {
                self.promptPasscode(completion: nil)
            }
        case 1:
            guard indexPath.row < self.accounts.count else { return }
            let accountId = self.accounts[indexPath.row].account.peerId.toInt64()
            self.ensureProfile { [weak self] profile in
                var hidden = profile.hiddenAccountIds
                if hidden.contains(accountId) {
                    hidden.remove(accountId)
                } else {
                    hidden.insert(accountId)
                }
                let _ = try? DoubleBottomSessionManager.shared.updateProfile(
                    id: profile.id,
                    filterMode: .hideList,
                    hiddenAccountIds: hidden
                )
                DoubleBottomSessionManager.shared.activateFullAccess()
                self?.tableView.reloadData()
            }
        case 2:
            guard indexPath.row < self.accounts.count else { return }
            let accountInfo = self.accounts[indexPath.row]
            self.ensureProfile { [weak self] profile in
                let picker = SGDoubleBottomChatPickerViewController(
                    accountInfo: accountInfo,
                    profileId: profile.id
                )
                self?.navigationController?.pushViewController(picker, animated: true)
            }
        case 3:
            for profile in DoubleBottomSessionManager.shared.currentConfig.profiles {
                let _ = try? DoubleBottomSessionManager.shared.removeProfile(id: profile.id)
            }
            DoubleBottomSessionManager.shared.activateFullAccess()
            self.tableView.reloadData()
        default:
            break
        }
    }

    @objc private func enableSwitchChanged(_ sender: UISwitch) {
        if sender.isOn {
            if self.activeProfile != nil {
                let _ = try? DoubleBottomSessionManager.shared.setEnabled(true)
                DoubleBottomSessionManager.shared.activateFullAccess()
            } else {
                sender.setOn(false, animated: true)
                self.promptPasscode { [weak self] created in
                    if created != nil {
                        self?.tableView.reloadData()
                    }
                }
            }
        } else {
            let _ = try? DoubleBottomSessionManager.shared.setEnabled(false)
            DoubleBottomSessionManager.shared.activateFullAccess()
        }
    }

    private func ensureProfile(completion: @escaping (DoubleBottomProfile) -> Void) {
        if let profile = self.activeProfile {
            completion(profile)
            return
        }
        self.promptPasscode { created in
            if let created {
                completion(created)
            }
        }
    }

    private func promptPasscode(completion: ((DoubleBottomProfile?) -> Void)?) {
        let existing = self.activeProfile
        let alert = UIAlertController(
            title: existing == nil ? "Set Decoy Passcode" : "Change Decoy Passcode",
            message: "Enter a passcode (e.g. 1112) different from your primary passcode.",
            preferredStyle: .alert
        )
        alert.addTextField { tf in
            tf.placeholder = "Decoy passcode"
            tf.isSecureTextEntry = true
            tf.keyboardType = .numberPad
        }
        alert.addAction(UIAlertAction(title: "Save", style: .default) { [weak self] _ in
            let code = alert.textFields?.first?.text ?? ""
            do {
                let saved: DoubleBottomProfile
                if let existing {
                    saved = try DoubleBottomSessionManager.shared.setProfilePasscode(id: existing.id, newPasscode: code)
                } else {
                    saved = try DoubleBottomSessionManager.shared.addProfile(
                        name: "DoubleBottom",
                        passcode: code,
                        filterMode: .hideList
                    )
                }
                DoubleBottomSessionManager.shared.activateFullAccess()
                self?.tableView.reloadData()
                completion?(saved)
            } catch {
                self?.showError(error)
                completion?(nil)
            }
        })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in
            completion?(nil)
        })
        self.present(alert, animated: true)
    }

    private func showError(_ error: Error) {
        let message: String
        if let dbError = error as? DoubleBottomError {
            switch dbError {
            case .emptyPasscode:
                message = "Passcode cannot be empty."
            case .matchesPrimaryPasscode:
                message = "Decoy passcode cannot match your primary passcode."
            case .duplicatePasscode:
                message = "This passcode is already in use."
            case .profileNotFound:
                message = "Profile not found."
            case let .storageFailure(reason):
                message = reason
            }
        } else {
            message = "\(error)"
        }
        let alert = UIAlertController(title: "Double Bottom", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        self.present(alert, animated: true)
    }
}

private final class SGDoubleBottomChatPickerViewController: UITableViewController, UISearchResultsUpdating {
    private let accountInfo: AccountWithInfo
    private let profileId: UUID
    private let chatsDisposable = MetaDisposable()
    private let searchController = UISearchController(searchResultsController: nil)

    private var allPeers: [EnginePeer] = []
    private var filteredPeers: [EnginePeer] = []
    private var isLoading = true

    init(accountInfo: AccountWithInfo, profileId: UUID) {
        self.accountInfo = accountInfo
        self.profileId = profileId
        super.init(style: .insetGrouped)
        self.title = peerDisplayTitle(accountInfo.peer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        self.chatsDisposable.dispose()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.searchController.searchResultsUpdater = self
        self.searchController.obscuresBackgroundDuringPresentation = false
        self.searchController.searchBar.placeholder = "Search chats"
        self.navigationItem.searchController = self.searchController
        self.definesPresentationContext = true
        self.loadChats()
    }

    private func loadChats() {
        let engine = TelegramEngine(account: self.accountInfo.account)
        let rootPeers = engine.messages.chatListPeers(group: .root, filterPredicate: nil, count: 200)
        let archivePeers = engine.messages.chatListPeers(group: .archive, filterPredicate: nil, count: 200)
        let signal = combineLatest(rootPeers, archivePeers)
            |> take(1)
            |> deliverOnMainQueue
        self.chatsDisposable.set(signal.start(next: { [weak self] rootResult, archiveResult in
            guard let self else { return }
            var seen = Set<Int64>()
            var combined: [EnginePeer] = []
            for peer in rootResult.0 + archiveResult.0 {
                let id = peer.id.toInt64()
                if !seen.contains(id) {
                    seen.insert(id)
                    combined.append(peer)
                }
            }
            self.allPeers = combined
            self.isLoading = false
            self.applyFilter()
        }))
    }

    func updateSearchResults(for searchController: UISearchController) {
        self.applyFilter()
    }

    private func applyFilter() {
        let query = self.searchController.searchBar.text?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        if query.isEmpty {
            self.filteredPeers = self.allPeers
        } else {
            self.filteredPeers = self.allPeers.filter { peerDisplayTitle($0).lowercased().contains(query) }
        }
        self.tableView.reloadData()
    }

    private var currentHiddenChatIds: Set<Int64> {
        let accountId = self.accountInfo.account.peerId.toInt64()
        let profile = DoubleBottomSessionManager.shared.currentConfig.profiles.first(where: { $0.id == self.profileId })
        return profile?.hiddenChatIdsByAccount[accountId] ?? []
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return "Tap chats to hide under decoy passcode"
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if self.isLoading || self.filteredPeers.isEmpty {
            return 1
        }
        return self.filteredPeers.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "ChatCell")
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: "ChatCell")

        if self.isLoading {
            cell.textLabel?.text = "Loading chats..."
            cell.detailTextLabel?.text = nil
            cell.accessoryType = .none
            cell.selectionStyle = .none
            return cell
        }

        if self.filteredPeers.isEmpty {
            cell.textLabel?.text = "No chats found"
            cell.detailTextLabel?.text = nil
            cell.accessoryType = .none
            cell.selectionStyle = .none
            return cell
        }

        let peer = self.filteredPeers[indexPath.row]
        let peerId = peer.id.toInt64()
        let isHidden = self.currentHiddenChatIds.contains(peerId)
        cell.textLabel?.text = peerDisplayTitle(peer)
        cell.detailTextLabel?.text = isHidden ? "Hidden" : "Visible"
        cell.accessoryType = isHidden ? .checkmark : .none
        cell.selectionStyle = .default
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard !self.isLoading, indexPath.row < self.filteredPeers.count else { return }

        let accountId = self.accountInfo.account.peerId.toInt64()
        let peerId = self.filteredPeers[indexPath.row].id.toInt64()
        guard let profile = DoubleBottomSessionManager.shared.currentConfig.profiles.first(where: { $0.id == self.profileId }) else {
            return
        }

        var chatMap = profile.hiddenChatIdsByAccount
        var set = chatMap[accountId] ?? []
        if set.contains(peerId) {
            set.remove(peerId)
        } else {
            set.insert(peerId)
        }
        chatMap[accountId] = set

        let _ = try? DoubleBottomSessionManager.shared.updateProfile(
            id: profile.id,
            filterMode: .hideList,
            hiddenChatIdsByAccount: chatMap
        )
        DoubleBottomSessionManager.shared.activateFullAccess()
        tableView.reloadRows(at: [indexPath], with: .automatic)
    }
}
