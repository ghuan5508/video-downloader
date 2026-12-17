# Build Status
- Result: failure
- Run: 6
- Time: 2026-12-17 07:22:49 UTC
```
                                 Dload  Upload   Total   Spent    Left  Speed
  0     0    0     0    0     0      0      0 --:--:-- --:--:-- --:--:--     0100 70651    0 70651    0     0   124k      0 --:--:-- --:--:-- --:--:--  124k
-rw-r--r--  1 runner  staff    69K Dec 17 07:22 source.zip
source.zip: Zip archive data, at least v1.0 to extract, compression method=store
Archive:  source.zip
  inflating: scripts/make_icon.swift  
  inflating: VideoDownloader/Assets.xcassets/AppIcon.appiconset/Contents.json  
  inflating: VideoDownloader/Assets.xcassets/AccentColor.colorset/Contents.json  
 extracting: VideoDownloader/Assets.xcassets/Contents.json  
  inflating: VideoDownloader/Models/MediaModels.swift  
  inflating: VideoDownloader/Utils/Helpers.swift  
  inflating: VideoDownloader/Services/LinkParser.swift  
  inflating: VideoDownloader/Services/Extractors.swift  
  inflating: VideoDownloader/Services/DownloadManager.swift  
  inflating: VideoDownloader/Services/WebSniffer.swift  
  inflating: VideoDownloader/Services/MoreExtractors.swift  
  inflating: VideoDownloader/Services/PanExtractors.swift  
  inflating: VideoDownloader/VideoDownloaderApp.swift  
  inflating: VideoDownloader/Views/HomeView.swift  
  inflating: VideoDownloader/Views/DownloadsView.swift  
  inflating: VideoDownloader/Views/SettingsView.swift  
  inflating: VideoDownloader/Views/HistoryView.swift  
  inflating: VideoDownloader/Views/PanView.swift  
  inflating: VideoDownloader/Views/ParseResultView.swift  
  inflating: VideoDownloader/Views/SnifferView.swift  
  inflating: VideoDownloader/ContentView.swift  
  inflating: README.md               
  inflating: project.yml             
  inflating: SafariExtension/Resources/background.js  
  inflating: SafariExtension/Resources/popup.html  
  inflating: SafariExtension/Resources/popup.js  
  inflating: SafariExtension/Resources/icon-128.png  
  inflating: SafariExtension/Resources/icon-256.png  
 extracting: SafariExtension/Resources/icon-48.png  
  inflating: SafariExtension/Resources/icon-512.png  
  inflating: SafariExtension/Resources/icon-96.png  
  inflating: SafariExtension/Resources/manifest.json  
  inflating: SafariExtension/SafariWebExtensionHandler.swift  
To https://github.com/ghuan5508/video-downloader
   208ada6..f945c0f  main -> main
```
```
error: Multiple commands produce '/Users/runner/work/video-downloader/video-downloader/build/Build/Products/Release-iphoneos/SafariExtension.appex/icon-128.png'
error: Multiple commands produce '/Users/runner/work/video-downloader/video-downloader/build/Build/Products/Release-iphoneos/SafariExtension.appex/icon-256.png'
error: Multiple commands produce '/Users/runner/work/video-downloader/video-downloader/build/Build/Products/Release-iphoneos/SafariExtension.appex/icon-48.png'
error: Multiple commands produce '/Users/runner/work/video-downloader/video-downloader/build/Build/Products/Release-iphoneos/SafariExtension.appex/icon-512.png'
error: Multiple commands produce '/Users/runner/work/video-downloader/video-downloader/build/Build/Products/Release-iphoneos/SafariExtension.appex/icon-96.png'
Command line invocation:
    /Applications/Xcode_26.6.app/Contents/Developer/usr/bin/xcodebuild -project VideoDownloader.xcodeproj -scheme VideoDownloader -configuration Release -sdk iphoneos -derivedDataPath build CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=

Build settings from command line:
    CODE_SIGN_IDENTITY = 
    CODE_SIGNING_ALLOWED = NO
    CODE_SIGNING_REQUIRED = NO
    SDKROOT = iphoneos26.5

2026-12-17 07:22:41.012 xcodebuild[1431:7501] [MT] IDERunDestination: Supported platforms for the buildables in the current scheme is empty.
--- xcodebuild: WARNING: Using the first of multiple matching destinations:
{ platform:iOS, id:dvtdevice-DVTiPhonePlaceholder-iphoneos:placeholder, name:Any iOS Device }
{ platform:macOS, arch:arm64, variant:Designed for [iPad,iPhone], id:90c4be8003f9db29feee804aba2fb2eae98f8081, name:My Mac }
{ platform:iOS Simulator, id:dvtdevice-DVTiOSDeviceSimulatorPlaceholder-iphonesimulator:placeholder, name:Any iOS Simulator Device }
note: Using codesigning identity override: 
ComputePackagePrebuildTargetDependencyGraph

Prepare packages

CreateBuildRequest

SendProjectDescription

CreateBuildOperation

ComputeTargetDependencyGraph
note: Building targets in dependency order
note: Target dependency graph (2 targets)
    Target 'VideoDownloader' in project 'VideoDownloader'
        ➜ Explicit dependency on target 'SafariExtension' in project 'VideoDownloader'
    Target 'SafariExtension' in project 'VideoDownloader' (no dependencies)

GatherProvisioningInputs

CreateBuildDescription

ExecuteExternalTool /Applications/Xcode_26.6.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swiftc --version

ExecuteExternalTool /Applications/Xcode_26.6.app/Contents/Developer/usr/bin/actool --print-asset-tag-combinations --output-format xml1 /Users/runner/work/video-downloader/video-downloader/VideoDownloader/Assets.xcassets

ExecuteExternalTool /Applications/Xcode_26.6.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/clang -v -E -dM -isysroot /Applications/Xcode_26.6.app/Contents/Developer/Platforms/iPhoneOS.platform/Developer/SDKs/iPhoneOS26.5.sdk -x c -c /dev/null

ExecuteExternalTool /Applications/Xcode_26.6.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/ld -version_details

ExecuteExternalTool /Applications/Xcode_26.6.app/Contents/Developer/usr/bin/actool --version --output-format xml1

Build description signature: eada73ab022637c1a90f1767a5c29ca0
Build description path: /Users/runner/work/video-downloader/video-downloader/build/Build/Intermediates.noindex/XCBuildData/eada73ab022637c1a90f1767a5c29ca0.xcbuilddata
error: Multiple commands produce '/Users/runner/work/video-downloader/video-downloader/build/Build/Products/Release-iphoneos/SafariExtension.appex/icon-128.png'
    note: Target 'SafariExtension' (project 'VideoDownloader') has copy command from '/Users/runner/work/video-downloader/video-downloader/SafariExtension/Resources/icon-128.png' to '/Users/runner/work/video-downloader/video-downloader/build/Build/Products/Release-iphoneos/SafariExtension.appex/icon-128.png'
    note: Target 'SafariExtension' (project 'VideoDownloader') has copy command from '/Users/runner/work/video-downloader/video-downloader/SafariExtension/Resources/images/icon-128.png' to '/Users/runner/work/video-downloader/video-downloader/build/Build/Products/Release-iphoneos/SafariExtension.appex/icon-128.png'
error: Multiple commands produce '/Users/runner/work/video-downloader/video-downloader/build/Build/Products/Release-iphoneos/SafariExtension.appex/icon-256.png'
    note: Target 'SafariExtension' (project 'VideoDownloader') has copy command from '/Users/runner/work/video-downloader/video-downloader/SafariExtension/Resources/icon-256.png' to '/Users/runner/work/video-downloader/video-downloader/build/Build/Products/Release-iphoneos/SafariExtension.appex/icon-256.png'
    note: Target 'SafariExtension' (project 'VideoDownloader') has copy command from '/Users/runner/work/video-downloader/video-downloader/SafariExtension/Resources/images/icon-256.png' to '/Users/runner/work/video-downloader/video-downloader/build/Build/Products/Release-iphoneos/SafariExtension.appex/icon-256.png'
error: Multiple commands produce '/Users/runner/work/video-downloader/video-downloader/build/Build/Products/Release-iphoneos/SafariExtension.appex/icon-48.png'
    note: Target 'SafariExtension' (project 'VideoDownloader') has copy command from '/Users/runner/work/video-downloader/video-downloader/SafariExtension/Resources/icon-48.png' to '/Users/runner/work/video-downloader/video-downloader/build/Build/Products/Release-iphoneos/SafariExtension.appex/icon-48.png'
    note: Target 'SafariExtension' (project 'VideoDownloader') has copy command from '/Users/runner/work/video-downloader/video-downloader/SafariExtension/Resources/images/icon-48.png' to '/Users/runner/work/video-downloader/video-downloader/build/Build/Products/Release-iphoneos/SafariExtension.appex/icon-48.png'
error: Multiple commands produce '/Users/runner/work/video-downloader/video-downloader/build/Build/Products/Release-iphoneos/SafariExtension.appex/icon-512.png'
    note: Target 'SafariExtension' (project 'VideoDownloader') has copy command from '/Users/runner/work/video-downloader/video-downloader/SafariExtension/Resources/icon-512.png' to '/Users/runner/work/video-downloader/video-downloader/build/Build/Products/Release-iphoneos/SafariExtension.appex/icon-512.png'
    note: Target 'SafariExtension' (project 'VideoDownloader') has copy command from '/Users/runner/work/video-downloader/video-downloader/SafariExtension/Resources/images/icon-512.png' to '/Users/runner/work/video-downloader/video-downloader/build/Build/Products/Release-iphoneos/SafariExtension.appex/icon-512.png'
error: Multiple commands produce '/Users/runner/work/video-downloader/video-downloader/build/Build/Products/Release-iphoneos/SafariExtension.appex/icon-96.png'
    note: Target 'SafariExtension' (project 'VideoDownloader') has copy command from '/Users/runner/work/video-downloader/video-downloader/SafariExtension/Resources/icon-96.png' to '/Users/runner/work/video-downloader/video-downloader/build/Build/Products/Release-iphoneos/SafariExtension.appex/icon-96.png'
    note: Target 'SafariExtension' (project 'VideoDownloader') has copy command from '/Users/runner/work/video-downloader/video-downloader/SafariExtension/Resources/images/icon-96.png' to '/Users/runner/work/video-downloader/video-downloader/build/Build/Products/Release-iphoneos/SafariExtension.appex/icon-96.png'
warning: duplicate output file '/Users/runner/work/video-downloader/video-downloader/build/Build/Products/Release-iphoneos/SafariExtension.appex/icon-128.png' on task: CopyPNGFile /Users/runner/work/video-downloader/video-downloader/build/Build/Products/Release-iphoneos/SafariExtension.appex/icon-128.png /Users/runner/work/video-downloader/video-downloader/SafariExtension/Resources/images/icon-128.png (in target 'SafariExtension' from project 'VideoDownloader')
warning: duplicate output file '/Users/runner/work/video-downloader/video-downloader/build/Build/Products/Release-iphoneos/SafariExtension.appex/icon-256.png' on task: CopyPNGFile /Users/runner/work/video-downloader/video-downloader/build/Build/Products/Release-iphoneos/SafariExtension.appex/icon-256.png /Users/runner/work/video-downloader/video-downloader/SafariExtension/Resources/images/icon-256.png (in target 'SafariExtension' from project 'VideoDownloader')
warning: duplicate output file '/Users/runner/work/video-downloader/video-downloader/build/Build/Products/Release-iphoneos/SafariExtension.appex/icon-48.png' on task: CopyPNGFile /Users/runner/work/video-downloader/video-downloader/build/Build/Products/Release-iphoneos/SafariExtension.appex/icon-48.png /Users/runner/work/video-downloader/video-downloader/SafariExtension/Resources/images/icon-48.png (in target 'SafariExtension' from project 'VideoDownloader')
warning: duplicate output file '/Users/runner/work/video-downloader/video-downloader/build/Build/Products/Release-iphoneos/SafariExtension.appex/icon-512.png' on task: CopyPNGFile /Users/runner/work/video-downloader/video-downloader/build/Build/Products/Release-iphoneos/SafariExtension.appex/icon-512.png /Users/runner/work/video-downloader/video-downloader/SafariExtension/Resources/images/icon-512.png (in target 'SafariExtension' from project 'VideoDownloader')
warning: duplicate output file '/Users/runner/work/video-downloader/video-downloader/build/Build/Products/Release-iphoneos/SafariExtension.appex/icon-96.png' on task: CopyPNGFile /Users/runner/work/video-downloader/video-downloader/build/Build/Products/Release-iphoneos/SafariExtension.appex/icon-96.png /Users/runner/work/video-downloader/video-downloader/SafariExtension/Resources/images/icon-96.png (in target 'SafariExtension' from project 'VideoDownloader')
** BUILD FAILED **


The following build commands failed:
	Building project VideoDownloader with scheme VideoDownloader and configuration Release
(1 failure)
```
