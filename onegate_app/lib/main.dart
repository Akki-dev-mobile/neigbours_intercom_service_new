import 'package:flutter/material.dart';

import 'call/call_coordinator.dart';
import 'call/call_nav_observer.dart';
import 'call/call_navigation.dart';
import 'intercom/intercom_bootstrap.dart';
import 'intercom/onegate_feature_host.dart';
import 'package:onegate_feature_core/onegate_feature_core.dart';
import 'package:onegate_guard_intercom/onegate_guard_intercom.dart';
import 'package:onegate_neighbours/onegate_neighbours.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  debugPrint('🧭 [OneGate] App starting');

  await bootstrapIntercomModule();

  await CallCoordinator.instance.initialize();
  final coldStart = await CallCoordinator.getAndClearColdStartCall();
  if (coldStart != null && coldStart.isNotEmpty) {
    debugPrint('🧭 [OneGate] Cold start payload received');
    await CallCoordinator.instance.handleColdStart(coldStart);
  }
  await CallCoordinator.instance.resumePendingJoinIfIdle();

  runApp(const OneGateApp());
}

class OneGateApp extends StatelessWidget {
  const OneGateApp({super.key});

  static const host = OneGateFeatureHost();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'OneGate',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1B5E20)),
        useMaterial3: true,
      ),
      navigatorKey: CallNavigation.navKey,
      navigatorObservers: [CallNavObserver()],
      home: const OneGateHome(host: host),
    );
  }
}

class OneGateHome extends StatelessWidget {
  const OneGateHome({super.key, required this.host});

  final FeatureHost host;

  @override
  Widget build(BuildContext context) {
    void safeNavigate(String label, VoidCallback action) {
      if (CallCoordinator.instance.isInCallFlow) {
        debugPrint('BLOCKED NAVIGATION DURING CALL → $label');
        return;
      }
      action();
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('OneGate'),
        backgroundColor: Theme.of(context).colorScheme.primaryContainer,
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(
                  Icons.shield_outlined,
                  size: 64,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(height: 16),
                Text(
                  'Call & Chats',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                Text(
                  'Reusable intercom module — OneApp is unchanged.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Colors.black54,
                      ),
                ),
                const SizedBox(height: 32),
                FilledButton.icon(
                  onPressed: () => safeNavigate(
                    'startIntercom',
                    () => startIntercom(context, host: host),
                  ),
                  icon: const Icon(Icons.phone_in_talk),
                  label: const Text('Guard Intercom'),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => safeNavigate(
                    'openNeighbours',
                    () => openNeighbours(context, host: host),
                  ),
                  icon: const Icon(Icons.groups_outlined),
                  label: const Text('Neighbours'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
