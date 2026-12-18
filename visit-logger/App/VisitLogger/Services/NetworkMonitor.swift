import Foundation
import Network

/// Watches the phone's real connection with NWPathMonitor.
final class NetworkMonitor: @unchecked Sendable {
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "NetworkMonitor")
    private let lock = NSLock()
    private var _isOnline = true

    /// Called on the main queue whenever online/offline flips.
    var onChange: ((Bool) -> Void)?

    var isOnline: Bool {
        lock.lock(); defer { lock.unlock() }
        return _isOnline
    }

    func start() {
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            let online = path.status == .satisfied
            self.lock.lock()
            let changed = online != self._isOnline
            self._isOnline = online
            self.lock.unlock()
            if changed {
                DispatchQueue.main.async { self.onChange?(online) }
            }
        }
        monitor.start(queue: queue)
    }
}
