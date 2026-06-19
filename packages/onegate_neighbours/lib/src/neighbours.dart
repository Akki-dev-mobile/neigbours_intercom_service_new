import 'package:flutter/material.dart';
import 'package:neigbours_intercom_service/intercom_module.dart' as nis;
import 'package:onegate_feature_core/onegate_feature_core.dart';

import 'neighbours_config.dart';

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
/// The host provides [FeatureHost] for auth/context/config boundaries.
Future<void> openNeighbours(
  BuildContext context, {
  required FeatureHost host,
  SocietyContext? ctx,
  NeighboursConfig? configOverride,
}) async {
  final effectiveCtx = ctx ?? host.currentContext();
  final baseConfig = host.featureConfig();
  final enabled = baseConfig.neighboursEnabled;

  if (!enabled) {
    host.log('Neighbours disabled by FeatureConfig');
    return;
  }

  final cfg = configOverride ?? const NeighboursConfig();
  final sdkConfig = nis.NeighboursConfig(
    postingEnabled: cfg.postingEnabled,
    commentsEnabled: cfg.commentsEnabled,
    mediaEnabled: cfg.mediaEnabled,
    allowedRoles: cfg.allowedRoles?.map(_mapRole).toSet(),
  );

  nis.tryOpenNeighbours(
    context,
    neighboursFeatureEnabled: enabled,
    currentRole: _mapRole(effectiveCtx.role),
    config: sdkConfig,
    onBlocked: (reason) => host.log(reason),
  );
}
