# Harbor: PASSED
branch: app/Harbor
commit: e12a914dcf364acd526ba4b3224ebbabba6eab1f
date: 2026-12-21T07:29:36Z
xcode: Xcode 26.6

## Errors and warnings
/Users/runner/work/AppStore/AppStore/apps/Harbor/Sources/Harbor/Widgets/BookmarksWidget.swift:119:44: warning: main actor-isolated static property 'dogearBundleID' can not be referenced from a nonisolated context; this is an error in the Swift 6 language mode
/Users/runner/work/AppStore/AppStore/apps/Harbor/Sources/Harbor/Widgets/BookmarksWidget.swift:124:78: warning: main actor-isolated static property 'dogearBundleID' can not be referenced from a nonisolated context; this is an error in the Swift 6 language mode

## Log tail
0%: Compute target dependency graph
Building targets in dependency order
Target dependency graph (2 targets)
0%: Gather provisioning inputs
0%: Create build description
Build description signature: 80d133f7e151e8a886323737ff330d14

Build description path: /Users/runner/work/AppStore/AppStore/apps/Harbor/.build/apple/Intermediates.noindex/XCBuildData/80d133f7e151e8a886323737ff330d14.xcbuilddata

0%: Create build directory $(TARGET_BUILD_DIR)
0%: Create build directory $(OBJROOT)
0%: Build stat cache for /Applications/Xcode_26.6.0.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX26.5.sdk
0%: Create build directory $(TARGET_BUILD_DIR)/Release
0%: Create build directory $(OBJROOT)/SwiftExplicitPrecompiledModules
0%: Create build directory $(OBJROOT)/ExplicitPrecompiledModules
0%: Create build directory $(TARGET_BUILD_DIR)/Release/PackageFrameworks
0%: Create build directory $(OBJROOT)/EagerLinkingTBDs/Release
0%: Write Harbor_const_extract_protocols.json (x86_64)
0%: Write Harbor.SwiftFileList (x86_64)
0%: Write Harbor.LinkFileList (x86_64)
0%: Write Harbor-OutputFileMap.json (x86_64)
0%: Write Harbor_const_extract_protocols.json (arm64)
0%: Write Harbor.SwiftFileList (arm64)
0%: Write Harbor.LinkFileList (arm64)
0%: Write Harbor-OutputFileMap.json (arm64)
0%: Write Harbor.DependencyStaticMetadataFileList
0%: Write Harbor.DependencyMetadataFileList
51%: Planning Swift module Harbor (arm64)
51%: Planning Swift module Harbor (x86_64)
main actor-isolated static property 'dogearBundleID' can not be referenced from a nonisolated context; this is an error in the Swift 6 language mode
main actor-isolated static property 'dogearBundleID' can not be referenced from a nonisolated context; this is an error in the Swift 6 language mode
/Users/runner/work/AppStore/AppStore/apps/Harbor/Sources/Harbor/Widgets/BookmarksWidget.swift:119:44: warning: main actor-isolated static property 'dogearBundleID' can not be referenced from a nonisolated context; this is an error in the Swift 6 language mode
        return base.appendingPathComponent(dogearBundleID, isDirectory: true).appendingPathComponent("library.json")
                                           ^
/Users/runner/work/AppStore/AppStore/apps/Harbor/Sources/Harbor/Widgets/BookmarksWidget.swift:81:16: note: static property declared here
    static let dogearBundleID = "com.inertiaprojects.dogear"
               ^
/Users/runner/work/AppStore/AppStore/apps/Harbor/Sources/Harbor/Widgets/BookmarksWidget.swift:124:78: warning: main actor-isolated static property 'dogearBundleID' can not be referenced from a nonisolated context; this is an error in the Swift 6 language mode
        if let custom = CFPreferencesCopyAppValue("sync.folder" as CFString, dogearBundleID as CFString) as? String, !custom.isEmpty {
                                                                             ^
/Users/runner/work/AppStore/AppStore/apps/Harbor/Sources/Harbor/Widgets/BookmarksWidget.swift:81:16: note: static property declared here
    static let dogearBundleID = "com.inertiaprojects.dogear"
               ^

92%: Link Harbor (arm64)
main actor-isolated static property 'dogearBundleID' can not be referenced from a nonisolated context; this is an error in the Swift 6 language mode
main actor-isolated static property 'dogearBundleID' can not be referenced from a nonisolated context; this is an error in the Swift 6 language mode
/Users/runner/work/AppStore/AppStore/apps/Harbor/Sources/Harbor/Widgets/BookmarksWidget.swift:119:44: warning: main actor-isolated static property 'dogearBundleID' can not be referenced from a nonisolated context; this is an error in the Swift 6 language mode
        return base.appendingPathComponent(dogearBundleID, isDirectory: true).appendingPathComponent("library.json")
                                           ^
/Users/runner/work/AppStore/AppStore/apps/Harbor/Sources/Harbor/Widgets/BookmarksWidget.swift:81:16: note: static property declared here
    static let dogearBundleID = "com.inertiaprojects.dogear"
               ^
/Users/runner/work/AppStore/AppStore/apps/Harbor/Sources/Harbor/Widgets/BookmarksWidget.swift:124:78: warning: main actor-isolated static property 'dogearBundleID' can not be referenced from a nonisolated context; this is an error in the Swift 6 language mode
        if let custom = CFPreferencesCopyAppValue("sync.folder" as CFString, dogearBundleID as CFString) as? String, !custom.isEmpty {
                                                                             ^
/Users/runner/work/AppStore/AppStore/apps/Harbor/Sources/Harbor/Widgets/BookmarksWidget.swift:81:16: note: static property declared here
    static let dogearBundleID = "com.inertiaprojects.dogear"
               ^

95%: Link Harbor (x86_64)
98%: Create universal binary Harbor
98%: Generate Harbor.dSYM for Harbor
99%: Register execution policy exception for Harbor
100%: Build succeeded
Build complete!
/Users/runner/work/AppStore/AppStore/dist/Harbor.app: replacing existing signature
/Users/runner/work/AppStore/AppStore/dist/Harbor.app: valid on disk
/Users/runner/work/AppStore/AppStore/dist/Harbor.app: satisfies its Designated Requirement
Bundled /Users/runner/work/AppStore/AppStore/dist/Harbor.app
