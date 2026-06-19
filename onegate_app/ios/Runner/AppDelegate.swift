import UIKit
import CallKit
import AVFAudio
import AVFoundation
import Foundation
import PushKit
import Flutter
import flutter_callkit_incoming
import CryptoKit

private let kColdStartVoIPPrefs = "cold_start_voip_accept"
private let kColdStartAction = "action"
private let kColdStartCallId = "call_id"
private let kColdStartMeetingId = "meeting_id"
private let kColdStartJitsiUrl = "jitsi_url"
private let kColdStartCallType = "call_type"
private let kColdStartTs = "ts"
private let kColdStartTtlSeconds: TimeInterval = 300

final class IncomingCallGuard {
    static let shared = IncomingCallGuard()

    private var activeCalls = Set<String>()
    private var callTimestamps: [String: Date] = [:]
    private let queue = DispatchQueue(label: "incoming.call.guard")
    private let ttl: TimeInterval = 300

    func shouldPresent(callId: String) -> Bool {
        return queue.sync {
            let now = Date()
            callTimestamps = callTimestamps.filter { now.timeIntervalSince($0.value) <= ttl }
            activeCalls = Set(callTimestamps.keys)
            if activeCalls.contains(callId) {
                return false
            }
            activeCalls.insert(callId)
            callTimestamps[callId] = now
            return true
        }
    }

    func clear(callId: String) {
        queue.sync {
            activeCalls.remove(callId)
            callTimestamps.removeValue(forKey: callId)
        }
    }
}

struct PendingAcceptedCall {
    let callId: String
    let meetingId: String
    let jitsiUrl: String
    let callType: String
    let callerName: String
    let callerPhone: String
    let callkitUUID: String
}

@main
@objc class AppDelegate: FlutterAppDelegate, PKPushRegistryDelegate, CallkitIncomingAppDelegate {

    private var voipRegistry: PKPushRegistry?
    private var voipPushChannel: FlutterMethodChannel?
    private var nativeCallChannel: FlutterMethodChannel?
    private let audioSession = AVAudioSession.sharedInstance()
    private var pendingAcceptedCall: PendingAcceptedCall?
    var pendingAcceptAction: CXAnswerCallAction?

    override func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        print("🧭 [new_one_app] AppDelegate.didFinishLaunchingWithOptions")
        GeneratedPluginRegistrant.register(with: self)

        // PushKit VoIP – required for incoming call wake-up when device is locked/off
        let mainQueue = DispatchQueue.main
        let registry = PKPushRegistry(queue: mainQueue)
        registry.delegate = self
        registry.desiredPushTypes = [.voIP]
        voipRegistry = registry

