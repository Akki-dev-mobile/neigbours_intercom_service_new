import UIKit
import JitsiMeetSDK
import flutter_callkit_incoming

/// Native host VC that owns a single `JitsiMeetView` instance. Keeping Jitsi
/// inside our own container avoids lifecycle churn from the SDK-provided
/// `JitsiMeetViewController` and gives us a clear close path.
final class CallHostViewController: UIViewController, JitsiMeetViewDelegate {
    private let room: String
    private let metadata: PendingAcceptedCall?
    private var jitsiView: JitsiMeetView?
    private var didRequestClose = false
    private var didNotifyOwner = false
    private var hasJoined = false
    private var callKitConnectedSent = false
    private var callKitEndedSent = false

    /// Notifies the owner (CallManager) that the call finished or was closed.
    var onCallEnded: (() -> Void)?

    init(room: String, metadata: PendingAcceptedCall?) {
        self.room = room
        self.metadata = metadata
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
        isModalInPresentation = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        guard !hasJoined else {
            print("🚫 Already joined")
            return
        }
        hasJoined = true

        view.backgroundColor = .black

        let jitsi = JitsiMeetView(frame: view.bounds)
        jitsi.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        jitsi.delegate = self
        view.addSubview(jitsi)
        jitsiView = jitsi

        let options = JitsiMeetConferenceOptions.fromBuilder { builder in
            builder.serverURL = URL(string: "https://collab.cubeone.in")
            builder.room = room
            builder.audioMuted = false
            builder.videoMuted = true
            builder.setFeatureFlag("prejoinpage.enabled", withValue: false)
            builder.setFeatureFlag("invite.enabled", withValue: false)
            builder.setFeatureFlag("enableSaveLogs", withValue: false)
            builder.setFeatureFlag("enableClosePage", withValue: false)
            builder.setFeatureFlag("disableDeepLinking", withValue: true)
        }

        jitsi.join(options)
    }

    // MARK: - JitsiMeetViewDelegate
    func conferenceJoined(_ data: [AnyHashable: Any]!) {
        print("✅ [CallHost] conferenceJoined \(String(describing: data))")
        notifyCallKitConnected()
    }

    func conferenceTerminated(_ data: [AnyHashable: Any]!) {
        print("🛑 [CallHost] conferenceTerminated \(String(describing: data))")
        close(reason: "conferenceTerminated")
    }

    func ready(toClose data: [AnyHashable: Any]!) {
        print("📴 [CallHost] readyToClose \(String(describing: data))")
        close(reason: "readyToClose")
    }

    /// Invoked by CallManager when Flutter asks to end the call.
    func requestEndFromManager() {
        close(reason: "managerEnd", hangUp: true)
    }

    private func close(reason: String, hangUp: Bool = false) {
        guard !didRequestClose else { return }
        didRequestClose = true

        if hangUp {
            jitsiView?.hangUp()
        }

        notifyCallKitEnded()

        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.dismiss(animated: true) { [weak self] in
                self?.notifyOwnerIfNeeded()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.notifyOwnerIfNeeded()
            }
        }
    }


    private func callkitData() -> flutter_callkit_incoming.Data? {
        guard let meta = metadata else { return nil }
        let uuid = meta.callkitUUID.isEmpty ? meta.callId : meta.callkitUUID
        let data = flutter_callkit_incoming.Data(
            id: uuid,
            nameCaller: meta.callerName,
            handle: meta.callerPhone,
            type: meta.callType.lowercased() == "video" ? 1 : 0
        )
        data.extra = [
            "call_id": meta.callId,
            "meeting_id": meta.meetingId,
            "jitsi_url": meta.jitsiUrl,
            "call_type": meta.callType,
            "caller_name": meta.callerName,
            "caller_phone": meta.callerPhone
        ] as NSDictionary
        return data
    }

    private func notifyCallKitConnected() {
        guard !callKitConnectedSent, let data = callkitData() else { return }
        callKitConnectedSent = true
        SwiftFlutterCallkitIncomingPlugin.sharedInstance?.connectedCall(data)
        if let appDelegate = UIApplication.shared.delegate as? AppDelegate {
            appDelegate.fulfillPendingAcceptIfNeeded()
        }
    }

    private func notifyCallKitEnded() {
        guard !callKitEndedSent, let data = callkitData() else { return }
        callKitEndedSent = true
        var extras = data.extra as? [String: Any] ?? [:]
        extras["action"] = "call_ended"
        extras["force_end"] = true
        data.extra = extras as NSDictionary
        SwiftFlutterCallkitIncomingPlugin.sharedInstance?.endCall(data)
        if let appDelegate = UIApplication.shared.delegate as? AppDelegate {
            appDelegate.fulfillPendingAcceptIfNeeded()
        }
    }

    private func notifyOwnerIfNeeded() {
        guard !didNotifyOwner else { return }
        didNotifyOwner = true
        onCallEnded?()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        print("🧹 Force cleanup Jitsi")
        jitsiView?.leave()
        jitsiView?.removeFromSuperview()
        jitsiView = nil
    }

    deinit {
        notifyOwnerIfNeeded()
        print("🧹 [CallHost] deinit")
    }
}
