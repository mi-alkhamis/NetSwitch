# NetSwitch

NetSwitch is a macOS menu bar utility for saving network profiles and switching between DHCP and static IPv4 settings. It also shows connection details and provides internet speed benchmarks.

## Requirements and installation

The app targets macOS 14 or later. To build from source, open `NetSwitch.xcodeproj` in Xcode, select the NetSwitch scheme and a Mac destination, then build and run. Use Xcode's signing settings to select your development team if required.

For a packaged release, move the app to Applications and open it. Release distribution requires an appropriately signed and notarized build. Keep a backup of your network settings before switching profiles.

## First launch

NetSwitch opens Status the first time you start it. Choose **Take Tour** for a short walkthrough, **Create First Profile** to save a configuration, or **Got It** to dismiss the welcome. Saving leaves your network unchanged until you choose **Apply**.

Already have profiles? Choose **Welcome Tour** at the bottom of the sidebar to replay the guide at any time. Your saved profiles and settings stay in place.

The **Appearance** picker in the sidebar offers **System**, **Light** and **Dark**. System follows your Mac’s appearance. NetSwitch remembers your choice between launches.

Closing the window leaves NetSwitch running in the menu bar. On later launches, use the globe icon and choose **Open NetSwitch**. Opening NetSwitch from Finder or Spotlight while it is already running brings the window back.

## Profiles

Create a profile in the management window, select a network service, and choose DHCP or enter a static IP address, subnet mask and gateway. DNS servers can be specified in priority order. Apply a profile from the management window or menu bar. Applying settings can interrupt your connection and may require administrator authorization.

Profiles are stored in `~/Library/Application Support/NetSwitch/profiles.json`. If the file cannot be loaded, the app attempts to back it up before starting with an empty list. If storage is unavailable, the app may use temporary memory and will warn that changes will not persist.

## Launch at login

Open NetSwitch from the menu bar and turn on **Launch at Login** at the bottom of the sidebar. If macOS asks for approval, select **Open Login Items** and allow NetSwitch. At your next sign-in, NetSwitch starts in the menu bar with the management window closed. Turn the switch off to remove the login item.

## Window and keyboard shortcuts

Open NetSwitch from the menu bar. Resize the window or toggle its sidebar with Control-Command-S. Command-1 opens Status, Command-2 opens Speed Test, and Command-R refreshes Status. Command-F finds profiles. Press Return to open the first match or Escape to clear the search.

Command-N creates a profile. Command-E edits the selected profile, Command-S saves changes, and Escape cancels editing. In Speed Test, Command-Return starts or stops the selected test.

## Permissions and privacy

When the Wi-Fi name is unavailable, choose **Show Wi-Fi Name** in Status to request Location access. You can use profiles without granting it. You can manage this in System Settings under Privacy & Security. Network changes use macOS administrator authorization.

Opening Speed Test and choosing a server do not send requests. **Find Servers** loads the LibreSpeed directory and checks latency on up to six servers. The default **Quick Test** looks up your public IP through Cloudflare and transfers about 12 MB with the selected server. Cloudflare is the default until you find or choose another server. These providers can see your public IP and request data.

**Apple Network Quality** runs the macOS networkQuality tool for up to 20 seconds. It measures download and upload capacity, idle latency and round trips per minute under load. It can transfer substantial data. It uses Apple’s test service and skips the Cloudflare IP lookup.

**FAST.com** opens Netflix’s test in your browser. It starts automatically and runs independently of NetSwitch. Its results stay outside the app.

Leaving Speed Test cancels unfinished in-app tests. NetSwitch stores up to 100 completed tests on this Mac, including network and profile names and the public IP when available. Use **Clear All** to remove the saved results.

## Troubleshooting

- If Wi-Fi names are missing, check Location permission and your current Wi-Fi connection.
- If applying a profile fails, check administrator authorization and that the selected network service still exists.
- If verification times out, inspect the service in System Settings and check connectivity before relying on the profile.
- If profiles cannot be loaded, look for a `profiles.broken-*.json` backup in the application support directory.

## Source layout

- `NetSwitchGUI/` contains the SwiftUI app.
- `Packages/NetSwitchCore/` contains shared networking and profile code.
- `netswitch-cli/` contains the command line interface.
