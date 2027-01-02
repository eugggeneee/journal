"""Embed the presentation-only Live Activity target in a generated Flutter iOS project."""
from pathlib import Path


def embed(path: Path):
    s = path.read_text()
    if 'JournalTracking.appex' in s:
        if s.count('path = JournalTracking.appex;') != 1 or 'name = JournalTracking;' not in s:
            raise ValueError('Некорректная интеграция Live Activity. Заново создайте платформу iOS из чистого дерева.')
        return
    if 'BA775718AAEEA12300000000' in s:
        raise ValueError('Старая сгенерированная платформа iOS. Используйте чистый checkout для генерации, сохранив собственные правки.')

    def before(anchor, line):
        nonlocal s
        if s.count(anchor) != 1:
            raise ValueError(f'Unexpected Xcode project structure: {anchor}')
        s = s.replace(anchor, line + '\n' + anchor)

    def obj(kind, key, props):
        before(f'/* End {kind} section */', f'\t\t{key} = {{isa = {kind}; {props} }};')

    def uid(i):
        return f'A17EAC710000001A0000{i:04X}'

    target, product, source, src_build, embed_build, sources, copy, dep, configs = map(uid,range(9))
    obj('PBXFileReference',product,'explicitFileType = "wrapper.app-extension"; path = JournalTracking.appex; sourceTree = BUILT_PRODUCTS_DIR;')
    obj('PBXFileReference',source,'lastKnownFileType = sourcecode.swift; path = JournalTracking/JournalTracking.swift; sourceTree = SOURCE_ROOT;')
    obj('PBXBuildFile',src_build,f'fileRef = {source};')
    obj('PBXBuildFile',embed_build,f'fileRef = {product}; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy, ); }};')
    obj('PBXSourcesBuildPhase',sources,f'buildActionMask = 2147483647; files = ({src_build}, ); runOnlyForDeploymentPostprocessing = 0;')
    obj('PBXCopyFilesBuildPhase',copy,f'buildActionMask = 2147483647; dstPath = ""; dstSubfolderSpec = 13; files = ({embed_build}, ); name = "Embed App Extensions"; runOnlyForDeploymentPostprocessing = 0;')
    obj('PBXTargetDependency',dep,f'target = {target};')
    obj('PBXNativeTarget',target,f'''buildConfigurationList = {configs}; buildPhases = ({sources}, );
            buildRules = (); dependencies = (); name = JournalTracking; productName = JournalTracking;
            productReference = {product}; productType = "com.apple.product-type.app-extension";''')
    for i,mode in enumerate(('Debug','Profile','Release'),10):
        obj('XCBuildConfiguration',uid(i),'''baseConfigurationReference = 9740EEB31CF90195004384FC;
            buildSettings = {
                APPLICATION_EXTENSION_API_ONLY = YES;
                INFOPLIST_FILE = JournalTracking/Info.plist;
                IPHONEOS_DEPLOYMENT_TARGET = 17.0;
                LD_RUNPATH_SEARCH_PATHS = ("$(inherited)", "@executable_path/Frameworks", "@executable_path/../../Frameworks", );
                PRODUCT_BUNDLE_IDENTIFIER = eugggeneee.journal.tracking;
                PRODUCT_NAME = JournalTracking;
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
    path.write_text(s)
