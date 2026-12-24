<p align="center"><img src="tools/icon-preview.png" width="160" alt="OneInstaller icon"></p>
<h1 align="center">OneInstaller</h1>

OneInstaller is a fork of [TrollStore Lite](https://github.com/opa334/TrollStore) rebuilt for already-jailbroken iOS 26+ devices with the Liquid Glass design language: a full SwiftUI UI, the system search tab, and a refreshed settings screen. It is primarily built for [OneiOS](https://github.com/akshaynexus/OneiOS), the iOS-on-Android port where XNU runs as a process on top of an Android kernel.

It does not use (and cannot use) the AMFI/CoreTrust multi-signer bug the original TrollStore relies on — that bug does not exist on iOS 26+. Instead, on a jailbroken device everything runs with root: `trollstorehelper` spawns as root, IPAs are fakesigned with ldid and installed through MobileContainerManager + uicache, so permasigned installs work without any exploit.

Supported versions: iOS 26.0+ on a jailbroken device (deployment target 26.0, built against the iOS 27.2 SDK, arm64e on device, arm64 on the simulator).

> [!WARNING]
> It has been tested ONLY on OneiOS (iOS 27.2) and the Xcode simulator (limited functionality, it is used mainly for UI testing).
> IT IS NOT GUARANTEED that it will work anywhere else, and most likely will not without changes.
> Feel free to open a pull request if you want to improve support for other iOS ports and potentially future iOS 26+ jailbreaks.


## What changed from TrollStore Lite

- Full SwiftUI rewrite of the app: tab bar (Apps / Settings), liquid-glass materials throughout.
- Official iOS 26 search: `Tab(role: .search)` at the trailing end of the tab bar with `.tabViewSearchActivation(.searchTabSelection)`.
- Settings rebuilt: Appearance (Explanations, off by default and persisted reliably), Security (URL scheme toggle, unified install-confirmation alert picker), Methods (installd / Custom pickers), About.
- Confirmations are proper two-button SwiftUI alerts.
- Search-in-toolbar per the HIG; icons removed from pickers.
- Error-181 LaunchServices patches kept in `RootHelper/{devmode,uicache}.m`.
- ObjC guts (TSAppInfo, TSApplicationsManager, TSInstallationController, trollstorehelper, TSPresentationDelegate) unchanged.

## Building

Ensure [theos](https://theos.dev/docs/installation) is installed, plus `libarchive` from brew.

Device build (arm64e, iOS 27.2 SDK with 16.5 private frameworks):

```sh
make make_trollstore_lite
```

Simulator build (arm64):

```sh
make TARGET=simulator:clang:27.2:26.0 ARCHS=arm64 \
  TARGET_PRIVATE_FRAMEWORK_PATH=$HOME/.theos/sdks/PrivateFrameworksSim \
  TARGET_PRIVATE_FRAMEWORK_INCLUDE_PATH=$HOME/.theos/sdks/PrivateFrameworksSim \
  "TrollStoreLite_CFLAGS=-fobjc-arc -Wno-deprecated-declarations -I../Shared -I$(brew --prefix)/opt/libarchive/include -DTROLLSTORE_LITE -F$HOME/.theos/sdks/PrivateFrameworksSim" \
  "TrollStoreLite_LIBRARIES=archive" \
  "TrollStoreLite_LDFLAGS=/tmp/librootstub.o"
```

`librootstub.o` stubs `libroot_dyn_jbrootpath` for the simulator.

## Installing

On a jailbroken iOS 26+ device (OneiOS, or any root-capable jailbreak), install the deb from `TrollStoreLite/packages/` with Sileo, Zebra or `dpkg -i`. The root helper (`trollstorehelper`) ships inside the package.

## Persistence Helper

On a jailbroken device `trollstorehelper` runs as root, so OneInstaller and its installed apps re-register as "System" after an icon-cache reload without the CoreTrust-based persistence dance the original TrollStore needed. The helper mechanism from TrollStore is kept as-is; the root jailbreak simply makes it unnecessary to babysit.

## URL Scheme

OneInstaller replaces the system URL scheme "apple-magnifier":

- `apple-magnifier://install?url=<URL_to_IPA>`
- `apple-magnifier://enable-jit?bundle-id=<Bundle_ID>`

## Features

The binaries inside an IPA can have arbitrary entitlements, fakesign them with ldid (`ldid -S<path/to/entitlements.plist> <path/to/binary>`) and OneInstaller preserves them when resigning with the fake root certificate on installation.

### Banned entitlements

iOS 15 on A12+ bans these three entitlements related to running unsigned code; apps signed with them crash on launch:

- `com.apple.private.cs.debugger`
- `dynamic-codesigning`
- `com.apple.private.skip-library-validation`

### Unsandboxing

```xml
<key>com.apple.private.security.container-required</key>
<false/>
```

```xml
<key>com.apple.private.security.no-container</key>
<true/>
```

```xml
<key>com.apple.private.security.no-sandbox</key>
<true/>
```

The third is recommended if you still want a sandbox container. You might also need `platform-application` (note: it tightens parts of the sandbox, so you may need additional exception entitlements for IOKit user clients). For container access with `no-sandbox` + `platform-application` you may need:

```xml
<key>com.apple.private.security.storage.AppDataContainers</key>
<true/>
```

### Root helpers

Unsandboxed apps can spawn other binaries with posix_spawn, and as root with:

```xml
<key>com.apple.private.persona-mgmt</key>
<true/>
```

You can also bundle your own binaries and spawn them as root via the `spawnRoot` function in [TSUtil.m](./Shared/TSUtil.m).

### Not possible with TrollStore

- Proper platformization (`TF_PLATFORM` / `CS_PLATFORMIZED`)
- Spawning a launch daemon (would need `CS_PLATFORMIZED`)
- Injecting a tweak into a system process (would need `TF_PLATFORM`, a userland PAC bypass and a PMAP trust level bypass)

## Credits

- Lars Fröder ([@opa334](https://github.com/opa334)) — TrollStore & TrollStore Lite
- [@denis0001_dev](https://github.com/denis0001-dev) — Liquid Glass redesign, OneiOS compatibility
- Google Threat Analysis Group, [@alfiecg_dev](https://twitter.com/alfiecg_dev/) — CoreTrust bug
- @lunotech11, @SerenaKit, @tylinux, @TheRealClarity, @dhinakg, @khanhduytran0 — various contributions
- @ProcursusTeam — uicache, ldid; @cstar_ow — uicache; @saurik — ldid

TrollStore is NOT for piracy.
