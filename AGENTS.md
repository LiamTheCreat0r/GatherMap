# Gathermap — Agent Guide

Flutter app (Dart SDK `^3.11.4`, Flutter stable) backed by Supabase, organised
**feature-first with a clean-architecture core**:

```
lib/
├── main.dart          bootstrap only: Supabase.initialize → runApp
├── app/               MyApp, provider scope wiring, nav shell
├── core/              cross-feature code: state, error, di, routing, theme, widgets
├── data/supabase/     the Supabase client wrapper
├── models/            Supadart output (generated — never hand-edit)
└── features/<name>/   data/ → domain/ ← presentation/
```

Dependency rule inside a feature: `presentation → domain ← data`. Only
`data/` imports Supabase or `lib/models/`; `domain/` is plain Dart and
`presentation/` talks to repository interfaces.

## Commands

- `flutter pub get` — install deps.
- `flutter analyze` — must be clean; CI gate.
- `flutter test` — full suite (no `.env` or Supabase needed; tests never call the network).
- Single file: `flutter test test/features/events/presentation/event_controller_test.dart`
- Single test: `flutter test --plain-name "an event exactly at [now] counts as past"`
- Run the app: `flutter run --dart-define-from-file=.env`. Config is compile-time via `String.fromEnvironment` in `lib/main.dart`, so it must be passed at build/run time. `.env` is gitignored; it holds `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY`.
- CI (`.github/workflows/dart.yml`, `main` branch): `flutter pub get` → `flutter analyze` → `flutter test`. The `dart format` check is present but commented out.

## Architecture notes

