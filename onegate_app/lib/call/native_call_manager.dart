import 'package:flutter/services.dart';

/// Thin bridge to the iOS-native CallManager.
class NativeCallManager {
  const NativeCallManager();

  static const MethodChannel _channel = MethodChannel('com.oneapp/native_call');

  Future<void> startCall({required String room}) async {
    await _channel.invokeMethod<void>('startCall', room);
  }

  Future<void> endCall() async {
    await _channel.invokeMethod<void>('endCall');
  }
}
