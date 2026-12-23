# TrollRefreshed

TrollRefreshed is a fork of [TrollStore Lite](https://github.com/opa334/TrollStore) for already-jailbroken iOS 26+ devices, rebuilt with the Liquid Glass design language: a full SwiftUI UI, the system search tab, and a refreshed settings screen. It is primarily built for [OneiOS](https://github.com/akshaynexus/OneiOS), the iOS-on-Android port where XNU runs as a process on top of an Android kernel.

The original TrollStore's multi-signer signature quirk (the one that made permanent permasigned installs possible on iOS 14–17) does not exist on iOS 26+. TrollRefreshed does not need it: on a jailbroken device everything runs as root, so `trollstorehelper` signs IPAs with ldid, installs them through MobileContainerManager and registers them with uicache. Permanent installs work because the device is rooted, full stop.

Supported: jailbroken iOS 26.0+ (deployment target 26.0, built against the iOS 27.2 SDK, arm64e on device, arm64 on the simulator).

## What changed from TrollStore Lite

- Full SwiftUI rewrite: tab bar (Apps / Settings), liquid-glass materials throughout.
- Official iOS 26 search: `Tab(role: .search)` at the trailing end of the tab bar with `.tabViewSearchActivation(.searchTabSelection)`.
- Settings rebuilt: Appearance (Explanations, off by default, persisted reliably), Security (URL scheme toggle, unified install-confirmation alert picker), Methods (installd / Custom pickers), About.
- Confirmations are proper two-button SwiftUI alerts.
- The multi-signer signature patcher from the original TrollStore is kept (`RootHelper/macholib/multisign.c`) for the ldid-less path.

## Building

Requires [theos](https://theos.dev/docs/installation) and `libarchive` from brew.

Device (arm64e):

```sh
THEOS=~/.theos make make_trollstore_lite
```

Simulator (arm64):

```sh
make TARGET=simulator:clang:27.2:26.0 ARCHS=arm64 \
  TARGET_PRIVATE_FRAMEWORK_PATH=$HOME/.theos/sdks/PrivateFrameworksSim \
  TARGET_PRIVATE_FRAMEWORK_INCLUDE_PATH=$HOME/.theos/sdks/PrivateFrameworksSim \
  "TrollStoreLite_CFLAGS=-fobjc-arc -Wno-deprecated-declarations -I../Shared -I$(brew --prefix)/opt/libarchive/include -DTROLLSTORE_LITE -F$HOME/.theos/sdks/PrivateFrameworksSim" \
  "TrollStoreLite_LIBRARIES=archive" \
  "TrollStoreLite_LDFLAGS=/tmp/librootstub.o"
```

`librootstub.o` stubs `libroot_dyn_jbrootpath` for the simulator. Debs land in `TrollStoreLite/packages/`.

## Installing

On a jailbroken iOS 26+ device, install the deb with Sileo, Zebra or `dpkg -i`. The root helper (`trollstorehelper`) ships inside the package.

## URL scheme

TrollRefreshed claims the system scheme `apple-magnifier`:

- `apple-magnifier://install?url=<URL_to_IPA>`
- `apple-magnifier://enable-jit?bundle-id=<Bundle_ID>`

## Entitlements

IPAs are re-signed with ldid, so any entitlements survive installation. Useful ones:

```xml
<key>com.apple.private.security.no-sandbox</key>
<true/>
<key>platform-application</key>
<true/>
<key>com.apple.private.persona-mgmt</key>  <!-- spawn binaries as root -->
<true/>
```

`no-sandbox` + `platform-application` tightens some sandbox parts; add `com.apple.private.security.storage.AppDataContainers` if you need container access.

## Credits

- Lars Fröder ([@opa334](https://github.com/opa334)) — TrollStore & TrollStore Lite, the original this fork is built on
- [@denis0001_dev](https://github.com/denis0001-dev) — Liquid Glass redesign, OneiOS compatibility
- Google Threat Analysis Group, [@alfiecg_dev](https://twitter.com/alfiecg_dev/) — the multi-signer signature quirk that made TrollStore possible
- @lunotech11, @SerenaKit, @tylinux, @TheRealClarity, @dhinakg, @khanhduytran0 — various contributions
- @ProcursusTeam — uicache, ldid; @cstar_ow — uicache; @saurik — ldid