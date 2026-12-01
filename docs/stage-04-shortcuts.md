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
