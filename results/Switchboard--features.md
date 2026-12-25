# Switchboard--features: PASSED
branch: app/Switchboard--features
commit: 4ad08effdc050e2a259149e98d52178ffdd67aa1
date: 2026-12-25T07:37:03Z
xcode: Xcode 26.6

## Errors and warnings

## Log tail
0%: Compute target dependency graph
Building targets in dependency order
Target dependency graph (2 targets)
0%: Gather provisioning inputs
0%: Create build description
Build description signature: bd0c09450d88a2dc9be7d4f24c84d4e5

Build description path: /Users/runner/work/AppStore/AppStore/apps/Switchboard/.build/apple/Intermediates.noindex/XCBuildData/bd0c09450d88a2dc9be7d4f24c84d4e5.xcbuilddata

0%: Create build directory $(TARGET_BUILD_DIR)
0%: Create build directory $(OBJROOT)
0%: Build stat cache for /Applications/Xcode_26.6.0.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX26.5.sdk
0%: Create build directory $(OBJROOT)/SwiftExplicitPrecompiledModules
0%: Create build directory $(TARGET_BUILD_DIR)/Release
0%: Create build directory $(OBJROOT)/ExplicitPrecompiledModules
0%: Create build directory $(OBJROOT)/EagerLinkingTBDs/Release
0%: Create build directory $(TARGET_BUILD_DIR)/Release/PackageFrameworks
0%: Write Switchboard.DependencyStaticMetadataFileList
0%: Write Switchboard.DependencyMetadataFileList
0%: Write Switchboard_const_extract_protocols.json (x86_64)
0%: Write Switchboard.SwiftFileList (x86_64)
0%: Write Switchboard.LinkFileList (x86_64)
0%: Write Switchboard-OutputFileMap.json (x86_64)
0%: Write Switchboard_const_extract_protocols.json (arm64)
0%: Write Switchboard.SwiftFileList (arm64)
0%: Write Switchboard.LinkFileList (arm64)
0%: Write Switchboard-OutputFileMap.json (arm64)
51%: Planning Swift module Switchboard (arm64)
51%: Planning Swift module Switchboard (x86_64)
91%: Link Switchboard (arm64)
95%: Link Switchboard (x86_64)
98%: Create universal binary Switchboard
98%: Generate Switchboard.dSYM for Switchboard
99%: Register execution policy exception for Switchboard
100%: Build succeeded
Build complete!
/Users/runner/work/AppStore/AppStore/dist/Switchboard.app: replacing existing signature
/Users/runner/work/AppStore/AppStore/dist/Switchboard.app: valid on disk
/Users/runner/work/AppStore/AppStore/dist/Switchboard.app: satisfies its Designated Requirement
Bundled /Users/runner/work/AppStore/AppStore/dist/Switchboard.app
Building for debugging...
Build complete! (74.28s)
	 Executed 2 tests, with 0 failures (0 unexpected) in 0.007 (0.008) seconds
	 Executed 9 tests, with 0 failures (0 unexpected) in 0.385 (0.387) seconds
	 Executed 4 tests, with 0 failures (0 unexpected) in 0.004 (0.004) seconds
	 Executed 2 tests, with 0 failures (0 unexpected) in 0.003 (0.004) seconds
	 Executed 6 tests, with 0 failures (0 unexpected) in 0.004 (0.006) seconds
	 Executed 4 tests, with 0 failures (0 unexpected) in 0.007 (0.008) seconds
	 Executed 6 tests, with 0 failures (0 unexpected) in 0.008 (0.010) seconds
	 Executed 9 tests, with 0 failures (0 unexpected) in 0.008 (0.009) seconds
	 Executed 3 tests, with 0 failures (0 unexpected) in 0.001 (0.001) seconds
	 Executed 45 tests, with 0 failures (0 unexpected) in 0.427 (0.437) seconds
	 Executed 45 tests, with 0 failures (0 unexpected) in 0.427 (0.445) seconds
◇ Test run started.
↳ Testing Library Version: 1902
↳ Target Platform: arm64e-apple-macos14.0
✔ Test run with 0 tests in 0 suites passed after 0.001 seconds.
--- smoke test
ok  : app starts
ok  : configuration upgraded
ok  : v1.1 backup kept
ok  : menus kept
ok  : access key is private
ok  : server answers
ok  : no key: refused
ok  : web page: refused
ok  : listens on this Mac only

[notice] A new release of pip is available: 26.3 -> 26.3.1
[notice] To update, run: /Users/runner/work/_temp/switchboard-smoke/venv/bin/python3.15 -m pip install --upgrade pip
ok  : official MCP client, current protocol
ok  : official MCP client, older protocol
ok  : file trigger runs with the path
ok  : clipboard history remembers text
ok  : concealed copies are skipped
ok  : history file is private
ok  : menu from the other Mac arrives
ok  : this Mac wrote its own file
ok  : synced file holds the menus, no clipboard and no key
ok  : its live script did not run by itself
ok  : app still running
0 failed
