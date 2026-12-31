#!/usr/bin/env python3
"""Dependency-free, deterministic Xcode project generation. Run from repository root."""
from pathlib import Path
import hashlib, json, plistlib, re
ROOT = Path(__file__).resolve().parents[1]
def uid(s): return hashlib.sha1(s.encode()).hexdigest()[:24].upper()
def q(s): return json.dumps(str(s))
objects = {}
def obj(key, value): objects[uid(key)] = value; return uid(key)
def arr(values): return '(' + ','.join(values) + ',)' if values else '()'
langs = ['en','es','fr','de','it','pt-BR','ru','uk','ar','he','hi','zh-Hans','zh-Hant','ja','ko','tr','id']
base = {'CFBundleDevelopmentRegion':'en','CFBundleExecutable':'$(EXECUTABLE_NAME)','CFBundleIdentifier':'$(PRODUCT_BUNDLE_IDENTIFIER)','CFBundleInfoDictionaryVersion':'6.0','CFBundleName':'$(PRODUCT_NAME)','CFBundleShortVersionString':'1.7','CFBundleVersion':'1','CFBundleLocalizations':langs}
# https://developers.google.com/admob/ios/privacy/strategies (reviewed Dec 19, 2026)
networks = (ROOT/'Resources/SKAdNetworkIDs.txt').read_text().splitlines()
if (len(set(networks)) != len(networks) or 'cstr6suwn9.skadnetwork' not in networks
        or any(not re.fullmatch(r'[a-z0-9]{10}\.skadnetwork', n) for n in networks)):
    raise ValueError("Invalid SKAdNetwork list")
app = dict(base, NSFaceIDUsageDescription="Authenticate to start a live assistant session.", NSLocalNetworkUsageDescription="Connect to a paired assistant on your Wi-Fi network while the session is open.", NSSupportsLiveActivities=True, NSCalendarsFullAccessUsageDescription='ShiftFree uses calendar access to import all-day holidays you select or sync shifts in a dedicated calendar.', CFBundlePackageType='APPL', UILaunchScreen={}, UIApplicationSupportsIndirectInputEvents=True, ITSAppUsesNonExemptEncryption=False, UISupportedInterfaceOrientations=['UIInterfaceOrientationPortrait','UIInterfaceOrientationPortraitUpsideDown','UIInterfaceOrientationLandscapeLeft','UIInterfaceOrientationLandscapeRight'], GADApplicationIdentifier='ca-app-pub-3940256099942544~1458002511', SKAdNetworkItems=[{'SKAdNetworkIdentifier':n} for n in networks])
app['NSLocationWhenInUseUsageDescription'] = 'Use your location to place a workplace pin, estimate a commute with Apple Maps, or detect arrival and departure.'
app['NSLocationAlwaysAndWhenInUseUsageDescription'] = 'Detect arrival at or departure from a saved workplace in the background to remind you to clock in for a shift or clock out when leaving.'
app['CFBundleURLTypes'] = [dict(CFBundleURLName='app.shiftfree.rotation', CFBundleURLSchemes=['shiftfree'])]
widget = dict(base, CFBundleDisplayName='ShiftFree Widgets', CFBundlePackageType='XPC!', NSExtension={'NSExtensionPointIdentifier':'com.apple.widgetkit-extension'})
for name, value in [('App/Info.plist',app),('Widget/Info.plist',widget),('App/ShiftFree.entitlements',{'com.apple.security.application-groups':['group.app.shiftfree.shared']}),('Widget/ShiftFree.entitlements',{'com.apple.security.application-groups':['group.app.shiftfree.shared']})]:
    (ROOT/name).write_bytes(plistlib.dumps(value))
