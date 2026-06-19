import Foundation
import JitsiMeetSDK
import UIKit

class CallManager: NSObject {
    static let shared = CallManager()

    private override init() {}

    private var hostVC: CallHostViewController?
    private var isCallActive = false
    var activeMetadata: PendingAcceptedCall?

    func startCall(room: String, from presenter: UIViewController) {
        if isCallActive {
            print("❌ Call already active")
            return
        }

        if hostVC != nil {
            print("❌ Host VC already exists")
            return
        }

        guard presenter.presentedViewController == nil else {
            print("❌ Something already presented, blocking call")
            return
        }

        let vc = CallHostViewController(room: room, metadata: activeMetadata)
        vc.onCallEnded = { [weak self] in
            self?.finishCallIfNeeded()
        }
        hostVC = vc
        isCallActive = true

        presenter.present(vc, animated: true)
    }

    func endCall() {
        guard isCallActive else { return }

        hostVC?.requestEndFromManager()
        // Cleanup happens from the host VC callback once dismissal completes.
    }

    private func finishCallIfNeeded() {
        guard isCallActive else {
            hostVC = nil
            activeMetadata = nil
            return
        }
        isCallActive = false
        hostVC = nil
        activeMetadata = nil
    }

    static func topViewController(from root: UIViewController?) -> UIViewController? {
        var current = root
        while let presented = current?.presentedViewController {
            current = presented
        }
        return current
    }
}
