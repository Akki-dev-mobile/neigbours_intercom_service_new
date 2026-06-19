import 'package:flutter_test/flutter_test.dart';
import 'package:onegate_feature_core/onegate_feature_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:new_one_app/intercom/intercom_bootstrap.dart';
import 'package:new_one_app/intercom/intercom_session_store.dart';
import 'package:new_one_app/intercom/onegate_feature_host.dart';
import 'package:neigbours_intercom_service/intercom_module.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await IntercomSessionStore.instance.load();
  });

  test('bootstrap configures IntercomModule', () async {
    await bootstrapIntercomModule();
    expect(IntercomModule.isConfigured, isTrue);
  });

  test('FeatureHost reads session store context', () async {
    await IntercomSessionStore.instance.save(
      societyId: 42,
      userUuid: 'user-abc',
      role: UserRole.resident,
      flatId: 'B-202',
    );

    const host = OneGateFeatureHost();
    final ctx = host.currentContext();

    expect(ctx.societyId, '42');
    expect(ctx.userId, 'user-abc');
    expect(ctx.role, UserRole.resident);
    expect(ctx.flatId, 'B-202');
  });
}