privacy = {'NSPrivacyTracking':False,'NSPrivacyTrackingDomains':[],'NSPrivacyCollectedDataTypes':[], 'NSPrivacyAccessedAPITypes':[{'NSPrivacyAccessedAPIType':'NSPrivacyAccessedAPICategoryUserDefaults','NSPrivacyAccessedAPITypeReasons':['CA92.1']}]}
(ROOT/'Resources/PrivacyInfo.xcprivacy').write_bytes(plistlib.dumps(privacy))
files = list(sorted(ROOT.glob('Sources/ShiftFreeCore/*.swift'))) + list(sorted(ROOT.glob('App/*.swift'))) + list(sorted(ROOT.glob('Widget/*.swift'))) + list(sorted(ROOT.glob('Tests/ShiftFreeCoreTests/*.swift'))) + list(sorted(ROOT.glob('UITests/*.swift'))) + [ROOT/'Resources/Localizable.xcstrings', ROOT/'Resources/PrivacyInfo.xcprivacy', ROOT/'Resources/Assets.xcassets', ROOT/'Resources/tax-catalog.json']
refs = {}
for f in files:
    path = str(f.relative_to(ROOT)); typ = 'sourcecode.swift' if path.endswith('.swift') else 'text.json.xcstrings' if path.endswith('.xcstrings') else 'folder.assetcatalog' if path.endswith('.xcassets') else 'text.json' if path.endswith('.json') else 'text.xml'
    refs[path] = obj(path, f'{{isa = PBXFileReference; lastKnownFileType = {typ}; path = {q(path)}; sourceTree = "<group>";}}')
products=[]; targets=[]
package=obj('gmaPackage','{isa = XCRemoteSwiftPackageReference; repositoryURL = "https://github.com/googleads/swift-package-manager-google-mobile-ads.git"; requirement = {kind = upToNextMajorVersion; minimumVersion = 12.0.0;};}')
ump=obj('umpPackage','{isa = XCRemoteSwiftPackageReference; repositoryURL = "https://github.com/googleads/swift-package-manager-google-user-messaging-platform.git"; requirement = {kind = upToNextMajorVersion; minimumVersion = 3.0.0;};}')
def configs(name, extra):
    ids=[]
    for config in ['Debug','Release']:
        settings={'ONLY_ACTIVE_ARCH':'YES' if config=='Debug' else 'NO','SWIFT_VERSION':'5.0','IPHONEOS_DEPLOYMENT_TARGET':'17.0','SDKROOT':'iphoneos','TARGETED_DEVICE_FAMILY':'1,2','CODE_SIGN_STYLE':'Automatic','SWIFT_OPTIMIZATION_LEVEL':'-Onone' if config=='Debug' else '-O','DEBUG_INFORMATION_FORMAT':'dwarf' if config=='Debug' else 'dwarf-with-dsym','ENABLE_TESTABILITY':'YES','CLANG_ENABLE_MODULES':'YES','SWIFT_EMIT_LOC_STRINGS':'YES'}
        if config == "Debug": settings["SWIFT_ACTIVE_COMPILATION_CONDITIONS"] = "DEBUG"
        settings.update(extra)
        ids.append(obj(name+config,'{isa = XCBuildConfiguration; name = '+q(config)+'; buildSettings = {'+''.join(q(k)+' = '+q(v)+';' for k,v in settings.items())+'};}'))
    return obj(name+'configs','{isa = XCConfigurationList; buildConfigurations = '+arr(ids)+'; defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;}')
