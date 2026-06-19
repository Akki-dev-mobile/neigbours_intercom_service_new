import 'package:flutter/material.dart';
import 'package:neigbours_intercom_service/intercom_module.dart' as nis;
import 'package:onegate_feature_core/onegate_feature_core.dart';

import 'guard_intercom_config.dart';

nis.NeighbourRole _mapRole(UserRole r) {
  switch (r) {
    case UserRole.resident:
      return nis.NeighbourRole.resident;
    case UserRole.guard:
      return nis.NeighbourRole.guard;
    case UserRole.admin:
      return nis.NeighbourRole.admin;
  }
}

/// Public entry point API for host apps.
///
/// Requires [IntercomModule.configure] in the host before first use.
Future<void> startIntercom(
  BuildContext context, {
  required FeatureHost host,
  SocietyContext? ctx,
  GuardIntercomConfig? configOverride,
}) async {
  final effectiveCtx = ctx ?? host.currentContext();
  final baseConfig = host.featureConfig();
  final enabled = baseConfig.guardIntercomEnabled;

  if (!enabled) {
    host.log('Guard Intercom disabled by FeatureConfig');
    return;
  }

  final cfg = configOverride ?? const GuardIntercomConfig();
  final sdkGuard = nis.GuardIntercomConfig(
    callsEnabled: cfg.callsEnabled,
    videoEnabled: cfg.videoEnabled,
    allowedRoles: cfg.allowedRoles?.map(_mapRole).toSet(),
  );

  nis.tryOpenIntercom(
    context,
    intercomFeatureEnabled: enabled,
    currentRole: _mapRole(effectiveCtx.role),
    config: sdkGuard,
    onBlocked: (reason) => host.log(reason),
  );
}
