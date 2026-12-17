import Foundation
import SwiftSignalKit

/// SwiftSignalKit adapter so TelegramUI / SharedAccountContext / ChatListUI can reactively subscribe to DoubleBottomMode.
public final class SGDoubleBottomSignalBridge {
    public static let shared = SGDoubleBottomSignalBridge(manager: .shared)

    private let manager: DoubleBottomSessionManager
    private let modePromise: ValuePromise<DoubleBottomMode>
    private var observerId: UUID?

    public var modeSignal: Signal<DoubleBottomMode, NoError> {
        self.modePromise.get()
    }

    public init(manager: DoubleBottomSessionManager) {
        self.manager = manager
        self.modePromise = ValuePromise(manager.currentMode, ignoreRepeated: true)
        self.observerId = manager.addObserver { [weak self] mode in
            self?.modePromise.set(mode)
        }
    }

    deinit {
        if let observerId = self.observerId {
            self.manager.removeObserver(observerId)
        }
    }
}