- **Dependency wiring lives in `lib/core/di/providers.dart`.** `AppDependencies` builds the concrete repositories; `buildProviderScope()` wraps the app in the `MultiProvider`. This is the only place that chooses an implementation. Constructing the graph performs no I/O — the `SupabaseService` resolves its client on first query — so **never touch Supabase at construction time** (asserted by `test/app/providers_test.dart`).
- **Every controller extends `BaseController`** (`lib/core/state/base_controller.dart`, a `ChangeNotifier`). Use `runAction` for writes, `runQuery` for reads, `watchTable` for realtime. These **never throw** — failures land in `status`/`error`, rendered via `describeError` from `lib/core/error/describe_error.dart`.
- **The events feature is fully layered** (`domain/` + `data/` + `presentation/`), and so are the invite flow in `invitations/` (`EventInviteRepository`, `EventInvitePage`) and **friends' `FriendController`**. The other features (`auth`, `chats`, `circles`, `profile`), plus the older `EventInvitationController`, hold just a controller in `presentation/`, ported from the old MVC layout; they still query Supabase directly and should be migrated to the events shape when their UI is wired. `friends` stays on the unmigrated list in `test/architecture_test.dart` only because `BlockedUserController` still queries Supabase directly.
- **Friend requests:** a `friend` row is a request from `user_id_1` to `user_id_2` with `status` `pending` → `accepted` (`supabase/migrations/20261206190000_friend_requests.sql`, plus `20261206191000_friend_drop_ordered_pair_check.sql`, which drops a hosted-only `CHECK (user_id_1 < user_id_2)` that would refuse half the requests). Only the sender inserts (as `pending`, not if blocked), only the receiver updates (to `accepted`; clients may update the `status` column only), and either side deletes (decline, cancel, unfriend). One row per unordered pair. `FriendController` follows the session through a `ChangeNotifierProxyProvider` like `ProfileController`, and `relationTo(id)` decides the button each search result shows. `SupabaseFriendRepository` turns SQLSTATE `23505`/`42501` into a `FriendshipException` with a French message.
- **Account page** (`features/profile/presentation/account_page.dart`): profile header with a gear that pushes `AppRoutes.settings` (`SettingsPage`: Notifications/Confidentialité/Aide placeholders, sign-out, `AboutFooter`), the dark-mode switch, and `FriendSearchSection` (debounced people search; incoming requests show when the field is empty).
- **Theme mode is persisted:** `AppThemes.setThemeMode` saves through a `ThemeModeStore` (`shared_preferences` in the app); `main.dart` calls `AppThemes.restoreThemeMode(...)` before `runApp`. Tests pass an in-memory store and call `AppThemes.resetThemeModeForTest` in `tearDown`.
- **The event detail sheet** (`features/events/presentation/widgets/event_detail_sheet.dart`) drags as a whole: its content's `_SheetScrollPosition` grows the sheet before scrolling and scrolls back to the top before shrinking or closing it, with flick snapping on release. It reads its event from `EventController` (falling back to the one passed in), so edits show at once. Only the organiser (`currentUserId == event.ownerId`) gets the editors: « À propos » (`event.description`), « Lieu » (must be picked from the geocoder, so the pin moves too) and « Quand »; they write through `EventController.update`. The organiser counts as coming and cannot answer the RSVP buttons, which are still no-ops.
- **Creating an event** runs `createAndInviteEvent` (`features/map/presentation/map_page.dart`): the create dialog, then `EventInvitePage`, then the map focuses the new pin and opens its sheet. Inviting a friend inserts an `event_invitation`; inviting a circle inserts an `event_circle`, a live link that RLS (`is_event_circle_member`) turns into visibility for every current and future member. Circle members get no invitation row, so they are not in the guest list and cannot RSVP yet.
- **The provider scope is a `ChangeNotifierProxyProvider<AuthController, ProfileController>` for the session.** `ProfileController.syncSession` follows `AuthController.userId`: it loads the profile on a sign-in and clears it on a sign-out. It queues the work in a microtask because the proxy `update` runs during a build.
- **`AuthController` owns the Supabase session** (`features/auth/presentation/auth_controller.dart`). `initialize()` is what restores the persisted session and starts following auth changes; it is called once by `AuthGate`, deferred to a post-frame callback because it notifies synchronously. Never touch Supabase in a constructor.
- **`AuthGate` (`lib/features/auth/presentation/auth_gate.dart`) is `home:`** and decides between splash → login → password recovery → onboarding → `NavBarShell`. Auth screens are pushed from `LoginPage` with `MaterialPageRoute`s, not named routes.
- **There are no public events and no private accounts** (both columns dropped in `supabase/migrations/20261210090000_drop_private_and_public.sql`). An event is seen by its owner, its invitees, and members of the circles it is shared with. That rule lives in both the `event_select_visible` policy and `can_view_event`, so keep the two in step.
- Sign-up and onboarding share one 3-step bar (`OnboardingProgress`, `features/onboarding/presentation/widgets/`): `SignUpPage` is step 1 (email + password only; names are no longer sent as metadata), then the 2 steps of `lib/features/onboarding/presentation/onboarding_flow.dart` (identity, then city + birth date, which finishes) are 2–3. Email confirmation is off on the hosted project, so `signUp` returns a session and the gate goes straight to onboarding. Onboarding writes `profiles.onboarding_completed`. A `profiles` row is created by the `on_auth_user_created` trigger at sign-up, so the client only updates it.
- `AUTH_REDIRECT_URL` (default `app.gathermap://login-callback`, in `auth_controller.dart`) must match the Android intent-filter, the iOS `CFBundleURLTypes` scheme, and the Supabase redirect list. Setup steps are in the README.
- **Generated row types stay behind the data layer in the layered features.** `features/events/data/event_mapper.dart` is the single bridge to `lib/models/event.dart`; a schema regen can only ripple through the mapper. The unmigrated controllers (including `ProfileController`) still import `lib/models/` directly.
- Row access uses extension getters on the client (`client.event`, `client.profiles`, …) from `lib/models/supadart_header.dart`. Data sources and unmigrated controllers import that header explicitly.
- UI shell: `lib/app/shell/nav_bar_shell.dart` hosts the four tabs in an `IndexedStack` and builds each tab only once visited (starting MapLibre on launch would ANR). Detail routes in `AppRoutes.hiddenNavRoutes` hide the bottom bar through `CurrentRoute`; `AppRoutes.onGenerateRoute` (core routes) lives in `lib/core/routing/app_routes.dart`, and `onGenerateAppRoute` in `lib/app/app.dart` adds the feature pages (`/settings`) on top of it — that is what `MaterialApp` uses.
- The Messages tab still renders hard-coded placeholder models (`ChatItem`). The Events tab, the map, the create-event dialog and the event detail sheet (overview, guests and bring-list tabs) are wired to real controllers; the Events tab's guest avatars are still placeholder names.
- **Event bring-list ("qui ramène quoi ?", spec `specs/001-event-bring-list/`)** is a slice inside `features/events`: `domain/bring_item.dart` (types, `BringItemRules`, `sortForDisplay`, `BringListException`), `domain/bring_access.dart` (which controls the viewer gets), `data/bring_list_*` and `presentation/bring_list_controller.dart` + `widgets/bring_*`. The **rules live in the database**, in `supabase/migrations/20261207090000_event_bring_list.sql`: RLS limits writes to attendees (owner + accepted guests) before the start time, `bring_commitment_guard` locks the item row so concurrent commitments can never exceed the target, `bring_item_guard` refuses a target below what is committed, and a trigger on `event_invitation` releases a guest's commitments when they stop attending. Triggers raise `P0001` with keys (`bring_over_commit`, …) that `BringListMapper.mapError` turns into French messages. `event_bring_commitment.event_id` is copied from the item server-side so both tables stream on one `event_id` filter. The data layer reads these two tables as raw maps keyed by `BringColumns` (no Supadart rows yet). The `BringListTab` opens/closes the controller itself, so `EventDetailSheet` tests need no `BringListController` unless they open that tab. The RSVP buttons are still no-ops, so in-app only the organiser can contribute until they are wired.
- **Device location lives in `lib/services/location_service.dart`** (cross-feature glue, alongside `data/supabase/`): a `LocationProvider` seam over `geolocator` (hand-written fakes in tests) plus a `LocationService.locate()` that never throws and folds denials into a `LocationResult`. The locate button in `features/map/presentation/widgets/map_widget.dart` takes an injectable `LocationService`. Android declares `ACCESS_FINE/COARSE_LOCATION`, iOS declares `NSLocationWhenInUseUsageDescription`; the browser prompts on its own (web needs HTTPS/localhost).

