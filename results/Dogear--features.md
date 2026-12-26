# Dogear--features: FAILED
branch: app/Dogear--features
commit: 7d2f6c1600399984458e3b80e625a2e6cba91bb8
date: 2026-12-26T07:25:50Z
xcode: Xcode 26.6

## Errors and warnings
/Users/runner/work/AppStore/AppStore/apps/Dogear/Tests/DogearTests/MacStoreTests.swift:31: error: -[DogearTests.MacStoreTests testDataFolderIsTheTemporaryOne] : XCTAssertEqual failed: ("/Users/runner/Library/Application Support/com.inertiaprojects.dogear") is not equal to ("/var/folders/td/609dj45d7gl546wl1mn7dsbh0000gn/T/dogear-tests-7EA6CD73-899B-4987-B43E-098750A08933")
not stripping binary because it is signed: /Users/runner/work/AppStore/AppStore/apps/Dogear/.build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework/Versions/B/Autoupdatewarning: not stripping binary because it is signed: /Users/runner/work/AppStore/AppStore/apps/Dogear/.build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework/Versions/B/Updater.app/Contents/MacOS/Updaterwarning: not stripping binary because it is signed: /Users/runner/work/AppStore/AppStore/apps/Dogear/.build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework/Versions/B/XPCServices/Downloader.xpc/Contents/MacOS/Downloaderwarning: not stripping binary because it is signed: /Users/runner/work/AppStore/AppStore/apps/Dogear/.build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework/Versions/B/XPCServices/Installer.xpc/Contents/MacOS/Installerwarning: not stripping binary because it is signed: /Users/runner/work/AppStore/AppStore/apps/Dogear/.build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework/Versions/B/Sparkle

## Log tail
Test Suite 'PageChangeTests' passed at 2026-12-26 07:23:03.430.
	 Executed 7 tests, with 0 failures (0 unexpected) in 0.005 (0.006) seconds
Test Suite 'ResurfacingTests' started at 2026-12-26 07:23:03.430.
Test Case '-[DogearTests.ResurfacingTests testISOWeek]' started.
Test Case '-[DogearTests.ResurfacingTests testISOWeek]' passed (0.001 seconds).
Test Case '-[DogearTests.ResurfacingTests testOnlyOldUnopenedLiveLinks]' started.
Test Case '-[DogearTests.ResurfacingTests testOnlyOldUnopenedLiveLinks]' passed (0.001 seconds).
Test Case '-[DogearTests.ResurfacingTests testStableWithinTheWeekAndNewNextWeek]' started.
Test Case '-[DogearTests.ResurfacingTests testStableWithinTheWeekAndNewNextWeek]' passed (0.001 seconds).
Test Suite 'ResurfacingTests' passed at 2026-12-26 07:23:03.434.
	 Executed 3 tests, with 0 failures (0 unexpected) in 0.003 (0.003) seconds
Test Suite 'SpeechScriptTests' started at 2026-12-26 07:23:03.434.
Test Case '-[DogearTests.SpeechScriptTests testOneEndlessWordAndProgress]' started.
Test Case '-[DogearTests.SpeechScriptTests testOneEndlessWordAndProgress]' passed (0.010 seconds).
Test Case '-[DogearTests.SpeechScriptTests testSplitsKeepAllWords]' started.
Test Case '-[DogearTests.SpeechScriptTests testSplitsKeepAllWords]' passed (0.004 seconds).
Test Suite 'SpeechScriptTests' passed at 2026-12-26 07:23:03.448.
	 Executed 2 tests, with 0 failures (0 unexpected) in 0.014 (0.015) seconds
Test Suite 'TabSessionTests' started at 2026-12-26 07:23:03.448.
Test Case '-[DogearTests.TabSessionTests testAddressesCannotBreakOutOfTheScript]' started.
Test Case '-[DogearTests.TabSessionTests testAddressesCannotBreakOutOfTheScript]' passed (0.000 seconds).
Test Case '-[DogearTests.TabSessionTests testKeepsWebPagesOnly]' started.
Test Case '-[DogearTests.TabSessionTests testKeepsWebPagesOnly]' passed (0.000 seconds).
Test Case '-[DogearTests.TabSessionTests testRoundTrip]' started.
Test Case '-[DogearTests.TabSessionTests testRoundTrip]' passed (0.000 seconds).
Test Suite 'TabSessionTests' passed at 2026-12-26 07:23:03.450.
	 Executed 3 tests, with 0 failures (0 unexpected) in 0.001 (0.001) seconds
