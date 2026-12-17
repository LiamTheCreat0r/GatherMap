# Gather Map

> Development guide (architecture, libraries, logger, `.env`, tests, Git
> conventions): **[DOCUMENTATION.md](DOCUMENTATION.md)**.

## Supabase configuration

Pull your project down:

```bash
npm i -g supabase          # or: brew install supabase/tap/supabase
supabase login
supabase init              # creates supabase/ folder with config.toml
supabase link --project-ref <your-project-ref>
```

Schema (tables, RLS, functions, triggers):

```bash
supabase db pull
```

Data (optional, local only — `supabase/` is gitignored):

```bash
supabase db dump --data-only -f supabase/seed.sql
```

Run database:

```bash
supabase start && supabase db reset
```

## Running the app

Configuration is compile-time. `.env` is gitignored and holds `SUPABASE_URL`
and `SUPABASE_PUBLISHABLE_KEY`, plus the optional `KLIPY_API_KEY` (a free key
from <https://partner.klipy.com>; a key in testing mode is limited to 100
requests per hour) that turns on GIFs in the chat; without it the composer
offers polls only. The optional `FIREBASE_*` keys turn on push notifications
on Android (see [Push notifications](#push-notifications-android)):

```bash
flutter pub get
flutter run --dart-define-from-file=.env
```

## Releases and mandatory updates (Android)

Every push to `main` that passes analyze and the tests runs the `apk` job of
`.github/workflows/dart.yml`. It builds one release APK per ABI
(`--split-per-abi`, about 30 MB each) and publishes them as the GitHub release
`build-<run number>`:
`gathermap-<version>-build-<N>-{arm64-v8a,armeabi-v7a,x86_64}.apk`. The
release keystore comes from the `ANDROID_KEYSTORE_*` secrets: every build must
be signed with the same key, or Android refuses to install it over the
previous one.

An installed CI build checks
`https://api.github.com/repos/LiamTheCreat0r/GatherMap/releases/latest` when it
starts, when it comes back to the foreground (at most once an hour) and from
Paramètres → « Rechercher une mise à jour ». If the release is newer, the
« Mise à jour requise » screen replaces the whole app until the user installs
it: there is no « Plus tard ». The app downloads the APK for its ABI, checks
the SHA-256 that GitHub reports, and opens Android's installer. The first time,
Android asks to allow « Installer des applis inconnues » for Gathermap. If the
check fails (offline, GitHub rate limit, no APK for the device), the app is not
blocked.

Only CI builds check. CI passes `--dart-define=BUILD_NUMBER=<N>` and the app
compares that number with the tag. It does not compare the Android
`versionCode`, which `--split-per-abi` turns into `abi × 1000 + N`. Debug and
profile builds, iOS, web and local `flutter build --release` builds have no
`BUILD_NUMBER`, so they never check. To try the update flow locally, build a
release with an older `BUILD_NUMBER` than the latest release and the same
keystore (`android/key.properties`).

## Authentication

Sign-in is Supabase Auth: Google and Apple first, then email + password.
Credentials live in `auth.users`; the app only ever touches `public.profiles`.

The email path asks for the address first, then calls the
`email_account_status` database function
(`supabase/migrations/20261210120000_email_account_status.sql`) to pick the next
step: the password for an existing account, the account creation for a new
address, or the provider button for a Google/Apple-only account. **Push that
migration** (`supabase db push`) before trying it: without the function the
email step reports « Impossible de vérifier cette adresse ». It lets anyone with
the publishable key check whether an address is registered — the usual
trade-off of an identifier-first login.

### One-time dashboard setup

1. **Redirect URLs** — Authentication → URL Configuration. Set **Site URL** to
   something real (a placeholder such as `https://gathermap.app` is enough in
   development) and add `app.gathermap://login-callback` to **Redirect URLs**.
   That is the value of `AUTH_REDIRECT_URL` in
   `lib/controllers/auth_controller.dart`; it must match the Android
   intent-filter in `android/app/src/main/AndroidManifest.xml` and the iOS
   `CFBundleURLTypes` scheme in `ios/Runner/Info.plist`.

   Both entries matter: an unlisted `redirect_to` is **silently replaced by the
   Site URL**, so the confirmation or recovery link opens `http://localhost:3000`
   in a browser instead of the app. An `access_denied` / `otp_expired` page on
   localhost is that fallback, not an app bug.
2. **Email** — keep "Confirm email" on; the app handles both settings. Set the
   minimum password length to at least 6, the value of `kMinPasswordLength` in
   `lib/views/auth/auth_validators.dart`, otherwise the form accepts a password
   the server rejects. The built-in mailer is development-only — see
   [Email delivery](#email-delivery).
3. **Google** — in Google Cloud Console create an OAuth client whose authorised
   redirect URI is `https://<project-ref>.supabase.co/auth/v1/callback`, then
   paste the id and secret into Authentication → Providers.
4. **Apple** — needs a paid Apple Developer account (Service ID + key). App
   Store guideline 4.8 makes it mandatory as soon as Google sign-in is offered.
5. **Native Google/Apple sheets** — optional, see
   [Native Google and Apple sign-in](#native-google-and-apple-sign-in). Without
   them both buttons keep using the browser.
6. **Deep link scheme** — `app.gathermap` is both the bundle id and the URL
   scheme. Renaming it means editing the two platform files above, the Supabase
   redirect list, and rebuilding.

### Native Google and Apple sign-in

« Continuer avec Google » opens Google's own account sheet on Android and iOS,
and « Continuer avec Apple » the system sheet on iOS. The sheet returns an ID
token that Supabase verifies (`signInWithIdToken`), so there is no browser
round trip and no deep link. Apple on Android, and both on the web, keep the
browser flow; so does Google in any build without its client ids.

**Google** — in Google Cloud Console → APIs & Services → Credentials, in the
project that holds the existing Web client:

1. **Web application** client (the one Supabase already uses): its id is
   `GOOGLE_WEB_CLIENT_ID`. Android needs it to get an ID token at all.
2. **Android** client: package `app.gathermap` and the **SHA-1** of each
   signing key — the debug key (`keytool -list -v -keystore
   ~/.android/debug.keystore -alias androiddebugkey -storepass android`) and
   the CI release keystore. Nothing from it goes in the app; Google matches the
   APK's signature. A missing SHA-1 shows « La connexion avec Google n'est pas
   configurée… ».
3. **iOS** client: bundle id `app.gathermap`. Its id is `GOOGLE_IOS_CLIENT_ID`;
   copy `ios/Flutter/GoogleSignIn.xcconfig.example` to
   `ios/Flutter/GoogleSignIn.xcconfig` (gitignored) and put its "iOS URL scheme"
   (the reversed id) in `GOOGLE_REVERSED_CLIENT_ID`.
4. Supabase → Authentication → Providers → Google: add the Web **and** iOS ids
   to **Client IDs** (comma-separated, Web first), so tokens issued for either
   audience are accepted. If iOS sign-in is refused with a nonce error, turn on
   **Skip nonce checks** there (Google's iOS SDK adds a nonce of its own).

Then add the ids to `.env` (and `GOOGLE_WEB_CLIENT_ID` as a repository secret,
which the CI APK build passes along):

```
GOOGLE_WEB_CLIENT_ID=1234-abc.apps.googleusercontent.com
GOOGLE_IOS_CLIENT_ID=1234-def.apps.googleusercontent.com
```

**Apple** (paid Apple Developer account):

1. Certificates, Identifiers & Profiles → the App ID `app.gathermap` → enable
   **Sign in with Apple**. The app already declares it in
   `ios/Runner/Runner.entitlements`; a team without the capability (e.g. a free
   personal team) cannot sign a device build with it.
2. Supabase → Authentication → Providers → Apple: add `app.gathermap` to
   **Client IDs**, next to the Service ID the browser flow uses.

Apple only shares the name on the very first sign-in, so names still come from
onboarding.

### Email delivery

The built-in mailer is a development convenience with hard limits:

- it delivers **only to addresses of your Supabase organisation**; any other
  address fails with `email_address_not_authorized`;
- it is capped at **2 emails per hour per project** (Authentication → Rate
  Limits), and at one every 60 seconds to the same address;
- every send **rotates the token**, so only the newest link works. An older
  email reports `otp_expired` — and so does a link a mail scanner prefetched
  before you tapped it.

For anything past a quick test, configure custom SMTP (Authentication → Emails →
SMTP Settings).

To skip delivery entirely while developing, turn **Confirm email** off
(Authentication → Sign In / Providers → Email, then Save). Sign-up then returns a
session and the app goes straight to onboarding. Re-enable it before release,
together with custom SMTP. This only affects sign-up: password-reset and resend
emails still go through the mailer and stay slow until SMTP is configured.

To iterate locally, run the stack and read the mail it captures in Inbucket at
`http://localhost:54324`, with no delivery or rate limits:

```bash
supabase start      # prints the local API URL and anon key for .env
supabase db reset
```

The login screen keeps the address waiting for its link and offers **Renvoyer
l'e-mail**, so an expired or lost link can be replaced from the app. Confirm on
the device that signed up: the PKCE verifier that completes the exchange is
stored there.

### Schema

`supabase/migrations/20261019090000_profiles_and_rls.sql` creates
`public.profiles`, the `on_auth_user_created` trigger that seeds a row from the
sign-up metadata, and the RLS policies for every table. Apply it with:

```bash
supabase db push      # linked project
supabase db reset     # local stack
```

The migration opens with a dev reset: it drops the old `public."user"` table and
clears the content that referenced it.

Until it has been applied, a signed-in account cannot load its profile: PostgREST
answers `Could not find the table 'public.profiles'` (PGRST205) and the gate
shows **Impossible de charger votre profil** with a **Réessayer** button.

### Event photos

`supabase/migrations/20261217100000_event_photos.sql` creates the
`event_photos` table **and** the private `event-photos` Storage bucket (10 MB
per file, images only) with its policies, so `supabase db push` is all it
takes; nothing to click in the dashboard. It replaces the old hand-made
`event_photos` table. Files left behind by a deleted event or account stay in
the bucket but can no longer be read; clear them from the Storage page if
needed.

## Push notifications (Android)

An event invitation (direct or through a circle), a friend request and an
accepted request send a push notification; tapping it opens the event on the
map or the account page. **Supabase decides who is notified; Firebase Cloud
Messaging only delivers** (Android cannot wake a closed app any other way):

```
event_invitation / event_circle / friend
  → triggers insert a public.notification row (not to oneself, not from
    someone the recipient blocked, once per recipient and event)
  → a trigger posts it to the send-push Edge Function (pg_net)
  → the function sends it to the recipient's device_token rows through FCM
```

Everything server-side is in
`supabase/migrations/20261217180000_push_notifications.sql` and
`supabase/functions/send-push/`. Without the steps below the app works as
before: no prompt, no token, and notifications are recorded but never sent.

### One-time setup

1. **Firebase project** (free plan): in <https://console.firebase.google.com>,
   create a project, then *Add app → Android* with the package
   `app.gathermap`. No `google-services.json` goes in the repo: copy four of
   its values into `.env` (and as repository secrets for CI):

   ```
   FIREBASE_API_KEY=...              # client[0].api_key[0].current_key
   FIREBASE_APP_ID=1:...:android:... # client[0].client_info.mobilesdk_app_id
   FIREBASE_MESSAGING_SENDER_ID=...  # project_info.project_number
   FIREBASE_PROJECT_ID=...           # project_info.project_id
   ```

2. **Service account for sending**: *Project settings → Service accounts →
   Generate new private key*, then store it and a random shared secret in the
   function's secrets (and delete the downloaded file):

   ```bash
   supabase secrets set FIREBASE_SERVICE_ACCOUNT="$(jq -c . service-account.json)"
   supabase secrets set PUSH_SECRET="$(openssl rand -hex 32)"
   ```

3. **Deploy the function and the schema**. `--no-verify-jwt` because the
   caller is the database, which checks in with `PUSH_SECRET` instead:

   ```bash
   supabase functions deploy send-push --no-verify-jwt
   supabase db push
   ```

4. **Tell the database where to send**, in the SQL editor (same secret as
   step 2):

   ```sql
   select vault.create_secret(
     'https://<project-ref>.supabase.co/functions/v1/send-push',
     'push_function_url'
   );
   select vault.create_secret('<PUSH_SECRET>', 'push_secret');
   ```

When something does not arrive: `public.notification` shows what was queued
(`sent_at` is set once the function ran), `net._http_response` the function's
answers, and the function's logs FCM's refusals. Tokens FCM no longer knows are
deleted by the function.

The app asks for the permission once, the first time the tabs are shown after
signing in; **Paramètres → Notifications** asks again or explains how to turn
them on in Android's settings. Signing out removes the device's token.

**iOS is not wired yet.** It needs a paid Apple Developer account, an APNs key
uploaded to Firebase, the Push Notifications capability (`aps-environment` in
`Runner.entitlements`), the `remote-notification` background mode, an iOS
deployment target of 15, and an iOS branch in
`FirebasePushMessaging.fromEnvironment`.

## Dart type generation

Model types are generated from the linked project's schema by the **Supadart**
CLI (one file per table in `lib/models/`, each with a "auto-generated by
Supadart" header). The config is `supadart.yaml`:

```yaml
SUPABASE_URL: env(SUPABASE_URL)
SUPABASE_API_KEY: env(SUPABASE_API_KEY)   # secret key (sb_secret_...) or service_role
schemas:
    - public
```

A table mapping there — for example `profiles: Profile` (see `mappings:` in
`supadart.yaml`) — decides the class name. The accessor keeps the table name
(`client.profiles`).

Regenerate:

```bash
# SUPABASE_URL and SUPABASE_API_KEY set in the environment or in supadart.yaml
supadart

# or explicitly
supadart --url <supabase_url> --key <supabase_secret_key>

# initialize a config file
supadart --init

# generate from schemas other than public (the first keeps plain names)
supadart --schema public,inventory
```

Then apply the analyzer's fixes to the output, which `flutter analyze` (and so
CI) would otherwise flag:

```bash
dart fix --apply lib/models
```

Each generated table exposes a row class (`Event` with typed fields),
static column tokens (`Event.c_scheduledAt`), payload builders
(`Event.insert(...)`, `Event.update(...)`) and converters
(`Event.converter(...)`, `Event.converterSingle(...)`), plus a
`client.event` extension on `SupabaseClient`.

**Never edit `lib/models/*.dart` by hand** — changes are overwritten on the
next generation. Feature code must not import them either: only the mapper in
`features/<name>/data/` bridges generated rows and domain entities.

## Logo, app icons and launch screen

The master logo is a flat-colour 5000×5000 PNG (orange mascot over a cream sky
and a green/teal globe). Everything else is derived from it:

| File | Used for |
|------|----------|
| `assets/branding/gathermap_icon.png` | the full square logo; launcher icons (iOS, legacy Android, web) |
| `assets/branding/gathermap_mascot.png` | the transparent mascot, drawn in-app by `AppLogo` (`lib/core/widgets/app_logo.dart`) |
| `assets/launcher/adaptive_foreground.png` | Android adaptive + themed (monochrome) icon foreground |
| `assets/launcher/splash.png`, `splash_android12.png` | native launch screens |

`assets/launcher/` only feeds the generators and is not bundled in the app.

After changing the logo, regenerate in this order:

```bash
# 1. Cut the mascot out and rebuild the images above (needs Pillow + numpy)
python3 tool/branding/generate_logo_assets.py path/to/gathermap.png

# 2. Launcher icons for Android, iOS and web (config: flutter_launcher_icons.yaml)
dart run flutter_launcher_icons

# 3. Native launch screens (config: flutter_native_splash.yaml)
dart run flutter_native_splash:create
```

Step 2 rewrites `ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS`
in `ios/Runner.xcodeproj/project.pbxproj` to `AppIcon`; revert that hunk. Step 3
re-indents `ios/Runner/Info.plist`; only its `UIStatusBarHidden` key matters.