        if #available(iOS 10.0, *) {
            UNUserNotificationCenter.current().delegate = self as UNUserNotificationCenterDelegate
        }

        let result = super.application(application, didFinishLaunchingWithOptions: launchOptions)
        application.registerForRemoteNotifications()

        if let controller = window?.rootViewController as? FlutterViewController {
            let channel = FlutterMethodChannel(
                name: "com.oneapp/call_events",
                binaryMessenger: controller.binaryMessenger
            )
            channel.setMethodCallHandler { [weak self] call, result in
                self?.handleCallEventsMethod(call, result: result)
            }

            voipPushChannel = FlutterMethodChannel(
                name: "com.oneapp/voip_push_channel",
                binaryMessenger: controller.binaryMessenger
            )

            let guardChannel = FlutterMethodChannel(
                name: "com.oneapp/call_guard",
                binaryMessenger: controller.binaryMessenger
            )
            guardChannel.setMethodCallHandler { call, result in
                switch call.method {
                case "tryStart":
                    let args = call.arguments as? [String: Any]
                    let callId = (args?["callId"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    let ok = IncomingCallGuard.shared.shouldPresent(callId: callId)
                    result(ok)
                case "clear":
                    let args = call.arguments as? [String: Any]
                    let callId = (args?["callId"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                    if let id = callId, !id.isEmpty {
                        IncomingCallGuard.shared.clear(callId: id)
                    }
                    result(true)
                default:
                    result(FlutterMethodNotImplemented)
                }
            }

            let nativeCallChannel = FlutterMethodChannel(
                name: "com.oneapp/native_call",
                binaryMessenger: controller.binaryMessenger
            )

            nativeCallChannel.setMethodCallHandler { [weak self] call, result in
                guard let self = self else {
                    result(FlutterError(
                        code: "native_call_unavailable",
                        message: "AppDelegate deallocated",
                        details: nil
                    ))
                    return
                }

                switch call.method {
                case "startCall":
                    guard let room = call.arguments as? String, !room.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                        result(FlutterError(
                            code: "invalid_room",
                            message: "startCall expects a non-empty room String",
                            details: nil
                        ))
                        return
                    }
                    if let topVC = self.getTopViewController() {
                        CallManager.shared.startCall(room: room, from: topVC)
                        result(true)
                    } else {
                        result(FlutterError(
                            code: "no_root_vc",
                            message: "Unable to resolve top view controller",
                            details: nil
                        ))
                    }
                case "endCall":
                    CallManager.shared.endCall()
                    result(true)
                default:
                    result(FlutterMethodNotImplemented)
                }
            }

            self.nativeCallChannel = nativeCallChannel
        }

        return result
    }

    // MARK: - com.oneapp/call_events method channel
    private func handleCallEventsMethod(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "getAndClearColdStartCall":
            let payload = Self.getAndClearColdStartVoIPPayload()
            result(payload)
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    static func saveColdStartVoIPPayload(
        action: String,
        callId: String,
        meetingId: String?,
        jitsiUrl: String?,
        callType: String?,
        callerName: String?,
        callerPhone: String?
    ) {
        let prefs = UserDefaults.standard
        prefs.set(action, forKey: kColdStartAction)
        prefs.set(callId, forKey: kColdStartCallId)
        prefs.set(meetingId ?? "", forKey: kColdStartMeetingId)
        prefs.set(jitsiUrl ?? "", forKey: kColdStartJitsiUrl)
        prefs.set(callType ?? "video", forKey: kColdStartCallType)
        prefs.set(callerName ?? "", forKey: "caller_name")
        prefs.set(callerPhone ?? "", forKey: "caller_phone")
        prefs.set(Date().timeIntervalSince1970, forKey: kColdStartTs)
        prefs.synchronize()
    }

    static func getAndClearColdStartVoIPPayload() -> [String: Any]? {
        let prefs = UserDefaults.standard
        let ts = prefs.double(forKey: kColdStartTs)
        guard ts > 0, Date().timeIntervalSince1970 - ts <= kColdStartTtlSeconds else {
            clearColdStartVoIPPayload()
            return nil
        }
        let action = prefs.string(forKey: kColdStartAction)
        let callId = prefs.string(forKey: kColdStartCallId)
        guard let a = action, !a.isEmpty, let c = callId, !c.isEmpty else {
            clearColdStartVoIPPayload()
            return nil
        }
        let payload: [String: Any] = [
            "action": a,
            "call_id": c,
            "meeting_id": prefs.string(forKey: kColdStartMeetingId) ?? "",
            "jitsi_url": prefs.string(forKey: kColdStartJitsiUrl) ?? "",
            "call_type": prefs.string(forKey: kColdStartCallType) ?? "video",
            "caller_name": prefs.string(forKey: "caller_name") ?? "",
            "caller_phone": prefs.string(forKey: "caller_phone") ?? "",
            "source": "native_cold_start"
        ]
        clearColdStartVoIPPayload()
        return payload
    }

    private static func clearColdStartVoIPPayload() {
        let prefs = UserDefaults.standard
        prefs.removeObject(forKey: kColdStartAction)
        prefs.removeObject(forKey: kColdStartCallId)
        prefs.removeObject(forKey: kColdStartMeetingId)
        prefs.removeObject(forKey: kColdStartJitsiUrl)
        prefs.removeObject(forKey: kColdStartCallType)
        prefs.removeObject(forKey: kColdStartTs)
        prefs.removeObject(forKey: "caller_name")
        prefs.removeObject(forKey: "caller_phone")
        prefs.synchronize()
    }

    override func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let userInfo = notification.request.content.userInfo
        if AppDelegate.isIncomingCallNotification(userInfo) {
            completionHandler([])
            return
        }
        CallkitNotificationManager.shared.userNotificationCenter(
            center,
            willPresent: notification,
            withCompletionHandler: completionHandler
        )
    }

    override func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let categoryId = response.notification.request.content.categoryIdentifier
        let isMissedCallCategory = categoryId == CallkitNotificationManager.MISSED_CALL_CATEGORY
        let isCallbackTap = response.actionIdentifier == CallkitNotificationManager.CALLBACK_ACTION
        let isDefaultOpenTap = response.actionIdentifier == UNNotificationDefaultActionIdentifier

        if isCallbackTap || (isMissedCallCategory && isDefaultOpenTap) {
            var data = response.notification.request.content.userInfo as? [String: Any] ?? [:]
            data["action"] = "call_callback"
            SwiftFlutterCallkitIncomingPlugin.sharedInstance?.sendCallbackEvent(data)
        }
        completionHandler()
    }

    // MARK: - PKPushRegistryDelegate
    func pushRegistry(_ registry: PKPushRegistry, didUpdate credentials: PKPushCredentials, for type: PKPushType) {
        guard type == .voIP else { return }
        let token = credentials.token.map { String(format: "%02x", $0) }.joined()
        SwiftFlutterCallkitIncomingPlugin.sharedInstance?.setDevicePushTokenVoIP(token)
    }

    func pushRegistry(_ registry: PKPushRegistry, didInvalidatePushTokenFor type: PKPushType) {
        SwiftFlutterCallkitIncomingPlugin.sharedInstance?.setDevicePushTokenVoIP("")
    }

    func pushRegistry(
        _ registry: PKPushRegistry,
        didReceiveIncomingPushWith payload: PKPushPayload,
        for type: PKPushType,
        completion: @escaping () -> Void
    ) {
        guard type == .voIP else {
            completion()
            return
        }

        let appState = UIApplication.shared.applicationState
        let isForeground = appState == .active
        let dict = payload.dictionaryPayload
        print("🧭 [new_one_app][PushKit] payload keys=\(dict.keys) action=\(dict[\"action\"] ?? \"\") call_id=\(dict[\"call_id\"] ?? dict[\"id\"] ?? \"\") meeting_id=\(dict[\"meeting_id\"] ?? \"\") jitsi_url=\(dict[\"jitsi_url\"] ?? \"\")")

        if AppDelegate.isCallEndedNotification(dict) {
            let callId = (dict["call_id"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                ?? (dict["id"] as? String)
                ?? ""
            if isForeground {
                var data: [String: Any] = [:]
                for (key, value) in dict {
                    if let keyStr = key as? String {
                        data[keyStr] = value
                    }
                }
                data["source"] = "pushkit_foreground"
                voipPushChannel?.invokeMethod("voipPushReceived", arguments: data)
            } else if !callId.isEmpty {
                IncomingCallGuard.shared.clear(callId: callId)
                endCallkitIfNeeded(payload: dict, callId: callId)
            }
            completion()
            return
        }

        if isForeground {
            var data: [String: Any] = [:]
            for (key, value) in dict {
                if let keyStr = key as? String {
                    data[keyStr] = value
                }
            }
            data["source"] = "pushkit_foreground"
            voipPushChannel?.invokeMethod("voipPushReceived", arguments: data)
            completion()
            return
        }

        let callId = (dict["call_id"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            ?? (dict["id"] as? String)
            ?? UUID().uuidString
        let callerName = dict["caller_name"] as? String ?? "Incoming Call"
        let callerPhone = dict["caller_phone"] as? String ?? ""
        let callTypeRaw = dict["call_type"] as? String ?? "video"

        let extra: [String: Any] = [
            "call_id": dict["call_id"] ?? callId,
            "meeting_id": dict["meeting_id"] ?? "",
            "jitsi_url": dict["jitsi_url"] ?? "",
            "call_type": callTypeRaw,
            "caller_name": callerName,
            "caller_phone": callerPhone,
            "action": dict["action"] ?? "incoming_call"
        ]

        guard IncomingCallGuard.shared.shouldPresent(callId: callId) else {
            completion()
            return
        }

        showCallkitIncoming(callId: callId, payload: extra, fromPushKit: true) {
            completion()
        }
    }

    // MARK: - CallkitIncomingAppDelegate
    func onAccept(_ call: Call, _ action: CXAnswerCallAction) {
        let d = call.data
        let extra = d.extra as? [String: Any] ?? [:]
        let callId = (extra["call_id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            .flatMap { $0.isEmpty ? nil : $0 } ?? d.uuid
        let meetingId = extra["meeting_id"] as? String ?? ""
        let jitsiUrl = extra["jitsi_url"] as? String ?? ""
        let callType = extra["call_type"] as? String ?? "video"
        let callerName = extra["caller_name"] as? String ?? d.nameCaller
        let callerPhone = extra["caller_phone"] as? String ?? d.handle
        let callkitId = callkitUUID(from: callId)

        Self.saveColdStartVoIPPayload(
            action: "call_accepted",
            callId: callId,
            meetingId: meetingId.isEmpty ? nil : meetingId,
            jitsiUrl: jitsiUrl.isEmpty ? nil : jitsiUrl,
            callType: callType,
            callerName: callerName,
            callerPhone: callerPhone
        )

        pendingAcceptedCall = PendingAcceptedCall(
            callId: callId,
            meetingId: meetingId,
            jitsiUrl: jitsiUrl,
            callType: callType,
            callerName: callerName,
            callerPhone: callerPhone,
            callkitUUID: callkitId
        )

        pendingAcceptAction = action
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            self?.fulfillPendingAcceptIfNeeded()
        }
    }

    func onDecline(_ call: Call, _ action: CXEndCallAction) {
        IncomingCallGuard.shared.clear(callId: call.data.uuid)
        pendingAcceptedCall = nil
        pendingAcceptAction = nil
        let d = call.data
        let extra = d.extra as? [String: Any] ?? [:]
        let callId = (extra["call_id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            .flatMap { $0.isEmpty ? nil : $0 } ?? d.uuid
        forwardCallActionToFlutter(
            action: "call_declined",
            callId: callId,
            meetingId: extra["meeting_id"] as? String,
            jitsiUrl: extra["jitsi_url"] as? String,
            callType: extra["call_type"] as? String,
            callerName: extra["caller_name"] as? String,
            callerPhone: extra["caller_phone"] as? String
        )
        action.fulfill()
    }

    func onEnd(_ call: Call, _ action: CXEndCallAction) {
        IncomingCallGuard.shared.clear(callId: call.data.uuid)
        pendingAcceptAction = nil
        CallManager.shared.endCall()
        action.fulfill()
    }

    func onTimeOut(_ call: Call) {
        IncomingCallGuard.shared.clear(callId: call.data.uuid)
    }

    func onCallConnected(_ callId: String?) {
        fulfillPendingAcceptIfNeeded()
    }

    func didActivateAudioSession(_ audioSession: AVAudioSession) {
        print("🔊 [CallKit] didActivate audio session")

        guard let call = pendingAcceptedCall else { return }

        do {
            try audioSession.setCategory(.playAndRecord, mode: .voiceChat, options: [.allowBluetooth, .defaultToSpeaker])
            try audioSession.setActive(true)
        } catch {
            print("❌ [iOS] Audio activation after didActivate failed: \(error)")
            return
        }

        // Start native call/UI if we have a presenter.
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            if let presenter = self.getTopViewController() ?? self.window??.rootViewController {
                CallManager.shared.activeMetadata = call
                CallManager.shared.startCall(room: call.meetingId, from: presenter)
            }
        }

        forwardCallActionToFlutter(
            action: "call_accepted",
            callId: call.callId,
            meetingId: call.meetingId,
            jitsiUrl: call.jitsiUrl,
            callType: call.callType,
            callerName: call.callerName,
            callerPhone: call.callerPhone
        )

        pendingAcceptedCall = nil
    }

    func didDeactivateAudioSession(_ audioSession: AVAudioSession) {}

    func fulfillPendingAcceptIfNeeded() {
        guard let action = pendingAcceptAction else { return }
        pendingAcceptAction = nil
        action.fulfill()
    }

    // MARK: - Helpers
    private static func isIncomingCallNotification(_ userInfo: [AnyHashable: Any]) -> Bool {
        if let action = userInfo["action"] as? String,
           action.lowercased() == "incoming_call" {
            return true
        }

        let hasCallId = (userInfo["call_id"] as? String)?.isEmpty == false
        let hasMeetingId = (userInfo["meeting_id"] as? String)?.isEmpty == false
        let hasJitsiUrl = (userInfo["jitsi_url"] as? String)?.isEmpty == false
        let hasCallType = (userInfo["call_type"] as? String)?.isEmpty == false

        return (hasCallId && hasCallType) && (hasMeetingId || hasJitsiUrl)
    }

    private static func isCallEndedNotification(_ userInfo: [AnyHashable: Any]) -> Bool {
        let action = (userInfo["action"] as? String)?.lowercased()
            ?? (userInfo["type"] as? String)?.lowercased()
        let status = (userInfo["status"] as? String)?.lowercased()

        if action == "call_ended" ||
            action == "call_declined" ||
            action == "call_rejected" ||
            action == "ended" ||
            action == "declined" ||
            action == "missed" {
            return true
        }

        if status == "ended" || status == "declined" || status == "missed" {
            return true
        }

        return false
    }

    private func callkitUUID(from callId: String) -> String {
        if UUID(uuidString: callId) != nil {
            return callId
        }

        let digest = Insecure.MD5.hash(data: Data(callId.utf8))
        var bytes = Array(digest)
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80

        let uuid = UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3],
            bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11],
            bytes[12], bytes[13], bytes[14], bytes[15]
        ))
        return uuid.uuidString
    }

    private func endCallkitIfNeeded(
        payload: [AnyHashable: Any],
        callId: String
    ) {
        let callerName = payload["caller_name"] as? String ?? "Incoming Call"
        let callerPhone = payload["caller_phone"] as? String ?? ""
        let callTypeRaw = payload["call_type"] as? String ?? "video"
        let callkitId = callkitUUID(from: callId)

        let extra: [String: Any] = [
            "call_id": payload["call_id"] ?? callId,
            "meeting_id": payload["meeting_id"] ?? "",
            "jitsi_url": payload["jitsi_url"] ?? "",
            "call_type": callTypeRaw,
            "caller_name": callerName,
            "caller_phone": callerPhone,
            "action": payload["action"] ?? "call_ended"
        ]

        let data = flutter_callkit_incoming.Data(
            id: callkitId,
            nameCaller: callerName,
            handle: callerPhone,
            type: callTypeRaw.lowercased() == "video" ? 1 : 0
        )
        data.extra = extra as NSDictionary
        SwiftFlutterCallkitIncomingPlugin.sharedInstance?.endCall(data)
    }

    private func showCallkitIncoming(
        callId: String,
        payload: [AnyHashable: Any],
        fromPushKit: Bool,
        completion: @escaping () -> Void
    ) {
        let callerName = payload["caller_name"] as? String ?? "Incoming Call"
        let callerPhone = payload["caller_phone"] as? String ?? ""
        let callTypeRaw = payload["call_type"] as? String ?? "video"
        let callkitId = callkitUUID(from: callId)

        let extra: [String: Any] = [
            "call_id": payload["call_id"] ?? callId,
            "meeting_id": payload["meeting_id"] ?? "",
            "jitsi_url": payload["jitsi_url"] ?? "",
            "call_type": callTypeRaw,
            "caller_name": callerName,
            "caller_phone": callerPhone,
            "action": payload["action"] ?? "incoming_call"
        ]

        let data = flutter_callkit_incoming.Data(
            id: callkitId,
            nameCaller: callerName,
            handle: callerPhone,
            type: callTypeRaw.lowercased() == "video" ? 1 : 0
        )
        data.extra = extra as NSDictionary

        SwiftFlutterCallkitIncomingPlugin.sharedInstance?.showCallkitIncoming(data, fromPushKit: fromPushKit) {
            completion()
        }
    }

    override func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any],
        fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        let isForeground = application.applicationState == .active
        let type = (userInfo["type"] as? String)?.lowercased()
            ?? (userInfo["action"] as? String)?.lowercased()
        print("🧭 [new_one_app][APNs] payload keys=\(userInfo.keys) action=\(userInfo[\"action\"] ?? \"\") call_id=\(userInfo[\"call_id\"] ?? userInfo[\"id\"] ?? \"\") meeting_id=\(userInfo[\"meeting_id\"] ?? \"\") jitsi_url=\(userInfo[\"jitsi_url\"] ?? \"\")")
        if type != "incoming_call" {
            if AppDelegate.isCallEndedNotification(userInfo) {
                let callId = (userInfo["call_id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                    ?? (userInfo["id"] as? String)
                    ?? ""
                if isForeground {
                    var data: [String: Any] = [:]
                    for (key, value) in userInfo {
                        if let keyStr = key as? String {
                            data[keyStr] = value
                        }
                    }
                    data["action"] = type ?? data["action"] ?? "call_ended"
                    data["status"] = (userInfo["status"] as? String)?.lowercased()
                    data["source"] = "fcm_foreground"
                    if !callId.isEmpty {
                        data["call_id"] = callId
                    }
                    voipPushChannel?.invokeMethod("voipPushReceived", arguments: data)
                    completionHandler(.newData)
                    return
                }
                if !callId.isEmpty {
                    IncomingCallGuard.shared.clear(callId: callId)
                    endCallkitIfNeeded(payload: userInfo, callId: callId)
                    completionHandler(.newData)
                    return
                }
            }
            completionHandler(.noData)
            return
        }

        let callId = (userInfo["call_id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            ?? (userInfo["id"] as? String)
            ?? UUID().uuidString

        guard IncomingCallGuard.shared.shouldPresent(callId: callId) else {
            completionHandler(.noData)
            return
        }

        showCallkitIncoming(callId: callId, payload: userInfo, fromPushKit: false) {
            completionHandler(.newData)
        }
    }

    // MARK: - Foreground / Flutter forwarding helpers
    private func forwardCallActionToFlutter(
        action: String,
        callId: String,
        meetingId: String?,
        jitsiUrl: String?,
        callType: String?,
        callerName: String?,
        callerPhone: String?
    ) {
        let payload: [String: Any] = [
            "action": action,
            "call_id": callId,
            "meeting_id": meetingId ?? "",
            "jitsi_url": jitsiUrl ?? "",
            "call_type": callType ?? "video",
            "caller_name": callerName ?? "",
            "caller_phone": callerPhone ?? "",
            "source": "callkit_action"
        ]

        DispatchQueue.main.async { [weak self] in
            self?.voipPushChannel?.invokeMethod("voipPushReceived", arguments: payload)
        }
    }

    // Pre-warm audio session to reduce cold-start failures before Jitsi takes over.
    private func prepareAudioSession() {
        // Avoid forcing activation while the app is still backgrounded; CallKit will
        // activate the session once we are foreground.
        if UIApplication.shared.applicationState != .active { return }
        do {
            try audioSession.setCategory(.playAndRecord, mode: .videoChat, options: [.allowBluetooth, .defaultToSpeaker])
            try audioSession.setActive(true)
            print("🔊 [Audio] Session pre-warmed")
        } catch {
            print("⚠️ [Audio] Session prep failed: \(error)")
        }
    }

    // Resolve the top-most view controller for presenting the native Jitsi VC.
    private func getTopViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let windows = scenes.flatMap { $0.windows }
        let candidates: [UIWindow?] = [
            windows.first(where: { $0.isKeyWindow }),
            windows.first(where: { $0.rootViewController != nil }),
            self.window
        ]

        for winOpt in candidates {
            if let win = winOpt, let root = win.rootViewController {
                var top: UIViewController = root
                while let presented = top.presentedViewController {
                    top = presented
                }
                return top
            }
        }
        return nil
    }

    override func application(_ app: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey : Any] = [:]) -> Bool {
        // Used by oneapp:// URL scheme to foreground the app from CallKit actions.
        return true
    }
}
