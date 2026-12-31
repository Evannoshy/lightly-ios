# Lightly for iPhone

<img src="Lightly/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png" alt="A photo dropping into a blue trash bin" width="128">

A personal photo and video cleaner with a baby blue interface. Review your library by swiping, compare the next three items, and confirm what to remove. Photo analysis and review choices stay on your iPhone.

**Want it on your own iPhone? Start with the [MacBook setup guide](docs/SETUP.md).** No coding experience or App Store publishing is required. You need a Mac, a compatible version of Xcode, an iPhone running iOS 17 or later, and your own Apple Account.

With Apple's free Personal Team signing, provisioning expires after seven days. Reconnect to your own Mac and run the same project again to renew it. [Apple explains free-account limits](https://developer.apple.com/help/account/basics/about-your-developer-account/).

## Features

- Swipe right to keep, left to queue; undo recent decisions.
- See the next three previews and tap one for a closer comparison.
- Browse exact original copies, similar moments, soft/blurry suggestions, screenshots, videos, or the full authorized library.
- Confirm before queuing a favorite. Batch duplicate selection skips favorites.
- Review the queue and confirm again before deleting from the real Photos library.
- Save review choices and scan results locally. Reopening reuses unchanged analysis and checks for new or edited items.
- Preload upcoming images and keep review-file writes off the UI thread.

## Install

1. Download this repository: **Code → Download ZIP**, then unzip it.
2. Open **Lightly.xcodeproj**, not **Package.swift**.
3. Add **your own** Apple Account in Xcode Settings.
4. In the Lightly target's **Signing & Capabilities**, choose your Personal Team and set a unique bundle identifier.
5. Connect, unlock, and trust your iPhone. Enable Developer Mode when prompted.
6. Select your physical iPhone and press **⌘R**.

The [step-by-step setup guide](docs/SETUP.md) covers certificate trust, common errors, weekly renewal, and updates.

## Privacy and deletion

There is no app server, account system, analytics SDK, or third-party dependency. Photos access is controlled by iOS. You can grant selected items or full access. Apple iCloud downloads are off by default; enabling them allows Photos to retrieve your own cloud originals for previews and deep scans.

Deleting through Lightly changes your actual Photos library. With iCloud Photos, deletion syncs to your other devices and iCloud. Deleted items normally stay in Recently Deleted for 30 days. Lightly does not empty that album. [Apple's deletion and recovery guide](https://support.apple.com/en-us/104967).

## Limits to understand

- Similar and blurry results are suggestions, not guaranteed judgments. Compare the originals yourself.
- Similar-photo matching uses a bounded capture-time window; it does not compare every pair in the library.
- Exact-copy checks compare original component bytes. Different edits or metadata can still produce different appearances.
- Sizes marked **≈** estimate original media size, not the storage currently used by an iCloud-optimized item. Actual recovered storage can differ.
- Keep the app open for the first scan. Large libraries and optional original-file scans can take time. Later launches reuse saved analysis.
- Downloaded source is not a pre-signed app. Each person signs it with their own account and installs it on their own phone.

## Development and verification

The app uses SwiftUI, PhotoKit, CryptoKit, AVKit, and local JSON files. Open the Xcode project for the app. `Package.swift` exists only to run the shared core tests.

```sh
swift test
```

For an unsigned simulator build:

```sh
xcodebuild -project Lightly.xcodeproj -scheme Lightly \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build
```

Read the [verification record](docs/VERIFICATION.md) for test coverage and its limits. Current version: **1.2.1 (build 4)**. The app icon was created with an image-generation tool; [asset notes](docs/ASSETS.md) describe its provenance.
