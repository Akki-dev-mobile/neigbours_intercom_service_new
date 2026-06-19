import 'package:neigbours_intercom_service/intercom_module.dart';

import 'intercom_session_store.dart';

class OneGateIntercomAuthPort implements IntercomAuthPort {
  @override
  Future<IntercomAuthTokens?> getTokens() async {
    final store = IntercomSessionStore.instance;
    final access = store.accessToken;
    if (access.isEmpty) return null;
    return IntercomAuthTokens(
      accessToken: access,
      idToken: store.idToken ?? access,
    );
  }
}

class OneGateIntercomContextPort implements IntercomContextPort {
  @override
  Future<int?> getSelectedSocietyId() async {
    final id = IntercomSessionStore.instance.societyId;
    return id > 0 ? id : null;
  }

  @override
  Future<String?> getCurrentUserUuid() async {
    return IntercomSessionStore.instance.userUuid;
  }

  @override
  Future<int?> getCurrentUserNumericId() async {
    final id = IntercomSessionStore.instance.userNumericId;
    return id > 0 ? id : null;
  }
}

class OneGateIntercomUploadPort implements IntercomUploadPort {
  @override
  Future<String?> uploadImage({
    required String filename,
    required List<int> bytes,
    String? contentType,
  }) async {
    // Wire to OneGate posts/media API when available.
    return null;
  }
}
