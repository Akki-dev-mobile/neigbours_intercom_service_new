import 'package:flutter_test/flutter_test.dart';
import 'package:new_one_app/call/call_coordinator.dart';
import 'package:new_one_app/call/jitsi_joiner.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeCallBackend implements CallBackend {
  int joinCalls = 0;
  int hangUpCalls = 0;
  int endCallCalls = 0;

  final List<void Function()?> _onJoined = <void Function()?>[];
  final List<void Function({Object? error, required bool didJoin})?>
      _onTerminated =
          <void Function({Object? error, required bool didJoin})?>[];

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
  }) async {
    joinCalls += 1;
    _onJoined.add(onConferenceJoined);
    _onTerminated.add(onConferenceTerminated);
    return JitsiJoinResult.success();
  }

  @override
  Future<void> hangUp() async {
    hangUpCalls += 1;
  }

  @override
  Future<void> endCall(String callId) async {
    endCallCalls += 1;
  }

  void fireJoined({int index = 0}) {
    _onJoined[index]?.call();
  }

  void fireTerminated({
    int index = 0,
    Object? error,
    required bool didJoin,
  }) {
    _onTerminated[index]?.call(error: error, didJoin: didJoin);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CallCoordinator coordinator;
  late FakeCallBackend backend;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    coordinator = CallCoordinator.instance;
    coordinator.resetForTest();
    backend = FakeCallBackend();
    coordinator.overrideBackend(backend);
    coordinator.configureAutoRejoin(
      const AutoRejoinConfig(
        maxAttempts: 1,
        backoffBase: Duration(milliseconds: 0),
      ),
    );
  });

  Future<void> _pump() async => pumpEventQueue(times: 5);

  test('auto-rejoins once when conference terminates unexpectedly', () async {
    await coordinator.beginJoin(
      callId: 'call-123',
      meetingId: 'room-abc',
      jitsiUrl: 'https://jitsi.example.com/room-abc',
      audioOnly: true,
      displayName: 'Tester',
    );

    expect(backend.joinCalls, 1);

    backend.fireJoined();
    expect(coordinator.phase, CallPhase.connected);

    backend.fireTerminated(didJoin: true);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await _pump();

    expect(backend.joinCalls, 2, reason: 'second join attempt for auto-rejoin');
    expect(coordinator.phase, CallPhase.connecting);
  });

  test('does not auto-rejoin after explicit local hangup', () async {
    await coordinator.beginJoin(
      callId: 'call-123',
      meetingId: 'room-abc',
      jitsiUrl: 'https://jitsi.example.com/room-abc',
      audioOnly: true,
      displayName: 'Tester',
    );

    backend.fireJoined();
    await coordinator.userHangup();

    backend.fireTerminated(didJoin: true);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await _pump();

    expect(backend.joinCalls, 1);
    expect(coordinator.phase, CallPhase.ended);
  });

  test('ignores stale termination callbacks from older epochs', () async {
    await coordinator.beginJoin(
      callId: 'call-123',
      meetingId: 'room-abc',
      jitsiUrl: 'https://jitsi.example.com/room-abc',
      audioOnly: true,
      displayName: 'Tester',
    );

    backend.fireJoined();

    // Store the first termination callback (epoch 1).
    backend.fireTerminated(didJoin: true);
    await _pump();

    // After auto-rejoin we have a second callback list entry (epoch 2).
    backend.fireTerminated(index: 0, didJoin: true); // stale
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await _pump();

    expect(backend.joinCalls, 2, reason: 'no third join triggered by stale event');
    expect(coordinator.phase, CallPhase.connecting);
  });
}
