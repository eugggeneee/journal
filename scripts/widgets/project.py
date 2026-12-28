"""Embed the WidgetKit extension in the generated Flutter 3.50 Xcode project."""
from pathlib import Path
import re


def embed(path: Path):
    s = path.read_text()
    if 'JournalWidgets.appex' in s:
        # Retire only our deterministic old art and body-font resource IDs.
        # Runner's Flutter fonts remain untouched on an incremental install.
        legacy = ('BA775718AAEEA1230000000E', 'BA775718AAEEA12300000010',
                  'BA775718AAEEA12300000012', 'BA775718AAEEA12300000013')
        for ident in legacy:
            s = re.sub(r'(?m)^\s*'+ident+r' = \{[^\n]*?\};\s*$', '', s)
            s = re.sub(r'(?m)^\s*'+ident+r',\s*$', '', s)
            s = s.replace(ident+', ', '')
        if s != path.read_text():
            path.write_text(s)
        return

    def before(anchor, line):
        nonlocal s
        if s.count(anchor) != 1:
            raise ValueError(f'Unexpected Xcode project structure: {anchor}')
        s = s.replace(anchor, line + '\n' + anchor)

    def obj(kind, key, props):
        before(f'/* End {kind} section */', f'\t\t{key} = {{isa = {kind}; {props} }};')

    def uid(i):
        return f'BA775718AAEEA1230000{i:04X}'

    target, product, source, src_build, embed_build, sources, copy, dep, configs = map(uid,range(9))
    obj('PBXFileReference',product,'explicitFileType = "wrapper.app-extension"; path = JournalWidgets.appex; sourceTree = BUILT_PRODUCTS_DIR;')
    obj('PBXFileReference',source,'lastKnownFileType = sourcecode.swift; path = JournalWidgets/JournalWidgets.swift; sourceTree = SOURCE_ROOT;')
    obj('PBXBuildFile',src_build,f'fileRef = {source};')
    obj('PBXBuildFile',embed_build,f'fileRef = {product}; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy, ); }};')
    obj('PBXSourcesBuildPhase',sources,f'buildActionMask = 2147483647; files = ({src_build}, ); runOnlyForDeploymentPostprocessing = 0;')
    obj('PBXCopyFilesBuildPhase',copy,f'buildActionMask = 2147483647; dstPath = ""; dstSubfolderSpec = 13; files = ({embed_build}, ); name = "Embed App Extensions"; runOnlyForDeploymentPostprocessing = 0;')
    obj('PBXTargetDependency',dep,f'target = {target};')
    for i, build, name in ((13, 15, 'JournalTimerDigits-Regular.ttf'),):
        obj('PBXFileReference', uid(i), f'lastKnownFileType = file; path = "JournalWidgets/{name}"; sourceTree = SOURCE_ROOT;')
        obj('PBXBuildFile', uid(build), f'fileRef = {uid(i)};')
        before('				97C146F01CF9000F007C117D /* Runner */,','				'+uid(i)+',')
    obj('PBXResourcesBuildPhase',uid(17),f'buildActionMask = 2147483647; files = ({uid(15)}, ); runOnlyForDeploymentPostprocessing = 0;')
    obj('PBXNativeTarget',target,f'''buildConfigurationList = {configs}; buildPhases = ({sources}, {uid(17)}, );
            buildRules = (); dependencies = (); name = JournalWidgets; productName = JournalWidgets;
            productReference = {product}; productType = "com.apple.product-type.app-extension";''')
    for i,mode in enumerate(('Debug','Profile','Release'),10):
        obj('XCBuildConfiguration',uid(i),'''baseConfigurationReference = 9740EEB31CF90195004384FC;
            buildSettings = {
                APPLICATION_EXTENSION_API_ONLY = YES;
                CODE_SIGN_ENTITLEMENTS = JournalWidgets/Widgets.entitlements;
                INFOPLIST_FILE = JournalWidgets/Info.plist;
                IPHONEOS_DEPLOYMENT_TARGET = 17.0;
                LD_RUNPATH_SEARCH_PATHS = ("$(inherited)", "@executable_path/Frameworks", "@executable_path/../../Frameworks", );
                PRODUCT_BUNDLE_IDENTIFIER = eugggeneee.journal.widgets;
                PRODUCT_NAME = JournalWidgets;
                SKIP_INSTALL = YES;
                SWIFT_VERSION = 5.0;
                TARGETED_DEVICE_FAMILY = "1,2";
            }; name = '''+mode+';')
    obj('XCConfigurationList',configs,f'buildConfigurations = ({uid(10)}, {uid(11)}, {uid(12)}, ); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;')
    before('				97C146EE1CF9000F007C117D /* Runner.app */,','				'+product+',')
    before('				97C146F01CF9000F007C117D /* Runner */,','				'+source+',')
    before('				97C146ED1CF9000F007C117D /* Runner */,','				'+target+',')
    before('				3B06AD1E1E4923F5004D2608 /* Thin Binary */,','				'+copy+',')
    before('			);\n			name = Runner;', '				'+dep+',')
    bundle = 'PRODUCT_BUNDLE_IDENTIFIER = eugggeneee.journal;'
    if s.count(bundle) != 3:
        raise ValueError('Runner bundle identifier changed')
    path.write_text(s.replace(bundle,bundle+'\n				CODE_SIGN_ENTITLEMENTS = Runner/Widgets.entitlements;'))
