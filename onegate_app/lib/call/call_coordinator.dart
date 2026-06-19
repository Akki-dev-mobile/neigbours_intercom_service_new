import 'dart:async';
import 'dart:convert';
import 'dart:developer';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'package:jitsi_meet_flutter_sdk/jitsi_meet_flutter_sdk.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'callkit_service.dart';
import 'call_session_coordinator.dart';
import 'jitsi_join_result.dart';

/// Abstraction layer to make call lifecycle testable and to decouple
/// coordinator logic from concrete SDK implementations.
abstract class CallBackend {
  Future<JitsiJoinResult> join({
    required String meetingId,
    required String jitsiUrl,
    required bool audioOnly,
    required String displayName,
    String? userEmail,
    String? avatarUrl,
    required void Function()? onConferenceJoined,
    required void Function({Object? error, required bool didJoin})?
        onConferenceTerminated,
  });

  Future<void> hangUp();

  Future<void> endCall(String callId);
}

class _DefaultCallBackend implements CallBackend {
  final CallSessionCoordinator _session = CallSessionCoordinator.instance;

  @override
  Future<JitsiJoinResult> join({
    required String meetingId,
    required String jitsiUrl,
    required bool audioOnly,
    required String displayName,
    String? userEmail,
    String? avatarUrl,
    required void Function()? onConferenceJoined,
    required void Function({Object? error, required bool didJoin})?
        onConferenceTerminated,
  }) {
    return _session.startCall(
      callId: meetingId,
      meetingId: meetingId,
      jitsiUrl: jitsiUrl,
      audioOnly: audioOnly,
      displayName: displayName,
    ).then((_) {
      onConferenceJoined?.call();
      return JitsiJoinResult.success();
    }).catchError((error, _) {
      onConferenceTerminated?.call(error: error, didJoin: false);
      return JitsiJoinResult.failure(error.toString());
    });
  }

  @override
  Future<void> hangUp() => _session.endCall();

  @override
  Future<void> endCall(String callId) => CallKitService.endCall(callId);
}

class _CallJoinParams {
  _CallJoinParams({
    required this.callId,
    required this.meetingId,
    required this.jitsiUrl,
    required this.audioOnly,
    required this.displayName,
  });

  final String callId;
  final String meetingId;
  final String jitsiUrl;
  final bool audioOnly;
  final String displayName;
}

class AutoRejoinConfig {
  const AutoRejoinConfig({
    required this.maxAttempts,
    required this.backoffBase,
  });

  final int maxAttempts;
  final Duration backoffBase;
}

enum CallPhase {
  idle,
  ringing,
  connecting,
  connected,
  ending,
  ended,
}

class CallCoordinator with WidgetsBindingObserver {
  CallCoordinator._();

  static final CallCoordinator instance = CallCoordinator._();

  static const String _callDetailsEndpointHint =
      'UNSET (provide call details endpoint, e.g. /calls/{call_id})';

  static const MethodChannel _callEventsChannel =
      MethodChannel('com.oneapp/call_events');
  static const MethodChannel _voipPushChannel =
      MethodChannel('com.oneapp/voip_push_channel');
  static const MethodChannel _callGuardChannel =
      MethodChannel('com.oneapp/call_guard');
  static const String _persistedJoinKey = 'call_coordinator.pending_join';
  static final JitsiMeet _jitsi = JitsiMeet();

  CallBackend _backend = _DefaultCallBackend();
  AutoRejoinConfig _autoRejoinConfig = const AutoRejoinConfig(
    maxAttempts: 1,
    backoffBase: Duration(seconds: 2),
  );

  bool _callKitListenerBound = false;
  bool _voipListenerBound = false;
  bool _jitsiListenerBound = false;
  bool _pendingJoinOnResume = false;

  CallPhase _phase = CallPhase.idle;

  String? _activeCallId;
  String? _activeMeetingId; // ALWAYS String. Never parse to int.
  _CallJoinParams? _activeJoinParams;
  int _epoch = 0;
  int? _activeEpoch;
  int _autoRejoinAttempts = 0;

  DateTime? _joinStartedAt;
  DateTime? _joinedAt;

