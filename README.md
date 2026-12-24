# NetSwitch

NetSwitch is a macOS menu bar utility for saving network profiles and switching between DHCP and static IPv4 settings. It also shows connection details and provides DNS and internet speed benchmarks.

## Requirements and installation

The app targets macOS 14 or later. To build from source, open `netSwitch.xcodeproj` in Xcode, select the netSwitch scheme and a Mac destination, then build and run. Use Xcode's signing settings to select your development team if required.

For a packaged release, move the app to Applications and open it. Release distribution requires an appropriately signed and notarized build. Keep a backup of your network settings before switching profiles.

## Profiles

Create a profile in the management window, select a network service, and choose DHCP or enter a static IP address, subnet mask and gateway. DNS servers can be specified in priority order. Apply a profile from the management window or menu bar. Applying settings can interrupt your connection and may require administrator authorization.

Profiles are stored in `~/Library/Application Support/NetSwitch/profiles.json`. If the file cannot be loaded, the app attempts to back it up before starting with an empty list. If storage is unavailable, the app may use temporary memory and will warn that changes will not persist.

## Permissions and privacy

macOS may request Location permission to expose Wi-Fi network names and details through CoreWLAN. You can manage this in System Settings under Privacy & Security. Network changes use macOS administrator authorization.

Speed tests send requests and transfer data to external measurement servers. Server discovery uses LibreSpeed; Cloudflare is also available. The public IP lookup uses Cloudflare. DNS benchmarks send DNS-over-HTTPS queries to Cloudflare, Google and Quad9. These providers can see the connection's public IP and request data. Benchmark results depend on network conditions.

## Troubleshooting

- If Wi-Fi names are missing, check Location permission and your current Wi-Fi connection.
- If applying a profile fails, check administrator authorization and that the selected network service still exists.
- If verification times out, inspect the service in System Settings and check connectivity before relying on the profile.
- If profiles cannot be loaded, look for a `profiles.broken-*.json` backup in the application support directory.

## Source layout

- `netSwitchGUI/` contains the SwiftUI app.
- `Packages/NetSwitchCore/` contains shared networking and profile code.
- `netswitch-cli/` contains the command line interface.
