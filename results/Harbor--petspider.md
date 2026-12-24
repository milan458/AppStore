# Harbor--petspider: FAILED
branch: app/Harbor--petspider
commit: f3084f45d6f10cbb3f3a3d7a590fc9c34ca47048
date: 2026-12-24T20:12:04Z
xcode: Xcode 26.6

## Errors and warnings
/Users/runner/work/AppStore/AppStore/apps/Harbor/Sources/Harbor/Agents/AgentViews.swift:385:28: error: cannot find 'WorkingRing' in scope
not stripping binary because it is signed: /Users/runner/work/AppStore/AppStore/apps/Harbor/.build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework/Versions/B/Autoupdatewarning: not stripping binary because it is signed: /Users/runner/work/AppStore/AppStore/apps/Harbor/.build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework/Versions/B/Updater.app/Contents/MacOS/Updaterwarning: not stripping binary because it is signed: /Users/runner/work/AppStore/AppStore/apps/Harbor/.build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework/Versions/B/XPCServices/Downloader.xpc/Contents/MacOS/Downloaderwarning: not stripping binary because it is signed: /Users/runner/work/AppStore/AppStore/apps/Harbor/.build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework/Versions/B/XPCServices/Installer.xpc/Contents/MacOS/Installerwarning: not stripping binary because it is signed: /Users/runner/work/AppStore/AppStore/apps/Harbor/.build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework/Versions/B/Sparkle

## Log tail
Fetching https://github.com/sparkle-project/Sparkle
[1/45302] Fetching sparkle
Fetched https://github.com/sparkle-project/Sparkle from cache (4.40s)
Computing version for https://github.com/sparkle-project/Sparkle
Computed https://github.com/sparkle-project/Sparkle at 2.11.1 (12.63s)
Creating working copy for https://github.com/sparkle-project/Sparkle
Working copy of https://github.com/sparkle-project/Sparkle resolved at 2.11.1
Downloading binary artifact https://github.com/sparkle-project/Sparkle/releases/download/2.11.1/Sparkle-for-Swift-Package-Manager.zip
[32750/10225915] Downloading https://github.com/sparkle-project/Sparkle/releases/download/2.11.1/Sparkle-for-Swift-Package-Manager.zip
Downloaded https://github.com/sparkle-project/Sparkle/releases/download/2.11.1/Sparkle-for-Swift-Package-Manager.zip (1.41s)
0%: Compute target dependency graph
Building targets in dependency order
Target dependency graph (3 targets)
0%: Gather provisioning inputs
0%: Create build description
Build description signature: 4d653885b9793217d900531b04bfca47

Build description path: /Users/runner/work/AppStore/AppStore/apps/Harbor/.build/apple/Intermediates.noindex/XCBuildData/4d653885b9793217d900531b04bfca47.xcbuilddata

0%: Create build directory $(OBJROOT)
0%: Create build directory $(TARGET_BUILD_DIR)
0%: Build stat cache for /Applications/Xcode_26.6.0.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX26.5.sdk
0%: Create build directory $(TARGET_BUILD_DIR)/Release
0%: Create build directory $(OBJROOT)/SwiftExplicitPrecompiledModules
0%: Create build directory $(OBJROOT)/ExplicitPrecompiledModules
0%: Create build directory $(TARGET_BUILD_DIR)/Release/PackageFrameworks
0%: Create build directory $(OBJROOT)/EagerLinkingTBDs/Release
0%: Process Sparkle.xcframework (macOS)
23%: Write LagoonDock.SwiftFileList (x86_64)
23%: Write LagoonDock_const_extract_protocols.json (x86_64)
23%: Write LagoonDock.LinkFileList (x86_64)
23%: Write LagoonDock-OutputFileMap.json (x86_64)
23%: Write LagoonDock_const_extract_protocols.json (arm64)
23%: Write LagoonDock.SwiftFileList (arm64)
23%: Write LagoonDock.LinkFileList (arm64)
23%: Write LagoonDock-OutputFileMap.json (arm64)
23%: Write LagoonDock.DependencyStaticMetadataFileList
23%: Write LagoonDock.DependencyMetadataFileList
not stripping binary because it is signed: /Users/runner/work/AppStore/AppStore/apps/Harbor/.build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework/Versions/B/Autoupdatewarning: not stripping binary because it is signed: /Users/runner/work/AppStore/AppStore/apps/Harbor/.build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework/Versions/B/Updater.app/Contents/MacOS/Updaterwarning: not stripping binary because it is signed: /Users/runner/work/AppStore/AppStore/apps/Harbor/.build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework/Versions/B/XPCServices/Downloader.xpc/Contents/MacOS/Downloaderwarning: not stripping binary because it is signed: /Users/runner/work/AppStore/AppStore/apps/Harbor/.build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework/Versions/B/XPCServices/Installer.xpc/Contents/MacOS/Installerwarning: not stripping binary because it is signed: /Users/runner/work/AppStore/AppStore/apps/Harbor/.build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework/Versions/B/Sparkle
54%: Planning Swift module Harbor (arm64)
54%: Planning Swift module Harbor (x86_64)
cannot find 'WorkingRing' in scope
/Users/runner/work/AppStore/AppStore/apps/Harbor/Sources/Harbor/Agents/AgentViews.swift:385:28: error: cannot find 'WorkingRing' in scope
            case .working: WorkingRing(tint: HarborTheme.accentWater, track: Color.primary.opacity(0.12), width: 2)
                           ^~~~~~~~~~~

