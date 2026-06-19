import 'package:flutter/widgets.dart';

/// Global navigator key reserved for call-flow navigation (if needed from
/// non-UI entry points such as CallKit/FCM).
class CallNavigation {
  static final GlobalKey<NavigatorState> navKey = GlobalKey<NavigatorState>();
}
