<div align="center">

# SubsTracker App

[简体中文](README.md) | **English**

**Native cross-platform client for SubsTracker (Android & iOS)**

Built with **Flutter (Impeller)** as a full replacement for the Web admin console — adding precise local reminders, home & lock-screen widgets, biometric app lock, and `substracker://` deep linking.

[![CI](https://github.com/Squarelan/SubsTracker-App/actions/workflows/ci.yml/badge.svg)](https://github.com/Squarelan/SubsTracker-App/actions/workflows/ci.yml)
[![Release Build](https://github.com/Squarelan/SubsTracker-App/actions/workflows/release.yml/badge.svg)](https://github.com/Squarelan/SubsTracker-App/actions/workflows/release.yml)
![Flutter](https://img.shields.io/badge/Flutter-3.50%2B-02569B?logo=flutter&logoColor=white)
![Dart](https://img.shields.io/badge/Dart-3.14%2B-0175C2?logo=dart&logoColor=white)
![Platform](https://img.shields.io/badge/Platform-Android%207.0%2B%20%7C%20iOS%2015.0%2B-22C55E)
![License](https://img.shields.io/badge/License-MIT-blue.svg)

Paired backend: **[Squarelan/SubsTracker](https://github.com/Squarelan/SubsTracker)**

</div>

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

**SubsTracker App** is not a WebView wrapper — it is a 100% native mobile client engineered with **Flutter + Riverpod + GoRouter**:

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
- **Native Gestures**: Swipe right to renew; swipe left to edit, clone, toggle active state, or delete; floating action button to add.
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

### 4. Settings (100% Web Parity)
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
| **Themes & Visuals** | 5 Web-aligned presets + light/dark/system + **EhViewer-Miuix grouped surface design** + **unified pill buttons** + **dedicated Android Impeller Liquid Glass shader (solid fallback for reduced motion)** | Same + **native iOS `UIGlassEffect` Liquid Glass** (iOS 26+, automatic `UIBlurEffect` fallback on iOS 15–18) |
| **Tablet Adaptive Layout** | Bottom floating Liquid Glass dock on phones; Android tablets / foldables (`≥ 720dp` & height `≥ 600dp`) switch to a floating Side Rail (`80dp` compact / `196dp` expanded) with a **master-detail subscription workspace** (`SubscriptionWorkspace`) and multi-column layouts | Same, tuned for iPad portrait and landscape with centered max-width frames for sub-pages & sheets |
| **Session Isolation & Security** | Per-instance `SessionStamp` guards (no stale responses/401 cross-talk), log secret redaction, 5 MB raw-byte backup preflight bound to target server, streaming SHA-256 & APK signature verification | Same + lock-screen widget privacy masking and dynamic midnight countdown |
| **QA & Release Gate** | Full 97-row QA status matrix and screenshot inventory in [`docs/ui-acceptance.md`](docs/ui-acceptance.md); CI runs `flutter analyze`, `flutter test`, and `tools/check_release_artifacts.dart --check-project` | Same |
| **In-App Updates** | Silent startup check + Settings "Check for Updates" via GitHub Latest Release with **in-app APK download, SHA-256 verification & native installer launch** (`FileProvider`) | Same; due to iOS sandboxing, supports **one-tap TrollStore install** (`apple-magnifier://`) or in-app IPA download + Share Sheet |

---

## Installation & Quick Start

### 1. Deploy the Backend
Make sure **[Squarelan/SubsTracker](https://github.com/Squarelan/SubsTracker)** is deployed (e.g., `https://sub.example.com`).

### 2. Install the Client

#### Android (APK)
1. Download the latest `android-apks` artifact from **Actions → Release Build** (or a tagged Release):
   - `SubsTracker-<tag>-arm64-v8a.apk` — recommended for modern 64-bit phones (smaller footprint).
   - `SubsTracker-<tag>-universal.apk` — supports both `arm64-v8a` and `armeabi-v7a`.
2. Install and sign in with your server URL (e.g., `https://sub.example.com`), username, and password.
3. To enable local precision reminders, open **Settings → Local Notifications & Widgets**:
   - Enable **Local Expiry Reminders**.
   - Follow the health-check panel to grant **Notifications**, **Exact Alarms**, and **Ignore Battery Optimizations**.
   - Tap **Send Local Test Notification** to verify alert delivery and tap-to-open navigation to Logs.

#### iOS (IPA)
Two installation paths are supported:
- **Option A: TrollStore (Recommended)**
  - Download `SubsTracker-<tag>-unsigned.ipa` from `ios-ipas` and install directly.
  - No 7-day re-signing, no 3-App-ID limit, full **App Group**, **WidgetKit**, and **Background Refresh** support.
- **Option B: Personal Certificate / Sideloading**
  - Fork this repository, configure your own `IOS_BUNDLE_ID`, `IOS_APP_GROUP` (and optional `.p12` / `.mobileprovision` Secrets) under **Custom CI/CD**, and build `SubsTracker-<tag>-signed.ipa`.
  - Note: If a sideloading tool rewrites the Bundle ID without a matching App Group entitlement, the WidgetKit extension cannot read shared snapshot data from the main app.

### 3. Optional Bark Deep Links
In **Settings → Notification Channels → Bark**, enable **`BARK_DEEPLINK_ENABLED`** and save. Tapping remote Bark pushes will then open the corresponding subscription detail, dashboard, or logs screen directly.

---

## Custom CI/CD & Fork Builds

Two GitHub Actions workflows are included:
- **[`.github/workflows/ci.yml`](.github/workflows/ci.yml)**: Runs `flutter analyze` and `flutter test` on pushes to main or master, on pull requests, and on manual dispatch.
- **[`.github/workflows/release.yml`](.github/workflows/release.yml)**: Builds Android APKs (`arm64-v8a` + `universal`) and iOS IPAs on `v*` tags or manual `workflow_dispatch`. Automatically runs [`ios/scripts/setup_widget_extension.rb`](ios/scripts/setup_widget_extension.rb) to configure `SubsTrackerWidgetExtension`, asserts the embedded `.appex` exists, and generates `SHA256SUMS.txt` + GitHub Release assets on tags.

### Signing credentials

Without signing credentials, both Android preview APKs use one temporary debug certificate per run. Upgrades across runs are not guaranteed. iOS produces an unsigned IPA. Tag releases require all four Android signing credentials below and a trusted `ANDROID_RELEASE_CERT_SHA256` repository variable or secret. The build number must exceed the previous release’s highest version code.

| Secret | Platform | Description |
| --- | --- | --- |
| `ANDROID_KEYSTORE_BASE64` | Android | Base64-encoded release `.jks` keystore |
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
| `ios_runner` (manual dispatch) | `macos-26-intel` | Select `macos-26-intel`, `macos-26`, `macos-15-intel`, `macos-latest`, or `macos-15` (defaults to Xcode 26 / iOS 26 SDK for native `UIGlassEffect`; overridable via `IOS_RUNNER`) |
| `tag_name` (manual dispatch) | `dev` | Version label used in output artifact filenames |

### Cutting a Release (Tag Push)

```bash
git tag v1.1.0
git push origin v1.1.0
```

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