Test Suite 'TextAnchorTests' started at 2026-12-26 07:23:03.450.
Test Case '-[DogearTests.TextAnchorTests testContextDoesNotSplitEmoji]' started.
Test Case '-[DogearTests.TextAnchorTests testContextDoesNotSplitEmoji]' passed (0.002 seconds).
Test Case '-[DogearTests.TextAnchorTests testLineBreaksAndContextPickTheRightPlace]' started.
Test Case '-[DogearTests.TextAnchorTests testLineBreaksAndContextPickTheRightPlace]' passed (0.000 seconds).
Test Suite 'TextAnchorTests' passed at 2026-12-26 07:23:03.452.
	 Executed 2 tests, with 0 failures (0 unexpected) in 0.002 (0.002) seconds
Test Suite 'DogearPackageTests.xctest' failed at 2026-12-26 07:23:03.452.
	 Executed 69 tests, with 1 failure (0 unexpected) in 70.697 (70.716) seconds
Test Suite 'All tests' failed at 2026-12-26 07:23:03.452.
	 Executed 69 tests, with 1 failure (0 unexpected) in 70.697 (70.724) seconds
script ok: com.apple.Safari
script ok: com.apple.Safari
script ok: com.google.Chrome
script ok: com.google.Chrome
script ok: com.microsoft.edgemac
script ok: com.microsoft.edgemac
speech speeds: 0.75→0.83 1.0→1.00 1.25→1.24 1.5→1.43 1.75→1.71 2.0→2.11
◇ Test run started.
↳ Testing Library Version: 1902
↳ Target Platform: arm64e-apple-macos14.0
✔ Test run with 0 tests in 0 suites passed after 0.001 seconds.
/Users/runner/work/AppStore/AppStore/dist/Savelark.app/Contents/PlugIns/DogearShare.appex: replacing existing signature
/Users/runner/work/AppStore/AppStore/dist/Savelark.app/Contents/PlugIns/DogearSafari.appex: replacing existing signature
/Users/runner/work/AppStore/AppStore/dist/Savelark.app/Contents/Helpers/DogearBridge: replacing existing signature
total 23824
drwx------   12 runner  staff       384 Dec 26 07:25 .
drwx------@ 183 runner  staff      5856 Dec 26 07:24 ..
-rw-r--r--    1 runner  staff  10227872 Dec 26 07:25 Dogear.o
-rw-r--r--    1 runner  staff     90483 Dec 26 07:24 Dogear.swiftconstvalues
-rwxr-xr-x    1 runner  staff    176736 Dec 26 07:23 DogearBridge-arm64
-rwxr-xr-x    1 runner  staff    145656 Dec 26 07:23 DogearBridge-x86_64
-rwxr-xr-x    1 runner  staff    180768 Dec 26 07:23 DogearSafari-arm64
-rwxr-xr-x    1 runner  staff    145632 Dec 26 07:23 DogearSafari-x86_64
-rwxr-xr-x    1 runner  staff     92912 Dec 26 07:23 DogearShare-arm64
-rwxr-xr-x    1 runner  staff     60936 Dec 26 07:23 DogearShare-x86_64
-rw-r--r--    1 runner  staff       343 Dec 26 07:23 protocols.json
-rw-r--r--    1 runner  staff      5296 Dec 26 07:23 sources.txt
2026-12-26 07:25:14.362 appintentsmetadataprocessor[12612:37926] Starting appintentsmetadataprocessor export
2026-12-26 07:25:14.450 appintentsmetadataprocessor[12612:37926] Writing Metadata.appintents
2026-12-26 07:25:14.450 appintentsmetadataprocessor[12612:37926] Metadata root: /Users/runner/work/AppStore/AppStore/dist/Savelark.app/Contents/Resources/Metadata.appintents
/Users/runner/work/AppStore/AppStore/dist/Savelark.app/Contents/Frameworks/Sparkle.framework/Versions/B/XPCServices/Downloader.xpc: replacing existing signature
/Users/runner/work/AppStore/AppStore/dist/Savelark.app/Contents/Frameworks/Sparkle.framework/Versions/B/XPCServices/Installer.xpc: replacing existing signature
/Users/runner/work/AppStore/AppStore/dist/Savelark.app/Contents/Frameworks/Sparkle.framework/Versions/B/Autoupdate: replacing existing signature
/Users/runner/work/AppStore/AppStore/dist/Savelark.app/Contents/Frameworks/Sparkle.framework/Versions/B/Updater.app: replacing existing signature
/Users/runner/work/AppStore/AppStore/dist/Savelark.app/Contents/Frameworks/Sparkle.framework: replacing existing signature
/Users/runner/work/AppStore/AppStore/dist/Savelark.app: replacing existing signature
--prepared:/Users/runner/work/AppStore/AppStore/dist/Savelark.app/Contents/Frameworks/Sparkle.framework/Versions/Current/.
--prepared:/Users/runner/work/AppStore/AppStore/dist/Savelark.app/Contents/PlugIns/DogearShare.appex
--validated:/Users/runner/work/AppStore/AppStore/dist/Savelark.app/Contents/PlugIns/DogearShare.appex
--prepared:/Users/runner/work/AppStore/AppStore/dist/Savelark.app/Contents/PlugIns/DogearSafari.appex
--validated:/Users/runner/work/AppStore/AppStore/dist/Savelark.app/Contents/PlugIns/DogearSafari.appex
--prepared:/Users/runner/work/AppStore/AppStore/dist/Savelark.app/Contents/Frameworks/Sparkle.framework/Versions/Current/Autoupdate
--validated:/Users/runner/work/AppStore/AppStore/dist/Savelark.app/Contents/Frameworks/Sparkle.framework/Versions/Current/Autoupdate
--prepared:/Users/runner/work/AppStore/AppStore/dist/Savelark.app/Contents/Frameworks/Sparkle.framework/Versions/Current/Updater.app
--validated:/Users/runner/work/AppStore/AppStore/dist/Savelark.app/Contents/Frameworks/Sparkle.framework/Versions/Current/Updater.app
--prepared:/Users/runner/work/AppStore/AppStore/dist/Savelark.app/Contents/Frameworks/Sparkle.framework/Versions/Current/XPCServices/Downloader.xpc
--validated:/Users/runner/work/AppStore/AppStore/dist/Savelark.app/Contents/Frameworks/Sparkle.framework/Versions/Current/XPCServices/Downloader.xpc
--prepared:/Users/runner/work/AppStore/AppStore/dist/Savelark.app/Contents/Frameworks/Sparkle.framework/Versions/Current/XPCServices/Installer.xpc
--validated:/Users/runner/work/AppStore/AppStore/dist/Savelark.app/Contents/Frameworks/Sparkle.framework/Versions/Current/XPCServices/Installer.xpc
--validated:/Users/runner/work/AppStore/AppStore/dist/Savelark.app/Contents/Frameworks/Sparkle.framework/Versions/Current/.
--prepared:/Users/runner/work/AppStore/AppStore/dist/Savelark.app/Contents/Helpers/DogearBridge
--validated:/Users/runner/work/AppStore/AppStore/dist/Savelark.app/Contents/Helpers/DogearBridge
/Users/runner/work/AppStore/AppStore/dist/Savelark.app: valid on disk
/Users/runner/work/AppStore/AppStore/dist/Savelark.app: satisfies its Designated Requirement
/Users/runner/work/AppStore/AppStore/dist/Savelark.app/Contents/PlugIns/DogearShare.appex: valid on disk
/Users/runner/work/AppStore/AppStore/dist/Savelark.app/Contents/PlugIns/DogearShare.appex: satisfies its Designated Requirement
x86_64 arm64
Shortcuts actions in the bundle:
['FindBookmarksIntent', 'NextReadLaterIntent', 'SaveLinkIntent', 'ShowCollectionIntent']
entities ['BookmarkEntity', 'CollectionEntity']
Share extension as macOS sees it:
     com.inertiaprojects.dogear.share(1.4.0)	3282F2E1-9DD6-4881-8684-2787A4057544	2026-12-26 07:25:15 +0000	/Users/runner/Applications/Savelark.app/Contents/PlugIns/DogearShare.appex
 (1 plug-in)
Safari extension as macOS sees it:
     com.inertiaprojects.dogear.safari(1.4.0)	44142DDA-44C3-4476-A490-F57CB1C133A8	2026-12-26 07:25:18 +0000	/Users/runner/Applications/Savelark.app/Contents/PlugIns/DogearSafari.appex
 (1 plug-in)
Xcode Project Location: /var/folders/td/609dj45d7gl546wl1mn7dsbh0000gn/T/tmp.Mx4Xae1FuN
App Name: Check
App Bundle Identifier: com.inertiaprojects.check
Platform: macOS
Language: Swift
Warning: The following keys in your manifest.json are not supported by your current version of Safari. If these are critical to your extension, you should review your code to see if you need to make changes to support Safari:
	persistent
launch check ok
helper: saved through the running app in 1124 ms
helper: later answers in ms: [206, 46, 51, 46, 39]
helper: Savelark was closed; answer after 1.5 s: started it and saved
Traceback (most recent call last):
  File "/Users/runner/work/AppStore/AppStore/apps/Dogear/Support/verify-bridge.py", line 46, in <module>
    assert [h["text"] for h in lib["highlights"]] == ["some words"]
           ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
AssertionError