  Timer? _joinTimeout;
  bool _pollEnabled = false;
  bool _ending = false;

  final Set<String> _terminalDedup = <String>{};
  final Map<String, DateTime> _dedupe = <String, DateTime>{};
  final Map<String, DateTime> _joinThrottle = <String, DateTime>{};

  VoidCallback? _onPausePolling;
  VoidCallback? _onResumePolling;
  final ValueNotifier<bool> pollingPaused = ValueNotifier<bool>(false);

  @visibleForTesting
  void overrideBackend(CallBackend backend) {
    _backend = backend;
  }

  @visibleForTesting
  void resetForTest() {
    _backend = _DefaultCallBackend();
    _autoRejoinConfig = const AutoRejoinConfig(
      maxAttempts: 1,
      backoffBase: Duration(seconds: 2),
    );
    _phase = CallPhase.idle;
    _activeCallId = null;
    _activeMeetingId = null;
    _activeJoinParams = null;
    _epoch = 0;
    _activeEpoch = null;
    _autoRejoinAttempts = 0;
    _joinStartedAt = null;
    _joinedAt = null;
    _joinTimeout?.cancel();
    _joinTimeout = null;
    _pollEnabled = false;
    _ending = false;
    _terminalDedup.clear();
    _dedupe.clear();
    _joinThrottle.clear();
    _onPausePolling = null;
    _onResumePolling = null;
    pollingPaused.value = false;
    _pendingJoinOnResume = false;
  }

  bool get isInCallFlow =>
      _phase == CallPhase.ringing ||
      _phase == CallPhase.connecting ||
      _phase == CallPhase.connected ||
      _phase == CallPhase.ending;

  CallPhase get phase => _phase;
  bool get isPollingBlocked => !_pollEnabled;

  bool get _inJoinWindow =>
      _phase == CallPhase.connecting &&
      _joinStartedAt != null &&
      DateTime.now().difference(_joinStartedAt!) < const Duration(seconds: 10);

  bool get _inStabilityWindow =>
      _phase == CallPhase.connected &&
      _joinedAt != null &&
      DateTime.now().difference(_joinedAt!) < const Duration(seconds: 12);

  Future<void> initialize() async {
    WidgetsBinding.instance.addObserver(this);
    _bindCallKitListeners();
    _bindVoipPushListener();
    _bindJitsiJoinListener();
    log(
      '🧭 [new_one_app][CallCoordinator] init: callDetailsEndpoint=$_callDetailsEndpointHint',
    );
  }

  void configureAutoRejoin(AutoRejoinConfig config) {
    _autoRejoinConfig = config;
  }

