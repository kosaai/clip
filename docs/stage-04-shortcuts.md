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
