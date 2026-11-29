# Stage 02 — toolchain and dependency modernization

Changes are source-only. No build, workflow dispatch, or device test was run.

- Update Roxas gitlink from c152110888bc420e39e68c4d97af168cbfe9cbb2 (2020-04-27) to d46dfe49be035e175590a1e2301a01d81168341e (2026-11-19), a descendant containing Xcode 27 project settings and Core Data / fetched-results / prefetch crash fixes. No floating branch dependency.
- Use GitHub's xcode-27 runner and explicitly select Xcode 27.1. The existing IPA workflow remains manual-only, Release, arm64, unsigned. Verify toolchain and checked-out submodule; retain build log on failure.
- Unify minimum deployment target to iOS 17, already required by the main app. No increase to the main app's existing minimum OS. Keep Swift 5 language mode; Swift 6 migration is not assumed to be safe without compilation.
- Remove hardcoded developer team and stale inter-app-audio capability metadata. Keep application identifiers and App Group strings unchanged. A valid signing team and shared App Group still need to be configured for a signed installation.
- Replace legacy MobileCoreServices identifiers with UniformTypeIdentifiers while retaining stored identifiers and formats; update app entry point, notification presentation, and location authorization delegate. Replace private haptic support KVC with public vibration API.
- No redesign, schema change, new background workaround, or deletion of the clipboard monitoring / notification / keyboard features.

## Verification still required
Manually run the existing IPA workflow when requested, inspect Xcode build and diagnostics, sign all targets with matching App Group capabilities, install on real iOS hardware, then check launch, existing clippings, text / image / URL / rich text, notification expansion, keyboard and background behavior. Background monitoring depends on the existing private mechanism and OS runtime behavior; successful compilation does not establish that it works.
