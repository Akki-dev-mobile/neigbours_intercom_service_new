import 'dart:developer';

import 'package:flutter/foundation.dart';

import 'package:neigbours_intercom_service/models/call_model.dart';

enum CallFlowState {
  idle,
  ringing,
  connecting,
  connected,
  ended,
}

/// Lightweight coordinator used by the extracted module UI.
///
/// The original app has a deeper integration (CallKit, routing, lifecycle).
/// For reusability, host apps can build on top of this or replace it.
class CallCoordinator {
  CallCoordinator._();

  static final CallCoordinator instance = CallCoordinator._();

  final ValueNotifier<CallFlowState> state =
      ValueNotifier<CallFlowState>(CallFlowState.idle);

  String? _activeCallId;
  bool _outgoingCreateInFlight = false;
  DateTime? _outgoingCreateLockedAt;

  static const Duration _outgoingCreateLockTtl = Duration(seconds: 30);

  String? get activeCallId => _activeCallId;

  bool tryLockOutgoingCallCreation() {
    _reconcileBeforeOutgoingCreateLock();
    if (state.value != CallFlowState.idle) return false;
    if (_outgoingCreateInFlight) return false;
    _outgoingCreateInFlight = true;
    _outgoingCreateLockedAt = DateTime.now();
    return true;
  }

  void unlockOutgoingCallCreation() {
    if (!_outgoingCreateInFlight) {
      _outgoingCreateLockedAt = null;
      return;
    }
    _outgoingCreateInFlight = false;
    _outgoingCreateLockedAt = null;
  }

  void startOutgoingCall(Call call) {
    _activeCallId = call.id.toString();
    state.value = CallFlowState.ringing;
    unlockOutgoingCallCreation();
    log('📞 [CallCoordinator] Outgoing call started id=$_activeCallId');
  }

  Future<void> acceptIncomingCall(Map<String, dynamic> payload) async {
    _activeCallId = payload['call_id']?.toString();
    state.value = CallFlowState.connecting;
    log('📞 [CallCoordinator] Incoming call accepted id=$_activeCallId');
  }

  Future<void> handleOutgoingCallAcceptedData(
    Map<String, dynamic> payload, {
    bool fromBackground = false,
  }) async {
    final callId = payload['call_id']?.toString();
    if (callId != null) _activeCallId = callId;
    state.value = CallFlowState.connecting;
    log(
      '📞 [CallCoordinator] Outgoing accepted id=$_activeCallId fromBackground=$fromBackground',
    );
  }

  Future<void> handleCallEndedData(
    Map<String, dynamic> payload, {
    bool fromBackground = false,
  }) async {
    state.value = CallFlowState.ended;
    log('📞 [CallCoordinator] Call ended fromBackground=$fromBackground payload=$payload');
    _resetToIdle();
  }

  Future<void> markEnded() async {
    state.value = CallFlowState.ended;
    _resetToIdle();
  }

  void _reconcileBeforeOutgoingCreateLock() {
    if (state.value == CallFlowState.ended) {
      log('🧹 [CallCoordinator] Reclaiming terminal call state before outgoing create');
      _resetToIdle();
      return;
    }

    if (state.value != CallFlowState.idle) return;

    if (_activeCallId?.trim().isNotEmpty == true) {
      log('🧹 [CallCoordinator] Clearing stale idle activeCallId=$_activeCallId');
      _activeCallId = null;
    }

    if (_outgoingCreateInFlight) {
      final lockedAt = _outgoingCreateLockedAt;
      final isStale = lockedAt == null ||
          DateTime.now().difference(lockedAt) > _outgoingCreateLockTtl;
      if (isStale) {
        log('🧹 [CallCoordinator] Clearing stale outgoing create lock');
        _outgoingCreateInFlight = false;
        _outgoingCreateLockedAt = null;
      }
    }
  }

  void _resetToIdle() {
    _activeCallId = null;
    _outgoingCreateInFlight = false;
    _outgoingCreateLockedAt = null;
    state.value = CallFlowState.idle;
  }
}
