# Adding the target to project.pbxproj by hand

`boringNotch.xcodeproj` uses `objectVersion = 70`. The `xcodeproj` and
`Defaults` Ruby gems available here are too old to parse it, so the target is
added by editing `project.pbxproj` directly.

**Fastest correct path: clone the `SampleNotchExtension` target.** It is the
known-good template. Every object below already exists for it in the file — the
job is to duplicate each with a fresh unique id and rename to your extension.
Search the file for `SampleNotchExtension` to find them all.

## ID convention

The existing extension objects use readable placeholder ids of the form
`DDB6000000000000000000XX` (24 hex chars). Follow the same style for yours
(e.g. `EE00000000000000000000XX`) so the additions are greppable and obviously
hand-authored. Every id in a pbxproj must be unique.

## The seven object kinds to add

Clone one of each, renamed, in the matching section of the file:

1. **`PBXFileReference`** for each source file, the entitlements, and the
   product:
   ```
   /* MyNotchExtension.swift */   = { isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = MyNotchExtension.swift; sourceTree = "<group>"; };
   /* MyNotchExtension.appex */   = { isa = PBXFileReference; explicitFileType = "wrapper.extensionkit-extension"; includeInIndex = 0; path = MyNotchExtension.appex; sourceTree = BUILT_PRODUCTS_DIR; };
   ```
   (`Info.plist` and `.entitlements` are referenced by build settings, not
   necessarily as group children — cloning Sample's group covers it.)

2. **`PBXBuildFile`** wrapping the source (for the Sources phase) and the appex
   (for the host's embed phase — keep `RemoveHeadersOnCopy`):
   ```
   /* MyNotchExtension.swift in Sources */ = { isa = PBXBuildFile; fileRef = <swift ref>; };
   /* MyNotchExtension.appex in Embed ExtensionKit Extensions */ = { isa = PBXBuildFile; fileRef = <appex ref>; settings = {ATTRIBUTES = (RemoveHeadersOnCopy, ); }; };
   ```

3. **`PBXGroup`** for the target folder, listing its source children; add it as
   a child of the main group.

4. **Three build phases** — `PBXSourcesBuildPhase` (lists your `.swift`
   `PBXBuildFile`s), `PBXFrameworksBuildPhase` (can be empty; ExtensionKit/
   SwiftUI come via `OTHER_LDFLAGS`), `PBXResourcesBuildPhase` (empty unless you
   bundle resources).

5. **`PBXNativeTarget`**:
   ```
   isa = PBXNativeTarget;
   buildConfigurationList = <your XCConfigurationList>;
   buildPhases = ( <Sources>, <Frameworks>, <Resources> );
   packageProductDependencies = ( <BoringNotchKit product dep> );
   productReference = <appex file ref>;
   productType = "com.apple.product-type.extensionkit-extension";
   ```
   Add its id to the project's `targets` list.

6. **`XCSwiftPackageProductDependency`** for `BoringNotchKit` (clone Sample's;
   it points at the local package's `productName = BoringNotchKit`), referenced
   from `packageProductDependencies` above.

7. **`XCBuildConfiguration` × 2 (Debug/Release) + `XCConfigurationList`.** The
   build settings are the crux — reproduce them exactly:

   ```
   CODE_SIGN_ENTITLEMENTS = MyNotchExtension/MyNotchExtension.entitlements;
   CODE_SIGN_IDENTITY = "Apple Development";
   "CODE_SIGN_IDENTITY[sdk=macosx*]" = "-";        // ad-hoc; no dev account
   CODE_SIGN_STYLE = Automatic;
   COMBINE_HIDPI_IMAGES = YES;
   DEVELOPMENT_TEAM = "";
   ENABLE_APP_SANDBOX = YES;
   ENABLE_DEBUG_DYLIB = NO;                          // Debug: REQUIRED for loading
   GENERATE_INFOPLIST_FILE = YES;
   INFOPLIST_FILE = MyNotchExtension/Info.plist;
   INFOPLIST_KEY_CFBundleDisplayName = "My Notch Extension";
   MACOSX_DEPLOYMENT_TARGET = 14.0;
   OTHER_LDFLAGS = ( "-framework", ExtensionKit, "-framework", SwiftUI );
   PRODUCT_BUNDLE_IDENTIFIER = theboringteam.boringnotch.MyNotchExtension;
   PRODUCT_NAME = "$(TARGET_NAME)";
   SKIP_INSTALL = YES;
   SWIFT_VERSION = 5.0;
   ```
   (Release is identical minus `ENABLE_DEBUG_DYLIB`, which only matters for
   Debug.)

## Wire it into the host target

Two edits to the **boringNotch** (host) target:

- **Embed phase.** Add the appex `PBXBuildFile` to the existing
  `PBXCopyFilesBuildPhase` named `Embed ExtensionKit Extensions`
  (`dstSubfolderSpec = 16`, `dstPath = "$(EXTENSIONS_FOLDER_PATH)"`). The
  `.appextensionpoint` plist is already in that phase — don't duplicate it.

- **Dependency.** Add a `PBXTargetDependency` (with its `PBXContainerItemProxy`
  pointing at your native target) to the host target's `dependencies`, so
  building the host builds and embeds your extension.

## Verify the edit

```bash
plutil -lint boringNotch.xcodeproj/project.pbxproj        # structural sanity
xcodebuild -list -project boringNotch.xcodeproj           # target + auto-scheme should appear
xcodebuild -project boringNotch.xcodeproj -scheme MyNotchExtension \
    -configuration Debug -derivedDataPath ./DerivedData build   # must succeed
```

Build by **scheme**, not `-target`: a bare `-target` build fails under Xcode 26
with `Unable to find module dependency: 'BoringNotchKit'` (explicit module
builds resolve the local package through the scheme graph). If `xcodebuild
-list` errors or the target is missing, an id is duplicated or a block is
malformed — re-check against the Sample target blocks.
