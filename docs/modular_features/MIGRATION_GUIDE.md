# Migration Guide (Current App → Plug-and-Play Features)

This repo currently hosts Neighbours + Intercom as app-coupled code:

- Neighbours entry UI: `lib/screens/neighbour_screen.dart` (tabs reuse intercom tabs)
- Intercom feature: `lib/modules/household/intercom/*`
- Call lifecycle coordinator: `lib/core/services/call_coordinator.dart`

Target state is **feature packages** + **backend services** that are reusable across apps:

- `packages/onegate_feature_core` (host boundary contracts)
- `packages/onegate_neighbours`
- `packages/onegate_guard_intercom`

## Migration principles

- **Strangler approach**: move code in small slices into packages, keep app working.
- **No host singletons inside packages**: replace `KeycloakService`, `ApiService`, `SecureStorageService` calls with `FeatureHost`.
- **No hard-coded URLs** inside feature packages: use `host.kongBaseUri()` and service-relative paths.
- **Backend enforces auth/roles**: UI flags only hide/disable.

## Phase 1 — Introduce host boundary (no behavior change)

1. Keep existing UI in place.
2. Implement a host adapter in the app layer:
   - Provides token via Keycloak (current)
   - Provides selected society/flat context (current providers/storage)
   - Provides local/remote feature flags
3. Add the new packages as path deps (development):
   - `onegate_feature_core`
   - `onegate_neighbours`
   - `onegate_guard_intercom`

Deliverable: host app compiles with packages present (no screen changes yet).

## Phase 2 — Extract data layer first (least UI disruption)

Intercom (high coupling today):
- Move API URL selection + headers building out of `IntercomService` into a package SDK client.
- Replace:
  - `KeycloakService.getAccessToken()` → `await host.authSession()`
  - `_societyBackendBaseUrl` / `_apiGatewayBaseUrl` / `_gateApiBaseUrl` → `host.kongBaseUri()`
  - society selection storage reads → `ctx = host.currentContext()`

Neighbours:
- Identify the real feature boundary:
  - “Neighbours directory” (Residents/Committee/Groups) vs “Society Feed” (posts/comments).
- Extract each into package data clients first, then unify UI later.

Deliverable: existing UI uses package SDK via adapters; no route changes required.

## Phase 3 — Extract UI screens into packages

1. Move widgets/screens file-by-file into:
   - `packages/onegate_neighbours/lib/src/ui/*`
   - `packages/onegate_guard_intercom/lib/src/ui/*`
2. Replace imports from `lib/core/*` with:
   - feature-local widgets, or
   - `onegate_feature_core` contracts, or
   - small reusable UI packages (if truly shared across apps).

Deliverable: host app routes point to package entry points.

## Phase 4 — Backend service split behind Kong

1. Route existing endpoints behind:
   - `/neighbours/v1/*`
   - `/intercom/v1/*`
2. Move/duplicate logic into:
   - `neighbours-service`
   - `guard-intercom-service`
3. Emit events to the notification pipeline (event bus).

Contracts:
- `docs/modular_features/openapi/neighbours-service.yaml`
- `docs/modular_features/openapi/guard-intercom-service.yaml`

## Phase 5 — Stabilize with contract testing + versioning

- Publish packages internally (or keep as git/path deps) with semver.
- Add API contract tests (OpenAPI-based) per service.
- Add integration smoke tests per feature package (golden tests for key screens).