for name, directory, extension, productType in [('ShiftFree','App','app','com.apple.product-type.application'),('ShiftFreeWidget','Widget','appex','com.apple.product-type.app-extension')]:
    product=obj(name+'product',f'{{isa = PBXFileReference; explicitFileType = {"wrapper.application" if extension=="app" else "wrapper.app-extension"}; path = {name}.{extension}; sourceTree = BUILT_PRODUCTS_DIR;}}'); products.append(product)
    sourceBuilds=[]; resourceBuilds=[]
    for path, ref in refs.items():
        if (path.startswith('Sources/') or path.startswith(directory+'/') or path.startswith('Resources/')) and not (directory=='Widget' and path.endswith('.xcassets')):
            build=obj(name+path+'build',f'{{isa = PBXBuildFile; fileRef = {ref};}}')
            (sourceBuilds if path.endswith('.swift') else resourceBuilds).append(build)
    sources=obj(name+'sources','{isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = '+arr(sourceBuilds)+'; runOnlyForDeploymentPostprocessing = 0;}')
    resources=obj(name+'resources','{isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = '+arr(resourceBuilds)+'; runOnlyForDeploymentPostprocessing = 0;}')
    deps=[]; frameworkBuilds=[]; packages=[]; phases=[sources,resources]
    if directory=='App':
        for prod,pkg in [('GoogleMobileAds',package),('GoogleUserMessagingPlatform',ump)]:
            dependency=obj(prod, f'{{isa = XCSwiftPackageProductDependency; package = {pkg}; productName = {prod};}}'); packages.append(dependency)
            frameworkBuilds.append(obj(prod+'build',f'{{isa = PBXBuildFile; productRef = {dependency};}}'))
        proxy=obj('widgetProxy', f'{{isa = PBXContainerItemProxy; containerPortal = {uid("project")}; proxyType = 1; remoteGlobalIDString = {uid("ShiftFreeWidgettarget")}; remoteInfo = ShiftFreeWidget;}}')
        deps.append(obj('widgetDependency',f'{{isa = PBXTargetDependency; target = {uid("ShiftFreeWidgettarget")}; targetProxy = {proxy};}}'))
        embed=obj('embedWidgetFile',f'{{isa = PBXBuildFile; fileRef = {uid("ShiftFreeWidgetproduct")}; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy,);}};}}')
        phases.append(obj('embedWidget', '{isa = PBXCopyFilesBuildPhase; buildActionMask = 2147483647; dstPath = ""; dstSubfolderSpec = 13; files = ('+embed+',); name = "Embed App Extensions"; runOnlyForDeploymentPostprocessing = 0;}'))
    phases.append(obj(name+'frameworks','{isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = '+arr(frameworkBuilds)+'; runOnlyForDeploymentPostprocessing = 0;}'))
    config=configs(name,{'PRODUCT_BUNDLE_IDENTIFIER':'app.shiftfree' + ('.widget' if directory=='Widget' else ''),'ASSETCATALOG_COMPILER_APPICON_NAME':'AppIcon' if directory=='App' else '', 'PRODUCT_NAME':'$(TARGET_NAME)','INFOPLIST_FILE':directory+'/Info.plist','CODE_SIGN_ENTITLEMENTS':directory+'/ShiftFree.entitlements','GENERATE_INFOPLIST_FILE':'NO','APPLICATION_EXTENSION_API_ONLY':'YES' if directory=='Widget' else 'NO','SKIP_INSTALL':'YES' if directory=='Widget' else 'NO','LD_RUNPATH_SEARCH_PATHS':'$(inherited) @executable_path/Frameworks @executable_path/../../Frameworks'})
    targets.append(obj(name+'target',f'{{isa = PBXNativeTarget; buildConfigurationList = {config}; buildPhases = {arr(phases)}; buildRules = (); dependencies = {arr(deps)}; name = {name}; packageProductDependencies = {arr(packages)}; productName = {name}; productReference = {product}; productType = {q(productType)};}}'))
# Standalone iOS logic tests compile the same core sources, independent of the app and ads.
name='ShiftFreeTests'
product=obj(name+'product','{isa = PBXFileReference; explicitFileType = wrapper.cfbundle; path = ShiftFreeTests.xctest; sourceTree = BUILT_PRODUCTS_DIR;}'); products.append(product)
builds=[]
for path,ref in refs.items():
    if path.startswith('Sources/') or path.startswith('Tests/') or path == 'App/MonthlySchedulePDF.swift':
        builds.append(obj(name+path+'build',f'{{isa = PBXBuildFile; fileRef = {ref};}}'))
phase=obj(name+'sources','{isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = '+arr(builds)+'; runOnlyForDeploymentPostprocessing = 0;}')
config=configs(name,{'PRODUCT_BUNDLE_IDENTIFIER':'app.shiftfree.tests','PRODUCT_NAME':'$(TARGET_NAME)','GENERATE_INFOPLIST_FILE':'YES'})
targets.append(obj(name+'target',f'{{isa = PBXNativeTarget; buildConfigurationList = {config}; buildPhases = ({phase},); buildRules = (); dependencies = (); name = {name}; productName = {name}; productReference = {product}; productType = "com.apple.product-type.bundle.unit-test";}}'))
name='ShiftFreeUITests'
product=obj(name+'product','{isa = PBXFileReference; explicitFileType = wrapper.cfbundle; path = ShiftFreeUITests.xctest; sourceTree = BUILT_PRODUCTS_DIR;}'); products.append(product)
builds=[]
for path,ref in refs.items():
    if path.startswith('UITests/'):
        builds.append(obj(name+path+'build',f'{{isa = PBXBuildFile; fileRef = {ref};}}'))