## Generated code & Supabase

- `lib/models/*.dart` are generated by the **Supadart** CLI from the linked project schema (files carry a "auto-generated by Supadart" header); config is `supadart.yaml`. **Do not hand-edit them** — regenerate with `supadart` (needs `SUPABASE_URL` + a _secret_ `SUPABASE_API_KEY`). `supadart.yaml` maps `profiles: Profile`, which names the class; the accessor keeps the table name (`client.profiles`). After a regen, run `dart fix --apply lib/models`: Supadart 2.1 emits `if (x != null)` map entries that `use_null_aware_elements` flags, and analyze is a CI gate. Since 2.1, generated `id`/`created_at` fields are non-null and numeric columns are sent as strings in `insert`/`update` payloads.
- The README "Dart type generation" section was rewritten to match this; the old `tool/gen_types.sh` / `.githooks` instructions referred to files that do not exist in this repo.
- `supabase/` is gitignored **except `supabase/migrations/`** (see `.gitignore`), so schema changes must land as a migration there. The linked project config (`config.toml`, `.temp/`) stays local. There is no `supabase/seed.sql` despite the README's `db dump` example.
- Schema/RLS lives in `supabase/migrations/20261019090000_profiles_and_rls.sql`: `public.profiles` (keyed to `auth.users`), the `on_auth_user_created` trigger, helper functions used by the policies, and RLS for every table. It opens with a destructive dev reset (drops `public."user"`).
- Keep `supabase_flutter` and `postgrest` pinned to the `3.0.0-dev.9` prereleases in `pubspec.yaml`; the generated model output depends on them.

## Testing quirks

