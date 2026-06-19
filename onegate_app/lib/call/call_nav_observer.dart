import 'package:flutter/widgets.dart';

class CallNavObserver extends NavigatorObserver {
  @override
  void didPush(Route route, Route? previousRoute) {
    _log('PUSH', route, previousRoute);
  }

  @override
  void didPop(Route route, Route? previousRoute) {
    _log('POP', route, previousRoute);
  }

  @override
  void didReplace({Route? newRoute, Route? oldRoute}) {
    _log('REPLACE', newRoute, oldRoute);
  }

  @override
  void didRemove(Route route, Route? previousRoute) {
    _log('REMOVE', route, previousRoute);
  }

  void _log(String op, Route? route, Route? previousRoute) {
    final current = route?.settings.name ?? route?.runtimeType.toString();
    final prev = previousRoute?.settings.name ?? previousRoute?.runtimeType.toString();
    // Using print to ensure visibility even when log filtering is applied.
    // Example: NAV REPLACE → call → dashboard
    debugPrint('NAV $op → $current ← $prev');
  }
}
