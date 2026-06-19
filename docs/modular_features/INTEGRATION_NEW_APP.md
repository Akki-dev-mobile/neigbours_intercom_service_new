# Integrate Neighbours + Guard Intercom into a New Flutter App

## 1) Add path / git dependencies

During development (monorepo or vendor copy):
- `onegate_feature_core`
- `onegate_neighbours`
- `onegate_guard_intercom`

## 2) Implement `FeatureHost`

Create an app-shell adapter implementing:
- `kongBaseUri()` (Kong base URL)
- `currentContext()` (societyId/flatId/userId/role)
- `featureConfig()` (feature enable/disable + flags)
- `authSession()` (access token + optional refresh callback)

## 3) Add entry points to your UI

- Neighbours:
  - `openNeighbours(context, host: host);`
- Guard Intercom:
  - `startIntercom(context, host: host);`

## 4) Enable/disable via config

- Set `FeatureConfig.neighboursEnabled` / `FeatureConfig.guardIntercomEnabled`
- For per-feature toggles, pass typed config overrides:
  - `NeighboursConfig(postingEnabled: false)`
  - `GuardIntercomConfig(videoEnabled: true)`

## 5) Backend readiness checklist

Kong routes (example):
- `docs/modular_features/kong/kong_modular_features_routes.yaml`

Service contracts:
- `docs/modular_features/openapi/neighbours-service.yaml`
- `docs/modular_features/openapi/guard-intercom-service.yaml`

