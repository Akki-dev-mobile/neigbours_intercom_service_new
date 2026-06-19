import 'dart:convert';
import 'dart:developer';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'package:flutter_callkit_incoming/entities/entities.dart';

class CallKitService {
  static const bool _disabled = false; // Enable CallKit on iOS
  static const int _incomingCallTimeoutMs = 45000;
  static final RegExp _uuidRegex = RegExp(
    r'^[0-9a-fA-F]{8}-'
    r'[0-9a-fA-F]{4}-'
    r'[0-9a-fA-F]{4}-'
    r'[0-9a-fA-F]{4}-'
    r'[0-9a-fA-F]{12}$',
  );

  static String _resolveCallkitId(String callId) {
    if (!Platform.isIOS) return callId;
    if (_uuidRegex.hasMatch(callId)) return callId;
    final bytes = md5.convert(utf8.encode(callId)).bytes;
    final b = List<int>.from(bytes);
    b[6] = (b[6] & 0x0F) | 0x50;
    b[8] = (b[8] & 0x3F) | 0x80;
    final hex = b.map((e) => e.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-'
        '${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-'
        '${hex.substring(16, 20)}-'
        '${hex.substring(20, 32)}';
  }

  static Future<void> showIncomingCall({
    required String callId,
    required String callerName,
    required String callerPhone,
    required String callType,
    Map<String, dynamic>? extra,
  }) async {
    if (!Platform.isIOS) return; // isolate CallKit to iOS only
    if (_disabled) return;

    try {
      try {
        final active = await FlutterCallkitIncoming.activeCalls();
        if (active is List) {
          final callkitId = _resolveCallkitId(callId);
          final alreadyActive = active.any((e) {
            if (e is Map) return e['id']?.toString() == callkitId;
            return false;
          });
          if (alreadyActive) return;
        }
      } catch (_) {
        // Ignore and continue showing call UI.
      }

      final params = CallKitParams(
        id: _resolveCallkitId(callId),
        nameCaller: callerName,
        handle: callerPhone,
        type: callType.toLowerCase() == 'video' ? 1 : 0,
        duration: _incomingCallTimeoutMs,
        textAccept: 'Accept',
        textDecline: 'Decline',
        missedCallNotification: NotificationParams(
          showNotification: true,
          isShowCallback: true,
          callbackText: 'Call back',
          subtitle: callType.toLowerCase() == 'video'
              ? 'Missed video call'
              : 'Missed audio call',
        ),
        extra: <String, dynamic>{
          'call_id': callId,
          'call_type': callType,
          'caller_name': callerName,
          'caller_phone': callerPhone,
          ...?extra,
        },
        android: const AndroidParams(
          isShowFullLockedScreen: true,
          isImportant: true,
          isShowLogo: true,
          logoUrl: 'assets/icons/oneapp_icon.png',
          ringtonePath: 'incoming_call',
          backgroundColor: '#FF6B6B',
          incomingCallNotificationChannelName: 'Incoming Calls',
          missedCallNotificationChannelName: 'Missed Calls',
          textColor: '#FFFFFF',
          actionColor: '#00C853',
        ),
        ios: IOSParams(
          iconName: 'LaunchLogo',
          handleType: 'generic',
          supportsVideo: callType.toLowerCase() == 'video',
          audioSessionMode: 'default',
          audioSessionActive: true,
          ringtonePath: 'system_ringtone_default',
        ),
      );

      await FlutterCallkitIncoming.showCallkitIncoming(params);
    } catch (e) {
      log('⚠️ [CallKit] Failed to show incoming call: $e');
    }
  }

  static Future<void> endCall(String callId) async {
    if (!Platform.isIOS) return; // isolate CallKit to iOS only
    if (_disabled) return;
    try {
      await FlutterCallkitIncoming.endCall(_resolveCallkitId(callId));
    } catch (e) {
      log('⚠️ [CallKit] Failed to end call: $e');
    }
  }
}
