import 'package:flutter/foundation.dart';
import 'package:onegate_feature_core/onegate_feature_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persists OneGate session data used by Call & Chats.
///
/// Populate these keys after OneGate login (Keycloak/OIDC). In debug builds,
/// empty values fall back to demo defaults so the module can be exercised.
class IntercomSessionStore {
  IntercomSessionStore._();

  static final IntercomSessionStore instance = IntercomSessionStore._();

  static const accessTokenKey = 'onegate_access_token';
  static const idTokenKey = 'onegate_id_token';
  static const societyIdKey = 'onegate_society_id';
  static const userUuidKey = 'onegate_user_uuid';
  static const userNumericIdKey = 'onegate_user_numeric_id';
  static const userRoleKey = 'onegate_user_role';
  static const flatIdKey = 'onegate_flat_id';

  /// Syntactically valid JWT for local dev when no token is stored.
  static const devJwt =
      'eyJhbGciOiJub25lIiwidHlwIjoiSldUIn0.'
      'eyJzdWIiOiIwMDAwMDAwMC0wMDAwLTAwMDAtMDAwMC0wMDAwMDAwMDAwMDAiLCJvbGRfZ2F0ZV91c2VyX2lkIjoxLCJ1c2VyX2lkIjoxLCJleHAiOjQxMDI0NDQ4MDB9.';

  String? _accessToken;
  String? _idToken;
  int? _societyId;
  String? _userUuid;
  int? _userNumericId;
  UserRole _role = UserRole.resident;
  String? _flatId;

  String get accessToken =>
      (_accessToken?.trim().isNotEmpty == true)
          ? _accessToken!.trim()
          : (kDebugMode ? devJwt : '');

  String? get idToken => _idToken;

  int get societyId => _societyId ?? (kDebugMode ? 1 : 0);

  String get userUuid =>
      (_userUuid?.trim().isNotEmpty == true)
          ? _userUuid!.trim()
          : '00000000-0000-0000-0000-000000000000';

  int get userNumericId => _userNumericId ?? (kDebugMode ? 1 : 0);

  UserRole get role => _role;

  String? get flatId => _flatId;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _accessToken = prefs.getString(accessTokenKey);
    _idToken = prefs.getString(idTokenKey);
    _societyId = prefs.getInt(societyIdKey);
    _userUuid = prefs.getString(userUuidKey);
    _userNumericId = prefs.getInt(userNumericIdKey);
    _flatId = prefs.getString(flatIdKey);
    _role = _parseRole(prefs.getString(userRoleKey));
  }

  Future<void> save({
    String? accessToken,
    String? idToken,
    int? societyId,
    String? userUuid,
    int? userNumericId,
    UserRole? role,
    String? flatId,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    if (accessToken != null) {
      _accessToken = accessToken;
      await prefs.setString(accessTokenKey, accessToken);
    }
    if (idToken != null) {
      _idToken = idToken;
      await prefs.setString(idTokenKey, idToken);
    }
    if (societyId != null) {
      _societyId = societyId;
      await prefs.setInt(societyIdKey, societyId);
    }
    if (userUuid != null) {
      _userUuid = userUuid;
      await prefs.setString(userUuidKey, userUuid);
    }
    if (userNumericId != null) {
      _userNumericId = userNumericId;
      await prefs.setInt(userNumericIdKey, userNumericId);
    }
    if (role != null) {
      _role = role;
      await prefs.setString(userRoleKey, role.name);
    }
    if (flatId != null) {
      _flatId = flatId;
      await prefs.setString(flatIdKey, flatId);
    }
  }

  SocietyContext toSocietyContext() {
    return SocietyContext(
      societyId: societyId.toString(),
      userId: userUuid,
      role: _role,
      flatId: _flatId,
    );
  }

  static UserRole _parseRole(String? raw) {
    switch (raw?.toLowerCase()) {
      case 'guard':
        return UserRole.guard;
      case 'admin':
        return UserRole.admin;
      case 'resident':
      default:
        return UserRole.resident;
    }
  }
}
