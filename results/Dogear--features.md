# Dogear--features: FAILED
branch: app/Dogear--features
commit: 8b1918091ec75d9c2f25c7062023f51be2ddbeda
date: 2026-12-25T07:33:51Z
xcode: Xcode 26.6

## Errors and warnings
/Users/runner/work/AppStore/AppStore/apps/Dogear/Sources/Dogear/Services/PageArchive.swift:241:99: warning: main actor-isolated static property 'maxPDFSize' cannot be accessed from outside of the actor; this is an error in the Swift 6 language mode
/Users/runner/work/AppStore/AppStore/apps/Dogear/Sources/Dogear/Services/PageArchive.swift:368:40: warning: main actor-isolated property 'isForMainFrame' can not be referenced from a nonisolated context
/Users/runner/work/AppStore/AppStore/apps/Dogear/Sources/Dogear/Services/PageArchive.swift:368:77: warning: main actor-isolated property 'response' can not be referenced from a nonisolated autoclosure

## Log tail
0%: Compute target dependency graph
Building targets in dependency order
Target dependency graph (2 targets)
0%: Gather provisioning inputs
0%: Create build description
Build description signature: aa580144d9f1bf19f2f0dbe320863db5

Build description path: /Users/runner/work/AppStore/AppStore/apps/Dogear/.build/apple/Intermediates.noindex/XCBuildData/aa580144d9f1bf19f2f0dbe320863db5.xcbuilddata

0%: Create build directory $(TARGET_BUILD_DIR)
0%: Create build directory $(OBJROOT)
0%: Build stat cache for /Applications/Xcode_26.6.0.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX26.5.sdk
0%: Create build directory $(TARGET_BUILD_DIR)/Release
0%: Create build directory $(OBJROOT)/SwiftExplicitPrecompiledModules
0%: Create build directory $(OBJROOT)/ExplicitPrecompiledModules
0%: Create build directory $(TARGET_BUILD_DIR)/Release/PackageFrameworks
0%: Create build directory $(OBJROOT)/EagerLinkingTBDs/Release
0%: Write Dogear.SwiftFileList (x86_64)
0%: Write Dogear_const_extract_protocols.json (x86_64)
0%: Write Dogear.LinkFileList (x86_64)
0%: Write Dogear-OutputFileMap.json (x86_64)
0%: Write Dogear_const_extract_protocols.json (arm64)
0%: Write Dogear.SwiftFileList (arm64)
0%: Write Dogear.LinkFileList (arm64)
0%: Write Dogear-OutputFileMap.json (arm64)
0%: Write Dogear.DependencyStaticMetadataFileList
0%: Write Dogear.DependencyMetadataFileList
51%: Planning Swift module Dogear (arm64)
51%: Planning Swift module Dogear (x86_64)
main actor-isolated static property 'maxPDFSize' cannot be accessed from outside of the actor; this is an error in the Swift 6 language mode
main actor-isolated property 'isForMainFrame' can not be referenced from a nonisolated context
main actor-isolated property 'response' can not be referenced from a nonisolated autoclosure
/Users/runner/work/AppStore/AppStore/apps/Dogear/Sources/Dogear/Services/PageArchive.swift:241:99: warning: main actor-isolated static property 'maxPDFSize' cannot be accessed from outside of the actor; this is an error in the Swift 6 language mode
        guard let size = (try? fm.attributesOfItem(atPath: source.path))?[.size] as? Int, size <= maxPDFSize else { return .failed }
                                                                                          ~~~~~~~~^~~~~~~~~~
                                                                                          await 
/Users/runner/work/AppStore/AppStore/apps/Dogear/Sources/Dogear/Services/PageArchive.swift:368:40: warning: main actor-isolated property 'isForMainFrame' can not be referenced from a nonisolated context
        let isPDF = navigationResponse.isForMainFrame && navigationResponse.response.mimeType?.lowercased() == "application/pdf"
                                       ^
/Applications/Xcode_26.6.0.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX26.5.sdk/System/Library/Frameworks/WebKit.framework/Headers/WKNavigationResponse.h:42:61: note: property declared here
@property (nonatomic, readonly, getter=isForMainFrame) BOOL forMainFrame;
                                                            ^
/Users/runner/work/AppStore/AppStore/apps/Dogear/Sources/Dogear/Services/PageArchive.swift:368:77: warning: main actor-isolated property 'response' can not be referenced from a nonisolated autoclosure
        let isPDF = navigationResponse.isForMainFrame && navigationResponse.response.mimeType?.lowercased() == "application/pdf"
                                                                            ^
/Applications/Xcode_26.6.0.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX26.5.sdk/System/Library/Frameworks/WebKit.framework/Headers/WKNavigationResponse.h:46:54: note: property declared here
@property (nonatomic, readonly, copy) NSURLResponse *response;
                                                     ^

92%: Link Dogear (x86_64)
main actor-isolated static property 'maxPDFSize' cannot be accessed from outside of the actor; this is an error in the Swift 6 language mode
main actor-isolated property 'isForMainFrame' can not be referenced from a nonisolated context
main actor-isolated property 'response' can not be referenced from a nonisolated autoclosure
/Users/runner/work/AppStore/AppStore/apps/Dogear/Sources/Dogear/Services/PageArchive.swift:241:99: warning: main actor-isolated static property 'maxPDFSize' cannot be accessed from outside of the actor; this is an error in the Swift 6 language mode
        guard let size = (try? fm.attributesOfItem(atPath: source.path))?[.size] as? Int, size <= maxPDFSize else { return .failed }
                                                                                          ~~~~~~~~^~~~~~~~~~
                                                                                          await 
/Users/runner/work/AppStore/AppStore/apps/Dogear/Sources/Dogear/Services/PageArchive.swift:368:40: warning: main actor-isolated property 'isForMainFrame' can not be referenced from a nonisolated context
        let isPDF = navigationResponse.isForMainFrame && navigationResponse.response.mimeType?.lowercased() == "application/pdf"
                                       ^
/Applications/Xcode_26.6.0.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX26.5.sdk/System/Library/Frameworks/WebKit.framework/Headers/WKNavigationResponse.h:42:61: note: property declared here
@property (nonatomic, readonly, getter=isForMainFrame) BOOL forMainFrame;
                                                            ^
/Users/runner/work/AppStore/AppStore/apps/Dogear/Sources/Dogear/Services/PageArchive.swift:368:77: warning: main actor-isolated property 'response' can not be referenced from a nonisolated autoclosure
        let isPDF = navigationResponse.isForMainFrame && navigationResponse.response.mimeType?.lowercased() == "application/pdf"
                                                                            ^
/Applications/Xcode_26.6.0.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX26.5.sdk/System/Library/Frameworks/WebKit.framework/Headers/WKNavigationResponse.h:46:54: note: property declared here
@property (nonatomic, readonly, copy) NSURLResponse *response;
                                                     ^

95%: Link Dogear (arm64)
98%: Create universal binary Dogear
98%: Generate Dogear.dSYM for Dogear
99%: Register execution policy exception for Dogear
100%: Build succeeded
Build complete!
