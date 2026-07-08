---
name: boring-notch-extension
description: >-
  Build, wire, or debug a boring.notch extension — an ExtensionKit app
  extension hosted by boring.notch that contributes closed-notch activities,
  open-notch tabs, and a settings pane through the BoringNotchKit SDK. Use
  whenever creating a new notch extension, adding a tab / live activity /
  settings scene, setting up the extensionkit-extension Xcode target, or
  debugging an extension that isn't discovered, won't connect, or crashes on
  enable (classically "Failed to create running extension of type:
  viewBridgeUI"). Use this even when the request only says "add X to the notch
  as a plugin/extension" without naming ExtensionKit — that is this skill.
---

# Building a boring.notch extension

## Mental model — read this first

A boring.notch extension is a macOS **ExtensionKit app extension** (`.appex`)
that boring.notch (the host) discovers, launches in its own sandboxed process,
and talks to over two channels:

- **A UI-less XPC control channel.** The extension calls the host to present
  activities, register tabs, request the notch open, and expose settings. The
  host calls back with context changes and activity-expiry events. All of this
  is typed by the `BoringNotchKit` SDK — you never touch raw XPC plumbing.
- **Remote SwiftUI scenes.** The extension declares named scenes
  (`activity.left`, `activity.right`, `tab.main`, `settings.main`); the host
  hosts them remotely and drops the rendered views into the notch. The host
  owns *where* they go — the extension never computes slot geometry.

The host side (extension point declaration, discovery, the hosting manager,
the settings UI) already exists in this repo. Building an extension means:
create the appex target, declare the scenes, and drive the notch through
`NotchExtensionControl`. The canonical working example is
`SampleNotchExtension/` — a notch timer. When in doubt, mirror it.

The extension point identifier is `theboringteam.boringnotch.extension`
(`NotchExtensionPoint.identifier`). It is hosted, not something you redeclare.

## Bundled references — load the one you need

- **`references/sdk-surface.md`** — the complete BoringNotchKit API: every DTO
  field, the XPC protocols, `NotchExtensionControl` and its convenience
  wrappers, the scene IDs. Read before writing extension code.
- **`references/pbxproj.md`** — copy-ready project surgery: the
  `extensionkit-extension` target, its build settings, the BoringNotchKit
  dependency, and the host's embed phase. Read when adding the target. The
  `xcodeproj`/`Defaults` Ruby gems are too old for this project's
  `objectVersion 70`, so the target is added by hand — the snippets there are
  the source of truth.
- **`references/crash-causes.md`** — every failure mode hit while bringing
  hosting up, with the exact fix. Read when the extension builds but won't
  load, isn't discovered, or crashes on enable. The `viewBridgeUI` crash has
  four distinct causes; this file disambiguates them.

## Build workflow

### 1. Scaffold the appex target

Create a target directory (e.g. `MyNotchExtension/`) with three files:
`MyNotchExtension.swift`, `Info.plist`, `MyNotchExtension.entitlements`.

Add the target to `boringNotch.xcodeproj/project.pbxproj` using the blocks in
`references/pbxproj.md`. The load-bearing choices there, each learned the hard
way (see crash-causes.md):

- `productType = "com.apple.product-type.extensionkit-extension"`.
- **Classic `PBXFileReference` + an explicit `Sources` phase — NOT a
  `PBXFileSystemSynchronizedRootGroup`.** A synchronized group compiles an
  empty binary and the extension fails to load with no useful diagnostic.
- `ENABLE_DEBUG_DYLIB = NO` (at least in Debug). The debug-dylib split breaks
  appex loading.
- `OTHER_LDFLAGS = ("-framework", "ExtensionKit", "-framework", "SwiftUI")`.
  Without this the principal class can't be instantiated at load time.
- A `BoringNotchKit` package product dependency on the target.
- On the **host** target: add the `.appex` (with `RemoveHeadersOnCopy`) to the
  "Embed ExtensionKit Extensions" copy phase (`dstSubfolderSpec = 16`,
  `dstPath = $(EXTENSIONS_FOLDER_PATH)`), and add a `PBXTargetDependency` so
  building the host builds and embeds the extension.

### 2. Info.plist and entitlements

`Info.plist` must contain (see `SampleNotchExtension/Info.plist`):

```xml
<key>EXAppExtensionAttributes</key>
<dict>
    <key>EXExtensionPointIdentifier</key>
    <string>theboringteam.boringnotch.extension</string>
    <key>EXExtensionPrincipalClass</key>
    <string>$(PRODUCT_MODULE_NAME).MyExtension</string>
</dict>
```

**The principal-class type name must differ from the module name.** If your
module is `MyNotchExtension`, name the `@main` type something else
(`MyExtension`) — a type whose name equals the module name fails to resolve and
you get the `viewBridgeUI` crash. This is the single most common mistake.

`entitlements`: `com.apple.security.app-sandbox = true` is the minimum. Add
capabilities as the feature needs them (e.g. `network.client`). The sandbox
**forbids binding a unix socket in `/tmp`** — bind under `NSHomeDirectory()`
(the extension's container) instead. Ad-hoc signing works with no paid
developer account: `CODE_SIGN_IDENTITY[sdk=macosx*] = "-"`, empty
`DEVELOPMENT_TEAM`.

### 3. Write the extension

Mirror `SampleNotchExtension/SampleNotchExtension.swift`. The skeleton:

```swift
import BoringNotchKit
import ExtensionFoundation
import ExtensionKit
import SwiftUI

@main
struct MyExtension: AppExtension {          // NB: type name ≠ module name
    var configuration: AppExtensionSceneConfiguration {
        AppExtensionSceneConfiguration(
            MyScenes(),
            configuration: NotchExtensionConfiguration(clientHandler: MyClient.shared)
        )
    }
    init() {
        NotchExtensionControl.shared.onControlConnected {
            MyClient.shared.controlConnected()
        }
    }
}

struct MyScenes: AppExtensionScene {
    @AppExtensionSceneBuilder                // NB: there is no AppExtensionSceneGroup
    var body: some AppExtensionScene {
        PrimitiveAppExtensionScene(id: NotchExtensionScenes.tabMain) {
            MyTabView()
        } onConnection: { connection in
            connection.resume()
            return true
        }
        // Declare activity.left / activity.right only if you render remote
        // scenes there; declarative text/symbol activities need no scene.
    }
}

final class MyClient: NSObject, NotchExtensionClientXPC, @unchecked Sendable {
    static let shared = MyClient()
    private let lock = NSLock(); private var didRegister = false

    func controlConnected() {                // register tabs ONCE, on connect
        lock.lock(); let done = didRegister; didRegister = true; lock.unlock()
        guard !done else { return }
        NotchExtensionControl.shared.registerTabs([
            NotchTabInfo(id: "mine.tab", label: "Mine", icon: "star")
        ])
    }
    func hostContextDidChange(_ contextJSON: Data) { controlConnected() }
    func activityDidExpire(_ activityID: String) { /* transient activity ended */ }
}
```

Register tabs from `controlConnected()` (fired the moment the control channel
is live), not by waiting for a host push. Guard registration so it runs once.
Tab IDs are global — **prefix them with your bundle id** so they can't collide;
the host keys everything off `identity.bundleIdentifier` (a stable id), not
`identity.id` (a per-session UUID).

### 4. Drive the notch

Everything goes through `NotchExtensionControl.shared` (full surface in
sdk-surface.md). The two ways to render a closed-notch activity:

- **Declarative** (preferred for status): set `leftText`/`rightText`,
  `leftSymbol`/`rightSymbol`, and `prefersDeclarativeRendering: true`. The host
  sizes it intrinsically and keeps it clear of the hardware notch — you declare
  no widths. For a countdown, set `timerEndDate` and the host renders a live
  ticking timer with zero further traffic, even if your process is suspended.
- **Remote scene**: declare `leftWidth`/`rightWidth` and implement the
  `activity.left`/`activity.right` scenes. Use only when text/symbols can't
  express the content (the buddy sprite in the Buddi extension, say). The host
  can't measure remote content, so your declared width is authoritative.

```swift
await NotchExtensionControl.shared.presentActivity(
    NotchActivityRequest(
        id: "mine.status", priority: .ambient, durationMs: 3000,
        rightText: "Done", leftSymbol: "checkmark.circle.fill",
        prefersDeclarativeRendering: true
    )
)
```

`priority` is clamped to at most `.notification` for extensions — you can't
preempt OSD feedback. `durationMs` makes it transient (auto-withdrawn, and you
get `activityDidExpire`); omit it for persistent. Open the notch with
`requestNotch(open: true, tabID:)` (host policy may refuse). Offer a settings
pane by calling `setSettingsSceneAvailable()` and implementing the
`settings.main` scene — the host adds a configure entry under its Extensions
settings section.

### 5. Build, deploy, enable, verify

**Build by scheme, not by target.** From the repo root:

```bash
# Build the extension via its scheme (Xcode auto-creates one per target).
xcodebuild -project boringNotch.xcodeproj -scheme MyNotchExtension \
    -configuration Debug -derivedDataPath ./DerivedData build
# Or build the host scheme, which builds AND embeds the extension:
xcodebuild -project boringNotch.xcodeproj -scheme boringNotch \
    -configuration Debug build      # (run `xcodebuild -list` to confirm names)
```

A bare `xcodebuild -target MyNotchExtension build` **fails** here with
`Unable to find module dependency: 'BoringNotchKit'` — Xcode 26 uses explicit
module builds that resolve the local `BoringNotchKit` package through the
*scheme's* dependency graph, not `-target`'s legacy search paths. The reference
Sample target fails the same way under `-target`. Always build by `-scheme`
(and pass `-derivedDataPath ./DerivedData` for a self-contained build dir).

A clean **build is the signal that matters** — every load-time crash cause
(principal class, linkage, empty-binary synchronized group) surfaces here or at
first load, and this is the only part an automated check can verify. Enabling
the extension cannot be automated (next paragraph).

Deploy the built `.app`, then **enable the extension once, manually**, in
System Settings → General → Login Items & Extensions (under the boring.notch
extension point). macOS requires this user gesture before boring.notch's
discovery (`AppExtensionIdentity.matching`) will even see it — there is no API
to click it for the user. After that first enable, toggle and inspect it
through the running DEBUG build's bridge:

```bash
scripts/notchctl '{"cmd":"extensions"}'                                   # list: discovered/enabled/connected/activities
scripts/notchctl '{"cmd":"extensions","action":"enable","id":"<bundleId>"}'
scripts/notchctl '{"cmd":"open","tabID":"mine.tab"}'                      # then screenshot with scripts/notch-shot.sh
```

If discovery shows the extension but connecting or enabling crashes it, go to
`references/crash-causes.md` — match the symptom, apply the fix, rebuild.
