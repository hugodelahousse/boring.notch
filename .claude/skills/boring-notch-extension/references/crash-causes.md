# Crash & failure causes (and fixes)

Every failure mode hit bringing ExtensionKit hosting up in this repo, with the
fix. ExtensionKit's diagnostics are famously unhelpful — most of these present
as the same opaque crash — so match by *what you changed last* as much as by
the message. To read the real crash reason, attach `lldb` to the launched appex
or check the crash report under `~/Library/Logs/DiagnosticReports/`.

## Build fails: `Unable to find module dependency: 'BoringNotchKit'`

You built with `xcodebuild -target MyNotchExtension build`. Under Xcode 26,
explicit module builds resolve the local `BoringNotchKit` Swift package through
the **scheme's** dependency graph, not `-target`'s legacy `-I` search paths, so
the target can't see the module. The reference Sample target fails identically
under `-target`. **Build by scheme instead:**
`xcodebuild -scheme MyNotchExtension -configuration Debug -derivedDataPath ./DerivedData build`
(or build the host scheme, which builds and embeds the extension). This is a
build-command issue, not a project defect — the same target builds fine by
scheme.

## "Failed to create running extension of type: 'viewBridgeUI'"

The catch-all load failure. It has **four distinct causes** — check them in
this order (cheapest first):

1. **Missing `EXExtensionPrincipalClass`.** `Info.plist` must set it under
   `EXAppExtensionAttributes`. Without it the loader has no class to
   instantiate.

2. **Principal-class type name equals the module name.** The value is
   `$(PRODUCT_MODULE_NAME).TypeName`. If `TypeName` == the module name (e.g.
   module `MyExtension`, `@main struct MyExtension`), resolution fails silently.
   **Name the type something different** from the module: module
   `MyNotchExtension` → `@main struct MyExtension`. This is the most common and
   most confusing cause.

3. **ExtensionKit / SwiftUI not linked.** The principal class can't be
   constructed at load time without them. Set
   `OTHER_LDFLAGS = ("-framework", "ExtensionKit", "-framework", "SwiftUI")` on
   the extension target.

4. **The target used a `PBXFileSystemSynchronizedRootGroup`.** These
   auto-membership groups (Xcode 16 default) compile an *empty* binary for an
   appex here — it "builds" but there's no code to load. Use classic
   `PBXFileReference` entries plus an explicit `Sources` build phase listing
   each `.swift` (see `pbxproj.md`).

## Builds, but the extension never loads

- **`ENABLE_DEBUG_DYLIB` not `NO`.** Xcode's debug-dylib split (separate
  `.debug.dylib`) breaks appex loading. Set `ENABLE_DEBUG_DYLIB = NO` on the
  extension target (Debug config at minimum).

- **No `AppExtensionSceneGroup`.** That type doesn't exist in this SDK path.
  Compose scenes with `@AppExtensionSceneBuilder var body: some AppExtensionScene`
  returning `PrimitiveAppExtensionScene`s. Each scene's `onConnection` must call
  `connection.resume()` and return `true`.

## Discovered but never connects / no tabs appear

- **Keying off `identity.id` instead of `identity.bundleIdentifier`.**
  `AppExtensionIdentity.id` is a **per-session UUID** that changes each launch;
  `bundleIdentifier` is stable. The host keys tabs, enable-state, sessions, and
  settings by `bundleIdentifier`. If tabs register but never show, or enable
  state doesn't stick, this is why. (Host-side, in
  `NotchExtensionHostManager`/`FeatureRegistry`, but worth knowing when
  debugging registration.)

- **Registering tabs too early or never.** Register from
  `onControlConnected` / `controlConnected()`, guarded to run once. Registering
  before the control channel is live drops the call.

## Not discovered at all

- **The user hasn't enabled it.** macOS requires a one-time manual enable in
  System Settings → General → Login Items & Extensions before
  `AppExtensionIdentity.matching` yields it. No API can do this for the user.

- **Extension point not embedded in the host.** The host must ship the
  `theboringteam.boringnotch.extension.appextensionpoint` plist in
  `Contents/Extensions/` (it's in the host's "Embed ExtensionKit Extensions"
  copy phase). This already exists in the repo; only relevant if you're
  standing hosting up from scratch.

- **"Host is not entitled observe."** The macOS 26 `AppExtensionPoint.Monitor`
  discovery API needs a host entitlement that isn't grantable with local/ad-hoc
  signing. The host deliberately uses the older
  `AppExtensionIdentity.matching(appExtensionPointIDs:)` + the
  `.appextensionpoint` file instead. Don't "upgrade" discovery to Monitor
  unless you have a provisioned host entitlement.

## Runtime, after it's connected

- **Sandbox blocks `bind()` in `/tmp`:** `"Operation not permitted (sandbox?)"`.
  A sandboxed appex cannot bind a unix socket in `/tmp`. Bind under
  `NSHomeDirectory()` (the extension's own container) and have the other side
  fall back to that path. (This is how the Buddi extension's hook listener
  works.)

- **Host crash on a countdown activity:** `Text(timerInterval:)` **traps if the
  range's end is in the past.** When you post `timerEndDate`, the host clamps
  (`if end > .now`), but if you build custom countdown UI, guard the same way —
  a re-render can race the activity's expiry.

- **Live activity content freezes / doesn't tick.** Per-second updates pushed
  over XPC into a plain (non-`@Published`) property won't re-render — SwiftUI
  can't see a mutation behind an unchanged object reference. Prefer
  `timerEndDate` (host renders the tick natively, no traffic). If you must push
  updates, drive them through an `ObservableObject` the view `@ObservedObject`s
  directly.

## Signing / accounts

Ad-hoc signing is sufficient — **no paid Apple Developer account needed** to
build, embed, and (after manual enable) run locally. Use
`CODE_SIGN_IDENTITY[sdk=macosx*] = "-"`, `DEVELOPMENT_TEAM = ""`,
`CODE_SIGN_STYLE = Automatic`. App-group entitlements *would* need a real dev
cert — avoid them; use the container path instead (see the sandbox/socket note
above).
