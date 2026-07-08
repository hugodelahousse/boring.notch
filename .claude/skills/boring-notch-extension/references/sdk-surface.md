# BoringNotchKit SDK surface

The SDK the extension links against. Sources:
`BoringNotchKit/Sources/BoringNotchKit/`. Everything below is `public`.

## Identifiers — `NotchExtensionPoint.swift`

```swift
NotchExtensionPoint.identifier         // "theboringteam.boringnotch.extension"

NotchExtensionScenes.activityLeft      // "activity.left"   — left of the notch
NotchExtensionScenes.activityRight     // "activity.right"  — right of the notch
NotchExtensionScenes.tabMain           // "tab.main"        — open-notch tab
NotchExtensionScenes.settingsMain      // "settings.main"   — settings pane
```

You reference these by the constants, never the string literals. The extension
point identifier goes into `Info.plist` under
`EXAppExtensionAttributes/EXExtensionPointIdentifier` (as a literal there,
since plists can't reference Swift).

## DTOs — `NotchExtensionDTOs.swift`

### `NotchActivityRequest`

The payload for `presentActivity`. All fields but `id`/`priority` are optional.

| field | type | meaning |
|---|---|---|
| `id` | `String` | Stable id, unique within your extension. Re-presenting the same id updates in place. The host namespaces it as `bundleId/id`, so you can't collide with other extensions. |
| `priority` | `NotchActivityPriorityDTO` | `.fallback` (-50), `.ambient` (0), `.notification` (50). Host clamps extensions to **at most `.notification`** — you can't preempt OSD/critical feedback. |
| `durationMs` | `Int?` | Auto-withdraw after N ms and fire `activityDidExpire`. `nil` = persistent (withdraw it yourself). |
| `leftWidth` / `rightWidth` | `Double?` | Point width of a **remote scene** on that side. Leave `nil` for declarative content — the host sizes that intrinsically. Only meaningful when you implement the matching `activity.left`/`activity.right` scene. |
| `leftText` / `rightText` | `String?` | Declarative text the host renders itself. |
| `leftSymbol` / `rightSymbol` | `String?` | SF Symbol names the host renders itself. |
| `timerEndDate` | `Double?` | Unix seconds. Host renders a **live countdown** to this instant in the right slot — post once, no per-second updates, keeps ticking even if your process is suspended. Pair with `durationMs` to be notified (`activityDidExpire`) at zero. |
| `prefersDeclarativeRendering` | `Bool` | Prefer host-rendered text/symbols over remote scenes. Cheaper; use for simple status. |

Rendering rule the host applies: a side renders **declaratively** if
`prefersDeclarativeRendering` is set, or any of that side's
`text`/`symbol`/`timerEndDate` is non-nil; otherwise it hosts the remote scene
for that side at the declared width (default 30pt).

### `NotchTabInfo`

```swift
NotchTabInfo(id: String, label: String, icon: String, panelHeight: Double? = nil)
```

`id` is global — **prefix with your bundle id**. `icon` is an SF Symbol.
`panelHeight` is the requested open-notch height in points; the host clamps it
(currently ≤ 500). The tab's content is your `tab.main` remote scene.

### `NotchHostContext`

Pushed to you via `hostContextDidChange` on connect and whenever it changes:
`notchState` (`"open"`/`"closed"`), `closedNotchWidth`, `closedNotchHeight`,
`screenUUID`, `hostVersion`. Decode the JSON `Data` you receive into this.

## XPC protocols — `NotchExtensionXPC.swift`

You rarely call these directly (use `NotchExtensionControl` wrappers), but this
is the contract.

**Host, called by you** (`NotchExtensionHostXPC`): `presentActivity(_:reply:)`,
`withdrawActivity(_:)`, `requestNotch(open:tabID:reply:)`, `registerTabs(_:)`,
`setPanelHeight(_:forTab:)`, `setGestureSuppression(_:)`,
`setSettingsSceneAvailable(_:)`.

**You, called by the host** (`NotchExtensionClientXPC`):
`hostContextDidChange(_:)`, `activityDidExpire(_:)`.

## Extension-side wiring — `NotchExtensionSupport.swift`

### `NotchExtensionConfiguration`

The UI-less control configuration. Pass it as the inner `configuration:` of
your `AppExtensionSceneConfiguration`:

```swift
AppExtensionSceneConfiguration(
    MyScenes(),
    configuration: NotchExtensionConfiguration(clientHandler: MyClient.shared)
)
```

Its init registers your client handler; its `accept(connection:)` hands the
host's control connection to `NotchExtensionControl`. A headless (no-UI)
extension can use `NotchExtensionConfiguration` directly as its `configuration`.

### `NotchExtensionControl.shared`

The control channel and typed host proxy.

- `setClientHandler(_:)` — set the callback object (usually done for you by
  `NotchExtensionConfiguration`).
- `onControlConnected(_:)` — **your entry point.** Fires the moment the host's
  control connection is live (immediately if already connected). Register tabs
  and present initial activities here. Do not wait for a host push.
- `host: NotchExtensionHostXPC?` — the raw typed proxy, or nil when
  disconnected.

Convenience wrappers (use these):

```swift
await presentActivity(_ request: NotchActivityRequest) -> Bool
withdrawActivity(id: String)
await requestNotch(open: Bool, tabID: String? = nil) -> Bool
registerTabs(_ tabs: [NotchTabInfo])
setPanelHeight(_ height: Double, forTab tabID: String)
setGestureSuppression(_ suppressed: Bool)      // suppress notch pan/scroll while your list scrolls
setSettingsSceneAvailable(_ available: Bool = true)
```

## Scene plumbing

Declare scenes with `PrimitiveAppExtensionScene`; there is **no
`AppExtensionSceneGroup`** — compose with `@AppExtensionSceneBuilder`:

```swift
struct MyScenes: AppExtensionScene {
    @AppExtensionSceneBuilder
    var body: some AppExtensionScene {
        PrimitiveAppExtensionScene(id: NotchExtensionScenes.tabMain) {
            MyTabView()                       // any SwiftUI view
        } onConnection: { connection in
            connection.resume()               // required
            return true
        }
    }
}
```

Only declare `activity.left`/`activity.right` scenes if you present remote
(non-declarative) activity content. `tab.main` is needed if you register a tab.
`settings.main` is needed if you call `setSettingsSceneAvailable()`.
