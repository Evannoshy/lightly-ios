# Install Lightly using your own MacBook

This guide is for someone with no coding experience. You will download the source, open it in Apple's Xcode app, and install a copy on your own iPhone using your own Apple Account. Nothing needs to be published on the App Store.

## Before you start

You need:

- A MacBook or other Mac that can run a version of Xcode compatible with your iPhone.
- An iPhone running **iOS 17 or later**.
- Your normal Apple Account and access to its verification codes.
- A data-capable cable connecting the iPhone to the Mac.
- An internet connection for Xcode, account sign-in, and initial device setup.

Xcode and a free Apple Account are enough for personal installation. A paid Apple Developer membership is not required for these steps. Free signing lasts **seven days**, after which you rebuild and reinstall using the same account and bundle identifier. [Apple's current account limits](https://developer.apple.com/help/account/basics/about-your-developer-account/).

## 1. Install Xcode on your Mac

1. Open the [Xcode page in the Mac App Store](https://apps.apple.com/app/xcode/id497799835).
2. Click **Get** or **Install** and let it finish downloading.
3. Open **Xcode** from Applications.
4. Complete Apple's first-launch setup. If prompted to install platform components, include **iOS**. Let any additional installation finish.

If the App Store says your macOS version is too old, check [Apple's Xcode system requirements](https://developer.apple.com/xcode/system-requirements/). You need an Xcode version that supports both your Mac and the iOS version on your phone.

## 2. Download Lightly

1. Open the Lightly GitHub repository containing this guide.
2. Click the green **Code** button, then **Download ZIP**.
3. In Finder, open Downloads and double-click the ZIP to unzip it.
4. Move the unzipped folder somewhere you can keep it, such as **Documents/Lightly**. Keep this folder for signing renewals and future updates.
5. Inside that folder, double-click **Lightly.xcodeproj**.

Open the file with the blue Xcode project icon. **Package.swift** is for developer tests and does not open the iPhone app target.

## 3. Sign in to your Apple Account in Xcode

1. With Xcode open, choose **Xcode → Settings** in the Mac's top menu bar.
2. Open **Apple Accounts**. Some versions call it **Accounts**.
3. Click **Sign In**, or **+ → Apple Account**.
4. Sign in with your own Apple Account and finish Apple's verification prompts.
5. Close Settings when your account appears.

Keep passwords and verification codes inside Apple's sign-in windows. You do not need anyone else's account, certificates, API keys, or developer-team access. [Apple's device setup instructions](https://developer.apple.com/documentation/xcode/running-your-app-on-simulated-or-physical-devices).

## 4. Choose your signing team and unique app identifier

1. In Xcode's left sidebar, click the blue **Lightly** project at the top. If the sidebar is hidden, choose **View → Navigators → Project**.
2. Under **TARGETS**, select **Lightly**.
3. Open **Signing & Capabilities**.
4. Leave **Automatically manage signing** checked.
5. For **Team**, choose your name followed by **Personal Team**.
6. Replace the example **Bundle Identifier** (`com.example.lightly`) with a unique identifier of your own, such as `com.youralias.lightly.a7b9`. Use letters, numbers, dots, and hyphens; no spaces.
7. Keep a note of the exact identifier you chose. Use the same one for renewals and updates.

The public project intentionally has no preselected development team. If Xcode says the identifier is unavailable, try a different unique suffix. Do not reuse another person's signing team or identifier.

## 5. Connect and select your iPhone

1. Connect the phone to the Mac with a data-capable cable.
2. Unlock the iPhone. If it asks **Trust This Computer?**, tap **Trust** and enter the phone's passcode on the phone.
3. In Xcode's top toolbar, find the run destination beside the **Lightly** scheme name.
4. Click it and select your actual iPhone by its device name.

Choose your physical phone, rather than a simulated device or **Any iOS Device**. If it is missing, open **Manage Devices** from the destination menu. Newer Xcode versions use **Device Hub**; older versions may show **Devices and Simulators**. Let pairing finish.

## 6. Enable Developer Mode on the iPhone

1. On the iPhone, open **Settings → Privacy & Security → Developer Mode**.
2. Turn it on and follow the restart prompt.
3. After restarting, unlock the phone, confirm **Turn On** or **Enable**, and enter its passcode if asked.
4. Keep the phone connected to the Mac.

If Developer Mode is not visible, first let Xcode pair with the phone or attempt to run the app once, then check again. [Apple's Developer Mode guide](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device/).

## 7. Build and install Lightly

1. In Xcode, confirm the scheme is **Lightly** and the destination is your iPhone.
2. Click the triangular **Run** button, or press **⌘R**.
3. Let Xcode build the app and install it. Keep the phone connected and unlocked.
4. On a first installation, Xcode may copy and extract OS library symbols or prepare device support. This can take several minutes. Wait for it to finish.

Xcode manages the app's development signing using the team you selected. If macOS asks to allow its signing tool to use your development key, review and respond to that prompt on your Mac.

## 8. Trust your developer certificate if asked

If the iPhone or Xcode says **Developer App Certificate is not trusted** or **Untrusted Developer**:

1. On the iPhone, open **Settings → General → VPN & Device Management**.
2. Under **Developer App**, select the entry for the Apple Account you used in Xcode.
3. Tap **Trust** and complete the confirmation. Depending on the iOS version, the phone may show an additional verification or restart step; follow its on-screen instructions.
4. Return to Xcode and press **⌘R** again.

When Xcode says **Running Lightly on [your phone]**, installation and launch have succeeded. If the app is not already on screen, find **Lightly** on your iPhone's Home Screen or in App Library.

## 9. Run your first cleanup review

1. Open Lightly and choose Photos access when iOS asks. **Full Access** lets the app review the full library; **Selected Photos** limits it to your chosen items.
2. Keep Lightly open until the first scan finishes. A large library can take time. Completed scan results are saved so later launches can reuse unchanged analysis.
3. Open **Swipe**. Swipe right to keep or left to queue. The next three previews appear above the buttons; tap one to compare.
4. A favorite asks for **Confirm Delete** before it can be queued. Cancel leaves its review choice unchanged.
5. Open **Review**, restore anything you want to keep, and choose **Delete reviewed items** only when you are ready. The app asks for final confirmation and iOS may also ask.

Deleting affects the real Photos library. If you use iCloud Photos, deletion also syncs to iCloud and your other devices. Items normally remain in **Recently Deleted** for 30 days. Lightly does not permanently empty that album. [Apple's recovery instructions](https://support.apple.com/en-us/104967).

Apple iCloud downloads in Lightly's Settings are off by default. Enabling them lets Photos retrieve your own cloud originals for full previews and deep scans, which can use data and temporary storage.

## 10. Renew the free installation after seven days

If Lightly stops opening after about a week:

1. Reconnect your iPhone to the same Mac and unlock it.
2. Open the same **Lightly.xcodeproj**.
3. Check that your **Personal Team** and saved **Bundle Identifier** are unchanged.
4. Select your iPhone and press **⌘R** again.
5. If Xcode asks to replace a running instance, choose **Replace**.

Install over the existing app. Deleting the app removes its local review history and scan cache. A rebuild under the same signing identity and bundle identifier is the intended renewal route. Apple's free-account profile expiry is seven days from issuance. [Account limits](https://developer.apple.com/help/account/basics/about-your-developer-account/).

## Update to a newer version

1. Note your existing bundle identifier and Personal Team.
2. Download the new source from the same repository and open its Xcode project.
3. Select **your own** Personal Team and set the **same bundle identifier you used before**.
4. Select your iPhone and press **⌘R** to install over the existing app.

Each person installs their own signed copy. Sharing the repository link does not automatically install the app, transfer anyone's Photos library, or renew another person's signing.

## Troubleshooting

| What you see | What to do |
| --- | --- |
| Signing requires a development team | Select the Lightly target, open Signing & Capabilities, and choose your Personal Team. |
| No Personal Team appears | Finish adding your Apple Account in Xcode Settings and follow any Apple account-registration prompts. |
| Bundle identifier unavailable | Change the example identifier to a unique value. Keep that value after the first successful installation. |
| Phone absent from the destination list | Unlock it, check the cable, tap Trust, and finish pairing in Manage Devices / Device Hub. |
| Developer Mode disabled | Enable it on the iPhone, restart, and confirm after the restart. |
| Certificate not trusted | Follow step 8 on the iPhone, then retry Run in Xcode. |
| Preparing device / copying or extracting symbols | Leave the phone connected and unlocked while Xcode finishes its first-time setup. |
| iOS version not supported by Xcode | Install a compatible Xcode version and its iOS platform component. |
| Free account limits reached | Follow the exact message in Xcode; Apple limits free app IDs, devices, and installed apps. Check the current account limits linked above. |
| The app stopped opening after a week | Rebuild and reinstall with the same account and bundle identifier; do not delete it first. |
| Empty library or missing items | Check Photos permission and whether the initial scan has finished. Selected Photos only exposes selected items. |
| Cloud preview unavailable | Download the item in Photos or enable Apple iCloud downloads in Lightly's Settings. |
| First scan starts again after deleting the app | Deleting the app also deletes its scan cache; let a new initial scan finish. |
| Deletion fails or is canceled | The queue remains saved. Refresh and retry. Computer-synced photos may need to be removed at their sync source. |

For a reproducible app issue, include the app version, iOS version, Xcode version, and a short description. Keep private photos, account credentials, device identifiers, and signing files out of public issue reports.
