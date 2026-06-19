import 'package:flutter/material.dart';

import 'call_navigation.dart';
import 'native_call_manager.dart';

/// Single owner for the active Jitsi session. Prevents duplicate joins and keeps
/// the native container stable while UI attaches/detaches.
class CallSessionCoordinator {
  CallSessionCoordinator._();
  static final CallSessionCoordinator instance = CallSessionCoordinator._();

  bool _active = false;
  bool _uiPresented = false;
  late final Widget jitsiView = const SizedBox.shrink(); // Native VC is presented by iOS.
  final NativeCallManager _nativeCallManager = const NativeCallManager();

  Future<void> startCall({
    required String callId,
    required String meetingId,
    required String jitsiUrl,
    required bool audioOnly,
    required String displayName,
  }) async {
    if (_active) return;
    try {
      await _nativeCallManager.startCall(room: meetingId);
      _active = true;
    } catch (e) {
      _active = false;
      rethrow;
    }
  }

  void attachUI() {}
  void detachUI() {}

  Future<void> endCall() async {
    if (!_active) return;
    _active = false;
    _popCallScreenIfAny();
    await _nativeCallManager.endCall();
  }

  void presentCallScreenOnce() {
    // Jitsi VC is presented natively; do not embed inside Flutter.
    _uiPresented = false;
  }

  void _popCallScreenIfAny() {
    if (!_uiPresented) return;
    final nav = CallNavigation.navKey.currentState;
    if (nav != null && nav.canPop()) {
      nav.pop();
    }
    _uiPresented = false;
  }
}
