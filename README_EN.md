<div align="center">

# SubsTracker App

[简体中文](README.md) | **English**

**Manage your SubsTracker subscriptions on Android and iOS**

Track upcoming renewals, record payments and compare monthly spending. Connect your own SubsTracker server to set up local reminders and home screen widgets.

[![CI](https://github.com/Squarelan/SubsTracker-App/actions/workflows/ci.yml/badge.svg)](https://github.com/Squarelan/SubsTracker-App/actions/workflows/ci.yml)
[![Latest release](https://img.shields.io/github/v/release/Squarelan/SubsTracker-App)](https://github.com/Squarelan/SubsTracker-App/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/Squarelan/SubsTracker-App/total)](https://github.com/Squarelan/SubsTracker-App/releases)
![Flutter](https://img.shields.io/badge/Flutter-3.50%2B-02569B?logo=flutter&logoColor=white)
![Dart](https://img.shields.io/badge/Dart-3.14%2B-0175C2?logo=dart&logoColor=white)
![Platform](https://img.shields.io/badge/Platform-Android%207.0%2B%20%7C%20iOS%2015.0%2B-22C55E)
![License](https://img.shields.io/badge/License-MIT-blue.svg)

**[Download latest](https://github.com/Squarelan/SubsTracker-App/releases/latest) · [Deploy the server](https://github.com/Squarelan/SubsTracker) · [Changelog](CHANGELOG.md) · [Report an issue](https://github.com/Squarelan/SubsTracker-App/issues)**

</div>

## Screenshots

| Light mode | Dark mode | Navigation and glass controls |
| :---: | :---: | :---: |
| <img src="docs/screenshots/subscriptions.png" width="260" alt="Light mode"> | <img src="docs/screenshots/dark.png" width="260" alt="Dark mode"> | <img src="docs/screenshots/navigation.png" width="260" alt="Navigation and glass controls"> |

![Tablet · subscription list and details](docs/screenshots/tablet.png)

These screenshots show the Chinese UI rendered from the v1.1.0 Flutter screens with sample data in a test environment. Fonts, system bars and native iOS glass effects may differ on devices.

---

## Table of Contents

1. [Overview & Backend Requirements](#overview--backend-requirements)
2. [Feature Matrix](#feature-matrix)
3. [Installation & Quick Start](#installation--quick-start)
4. [Custom CI/CD & Fork Builds](#custom-cicd--fork-builds)
5. [Deep Link Scheme](#deep-link-scheme)
6. [Local Development & Project Structure](#local-development--project-structure)
7. [Security & Privacy](#security--privacy)
8. [License & Acknowledgments](#license--acknowledgments)

---

## Overview & Backend Requirements

The app uses **Flutter, Riverpod and GoRouter** to connect to your self-hosted server through its mobile API.

- **Full Web Console Parity**: Manage subscriptions, dual-basis analytics dashboard, notification/scheduler logs, all **11 remote notification channels** (with 14 redacted secret fields), minute-level delivery windows, MCP / third-party API tokens, admin password rotation, and JSON backup/restore natively.
- **Native Mobile Craft**: Offline snapshot caching, swipe-to-renew & management gestures, haptic feedback, built-in arithmetic keypad, lunar calendar picker, Face ID / fingerprint lock, precise local notifications, home/lock-screen widgets, and deep links.
- **Zero Push Infrastructure**: Local precision reminders rely purely on native iOS/Android scheduling — no APNs `.p8` key or Firebase FCM required. Remote delivery continues to use the backend's 11 channels (with optional Bark deep links).

### Backend Prerequisite

Deploy the latest **[Squarelan/SubsTracker](https://github.com/Squarelan/SubsTracker)** (Cloudflare Workers + KV + Durable Objects) with its backward-compatible mobile API enhancements (preserving existing Web Cookie auth and `/mcp` tokens):

- `POST /api/login` supporting `X-Auth-Mode: bearer` (returns JWT + expiry)
- `POST /api/auth/refresh` for seamless Bearer JWT renewal (automatically triggered single-flight when TTL `< 15` days)
- `POST /api/config` rotating and returning a fresh Bearer JWT upon credential changes
- `GET /api/mobile/bootstrap` returning version, timezone, redacted config, categories, and subscriptions in a single round-trip
- Optional `BARK_DEEPLINK_ENABLED` setting to attach `substracker://` deep links to Bark pushes

---

## Feature Matrix

### 1. Full Subscription Lifecycle
- **Search & Filtering**: Real-time keyword search, urgency filter (overdue / expiring soon / active), category chips, and optional lunar date display.
- **Native Gestures**: Swipe right to renew; swipe left to edit, clone, toggle active state, or delete; tap **+** at the top right to add a subscription.
- **Rich Detail View**: Countdown ring, quick actions, per-rule enable/disable and overdue acknowledgment (`acknowledgedAt`), plus payment history editing and rollback deletion.
- **Smart Input**:
  - Built-in **arithmetic keypad** (normalizes full-width operators, live expression preview, rounded to 2 decimal places).
  - Built-in **1900–2100 lunar date picker** (with leap-month round-trip conversion and lunar period stepping).
  - Exact parity with all **9 currencies** (`CNY`, `USD`, `HKD`, `TWD`, `JPY`, `EUR`, `GBP`, `KRW`, `TRY`).
  - Supports `cycle` & `reset` modes, `endOfMonth` alignment, multi-rule reminders (`before_expiry` / `on_expiry` / `after_expiry`), and rule templates.

### 2. Dual-Basis Analytics Dashboard
- **Cron Health Bar**: Latest cloud scheduler execution status at a glance.
- **Dual-Basis Bento Cards**: Monthly recurring average vs. actual monthly/yearly paid expenses side by side.
- **FX & Charts**: Live exchange-rate source badge, interactive category pie chart and type bar chart powered by `fl_chart`.
- **Upcoming & Recent Timelines**: 7-day upcoming renewals and recent payments with foreign-currency `≈ ¥` estimates.

### 3. Logs Center
- Dual tabs: **Notification History** and **Scheduler Logs**.
- Status/keyword filters, cursor-based pagination, and expandable detail sheets for diagnosing sent or skipped reminders.

### 4. Settings
- **11 Remote Notification Channels**: Complete forms and test triggers protecting **14 redacted secret fields** (blank preserves existing secret; explicit toggle clears it), plus `BARK_DEEPLINK_ENABLED` on Bark.
- **Timezone & Minute-Level Schedule**: IANA timezone selector, multiple `HH:mm` delivery slots, and next-trigger preview.
- **Account & Security**: Updating admin username/password seamlessly rotates and persists the local Bearer JWT session.
- **MCP & Third-Party API**: Toggle MCP and generate cryptographically random hex tokens.
- **Backup & Restore**: Export/import JSON backups (format & 5 MB size validation, merge or overwrite modes) via native share sheet and file picker.

### 5. Native Mobile Enhancements
| Capability | Android | iOS |
| --- | --- | --- |
| **Local Reminders** | `exactAllowWhileIdle` exact alarms (up to 120 slots) + boot recovery (`BOOT_COMPLETED`) | 60-slot rolling window + `BGAppRefreshTask` (rescheduled every 6 hours) |
| **Health Self-Check** | Notifications, exact alarms, and battery optimization exemption checks + one-tap jump to system settings | Notification permission check + one-tap jump to system settings |
| **Home / Lock Widgets** | `2×2` overview & `4×2` upcoming (`AppWidgetProvider`, deep links to detail/dashboard) | `systemSmall`, `systemMedium`, and iOS 16+ lock-screen `accessoryRectangular` (WidgetKit, 7-day midnight timeline, transparent iOS 17+ lock-screen background) |
| **Multi-Server & Lock** | Multi-instance switching, encrypted token storage, fingerprint lock (off by default, locks after 5s in background) | Multi-instance switching, Keychain token storage, Face ID lock (off by default, locks after 5s in background) |
| **Themes and controls** | Five presets with light, dark and system modes. Choose glass or solid controls for Add, Save and More | Native glass buttons and menus on supported iOS 26 devices. Solid mode disables native glass |
| **Tablets and wide screens** | A side rail appears at 720 dp wide and 600 dp tall or more. Wider windows show the list and details side by side | iPad adapts to the available split-screen space |
| **Session Isolation & Security** | Per-instance `SessionStamp` guards (no stale responses/401 cross-talk), log secret redaction, 5 MB raw-byte backup preflight bound to target server, streaming SHA-256 & APK signature verification | Same + lock-screen widget privacy masking and dynamic midnight countdown |
| **QA & Release Gate** | Full 97-row QA status matrix and screenshot inventory in [`docs/ui-acceptance.md`](docs/ui-acceptance.md); CI runs `flutter analyze`, `flutter test`, and `tools/check_release_artifacts.dart --check-project` | Same |

### Customize navigation

Open **Settings → Navigation & Liquid Glass** (底栏与液态玻璃). Check the preview, then tap **Apply settings** (应用设置).

- **Layout and behavior** lets you choose a floating or docked bar, height, labels, search placement and scrolling behavior.
- **Items** lets you reorder and rename destinations. Hidden optional destinations stay accessible from **⋯** at the top right.
- Under **Glass and buttons**, choose a material. Save a combination to switch between preferred setups.


---

## Installation & Quick Start

### 1. Deploy the Backend
Make sure **[Squarelan/SubsTracker](https://github.com/Squarelan/SubsTracker)** is deployed (e.g., `https://sub.example.com`).

### 2. Install the Client

Download from **[Latest release](https://github.com/Squarelan/SubsTracker-App/releases/latest)** under Assets. Compare the file’s SHA-256 with the matching entry in that release’s `SHA256SUMS.txt`. Actions artifacts are intended for build testing.

#### Android (APK)
> **Upgrading from v1.0.0 or a preview**
> Starting with v1.1.0, Android releases use a stable signing certificate. Sync and back up your data first. Record your server URL and local reminder settings. If Android reports a signature conflict, uninstall the old app and install the new one. After signing in, check notification permissions and widgets.

1. On Android 7.0 or later, choose the APK for your device.
   - `SubsTracker-<tag>-arm64-v8a.apk` — recommended for modern 64-bit phones (smaller footprint).
   - `SubsTracker-<tag>-universal.apk` — supports both `arm64-v8a` and `armeabi-v7a`.
2. Install and sign in with your server URL (e.g., `https://sub.example.com`), username, and password.
3. To enable local precision reminders, open **Settings → Local Notifications & Widgets**:
   - Enable **Local Expiry Reminders**.
   - Follow the health-check panel to grant **Notifications**, **Exact Alarms**, and **Ignore Battery Optimizations**.
   - Tap **Send Local Test Notification** to verify alert delivery and tap-to-open navigation to Logs.

#### iOS (IPA)
For iOS 15 or later, download `SubsTracker-<tag>-unsigned.ipa`. The v1.1.0 IPA is **unsigned**. On a standard device, sign it with your own certificate before installation.

Widgets require iOS 16 or later. Keep the Widget extension when signing. Use matching provisioning profiles for the app and extension and assign both to the same App Group so the widget can read subscription data. See the signing section below for custom builds.

### 3. Optional Bark Deep Links
In **Settings → Notification Channels → Bark**, enable **`BARK_DEEPLINK_ENABLED`** and save. Tapping remote Bark pushes will then open the corresponding subscription detail, dashboard, or logs screen directly.

---

## Custom CI/CD & Fork Builds

Two GitHub Actions workflows are included:
- **[`.github/workflows/ci.yml`](.github/workflows/ci.yml)**: Runs static analysis, tests and release metadata checks on pushes to `main` or `master`, on pull requests and on manual runs.
- **[`.github/workflows/release.yml`](.github/workflows/release.yml)**: Builds Android APKs (`arm64-v8a` + `universal`) and iOS IPAs on `v*` tags or manual `workflow_dispatch`. Automatically runs [`ios/scripts/setup_widget_extension.rb`](ios/scripts/setup_widget_extension.rb) to configure `SubsTrackerWidgetExtension`, asserts the embedded `.appex` exists, and generates `SHA256SUMS.txt` + GitHub Release assets on tags.

### Signing credentials

Without signing credentials, both Android preview APKs use one temporary debug certificate per run. Upgrades across runs are not guaranteed. iOS produces an unsigned IPA. Tag releases require all four Android signing credentials below and a trusted `ANDROID_RELEASE_CERT_SHA256` repository variable or secret. The build number must exceed the previous release’s highest version code.

| Secret | Platform | Description |
| --- | --- | --- |
| `ANDROID_KEYSTORE_BASE64` | Android | Base64-encoded release (`.jks` / `.p12`) keystore |
| `ANDROID_KEYSTORE_PASSWORD` | Android | Keystore password |
| `ANDROID_KEY_ALIAS` | Android | Signing key alias |
| `ANDROID_KEY_PASSWORD` | Android | Signing key password |
| `IOS_P12_BASE64` | iOS | Base64-encoded `.p12` certificate |
| `IOS_P12_PASSWORD` | iOS | `.p12` certificate password |
| `IOS_PROFILE_APP_BASE64` | iOS | Base64-encoded `.mobileprovision` for `<IOS_BUNDLE_ID>` |
| `IOS_PROFILE_WIDGET_BASE64` | iOS | Base64-encoded `.mobileprovision` for `<IOS_BUNDLE_ID>.widget` (optional) |

### Optional Variables / Dispatch Inputs

| Name | Default | Description |
| --- | --- | --- |
| `IOS_BUNDLE_ID` / `ios_bundle_id` | `dev.sqdevs.substracker` | Custom iOS Bundle ID (extension uses `.widget` suffix) |
| `IOS_APP_GROUP` / `ios_app_group` | `group.dev.sqdevs.substracker` | Custom iOS App Group (applied to entitlements, Widget Swift, and `--dart-define`) |
| `ANDROID_LAST_RELEASE_VERSION_CODE` | 2002 (upstream v1.1.0) | Last Android version code. Forks should use their own release history. |
| `ios_runner` (manual dispatch) | `macos-26-intel` | Select `macos-26-intel`, `macos-26`, `macos-15-intel`, `macos-latest`, or `macos-15` (defaults to Xcode 26 / iOS 26 SDK for native `UIGlassEffect`; overridable via `IOS_RUNNER`) |
| `tag_name` (manual dispatch) | `dev` | Version label used in output artifact filenames |

### Cutting a Release (Tag Push)

Update `pubspec.yaml` first. Match the tag to the version before `+` and increment the build number. Upstream released `1.1.0+2002`, so the next build needs at least `2003`. Verify CI and a manual preview build before pushing a new tag.

```bash
version=$(awk '/^version:/ {print $2}' pubspec.yaml)
tag="v${version%%+*}"
git tag -a "$tag" -m "SubsTracker App $tag" && git push origin "refs/tags/$tag"
```

After publication, set the repository variable `ANDROID_LAST_RELEASE_VERSION_CODE` to the released build number. The workflow can update it automatically with a `RELEASE_VARS_TOKEN` that has permission to write repository variables.

---

## Deep Link Scheme

Both Android `intent-filter` and iOS `CFBundleURLSchemes` register `substracker://` for external launches, home-screen widget taps, and local notification taps. If the user is unauthenticated, the target route is queued and opened automatically after sign-in.

| URI | Destination |
| --- | --- |
| `substracker://sub/<id>` | Subscription detail view (single decode/encode to avoid double escaping) |
| `substracker://dashboard` | Dual-basis dashboard |
| `substracker://logs` | Notification & scheduler logs center |
| `substracker://settings` | Settings home |
| `substracker://settings/local-notify` | Local notifications & widgets settings |
| Any other `substracker://...` | Falls back to the subscriptions list |

---

## Local Development & Project Structure

### Prerequisites
- **Flutter** `3.50+` / **Dart** `3.14+` (uses `package:material_ui/material_ui.dart`)
- **Android**: Java 17, Android SDK `37` (with `coreLibraryDesugaring`)
- **iOS**: macOS + Xcode 16+, Ruby (with `xcodeproj` gem for WidgetKit extension setup)

### Common Commands

```bash
# Install dependencies
flutter pub get

# Static analysis
flutter analyze

# Run all unit & widget tests
flutter test

# Build Android release APK (arm64)
flutter build apk --release --split-per-abi --target-platform=android-arm64

# Inject iOS WidgetKit extension & build unsigned IPA (macOS only)
ruby ios/scripts/setup_widget_extension.rb dev.sqdevs.substracker group.dev.sqdevs.substracker
flutter build ios --release --no-codesign --dart-define=IOS_APP_GROUP=group.dev.sqdevs.substracker
```

### Architecture Overview

```text
SubsTracker-App/
├── .github/workflows/
│   ├── ci.yml                         # Automated analyze + test
│   └── release.yml                    # Android APK / iOS IPA (+ WidgetKit check) builds & releases
├── android/
│   └── app/src/main/
│       ├── kotlin/dev/sqdevs/substracker_app/
│       │   ├── MainActivity.kt                    # MethodChannel (health check / settings jump)
│       │   ├── WidgetSnapshotHelper.kt            # Snapshot parser & deep-link PendingIntent
│       │   ├── SubsTrackerSmallWidgetProvider.kt  # 2×2 AppWidget
│       │   └── SubsTrackerMediumWidgetProvider.kt # 4×2 AppWidget
│       └── res/                                   # Widget layouts, drawables & provider metadata
├── ios/
│   ├── Runner/
│   │   ├── AppDelegate.swift          # BGAppRefreshTask + UNUserNotificationCenter + MethodChannel
│   │   ├── Info.plist                 # URL scheme, Face ID & background fetch identifier
│   │   └── Runner.entitlements        # App Group entitlement
│   ├── SubsTrackerWidget/             # WidgetKit extension (small/medium/lock screen + 7-day timeline)
│   └── scripts/
│       └── setup_widget_extension.rb  # Idempotent Bundle ID / App Group / extension embedding script
├── lib/
│   ├── core/
│   │   ├── domain/                    # Pure Dart: expr parser, lunar calendar, currency, tz, scheduler, widget snapshot
│   │   ├── network/                   # Dio client (Bearer auth, single-flight refresh, 401 handling)
│   │   ├── routing/                   # GoRouter routes, deep-link parser & controller
│   │   ├── storage/                   # Secure token storage & offline snapshot cache
│   │   └── theme/                     # 5 Web-aligned presets & frosted-glass controller
│   ├── data/
│   │   ├── models/                    # Subscription, rules, payments, config, stats & log models
│   │   └── repositories/              # API repositories
│   └── features/
│       ├── auth/                      # Login, multi-server profiles & biometric lock gate
│       ├── dashboard/                 # Dual-basis metrics & fl_chart visualizations
│       ├── logs/                      # Notification & scheduler logs
│       ├── notifications/             # Local notification scheduling & health checks
│       ├── settings/                  # 11 channels, schedule, password, MCP, backup & local notify
│       ├── shell/                     # 4-Tab navigation shell
│       ├── subscriptions/             # List, detail, form, renew sheet, math keypad, lunar picker
│       └── widgets/                   # Cross-platform widget snapshot sync service
└── test/                              # Unit & widget tests (incl. tablet adaptive tests)
```

---

## Security & Privacy

- **Direct Self-Hosted Connection**: The app talks solely to the SubsTracker instance(s) you configure — no analytics, telemetry, or third-party push servers.
- **Secure Credential Storage**: Bearer JWTs are stored in OS-backed secure storage (Android EncryptedSharedPreferences / iOS Keychain) and isolated per server profile.
- **Secret Protection**: All 14 sensitive backend fields display only their configured state; leaving an input blank preserves the server value, and clearing requires an explicit action.
- **Clean Repository**: No keystores (`.jks`), certificates (`.p12`), provisioning profiles, personal domains, or secrets are committed.

---

## License & Acknowledgments

- Licensed under the **[MIT License](LICENSE)**.
- Paired backend: **[Squarelan/SubsTracker](https://github.com/Squarelan/SubsTracker)** (based on upstream [wangwangit/SubsTracker](https://github.com/wangwangit/SubsTracker)).
- Thanks to the open-source ecosystem powering this client: Flutter, Riverpod, GoRouter, Dio, fl_chart, flutter_local_notifications, home_widget, app_links, local_auth, and more.
