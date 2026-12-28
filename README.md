<p align="center"><img src="tools/icon-preview.png" width="160" alt="OneInstaller icon"></p>
<h1 align="center">OneInstaller</h1>

OneInstaller is a fork of [TrollStore Lite](https://github.com/opa334/TrollStore) rebuilt for jailbroken iOS 26+ devices with the Liquid Glass design language: a full SwiftUI UI, the system search tab, and a refreshed settings screen. It is primarily built for [OneiOS](https://github.com/akshaynexus/OneiOS), the iOS-on-Android port where XNU runs as a process on top of an Android kernel.

It does not use and cannot use the AMFI/CoreTrust multi-signer bug the original TrollStore relies on — it doesn't exist on iOS 26+. 
Instead, `trollstorehelper` spawns as `root`, IPAs are resigned with `ldid` and installed through `MobileContainerManager` + `uicache`.

At the time of writing, no iOS 26+ jailbreaks exist, so it can't be installed on a real iPhone.

> [!WARNING]
> It has been tested ONLY on OneiOS (iOS 27.2) and the Xcode simulator (limited functionality, it is used mainly for UI testing).
> IT IS NOT GUARANTEED that it will work anywhere else, and most likely will not without changes.
> Feel free to open a pull request if you want to improve support for other iOS ports and potentially future iOS 26+ jailbreaks.

## What changed from TrollStore Lite

- Full SwiftUI rewrite of the app: tab bar (Apps / Settings), liquid-glass materials throughout.
- Official iOS 26 search: `Tab(role: .search)` at the trailing end of the tab bar with `.tabViewSearchActivation(.searchTabSelection)`.
- Settings rebuilt: Appearance (Explanations, off by default and persisted reliably), Security (URL scheme toggle, unified install-confirmation alert picker), Methods (installd / Custom pickers), About.
- Install confirmations use a bottom sheet. The Liquid Glass installation and download dialogs center their contents over the current tab. Installation shows live status and downloads can be cancelled. Apps and IPAs without an available icon use the system default app icon.
- The Apps tab supports native pull-to-refresh, including when empty. It shows a loading indicator during the initial scan.
- Error-181 LaunchServices patches kept in `RootHelper/{devmode,uicache}.m`.

## Installing

Simply install the deb from [releases](https://github.com/denis0001-dev/OneInstaller/releases/latest) `TrollStoreLite/packages/` with your package manager. A jailbreak is required.

The app bundle must contain an executable `trollstorehelper` beside
`TrollStoreLite`. Building the app target alone does not build or copy the
helper. Use the repository's `make make_trollstore_lite` target for a device
package. If the helper cannot launch, Copy Debug Log includes its path and the
spawn error. Installation failures also include the helper's exit status and
captured standard output and standard error.

On OneiOS, the GUI launches the root helper with iKernel's no-persona
sentinel and root credentials. Explicit mobile and system personas caused
MobileContainerManager to reject data-container creation with error 76,
which surfaced as icon-cache error 181.

The package also installs `/var/jb/bin/oneinstaller`. Run it as root, for
example over SSH. It uses the same signing, container creation and LaunchServices
registration code as the GUI.

```sh
oneinstaller install /path/to/App.ipa
oneinstaller install https://example.com/App.ipa
oneinstaller list
oneinstaller list --json
oneinstaller info com.example.app
oneinstaller uninstall com.example.app
oneinstaller --help
oneinstaller help install
```

In a terminal, `list` shows a colored table sorted by app name. Redirected
output retains the tab-separated identifier, version and name columns.
Use `list --plain` for those columns in a terminal, or `list --json` for
structured records. `info --json <bundle-id>` returns one record.
Set `NO_COLOR` to disable ANSI colors. Running without a command prints
usage to standard error and exits with status 64.

Install defaults to the GUI's custom method. Use `--installd` for the
placeholder method and `--force` to replace a conflicting installation.
Custom uninstall is the default in the GUI and CLI. Use `uninstall --installd`
to select the system method in the CLI. Custom uninstall unregisters the bundle with LaunchServices before
removing it. If unregistration fails, the bundle and its data are retained.
`refresh` refreshes registrations. `rebuild` also rebuilds the icon cache and
restarts backboardd. The CLI exposes `enable-jit` and `url-scheme` as well.
LaunchServices rescans can take tens of seconds. The helper prints progress to
standard error while a rescan is running.

The native OneiOS `phone ikernel install-guest-app` command also creates the
CLI link when installing `OneInstaller.app`.

URL installs move the downloaded IPA into the app's temporary directory before
the download completion returns. HTTP errors and file-move failures are shown
before the confirmation sheet opens.

## Features

### Persistence Helper

`trollstorehelper` runs as root, so OneInstaller and its installed apps re-register as "System" after an icon-cache reload. The helper mechanism from TrollStore is kept as-is.

### URL Scheme

OneInstaller replaces the system URL scheme "apple-magnifier":

- `apple-magnifier://install?url=<URL_to_IPA>`
- `apple-magnifier://enable-jit?bundle-id=<Bundle_ID>`

## Building

Ensure [theos](https://theos.dev/docs/installation) is installed, plus `libarchive` from brew.

Device build (arm64e, iOS 27.2 SDK with 16.5 private frameworks):

```sh
make make_trollstore_lite
```

Simulator build (arm64, UI testing only, functionality is limited):

```sh
make TARGET=simulator:clang:27.2:26.0 ARCHS=arm64 \
  TARGET_PRIVATE_FRAMEWORK_PATH=$HOME/.theos/sdks/PrivateFrameworksSim \
  TARGET_PRIVATE_FRAMEWORK_INCLUDE_PATH=$HOME/.theos/sdks/PrivateFrameworksSim \
  "TrollStoreLite_CFLAGS=-fobjc-arc -Wno-deprecated-declarations -I../Shared -I$(brew --prefix)/opt/libarchive/include -DTROLLSTORE_LITE -F$HOME/.theos/sdks/PrivateFrameworksSim" \
  "TrollStoreLite_LIBRARIES=archive" \
  "TrollStoreLite_LDFLAGS=/tmp/librootstub.o"
```

`librootstub.o` stubs `libroot_dyn_jbrootpath` for the simulator.

## Entitlements
The binaries inside an IPA can have arbitrary entitlements, resign them with ldid (`ldid -S<path/to/entitlements.plist> <path/to/binary>`) and OneInstaller preserves them when resigning with the root certificate on installation.

### Banned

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

## Credits

- Lars Fröder ([@opa334](https://github.com/opa334)) — TrollStore & TrollStore Lite
- [@denis0001_dev](https://github.com/denis0001-dev) — Liquid Glass redesign, OneiOS compatibility
- Google Threat Analysis Group, [@alfiecg_dev](https://twitter.com/alfiecg_dev/) — CoreTrust bug
- @lunotech11, @SerenaKit, @tylinux, @TheRealClarity, @dhinakg, @khanhduytran0 — various contributions
- @ProcursusTeam — uicache, ldid; @cstar_ow — uicache; @saurik — ldid

OneInstaller is NOT for piracy.
