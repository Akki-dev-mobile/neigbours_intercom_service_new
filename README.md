# Neighbours Intercom Service (OneGate)

Reusable **Call & Chats** module for OneGate and other Flutter apps.  
Extracted from CubeOne OneApp — host apps inject auth, society context, and API endpoints.

## Repository layout

```
neigbours_intercom_service/   # Core UI + chat/call services (Flutter package)
packages/
  onegate_feature_core/       # FeatureHost contract (auth/context/config)
  onegate_neighbours/         # openNeighbours() entry API
  onegate_guard_intercom/     # startIntercom() entry API
  flutter_callkit_incoming/   # CallKit wrapper (iOS/Android)
onegate_app/                  # Standalone OneGate app shell (demo + integration)
docs/modular_features/        # Architecture & integration guides
```

## Quick start (OneGate app)

```bash
git clone https://github.com/Akki-dev-mobile/neigbours_intercom_service_new.git
cd neigbours_intercom_service_new/onegate_app
flutter pub get
flutter run
```

## Use as a Flutter package in your app

Add to `pubspec.yaml`:

```yaml
dependencies:
  neigbours_intercom_service:
    git:
      url: https://github.com/Akki-dev-mobile/neigbours_intercom_service_new.git
      path: neigbours_intercom_service
      ref: main
  onegate_feature_core:
    git:
      url: https://github.com/Akki-dev-mobile/neigbours_intercom_service_new.git
      path: packages/onegate_feature_core
      ref: main
  onegate_guard_intercom:
    git:
      url: https://github.com/Akki-dev-mobile/neigbours_intercom_service_new.git
      path: packages/onegate_guard_intercom
      ref: main
```

Configure before first use:

```dart
import 'package:neigbours_intercom_service/intercom_module.dart';

IntercomModule.configure(
  IntercomModuleConfig.cubeOne(
    authPort: MyAuthPort(),
    contextPort: MyContextPort(),
  ),
);
```

Open screens:

```dart
import 'package:onegate_guard_intercom/onegate_guard_intercom.dart';

await startIntercom(context, host: myFeatureHost);
```

See `docs/modular_features/INTEGRATION_NEW_APP.md` and `onegate_app/README.md`.

## Session keys (OneGate login)

After login, persist via `IntercomSessionStore` (see `onegate_app/lib/intercom/`):

- `onegate_access_token`
- `onegate_society_id`
- `onegate_user_uuid`
- `onegate_user_numeric_id`
- `onegate_user_role` (`resident` | `guard` | `admin`)

## License

Private — Futurescape / CubeOne internal use.
