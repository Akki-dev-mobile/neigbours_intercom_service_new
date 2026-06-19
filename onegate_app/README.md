# OneGate App

Standalone OneGate Flutter shell that consumes the reusable Call & Chats module.

Parent repo: [neigbours_intercom_service_new](https://github.com/Akki-dev-mobile/neigbours_intercom_service_new)

## Run

```bash
cd onegate_app
flutter pub get
flutter run
```

## Integration

On startup, `bootstrapIntercomModule()` configures `neigbours_intercom_service`
via auth/context ports backed by `IntercomSessionStore` (SharedPreferences).

After OneGate login, persist session keys:

- `onegate_access_token`
- `onegate_society_id`
- `onegate_user_uuid`
- `onegate_user_numeric_id`
- `onegate_user_role` (`resident` | `guard` | `admin`)

In debug builds, demo JWT + society `1` are used when keys are empty.

## Entry points

- **Guard Intercom** → `startIntercom(context, host: OneGateFeatureHost())`
- **Neighbours** → `openNeighbours(context, host: OneGateFeatureHost())`

See `../docs/modular_features/INTEGRATION_NEW_APP.md` for the full checklist.