phase=obj(name+'sources','{isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = '+arr(builds)+'; runOnlyForDeploymentPostprocessing = 0;}')
config=configs(name,{'PRODUCT_BUNDLE_IDENTIFIER':'app.shiftfree.uitests','PRODUCT_NAME':'$(TARGET_NAME)','GENERATE_INFOPLIST_FILE':'YES','TEST_TARGET_NAME':'ShiftFree'})
proxy=obj('appProxy',f'{{isa = PBXContainerItemProxy; containerPortal = {uid("project")}; proxyType = 1; remoteGlobalIDString = {uid("ShiftFreetarget")}; remoteInfo = ShiftFree;}}')
dep=obj('appDependency',f'{{isa = PBXTargetDependency; target = {uid("ShiftFreetarget")}; targetProxy = {proxy};}}')
targets.append(obj(name+'target',f'{{isa = PBXNativeTarget; buildConfigurationList = {config}; buildPhases = ({phase},); buildRules = (); dependencies = ({dep},); name = {name}; productName = {name}; productReference = {product}; productType = "com.apple.product-type.bundle.ui-testing";}}'))
productGroup=obj('products','{isa = PBXGroup; children = '+arr(products)+'; name = Products; sourceTree = "<group>";}')
mainGroup=obj('mainGroup','{isa = PBXGroup; children = '+arr(list(refs.values())+[productGroup])+'; sourceTree = "<group>";}')
projectConfig=configs('project',{})
project=obj('project',f'{{isa = PBXProject; attributes = {{BuildIndependentTargetsInParallel = YES; LastUpgradeCheck = 1600;}}; buildConfigurationList = {projectConfig}; compatibilityVersion = "Xcode 14.0"; developmentRegion = en; hasScannedForEncodings = 0; knownRegions = {arr([q(x) for x in langs])}; mainGroup = {mainGroup}; productRefGroup = {productGroup}; projectDirPath = ""; projectRoot = ""; packageReferences = {arr([package,ump])}; targets = {arr(targets)};}}')
out=ROOT/'ShiftFree.xcodeproj'; out.mkdir(exist_ok=True)
(out/'project.pbxproj').write_text('// !$*UTF8*$!\n{archiveVersion = 1; classes = {}; objectVersion = 56; objects = {\n'+ '\n'.join(k+' = '+v+';' for k,v in objects.items())+'\n}; rootObject = '+project+';}\n')
scheme=out/'xcshareddata/xcschemes'; scheme.mkdir(parents=True,exist_ok=True)
(scheme/'ShiftFree.xcscheme').write_text('''<?xml version="1.0" encoding="UTF-8"?><Scheme LastUpgradeVersion="1600" version="1.3"><BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries><BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES"><BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="'''+uid('ShiftFreetarget')+'''" BuildableName="ShiftFree.app" BlueprintName="ShiftFree" ReferencedContainer="container:ShiftFree.xcodeproj"/></BuildActionEntry></BuildActionEntries></BuildAction><LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" allowLocationSimulation="YES"><BuildableProductRunnable runnableDebuggingMode="0"><BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="'''+uid('ShiftFreetarget')+'''" BuildableName="ShiftFree.app" BlueprintName="ShiftFree" ReferencedContainer="container:ShiftFree.xcodeproj"/></BuildableProductRunnable></LaunchAction><ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/></Scheme>''')
print('Generated ShiftFree.xcodeproj')

# Add a shared TestAction so xcodebuild test runs the core suite on iOS.
path=scheme/'ShiftFree.xcscheme'
xml=path.read_text()
xml=xml.replace('<LaunchAction', '<TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.PosixSpawn" shouldUseLaunchSchemeArgsEnv="YES"><Testables><TestableReference skipped="NO"><BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="'+uid('ShiftFreeTeststarget')+'" BuildableName="ShiftFreeTests.xctest" BlueprintName="ShiftFreeTests" ReferencedContainer="container:ShiftFree.xcodeproj"/></TestableReference></Testables></TestAction><LaunchAction',1)
path.write_text(xml)

xml=path.read_text().replace('</Testables>', '<TestableReference skipped="NO"><BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="'+uid('ShiftFreeUITeststarget')+'" BuildableName="ShiftFreeUITests.xctest" BlueprintName="ShiftFreeUITests" ReferencedContainer="container:ShiftFree.xcodeproj"/></TestableReference></Testables>')
path.write_text(xml)
