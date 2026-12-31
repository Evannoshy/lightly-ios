# Verification

The application has previously built and launched on two physical iPhones, including iOS 18 and a newer iOS version. It has also built for the simulator. This does not establish compatibility with every device or every Photos library.

The shared core has **25 automated tests** covering:

- Swipe ordering, photo/video filters, next-three previews, undo, and a 22,000-item deck advanced through 1,000 choices.
- Horizontal gesture thresholds and queued/kept decisions.
- Per-item favorite approval, persistence, undo, revocation, legacy review files, and clearing approvals after deletion.
- Grouping and surviving-copy selection for exact and similar suggestions.
- Scan-cache serialization and invalidation when content changes.
- Background review writes and rejection of stale revisions.
- Estimated-size labels and measured-size overrides.

Run these with `swift test` from the repository root. The package tests do not execute PhotoKit deletion, request Photos permission, or benchmark the physical iPhone's frame rate.

The public project starts with no development team and an example bundle identifier. Each installer must choose their own Personal Team and a unique bundle identifier, as described in the setup guide.

On 31 December 2026, the clean public copy passed all 25 core tests with zero failures. The application Swift files and tests match the previously installed source. Source syntax, project/property-list/XML structure, relative documentation links, and the public export's signing defaults were checked. Personal device identifiers, local account paths, and the original signing-team setting are excluded. A new full simulator build of the sanitized export was not performed during this packaging pass.

Real-device deletion and recovery should be checked only with owner-chosen disposable media. Visual layout, cloud-only resources, large libraries, permission changes, and free-signing renewal require hands-on testing. Do not interpret a successful build or a passing core suite as proof that every suggestion is correct.