Failed frontend command:
/Applications/Xcode_26.6.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift-frontend -frontend -c -filelist /Users/runner/work/AppStore/AppStore/apps/Harbor/.build/apple/Intermediates.noindex/Harbor.build/Release/LagoonDock.build/Objects-normal/arm64/sources-2 -supplementary-output-file-map /Users/runner/work/AppStore/AppStore/apps/Harbor/.build/apple/Intermediates.noindex/Harbor.build/Release/LagoonDock.build/Objects-normal/arm64/supplementaryOutputs-2 -emit-localized-strings -emit-localized-strings-path /Users/runner/work/AppStore/AppStore/apps/Harbor/.build/apple/Intermediates.noindex/Harbor.build/Release/LagoonDock.build/Objects-normal/arm64 -target arm64-apple-macos14.0 -load-resolved-plugin /Applications/Xcode_26.6.0.app/Contents/Developer/Platforms/MacOSX.platform/Developer/usr/lib/swift/host/plugins/libFoundationMacros.dylib\#/Applications/Xcode_26.6.0.app/Contents/Developer/Platforms/MacOSX.platform/Developer/usr/bin/swift-plugin-server\#FoundationMacros -load-resolved-plugin /Applications/Xcode_26.6.0.app/Contents/Developer/Platforms/MacOSX.platform/Developer/usr/lib/swift/host/plugins/libObservationMacros.dylib\#/Applications/Xcode_26.6.0.app/Contents/Developer/Platforms/MacOSX.platform/Developer/usr/bin/swift-plugin-server\#ObservationMacros -load-resolved-plugin /Applications/Xcode_26.6.0.app/Contents/Developer/Platforms/MacOSX.platform/Developer/usr/lib/swift/host/plugins/libPreviewsMacros.dylib\#/Applications/Xcode_26.6.0.app/Contents/Developer/Platforms/MacOSX.platform/Developer/usr/bin/swift-plugin-server\#PreviewsMacros -load-resolved-plugin /Applications/Xcode_26.6.0.app/Contents/Developer/Platforms/MacOSX.platform/Developer/usr/lib/swift/host/plugins/libSwiftMacros.dylib\#/Applications/Xcode_26.6.0.app/Contents/Developer/Platforms/MacOSX.platform/Developer/usr/bin/swift-plugin-server\#SwiftMacros -load-resolved-plugin /Applications/Xcode_26.6.0.app/Contents/Developer/Platforms/MacOSX.platform/Developer/usr/lib/swift/host/plugins/libSwiftUIMacros.dylib\#/Applications/Xcode_26.6.0.app/Contents/Developer/Platforms/MacOSX.platform/Developer/usr/bin/swift-plugin-server\#SwiftUIMacros -disable-implicit-swift-modules -Xcc -fno-implicit-modules -Xcc -fno-implicit-module-maps -explicit-swift-module-map-file /Users/runner/work/AppStore/AppStore/apps/Harbor/.build/apple/Intermediates.noindex/Harbor.build/Release/LagoonDock.build/Objects-normal/arm64/Harbor-dependencies-2.json -debug-module-path /Users/runner/work/AppStore/AppStore/apps/Harbor/.build/apple/Intermediates.noindex/Harbor.build/Release/LagoonDock.build/Objects-normal/arm64/Harbor.swiftmodule -Xllvm -aarch64-use-tbi -enable-objc-interop -stack-check -sdk /Applications/Xcode_26.6.0.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX26.5.sdk -I /Applications/Xcode_26.6.app/Contents/Developer/Platforms/MacOSX.platform/Developer/usr/lib -I /Users/runner/work/AppStore/AppStore/apps/Harbor/.build/apple/Products/Release -Isystem /Applications/Xcode_26.6.0.app/Contents/Developer/Platforms/MacOSX.platform/Developer/usr/lib -F /Applications/Xcode_26.6.app/Contents/Developer/Platforms/MacOSX.platform/Developer/Library/Frameworks -F /Users/runner/work/AppStore/AppStore/apps/Harbor/.build/apple/Products/Release -F /Applications/Xcode_26.6.0.app/Contents/Developer/Platforms/MacOSX.platform/Developer/Library/Frameworks -no-color-diagnostics -Xcc -fno-color-diagnostics -g -debug-info-format\=dwarf -dwarf-version\=4 -module-cache-path /Users/runner/work/AppStore/AppStore/apps/Harbor/.build/apple/Intermediates.noindex/SwiftExplicitPrecompiledModules -swift-version 5 -O -D SWIFT_PACKAGE -D SWIFT_MODULE_RESOURCE_BUNDLE_UNAVAILABLE -serialize-debugging-options -const-gather-protocols-file /Users/runner/work/AppStore/AppStore/apps/Harbor/.build/apple/Intermediates.noindex/Harbor.build/Release/LagoonDock.build/Objects-normal/arm64/LagoonDock_const_extract_protocols.json -enable-experimental-feature DebugDescriptionMacro -enable-bare-slash-regex -empty-abi-descriptor -validate-clang-modules-once -clang-build-session-file /Users/runner/work/AppStore/AppStore/apps/Harbor/.build/apple/ModuleCache.noindex/Session.modulevalidation -Xcc -working-directory -Xcc /Users/runner/work/AppStore/AppStore/apps/Harbor -file-compilation-dir /Users/runner/work/AppStore/AppStore/apps/Harbor -Xcc -ivfsstatcache -Xcc /Users/runner/work/AppStore/AppStore/apps/Harbor/.build/apple/SDKStatCaches.noindex/macosx26.5-25F70-064493fdc528fbc3d846e59048c2de49.sdkstatcache -Xcc -I/Users/runner/work/AppStore/AppStore/apps/Harbor/.build/apple/Products/Release/include -Xcc -I/Users/runner/work/AppStore/AppStore/apps/Harbor/.build/apple/Intermediates.noindex/Harbor.build/Release/LagoonDock.build/DerivedSources-normal/arm64 -Xcc -I/Users/runner/work/AppStore/AppStore/apps/Harbor/.build/apple/Intermediates.noindex/Harbor.build/Release/LagoonDock.build/DerivedSources/arm64 -Xcc -I/Users/runner/work/AppStore/AppStore/apps/Harbor/.build/apple/Intermediates.noindex/Harbor.build/Release/LagoonDock.build/DerivedSources -Xcc -DSWIFT_PACKAGE -no-auto-bridging-header-chaining -module-name Harbor -package-name harbor -frontend-parseable-output -disable-clang-spi -clang-target arm64-apple-macos26.5 -target-sdk-version 26.5 -target-sdk-name macosx26.5 -in-process-plugin-server-path /Applications/Xcode_26.6.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/lib/swift/host/libSwiftInProcPluginServer.dylib -enable-default-cmo -num-threads 3 -output-filelist /Users/runner/work/AppStore/AppStore/apps/Harbor/.build/apple/Intermediates.noindex/Harbor.build/Release/LagoonDock.build/Objects-normal/arm64/outputs-2 -index-unit-output-path-filelist /Users/runner/work/AppStore/AppStore/apps/Harbor/.build/apple/Intermediates.noindex/Harbor.build/Release/LagoonDock.build/Objects-normal/arm64/index-unit-outputs-2

Build failed