- Controller tests use hand-written fakes; no mockito/mocktail, no live DB. `EventController` tests pass a `_FakeEventRepository` implementing the domain interface, so they never touch Supabase.
- Feed state directly where a setter is marked `@visibleForTesting`.
- Widget tests that mount the app must stub the map plugin by replacing `MapLibrePlatform.createInstance` with a fake `MapLibreMethodChannel` (see `test/widget_test.dart`); otherwise disposal throws `LateInitializationError`.
- Widget tests host `NavBarShell` on `buildProviderScope` + `MaterialApp` rather than pumping `MyApp` (which goes through `AuthGate` and would need a session). See `test/widget_test.dart`.
- Auth state in widget tests is faked with the `@visibleForTesting` seams: `AuthController.setSessionForTest(session)` and `ProfileController.setCurrent(profile)`. `setSessionForTest` also marks the controller initialized, so `AuthGate`'s deferred `initialize()` never reaches for `Supabase.instance`. `test/features/auth/presentation/auth_gate_test.dart` also has one test that skips the seam (`authController(..., initialize: false)`) to exercise the gate's own restore, which is where notifying during build would surface. See `test/support/auth_harness.dart`.
- Auth requests are tested for real by `test/support/auth_harness.dart`: `authController(handler)` builds a `SupabaseClient` on a `MockClient` (in-memory PKCE/session storage, no refresh timer) and initializes it like `AuthGate` does. Use it for sign-up/sign-in/resend flows and for the login screen's confirmation notice — no network involved.
- GoTrue failures reach the app **without their error code**: `supabase_auth` keeps an error code only when the response's `code` field is a string, while GoTrue puts the HTTP status there and the identifier in `error_code`. `authErrorMessage` therefore matches identifiers first and GoTrue's wording second; keep both in step when adding a message. `AuthController` detects the unconfirmed-address refusal the same way.
- `pumpAndSettle()` never quiesces on the Map tab (`LoadingDots` animates forever under the fake platform) nor on `SplashScreen` — use bounded `pump(...)` there.
- `CreateEventDialog` takes an optional `AddressSearch`, so the geocoder can be stubbed instead of hitting MapTiler.
- Friends tests use `test/support/fake_friend_repository.dart` (an in-memory `FriendRepository` with the same pair/duplicate rules as the database). `AccountPage(searchDebounce: Duration.zero)` skips the typing delay; a `tester.pump()` is still needed for the zero-length timer.

## Conventions

- `STYLE_GUIDE.md` governs naming (files `snake_case`, classes `PascalCase`, members `camelCase`) and git: commits `Feat-(Description)` / `Fix-(Description)` / `Doc-(Description)`; branches `feat-(description)` / `fix-(description)`.
- Lints come from `flutter_lints` via `analysis_options.yaml`; `build/` and platform dirs (`android/`, `ios/`, `web/`, …) are excluded from analysis.
- `lib/core/logging/logs.dart` wraps `package:logging`; `lib/core/theme/` exposes colors/text styles as `ThemeExtension`s read through the `context.colors` / `context.textStyles` getters.
- Shared presentation widgets (`SectionTitle`, `Avatar`, `AvatarRow`, `PageHeader`, `LoadingDots`, `AppPrimaryButton`/`AppSecondaryButton`/`AppErrorText`, `AppTextField`, `AppLogo`, `SplashScreen`) live in `lib/core/widgets/`; feature-specific ones stay under `features/<name>/presentation/widgets/`.

## Branding

- `AppLogo` draws the transparent mascot (`assets/branding/gathermap_mascot.png`); `color:` recolours it via `BlendMode.srcIn`. It appears on `SplashScreen`, `LoginPage`, the first onboarding step, the settings page's `AboutFooter`, and in white on the tab pages' `PageHeader(showLogo: true)` (which asserts it is not combined with `leading`).
- The accent colour is the logo orange `#FF8000` (`CustomColors.accentColor`, `AppThemes.primaryBrand`).
- Launcher icons and native launch screens are **generated** — never hand-edit `android/.../res/mipmap-*`, `drawable*/` splash images, `AppIcon.appiconset`, `LaunchImage.imageset`, `web/icons`, or `web/splash`. Config lives in `flutter_launcher_icons.yaml` and `flutter_native_splash.yaml`; the README's "Logo, app icons and launch screen" section has the regeneration steps (`tool/branding/generate_logo_assets.py` first).
- `SplashScreen` continues the native splash: same background colours and a 160 dp logo dead centre. Keep `SplashScreen.logoSize`, the 640 px `assets/launcher/splash.png`, and the colours in `flutter_native_splash.yaml` in step.
- `main.dart` calls `FlutterNativeSplash.remove()` after `runApp`; it only acts on web, where the splash is an `<img>` in `index.html`.
- `AboutFooter` reads the version through `package_info_plus`; tests pass `loadVersion:` instead because there is no platform channel.
