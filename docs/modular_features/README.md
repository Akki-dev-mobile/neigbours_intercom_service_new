# Modular Features (Neighbours + Guard Intercom)

This folder defines the **plug-and-play** architecture for extracting Neighbours and Guard Intercom into reusable Flutter feature packages and reusable backend services behind Kong.

## What exists in this repo today

- Current implementation is tightly coupled under:
  - `lib/screens/neighbour_screen.dart`
  - `lib/modules/household/intercom/*`
  - `lib/core/services/call_coordinator.dart` (call lifecycle coordinator)

## What we are building (incremental migration)

Flutter packages (in-repo path packages for now):
- `packages/onegate_feature_core`
- `packages/onegate_neighbours`
- `packages/onegate_guard_intercom`

Backend services (contracts in this repo for now):
- `neighbours-service` (OpenAPI: `docs/modular_features/openapi/neighbours-service.yaml`)
- `guard-intercom-service` (OpenAPI: `docs/modular_features/openapi/guard-intercom-service.yaml`)

Kong routes proposal:
- `docs/modular_features/kong/kong_modular_features_routes.yaml`

