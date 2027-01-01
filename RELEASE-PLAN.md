# NetSwitch 1.0 release plan

## Beta versioning

Use **NetSwitch 1.0 Beta** in the sidebar and release title. For each public beta update, including bug fixes, increment the minor version in `MARKETING_VERSION` for Debug and Release (1.0 → 1.1 → 1.2). The next release is **NetSwitch 1.1 Beta**. Keep `CURRENT_PROJECT_VERSION` as a separate internal build number.

## Baseline at 7a90995

The working copy passed 25 XCTest cases and an unsigned arm64 Release build. The built app includes AppIcon.icns and version 1.0 but lacks CFBundleVersion. An isolated Release build from git archive HEAD failed at DNSBenchmarkView.swift line 6 because DNSBenchmarkResult was missing. The local build includes untracked files.

## Implementation and acceptance checks

Work in order. For each step, record the changed files, proposed commit message, checks run, results and any remaining blockers. Run the full core suite and rebuild after each code change. Mark a step complete only after its acceptance checks pass.

| Step | Change | Required checks |
| --- | --- | --- |
| 1 | Make the release reproducible. Exclude the unfinished DNS view from the app target, preserve its source, record scanner removals and include the asset catalog. Review unrelated files separately. | Build Debug and Release from an isolated copy of the proposed Git tree. Check app icon, accent color, speed test artwork and absence of both unfinished screens. Repeat from the final commit. |
| 2 | Preserve networking settings in NetworkClient. Start with the existing protocol dictionaries, explicitly removing obsolete static keys on DHCP and only clearing the DNS server override for automatic DNS. | Use fixtures with search domains, DHCP client ID and unrelated keys. Compare before and after for static, DHCP, DNS replacement and DNS clearing. Simulate failures before and after commit. |
| 3 | Verify configured IPv4 mode and manual DNS separately from effective network values. | Reject stale static data after DHCP, missing leases and lingering manual DNS. Accept automatic DNS with DHCP resolvers. Check ordered custom DNS, wrong service, delayed convergence, timeout and authorization cancellation. |
| 4 | Add Keep Changes and Restore Previous Settings with a 30-second countdown. Save the prior configuration by service ID before writing. | Simulate keep, restore, timeout, quit, relaunch, lost authorization, failed restore and external edits. Verify the actual restored values. Never report a failed restore as successful or overwrite a newer external change silently. |
| 5 | Derive the active profile from current settings. Refresh on system network changes and wake. | Apply A, change settings externally, edit and delete A, switch services and relaunch. Check both windows agree and Apply becomes available after drift. Test identical profiles and delayed refreshes. |
| 6 | Identify the active network service independently of Wi-Fi name visibility. | Check Ethernet only, Wi-Fi only, both active, renamed service, disabled Wi-Fi, denied location and offline. Ensure IP, gateway and DNS belong to the displayed service. |
| 7 | Show storage recovery alerts on first presentation. Keep temporary storage visible and prevent reload errors from being overwritten by success. | Use temporary directories for corrupt JSON, backup failure and failed writes. Confirm exact backup bytes, preserved drafts and selection, visible errors in the sheet and no false saved state after relaunch. |
| 8 | Make Speed Test discovery and public IP lookup user initiated. Bound requests and cancel work when leaving. | Use a mock transport. Opening the screen and waiting 65 seconds must produce zero external requests. Check explicit start, server selection, malformed responses, cancellation and history clearing. |
| 9 | Restore the build number and check release metadata. | Inspect the built Info.plist for version, build, identifier, icon and Location purpose. Compare the sidebar against the bundle. |
| 10 | Make the management window resizable and use adaptive colors. Handle long DNS lists. | Check light and dark appearances, a small display, long SSIDs, multiple DNS entries, keyboard navigation and menu bar launch. Open, resize, close and reopen the window. |
| 11 | Optional for v1. Add a launch at login preference. | Verify enable, disable, pending approval and changes made in System Settings. Log out and back in with each setting and confirm a single menu item and no unexpected window. |
| 12 | Archive the release commit, sign with Developer ID, notarize and staple the release. | Check the signature, Gatekeeper assessment and stapled ticket. Install the downloaded package on a clean Mac. Exercise denied authorization, DHCP, static, DNS, timeout and restore through both UI entry points. Verify original settings at the end. |

## Repeatable checks

Run from the repository root or the isolated source snapshot. Use separate build directories for each snapshot.

```sh
swift test --package-path Packages/NetSwitchCore
xcodebuild -project NetSwitch.xcodeproj -scheme NetSwitch -configuration Debug -derivedDataPath ./build/DebugCheck CODE_SIGNING_ALLOWED=NO build
xcodebuild -project NetSwitch.xcodeproj -scheme NetSwitch -configuration Release -derivedDataPath ./build/ReleaseCheck CODE_SIGNING_ALLOWED=NO build
```

Use injected network state and a controllable clock for automated cases. Reserve live changes for a dedicated test Mac with a known recovery configuration and local access. Record the macOS version, commit, build number, initial settings, expected result and observed result for each manual check.