  static Future<Map<String, dynamic>?> getAndClearColdStartCall() async {
    if (kIsWeb) return null;
    try {
      final result =
          await _callEventsChannel.invokeMethod('getAndClearColdStartCall');
      if (result is Map) return Map<String, dynamic>.from(result);
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<void> handleColdStart(Map<String, dynamic> payload) async {
    log(
      '🧭 [new_one_app][CallCoordinator] coldStart payload keys=${payload.keys.toList()}',
    );
    final action = payload['action']?.toString().toLowerCase().trim();
    if (action == 'call_accepted' || action == 'call_answered') {
      if (_phase == CallPhase.connecting || _phase == CallPhase.connected) {
        log('🚫 duplicate join blocked (coldStart while $_phase)');
        return;
      }
      await _handleAccept(payload);
      return;
    }
    if (action == 'declined' || action == 'call_declined') {
      await _handleEnded(payload, source: 'coldStartDeclined');
    }
  }

  Future<void> userHangup() async {
    if (_activeEpoch == null) return;
    await _handleTerminal(
      source: 'local_hangup',
      epoch: _activeEpoch!,
      force: true,
    );
  }

  void _bindCallKitListeners() {
    // Listen to CallKit events on both platforms so accept/decline flows work.
    if (_callKitListenerBound || kIsWeb) return;
    _callKitListenerBound = true;

    FlutterCallkitIncoming.onEvent.listen((event) async {
      final eventName = event?.event;
      if (eventName == null) return;
      final data = _extractCallData(event?.body);
      log(
        '🧭 [new_one_app][CallCoordinator] CallKit event=$eventName keys=${data.keys.toList()} call_id=${data['call_id']}',
      );

      if (eventName == Event.actionCallAccept) {
        await _handleAccept(data);
        return;
      }

      if (eventName == Event.actionCallDecline ||
          eventName == Event.actionCallTimeout ||
          eventName == Event.actionCallEnded) {
        await _handleEnded(data, source: 'callkitEnded');
        return;
      }
    });
  }

  void _logLifecycle(String event, Map<String, Object?> payload) {
    final fields = {
      'event': event,
      'phase': _phase.toString().split('.').last,
      'callId': _activeCallId,
      'meetingId': _activeMeetingId,
      'epoch': _activeEpoch,
      'autoRejoinAttempts': _autoRejoinAttempts,
      ...payload,
    };
    log('[CallLifecycle] ${fields.entries.map((e) => '${e.key}=${e.value}').join(' ')}');
  }

  void _bindVoipPushListener() {
    if (_voipListenerBound || kIsWeb) return;
    _voipListenerBound = true;

    _voipPushChannel.setMethodCallHandler((call) async {
      if (call.method != 'voipPushReceived') return;
      final args = call.arguments;
      if (args is! Map) return;
      final data = Map<String, dynamic>.from(args);
      log(
        '🧭 [new_one_app][CallCoordinator] voipPushReceived keys=${data.keys.toList()} action=${data['action']} call_id=${data['call_id']}',
      );

      final action = data['action']?.toString().toLowerCase().trim();
      if (action == 'call_accepted' ||
          action == 'call_answered' ||
          action == 'accepted') {
        await _handleAccept(data);
        return;
      }

      if (action == 'call_declined' ||
          action == 'declined' ||
          action == 'call_rejected') {
        await _handleEnded(data, source: 'voipPushDeclined');
        return;
      }

      if (isIncomingCallData(data)) {
        await handleIncomingCallData(data);
        return;
      }

      if (isCallEndedData(data)) {
        await _handleEnded(data, source: 'voipPushEnded');
      }
    });
  }

  void _bindJitsiJoinListener() {
    if (_jitsiListenerBound || kIsWeb) return;
    _jitsiListenerBound = true;
    _jitsi.addListener(JitsiMeetEventListener(
      conferenceJoined: (url) {
        debugPrint('✅ REAL JOIN EVENT url=$url');
      },
    ));
  }

  bool isIncomingCallData(Map<String, dynamic> data) {
    final action = data['action']?.toString().toLowerCase().trim();
    final type = data['type']?.toString().toLowerCase().trim();
    if (action == 'incoming_call' || type == 'incoming_call') return true;

    final callId = _resolveCallId(data);
    final hasCallBits = callId.isNotEmpty &&
        ((data['meeting_id']?.toString().isNotEmpty ?? false) ||
            (data['jitsi_url']?.toString().isNotEmpty ?? false)) &&
        (data['call_type']?.toString().isNotEmpty ?? false);
    return hasCallBits;
  }

  bool isCallEndedData(Map<String, dynamic> data) {
    final action = data['action']?.toString().toLowerCase().trim();
    final status = data['status']?.toString().toLowerCase().trim();
    return action == 'call_ended' ||
        action == 'call_declined' ||
        action == 'call_rejected' ||
        action == 'ended' ||
        action == 'declined' ||
        action == 'missed' ||
        status == 'ended' ||
        status == 'declined' ||
        status == 'missed';
  }

  String _resolveCallId(Map<String, dynamic> data) {
    const keys = ['call_id', 'callId', 'id', 'uuid', 'callkit_id'];
    for (final key in keys) {
      final raw = data[key]?.toString().trim();
      if (raw != null && raw.isNotEmpty) return raw;
    }
    return '';
  }

  Future<void> handleIncomingCallData(Map<String, dynamic> data) async {
    if (!isIncomingCallData(data)) return;

    _pendingJoinOnResume = false;
    final callId = _resolveCallId(data);
    log(
      '🧭 [new_one_app][CallCoordinator] incoming_call call_id=$callId meeting_id=${data['meeting_id']} jitsi_url=${data['jitsi_url']} call_type=${data['call_type']}',
    );
    if (callId.isEmpty) return;

    if (!await _tryStartGuard(callId)) {
      return;
    }

    _activeCallId = callId;
    _activeMeetingId = data['meeting_id']?.toString().trim();
    _phase = CallPhase.ringing;
    _terminalDedup.clear();
    _ending = false;
    _joinStartedAt = null;
    _joinedAt = null;
    _setPollEnabled(false);

    await CallKitService.showIncomingCall(
      callId: callId,
      callerName: data['caller_name']?.toString() ?? 'Incoming Call',
      callerPhone: data['caller_phone']?.toString() ?? '',
      callType: data['call_type']?.toString() ?? 'audio',
      extra: {
        'meeting_id': data['meeting_id']?.toString() ?? '',
        'jitsi_url': data['jitsi_url']?.toString() ?? '',
      },
    );
  }

  Future<void> _handleAccept(Map<String, dynamic> data) async {
    final callId = _resolveCallId(data);
    if (callId.isEmpty) return;
    _activeCallId = callId;

    if (_phase == CallPhase.connecting || _phase == CallPhase.connected) {
      log('🚫 JOIN blocked: already in $_phase callId=$_activeCallId');
      return;
    }

    final meetingId = data['meeting_id']?.toString().trim() ?? '';
    final jitsiUrl = data['jitsi_url']?.toString().trim() ?? '';
    final callType = data['call_type']?.toString().trim() ?? 'audio';
    final callerName = data['caller_name']?.toString().trim();

    if (meetingId.isEmpty || jitsiUrl.isEmpty) {
      log(
        '⚠️ [new_one_app][CallCoordinator] Missing meeting_id/jitsi_url; cannot join. call_id=$callId endpoint=$_callDetailsEndpointHint',
      );
      return;
    }

    final micGranted = await Permission.microphone.isGranted;
    if (!micGranted) {
      log('❌ [CallCoordinator] Microphone permission not granted (must be obtained earlier)');
      return;
    }
    if (callType.toLowerCase() == 'video') {
      final camGranted = await Permission.camera.isGranted;
      if (!camGranted) {
        log('❌ [CallCoordinator] Camera permission not granted (must be obtained earlier)');
        return;
      }
    }

    final audioOnly = callType.toLowerCase() != 'video';
    _epoch += 1;
    _activeEpoch = _epoch;
    _activeMeetingId = meetingId;
    _phase = CallPhase.connecting;
    _joinStartedAt = DateTime.now();
    _joinedAt = null;
    _setPollEnabled(false);
    _ending = false;

    debugPrint('START CALL TRIGGERED');
    await Future.delayed(const Duration(milliseconds: 300));

    if (Platform.isIOS &&
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      _pendingJoinOnResume = true;
      return;
    }

    await CallSessionCoordinator.instance.startCall(
      callId: callId,
      meetingId: meetingId,
      jitsiUrl: jitsiUrl,
      audioOnly: audioOnly,
      displayName:
          callerName?.isNotEmpty == true ? callerName! : 'User', // leave as-is
    );
  }

  Future<void> _handleEnded(
    Map<String, dynamic> data, {
    String source = 'handleCallEndedData',
  }) async {
    final resolvedId = _resolveCallId(data);
    final callId = resolvedId.isNotEmpty ? resolvedId : _activeCallId;
    _activeEpoch ??= _ensureActiveEpoch();
    await _handleTerminal(
      source: source,
      epoch: _activeEpoch!,
      callId: callId,
    );
  }

  Map<String, dynamic> _extractCallData(dynamic body) {
    if (body is Map) {
      final raw = Map<String, dynamic>.from(body);
      final extra = raw['extra'];
      if (extra is Map) {
        final data = Map<String, dynamic>.from(extra);
        if (!data.containsKey('call_id') && raw['id'] != null) {
          data['call_id'] = raw['id'];
        }
        return data;
      }
      if (!raw.containsKey('call_id') && raw['id'] != null) {
        raw['call_id'] = raw['id'];
      }
      return raw;
    }
    return <String, dynamic>{};
  }

  Future<bool> _tryStartGuard(String callId) async {
    final now = DateTime.now();
    _dedupe.removeWhere((_, until) => until.isBefore(now));
    if (_dedupe.containsKey(callId)) return false;
    _dedupe[callId] = now.add(const Duration(seconds: 60));

    if (kIsWeb || !(Platform.isIOS || Platform.isAndroid)) return true;
    try {
      final ok = await _callGuardChannel.invokeMethod<bool>('tryStart', {
        'callId': callId,
        'ttlMs': 60000,
      });
      return ok ?? true;
    } catch (_) {
      return true;
    }
  }

  Future<void> _clearGuard(String callId) async {
    _dedupe.remove(callId);
    if (kIsWeb || !(Platform.isIOS || Platform.isAndroid)) return;
    try {
      await _callGuardChannel.invokeMethod<void>('clear', {
        'callId': callId,
      });
    } catch (_) {
      // ignore
    }
  }

  void registerPollingHandlers({
    VoidCallback? onPause,
    VoidCallback? onResume,
  }) {
    _onPausePolling = onPause;
    _onResumePolling = onResume;
  }

  Future<void> _persistJoinParams() async {
    if (_activeJoinParams == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = jsonEncode({
        'callId': _activeJoinParams!.callId,
        'meetingId': _activeJoinParams!.meetingId,
        'jitsiUrl': _activeJoinParams!.jitsiUrl,
        'audioOnly': _activeJoinParams!.audioOnly,
        'displayName': _activeJoinParams!.displayName,
        'ts': DateTime.now().millisecondsSinceEpoch,
      });
      await prefs.setString(_persistedJoinKey, payload);
      _logLifecycle('persist_join_saved', {});
    } catch (e) {
      _logLifecycle('persist_join_save_failed', {'error': e.toString()});
    }
  }

  Future<_CallJoinParams?> _loadPersistedJoinParams() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_persistedJoinKey);
      if (raw == null || raw.isEmpty) return null;
      final map = jsonDecode(raw);
      if (map is! Map) return null;
      final meetingId = map['meetingId']?.toString() ?? '';
      final jitsiUrl = map['jitsiUrl']?.toString() ?? '';
      if (meetingId.isEmpty || jitsiUrl.isEmpty) return null;
      return _CallJoinParams(
        callId: map['callId']?.toString() ?? '',
        meetingId: meetingId,
        jitsiUrl: jitsiUrl,
        audioOnly: map['audioOnly'] == true,
        displayName: map['displayName']?.toString() ?? 'User',
      );
    } catch (e) {
      _logLifecycle('persist_join_load_failed', {'error': e.toString()});
      return null;
    }
  }

  Future<void> _clearPersistedJoinParams() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_persistedJoinKey);
      _logLifecycle('persist_join_cleared', {});
    } catch (e) {
      _logLifecycle('persist_join_clear_failed', {'error': e.toString()});
    }
  }

  /// Invoke on cold start to resume an in-progress join, if any. Returns true
  /// when a resume attempt is started.
  Future<bool> resumePendingJoinIfIdle() async {
    if (isInCallFlow || _phase != CallPhase.idle) return false;
    final saved = await _loadPersistedJoinParams();
    if (saved == null) return false;
    await beginJoin(
      callId: saved.callId,
      meetingId: saved.meetingId,
      jitsiUrl: saved.jitsiUrl,
      audioOnly: saved.audioOnly,
      displayName: saved.displayName,
    );
    return true;
  }

  Future<void> pollCallStatus() async {
    if (!_pollEnabled) {
      log('🚫 poll skipped: not enabled phase=$_phase');
      return;
    }
  }

  Future<void> beginJoin({
    required String callId,
    required String meetingId,
    required String jitsiUrl,
    required bool audioOnly,
    required String displayName,
  }) async {
    final now = DateTime.now();
    _joinThrottle.removeWhere((_, until) => until.isBefore(now));
    final throttledUntil = _joinThrottle[callId];
    if (throttledUntil != null && throttledUntil.isAfter(now)) {
      _logLifecycle('join_throttled', {
        'callId': callId,
        'untilMs': throttledUntil.millisecondsSinceEpoch,
      });
      return;
    }

    if (_phase == CallPhase.connecting || _phase == CallPhase.connected) {
      log('🚫 JOIN blocked: already in $_phase callId=$_activeCallId');
      return;
    }

    _activeJoinParams = _CallJoinParams(
      callId: callId.trim(),
      meetingId: meetingId.trim(),
      jitsiUrl: jitsiUrl.trim(),
      audioOnly: audioOnly,
      displayName: displayName,
    );
    _autoRejoinAttempts = 0;
    unawaited(_persistJoinParams());
    _joinThrottle[callId] = now.add(const Duration(seconds: 8));

    _epoch += 1;
    final epoch = _epoch;

    _activeEpoch = epoch;
    _activeCallId = _activeJoinParams!.callId;
    _activeMeetingId = _activeJoinParams!.meetingId;
    _phase = CallPhase.connecting;
    _joinStartedAt = DateTime.now();
    _joinedAt = null;
    _setPollEnabled(false);
    _ending = false;
    _terminalDedup.clear();

    _joinTimeout?.cancel();
    _joinTimeout = Timer(const Duration(seconds: 20), () {
      if (_activeEpoch == epoch && _phase == CallPhase.connecting) {
        _handleTerminal(
          source: 'join_timeout',
          force: true,
          epoch: epoch,
        );
      }
    });

    _logLifecycle('join_start', {
      'epoch': epoch,
      'room': _activeMeetingId,
    });

    final result = await _startJoinFlow(
      epoch: epoch,
      params: _activeJoinParams!,
    );

    if (!result.ok) {
      await _handleTerminal(
        source: 'join_start_failed',
        force: true,
        epoch: epoch,
      );
    }
  }

  Future<JitsiJoinResult> _startJoinFlow({
    required int epoch,
    required _CallJoinParams params,
  }) {
    return _backend.join(
      meetingId: params.meetingId,
      jitsiUrl: params.jitsiUrl,
      audioOnly: params.audioOnly,
      displayName: params.displayName,
      onConferenceJoined: () => _onConferenceJoined(epoch: epoch),
      onConferenceTerminated: ({Object? error, required bool didJoin}) {
        _onConferenceTerminated(
          epoch: epoch,
          error: error,
          didJoin: didJoin,
        );
      },
    );
  }

  void _onConferenceJoined({required int epoch}) {
    if (_activeEpoch != epoch) {
      log('⚠️ IGNORE conferenceJoined for stale epoch=$epoch');
      return;
    }

    _phase = CallPhase.connected;
    _joinedAt = DateTime.now();

    _logLifecycle('conference_joined', {
      'epoch': epoch,
      'room': _activeMeetingId,
    });

    _setPollEnabled(false);
    Timer(const Duration(seconds: 5), () {
      if (_activeEpoch == epoch && _phase == CallPhase.connected) {
        _setPollEnabled(true);
        log('✅ Polling enabled after stability window epoch=$epoch');
      }
    });

    _logLifecycle('call_connected', {'epoch': epoch});
  }

  void _onConferenceTerminated({
    required int epoch,
    required Object? error,
    required bool didJoin,
  }) {
    if (_activeEpoch != epoch) {
      _logLifecycle('conference_terminated_ignored_stale', {'epoch': epoch});
      return;
    }

    if (!didJoin) {
      _logLifecycle('conference_terminated_ignored_prejoin', {'epoch': epoch});
      return;
    }

    if (_tryAutoRejoinAfterDrop(epoch: epoch)) {
      return;
    }

    unawaited(_handleTerminal(
      source: 'jitsi_terminated_post_join',
      epoch: epoch,
    ));
  }

  bool _shouldIgnoreTerminal({
    required String source,
    String? callId,
    required bool force,
  }) {
    if (force) return false;

    final normalized = callId?.trim();
    if (normalized != null &&
        normalized.isNotEmpty &&
        _activeCallId != null &&
        normalized != _activeCallId) {
      log(
        '🚫 IGNORE terminal source=$source staleCallId=$normalized active=$_activeCallId',
      );
      return true;
    }

    if (_inJoinWindow) {
      log('🚫 IGNORE terminal source=$source during CONNECTING join window');
      return true;
    }

    if (_inStabilityWindow && source != 'local_hangup') {
      log('🚫 IGNORE terminal source=$source during CONNECTED stability window');
      return true;
    }

    return false;
  }

  Future<void> _handleTerminal({
    required String source,
    required int epoch,
    bool force = false,
    String? callId,
  }) async {
    if (_activeEpoch != epoch) {
      log('⚠️ IGNORE terminal source=$source stale epoch=$epoch active=$_activeEpoch');
      return;
    }

    if (_ending || _phase == CallPhase.ended || _phase == CallPhase.idle) {
      return;
    }

    final dedupKey = '$source:${callId ?? _activeCallId}:$epoch';
    if (!_terminalDedup.add(dedupKey)) {
      return;
    }

    if (_shouldIgnoreTerminal(
      source: source,
      callId: callId,
      force: force,
    )) {
      return;
    }

    _ending = true;
    _joinTimeout?.cancel();
    _phase = CallPhase.ending;

    _logLifecycle('call_end_triggered', {
      'source': source,
      'epoch': epoch,
      'room': _activeMeetingId,
    });

    try {
      await _backend.hangUp();
    } catch (_) {}

    try {
      if (_activeCallId != null && _activeCallId!.isNotEmpty) {
        await _backend.endCall(_activeCallId!);
        await _clearGuard(_activeCallId!);
      }
    } catch (_) {}

    _phase = CallPhase.ended;
    _activeCallId = null;
    _activeMeetingId = null;
    _activeEpoch = null;
    _activeJoinParams = null;
    _pendingJoinOnResume = false;
    _autoRejoinAttempts = 0;
    unawaited(_clearPersistedJoinParams());
    _joinStartedAt = null;
    _joinedAt = null;
    _setPollEnabled(false);
    _ending = false;
  }

  int _ensureActiveEpoch() {
    _epoch += 1;
    _activeEpoch = _epoch;
    return _activeEpoch!;
  }

  void _setPollEnabled(bool enabled) {
    if (_pollEnabled == enabled) return;
    _pollEnabled = enabled;
    pollingPaused.value = !enabled;
    if (enabled) {
      _onResumePolling?.call();
    } else {
      _onPausePolling?.call();
    }
  }

  bool _tryAutoRejoinAfterDrop({required int epoch}) {
    if (_ending) return false;
    if (_activeJoinParams == null) return false;
    if (_autoRejoinAttempts >= _autoRejoinConfig.maxAttempts) return false;

    _autoRejoinAttempts += 1;
    _epoch += 1;
    final newEpoch = _epoch;
    _activeEpoch = newEpoch;
    _phase = CallPhase.connecting;
    _joinStartedAt = DateTime.now();
    _joinedAt = null;
    _terminalDedup.clear();
    _setPollEnabled(false);

    _joinTimeout?.cancel();
    _joinTimeout = Timer(const Duration(seconds: 20), () {
      if (_activeEpoch == newEpoch && _phase == CallPhase.connecting) {
        _handleTerminal(
          source: 'join_timeout',
          force: true,
          epoch: newEpoch,
        );
      }
    });

    final delay = _autoRejoinConfig.backoffBase * _autoRejoinAttempts;
    _logLifecycle('auto_rejoin_scheduled', {
      'attempt': _autoRejoinAttempts,
      'max': _autoRejoinConfig.maxAttempts,
      'backoffMs': delay.inMilliseconds,
    });

    unawaited(Future<void>.delayed(delay, () {
      return _startJoinFlow(epoch: newEpoch, params: _activeJoinParams!);
    }));
    return true;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _pendingJoinOnResume &&
        _activeEpoch != null &&
        _activeJoinParams != null &&
        _phase == CallPhase.connecting) {
      _pendingJoinOnResume = false;
      _startJoinFlow(epoch: _activeEpoch!, params: _activeJoinParams!);
    }
  }
}
