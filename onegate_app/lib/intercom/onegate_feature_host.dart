import 'package:onegate_feature_core/onegate_feature_core.dart';

import 'intercom_session_store.dart';

/// Bridges OneGate app session data into plug-and-play feature packages.
class OneGateFeatureHost implements FeatureHost {
  const OneGateFeatureHost();

  static const kongBase = 'https://apigw.cubeone.in';

  @override
  Uri kongBaseUri() => Uri.parse(kongBase);

  @override
  SocietyContext currentContext() =>
      IntercomSessionStore.instance.toSocietyContext();

  @override
  FeatureConfig featureConfig() => const FeatureConfig(
        neighboursEnabled: true,
        guardIntercomEnabled: true,
      );

  @override
  Future<AuthSession> authSession() async {
    final token = IntercomSessionStore.instance.accessToken;
    return AuthSession(accessToken: token);
  }

  @override
  void track(String name, {Map<String, Object?> props = const {}}) {}

  @override
  void log(String message, {Object? error, StackTrace? stackTrace}) {
    // ignore: avoid_print
    print('[OneGateFeatureHost] $message${error != null ? ' → $error' : ''}');
  }
}
