# Stage 04 — Shortcut-based saving

Adds a background-capable App Intent named Save Clipping in the main app target. It accepts explicit text from Shortcuts and saves it through the existing database queue, without reading or rewriting the system clipboard. Links and rich text may be coerced to plain text by Shortcuts; images and original rich formatting are not supported by this action. Existing manual save remains available.

## Setup on iOS 27
After installing the new build and enabling Clip monitoring and notifications, create a notification-triggered automation in Shortcuts:
1. When receiving a notification from this installed Clip, title contains `Clipboard Changed`.
2. Add the installed app's Save Clipping action. Set Content to the Clipboard magic variable.
3. Enable immediate execution if offered. Grant requested permissions.
4. Keep Clip notifications enabled; choose Notification Center only to hide banners, and turn off sounds if desired.

No signed shortcut or automatic automation installation is included. Select the new app, not the official beta, in the trigger and action.

## Device verification required
Copy three different texts in another app with Clip in the background; check all three in history and keyboard. Test consecutive duplicates, URLs, denied permissions, locked device, fast copies and free-account signing. Background monitoring still uses the pre-existing mechanism and depends on iOS behavior; delivery is not guaranteed. App Groups still required for shared keyboard history. No signing or build workflow changes. No build/device test performed.

## First-launch setup screen
On iOS 27 or later a standalone onboarding sheet is presented once in a foreground scene. Settings retains its original layout. Add Shortcut opens the configured iCloud import link if present; otherwise it presents manual steps and the native Shortcuts link. Not Now and Close dismiss the sheet. No signed iCloud automation link is bundled yet. Export and test a corrected two-block shortcut from the actual signed fork, then configure ClipAutomationShortcutURL in Clip/Info.plist. Do not use the official beta's action or notification source: re-signing can change bundle identifiers. The shortcut should have a notification trigger with title Contains Clipboard Changed and Save Clipboard to Clip (no type-filter If). Existing imported shortcuts are not changed by an app update. Empty text now reports noItem instead of silently reporting success. No changes to clipboard monitoring, location behavior, app group, keyboard, signing or workflow.

## Configured shortcut import
The app now includes the user-provided iCloud shortcut URL: https://www.icloud.com/shortcuts/d054d915b3ee4997b59f5fc7f2bb805d. Add Shortcut opens it directly instead of displaying the manual setup screen when the URL is configured. The onboarding flag is versioned to V2 so existing installs that already saw the earlier setup sheet can see the import screen once. The shared shortcut contents could not be independently retrieved; verify on the signed fork that it references the correct app and contains the notification trigger and clipboard-saving action. No build or device test was run.

## Arabic interface and tested shortcut URL
Updated the supplied iCloud import link to https://www.icloud.com/shortcuts/ef667811acf0415b9c0697c6f4421c93 (user confirmed that their newly created shortcut works before localization). The alert title retains the English substring Clipboard Changed alongside Arabic to preserve the existing Contains filter. All action identifiers, parameter identifiers, notification identifiers, app group values, bundle identifiers and signing settings remain unchanged. The English filter can be removed only after exporting a working shortcut with an Arabic filter. The Clip brand is unchanged; iOS-owned prompts and Apple Maps content depend on system settings. App-owned UI strings, onboarding, errors, keyboard, notification content and dates are translated to Arabic; RTL is explicitly applied. Build and post-localization shortcut import still require device verification.
