# Stage 01 — startup hardening

Source-only changes; no IPA build or device test was run.

- Select an accessible App Group; avoid force-unwrapping a missing container or defaults suite.
- Main app falls back to local persistent storage with a warning; shared history is not migrated or erased. Notification extension reports unavailable shared storage; keyboard uses its existing temporary in-memory mode.
- Skip operations before a persistent store has loaded; do not purge after a failed load.
- Check availability of the existing private selector. If absent, register the public foreground notification, report unavailable background monitoring and avoid scheduling the stopped-running timer. Presence of the selector does not establish runtime compatibility.
- Remove legacy inter-app-audio entitlement, unused by the current location-based monitor. Keep bundle identifiers and group identifiers until signing is configured. The IPA workflow is unchanged.

## Device verification (not executed)

1. Sign with matching App Group entitlements and ALTAppGroups in app, keyboard and notification extension. The group must be provisioned and accessible to all three targets.
2. Launch on real hardware. Save a non-sensitive test string, restart and verify history. Check notification expansion and keyboard access to the same history.
3. With unavailable group, verify warning and local history. Verify notification saving fails explicitly and keyboard does not write a separate history.
4. Check notification permission, foreground copying and background copying independently. If monitoring is unavailable, verify app still opens.
5. Collect any crash report or device console output. A successful build alone is not proof of runtime compatibility.

The original UI and background strategy remain in place. Stage 02/03 and device verification are pending.
