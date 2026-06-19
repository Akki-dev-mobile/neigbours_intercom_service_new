import 'package:neigbours_intercom_service/intercom_module.dart';

import 'intercom_ports.dart';
import 'intercom_session_store.dart';

/// Configures the reusable Call & Chats module for the OneGate app shell.
Future<void> bootstrapIntercomModule() async {
  await IntercomSessionStore.instance.load();

  IntercomModule.configure(
    IntercomModuleConfig.cubeOne(
      authPort: OneGateIntercomAuthPort(),
      contextPort: OneGateIntercomContextPort(),
      uploadPort: OneGateIntercomUploadPort(),
      appPackageName: 'com.futurescape.onegate',
    ),
  );
}
