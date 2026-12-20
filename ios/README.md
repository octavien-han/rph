# RPH for iPhone

RPH estimates how many Instagram Reels you scroll through per hour. You start one
screen broadcast per viewing session; there’s no tap per reel. The app shows
the active-session pace, the last 10 minutes, today, this calendar week, and a
seven-day history.

## Install on your iPhone for free

You need a Mac, an iPhone with iOS 17 or later, a cable that carries data, and
your regular Apple Account. You don’t need to buy an Apple Developer membership.

1. **Install Xcode.** Get it from the Mac App Store. Open it, accept its license,
   and let it install the iOS components if prompted. If your iPhone is running
   a newer iOS release than Xcode supports, update Xcode first.
2. **Open RPH.** Download and unzip the source if you don’t already have it.
   In Finder, open the `ios` folder and double-click `RPH.xcodeproj`. You don’t
   need XcodeGen to install from this checkout.
3. **Sign in to Xcode.** In the menu bar choose **Xcode → Settings → Accounts**.
   Use **+ → Apple Account** and sign in. Your free signing team appears as
   **Your Name (Personal Team)**.
4. **Connect the iPhone and enable Developer Mode.** Unlock the phone and
   connect it to your Mac. If the iPhone asks **Trust This Computer?**, tap
   **Trust** and enter your passcode. Once Xcode has paired the phone, go to
   **Settings → Privacy & Security → Developer Mode** on the iPhone, turn it
   on, restart when prompted, then unlock and confirm **Turn On**. If the option
   hasn’t appeared yet, select the connected phone in Xcode or try Run once.
5. **Pick a unique app ID and your Team.** In Xcode’s left sidebar open
   `Signing.xcconfig`. Replace `com.example.rph` with a unique ID, such as
   `com.octavien.rph`. This also sets the IDs for both extensions and shared
   storage. Then click the blue **RPH** project in the sidebar. Under
   **Targets**, select **RPH**, then **Signing & Capabilities**. Leave
   **Automatically manage signing** on and pick your **Personal Team** as
   **Team**. Repeat for **RPHBroadcast** and **RPHWidgets** using the same team.
   If you know your Team ID, you can instead set it once in `Signing.xcconfig`.
   If Xcode says your identifier is already taken, choose another unique string
   in that file and try again.
   If Xcode says **“Personal development teams do not support the App Groups
   capability”**, change `SHARED_STORE = appgroup` to
   `SHARED_STORE = keychain` in `Signing.xcconfig`, then Run again.
6. **Run on the phone.** In Xcode’s top toolbar choose the **RPH** scheme and
   select your own iPhone instead of a simulator. Click the triangle **Run**
   button (or press **⌘R**). Keep the phone unlocked and connected.
7. **Trust the developer if asked.** If the iPhone shows **Untrusted
   Developer**, open **Settings → General → VPN & Device Management**. Under
   **Developer App**, select your Apple Account, then choose **Trust** or
   **Allow & Restart** as offered. Afterward, Run again or open RPH from the
   Home Screen.
8. **Reinstall every seven days.** Personal Team provisioning profiles expire
   seven days after issue. Reconnect the iPhone and click **Run** again to renew
   the installation. Keep the same identifiers, Team, and installed app; don’t
   delete it first, since removal can delete its history.

### Start counting

1. Open RPH. For the optional Lock Screen or Dynamic Island display, tap
   **Prepare Live Activity** just before starting. You can also return to RPH
   during an active broadcast to ask it to start a Live Activity.
2. Open **Control Center**, touch and hold **Screen Recording**, select **RPH**,
   and tap **Start Broadcast**. If the Screen Recording control is missing, add
   it in Control Center (**Settings → Control Center** on iOS 17). You can also
   use the screen broadcast button in RPH. Leave the microphone off; RPH does
   not use audio.
3. Open Instagram’s **Reels** tab and scroll normally. The first stable view is
   a baseline; RPH counts detected changes, not the initial frame.
4. Stop from the red screen recording indicator or Control Center when you
   leave Reels. Open RPH to review the results. Optionally add the **Today’s
   Reels** widget from the Home Screen widget gallery; iOS decides how often
   it refreshes.

ReplayKit doesn’t identify the app in front of you. RPH processes the entire
portrait screen while a broadcast is active and can’t enforce an Instagram-only
filter. Video edits and other screens can produce false counts; fast or very
similar swipes can be missed. It samples small grayscale frames in memory,
ignores audio, and saves only detection times and broadcast timings locally
(about eight days). No screenshots or video are saved or uploaded.

Active-session, daily, and weekly RPH divide the number of detections by
broadcast time in the relevant interval. The rolling number uses the full
ten-minute window (six times the detected count). Calendar periods use the
iPhone’s time zone and week settings.

## Personal Team capabilities and verification

- Apple’s [Supported capabilities (iOS)](https://developer.apple.com/help/account/reference/supported-capabilities-ios/)
  lists the row **“App groups”** with check marks in all three columns:
  **ADP**, **ADEP**, and **Apple Developer**. The latter is the no-cost
  tier on that page. **“Keychain sharing”** is also checked in all three
  columns. This is documentation evidence, not a verified Personal Team
  installation. By default, the app and both extensions use the same App
  Group. The Keychain fallback replaces that entitlement with a shared
  Keychain access group; it does not require an App Group. History is local to
  the selected store and is not migrated when you switch modes.
- Local Live Activities use `NSSupportsLiveActivities` and no push token or APNs
  entitlement. The iOS 26.5 SDK exposes
  `Activity.request(attributes:content:pushType:)` and `Activity.update(_:)`
  with `@available(iOS 16.2, *)` and **no**
  `@available(iOSApplicationExtension, unavailable)` annotation. RPH starts
  the activity from the app and the Broadcast Upload Extension attempts local
  updates and dismissal. That compiles with extension-safe APIs enabled, but
  does not confirm that ActivityKit finds or updates the host activity from a
  running ReplayKit process. Darwin notifications let RPH refresh when it’s
  running; they don’t wake a suspended app. If extension updates don’t arrive,
  the activity shows its last reported value and may go stale until you open
  RPH again. Dynamic Island requires compatible iPhone hardware.
- The free team does not have Push Notifications, TestFlight, or App Store
  distribution. TestFlight would require paid Apple Developer Program
  membership and is not needed for the cable install.

On a physical iPhone, verify Personal Team signing for the app and
both extensions, RPH appearing in Control Center, real Instagram accuracy,
counts persisting across app launches and session stops, and memory use during
a long broadcast. Check Live Activity updates and dismissal with RPH suspended,
including the Lock Screen and Dynamic Island, and widget reads from the shared
store. Simulator tests cover synthetic detection, rate calculations, and
round-tripping records through the selected real store; they do not verify
those device behaviors.

## Build and test

The checked-in project was generated with XcodeGen. If you edit `project.yml`,
regenerate the project with `xcodegen generate` from `ios/`. The core target
is pure Swift (no ReplayKit, ActivityKit, or UI dependencies).

```sh
xcodebuild -project RPH.xcodeproj -scheme RPH \
  -destination 'platform=iOS Simulator,name=iPhone 17,OS=26.5' SHARED_STORE=appgroup build test
xcodebuild -project RPH.xcodeproj -scheme RPH \
  -destination 'platform=iOS Simulator,name=iPhone 17,OS=26.5' SHARED_STORE=keychain build test
```

Use `xcrun simctl list devices available` to find the name and OS version of an
installed simulator if the example destination isn’t available.
