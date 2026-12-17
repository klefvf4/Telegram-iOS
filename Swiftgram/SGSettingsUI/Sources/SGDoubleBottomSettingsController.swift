import Foundation
import UIKit
import AccountContext
import SGDoubleBottom

func presentDoubleBottomSettings(context: AccountContext) {
    let currentAccountId = context.account.peerId.toInt64()
    let config = DoubleBottomSessionManager.shared.currentConfig
    let statusText = config.isEnabled
        ? "Active (\(config.profiles.count) profile(s)).\nCurrent Account ID: \(currentAccountId)"
        : "Disabled.\nCurrent Account ID: \(currentAccountId)"

    let alert = UIAlertController(
        title: "Double Bottom",
        message: statusText,
        preferredStyle: .alert
    )

    alert.addAction(UIAlertAction(title: "Add / Replace Profile", style: .default) { _ in
        presentAddDoubleBottomProfileAlert(currentAccountId: currentAccountId)
    })

    if !config.profiles.isEmpty {
        let toggleTitle = config.isEnabled ? "Disable Double Bottom" : "Enable Double Bottom"
        alert.addAction(UIAlertAction(title: toggleTitle, style: .default) { _ in
            try? DoubleBottomSessionManager.shared.setEnabled(!config.isEnabled)
        })
        alert.addAction(UIAlertAction(title: "Clear All Profiles", style: .destructive) { _ in
            for profile in config.profiles {
                try? DoubleBottomSessionManager.shared.removeProfile(id: profile.id)
            }
        })
    }

    alert.addAction(UIAlertAction(title: "Close", style: .cancel))
    presentTopUIAlertController(alert)
}

private func presentAddDoubleBottomProfileAlert(currentAccountId: Int64) {
    let alert = UIAlertController(
        title: "New Double Bottom Profile",
        message: "Enter decoy passcode (e.g. 1112), allowed Account IDs, and allowed Chat IDs (comma-separated).",
        preferredStyle: .alert
    )

    alert.addTextField { tf in
        tf.placeholder = "Profile name (e.g. Work)"
        tf.text = "Work"
    }
    alert.addTextField { tf in
        tf.placeholder = "Decoy passcode (e.g. 1112)"
        tf.isSecureTextEntry = true
    }
    alert.addTextField { tf in
        tf.placeholder = "Allowed Account IDs (comma-separated)"
        tf.text = "\(currentAccountId)"
    }
    alert.addTextField { tf in
        tf.placeholder = "Allowed Chat Peer IDs (comma-separated)"
    }

    alert.addAction(UIAlertAction(title: "Save", style: .default) { _ in
        let name = alert.textFields?[0].text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Work"
        let passcode = alert.textFields?[1].text ?? ""
        let accountIds = parseInt64Set(alert.textFields?[2].text)
        let chatIds = parseInt64Set(alert.textFields?[3].text)

        var chatMap: [Int64: Set<Int64>] = [:]
        for accId in accountIds {
            chatMap[accId] = chatIds
        }

        do {
            _ = try DoubleBottomSessionManager.shared.addProfile(
                name: name.isEmpty ? "Work" : name,
                passcode: passcode,
                allowedAccountIds: accountIds,
                allowedChatIdsByAccount: chatMap
            )
            DoubleBottomSessionManager.shared.activateFullAccess()
        } catch {
            let errAlert = UIAlertController(
                title: "Double Bottom Error",
                message: "\(error)",
                preferredStyle: .alert
            )
            errAlert.addAction(UIAlertAction(title: "OK", style: .default))
            presentTopUIAlertController(errAlert)
        }
    })

    alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
    presentTopUIAlertController(alert)
}

private func parseInt64Set(_ raw: String?) -> Set<Int64> {
    guard let raw else { return [] }
    let parts = raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    return Set(parts.compactMap { Int64($0) })
}

private func presentTopUIAlertController(_ controller: UIAlertController) {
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
