# Stage 03 — clipboard events and notifications

Source-only changes. No build, workflow dispatch or physical-device tests performed.

- Preserve the original background mechanism, but do not claim it works on iOS 27. Use public foreground notifications even when the existing background API is unavailable. Simulator reports foreground-only.
- Serialize event handling on main; suppress duplicate foreground change counts and coalesce background bursts within 350 ms. The existing keyboard self-copy signal expires after 750 ms rather than suppressing an unrelated future event indefinitely. Rapid distinct background copies can be coalesced.
- Check notification authorization before sending; keep a single clipboard notification, invalidate stale asynchronous requests after a newer event or successful save, and never include clipboard text in notification content.
- Wait for database preparation when a notification is opened or expanded. Avoid repeated extension saves and do not process error notifications as clipboard saves.
- Serialize asynchronous saves within each process and remove clipboard-object logging. Original consecutive-content deduplication remains; concurrent writes across the app and extension are not proven globally unique.
- Preserve the existing foreground-save behavior and notification interaction. The notification saves the current clipboard when acted upon, not a snapshot of an earlier copy. No new background bypass or automatic reading of protected clipboard data was introduced.
- Keep the original suspension watchdog and clear stale stopped-running notifications on restart. Battery impact is not measured.

## Physical-device acceptance checks (not executed)
1. Open Clip, allow notifications, copy a test string in another app and verify a single notification if background monitoring works.
2. Expand notification; check saved text and shared history. Deny paste permission and confirm no crash or false success.
3. Repeat identical text, copy quickly, paste from Clip keyboard, and test a different string after the suppression window.
4. Reopen after suspension, disable notifications, revoke location or shared App Group access, and verify honest failure behavior.
5. Confirm no private clipboard content appears in console logs or notification previews. Test URLs, images and rich text.
6. Measure energy use and test on iOS 27; the existing OS-dependent background mechanism may be unavailable.
