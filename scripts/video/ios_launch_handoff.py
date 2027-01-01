"""Immutable, same-run debug Simulator launch bundle. Never a release IPA.

The builder is independent of the capture worker. Only this launch observer
bundle is transported; Flutter still builds, installs and tests its own tour.
No re-signing, external symlink, installed-container substitution or timer change.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import plistlib
import re
import shutil
import stat
import subprocess
import tarfile
import time
import unicodedata
import zipfile

from native import digest, dump, read, require
from android_launch_handoff import safe_entries, toolchain as flutter_toolchain

HERE=Path(__file__).resolve().parent
PACKAGE='eugggeneee.journal'
BUNDLE='Runner.app'
ARCHIVE='Runner.app.tar'
BUILD_LOG='ios-launch-build.log'
RECEIPT='receipt.json'
HANDOFF='journal-ios-launch-handoff.json'
BUILD_DIR='ios-motion-launch-build'
CONSUMER_DIR='ios-motion-launch-consumer'
HEX=r'[0-9a-f]{64}'
MAX_MEMBERS=30000
MAX_TREE_BYTES=2*1024**3
MAX_TAR_BYTES=MAX_TREE_BYTES+128*1024**2
MAX_METADATA_BYTES=16*1024**2
MAX_MACHO=256
MACHO_MAGIC={bytes.fromhex(x) for x in ('feedface','cefaedfe','feedfacf','cffaedfe',
                                        'cafebabe','bebafeca','cafebabf','bfbafeca')}
REQUIRED_MACHO=('Runner','Frameworks/App.framework/App','Frameworks/Flutter.framework/Flutter')


def context(app):
    values={key:os.environ[env] for key,env in
            [('source','SOURCE_SHA'),('recipe','RECIPE_SHA'),('side','SIDE'),
             ('run','GITHUB_RUN_ID'),('attempt','GITHUB_RUN_ATTEMPT')]}
    require(os.getenv('GITHUB_ACTIONS')=='true' and os.getenv('RUNNER_ENVIRONMENT')=='github-hosted'
            and os.environ['GITHUB_REPOSITORY']=='eugggeneee/journal' and os.environ['PLATFORM']=='ios',
            'Expected owner hosted iOS motion job')
    require(all(re.fullmatch(r'[0-9a-f]{40}',values[k]) for k in ('source','recipe'))
            and all(re.fullmatch(r'[1-9][0-9]*',values[k]) for k in ('run','attempt'))
            and values['side'] in ('baseline','candidate')
            and (values['source']==values['recipe'])==(values['side']=='candidate'), 'Wrong iOS launch role')
    require(app.resolve()!=HERE.parents[1] and subprocess.run(['git','symbolic-ref','-q','HEAD'],cwd=app,
            timeout=10).returncode==1, 'Expected detached separate iOS launch source checkout')
    require(read('git','rev-parse','HEAD',cwd=app)==values['source'] and
            read('git','rev-parse','HEAD',cwd=HERE)==values['recipe'] and
            not read('git','diff','--name-only','HEAD','--','lib',cwd=app), 'Wrong iOS launch source checkout')
    return values


def artifact_name(ctx,attempt):
    require(isinstance(attempt,str) and re.fullmatch(r'[1-9][0-9]*',attempt) and
            int(attempt)<=int(ctx['attempt']), 'Wrong iOS launch producer attempt')
    return f"motion-launch-ios-{ctx['side']}-{ctx['recipe']}-a{attempt}"


def artifact_identity(meta,ctx,artifact_id,sha,producer_attempt):
    require(isinstance(artifact_id,str) and isinstance(sha,str) and isinstance(producer_attempt,str),
            'Missing iOS immutable producer output')
    sha=sha.removeprefix('sha256:')
    require(re.fullmatch(r'[1-9][0-9]*',artifact_id) and re.fullmatch(HEX,sha), 'Missing iOS producer ID/digest')
    run=meta.get('workflow_run') or {}
    require(type(meta.get('id')) is int and meta['id']==int(artifact_id) and meta.get('expired') is False and
            meta.get('name')==artifact_name(ctx,producer_attempt) and meta.get('digest')=='sha256:'+sha and
            type(meta.get('size_in_bytes')) is int and 0<meta['size_in_bytes']<=MAX_TAR_BYTES+2*MAX_METADATA_BYTES and
            run.get('id')==int(ctx['run']) and run.get('head_sha')==ctx['recipe'],
            'Wrong current-run immutable iOS launch artifact')
    return dict(id=int(artifact_id),name=meta['name'],sha256=sha,bytes=meta['size_in_bytes'],
                run=ctx['run'],recipe=ctx['recipe'],producerAttempt=producer_attempt)


def canonical_path(name):
    require(isinstance(name,str) and name and '\\' not in name and '\0' not in name,
            'Unsafe launch bundle path')
    pure=PurePosixPath(name)
    require(not pure.is_absolute() and pure.as_posix()==name and '..' not in pure.parts and
            pure.parts and pure.parts[0]==BUNDLE, 'Unsafe launch bundle path')
    return pure


def relative_link(name,target):
    require(isinstance(target,str) and target and '\0' not in target and '\\' not in target and
            not PurePosixPath(target).is_absolute(), 'Unsafe launch bundle symlink')
    stack=list(canonical_path(name).parent.parts)
    for part in PurePosixPath(target).parts:
        if part=='..':
            require(len(stack)>1,'Launch bundle symlink escapes root')
            stack.pop()
        elif part!='.':
            stack.append(part)
    require(stack and stack[0]==BUNDLE, 'Launch bundle symlink escapes root')


def validate_tree(entries):
    require(type(entries) is list and 0<len(entries)<=MAX_MEMBERS,'Unreasonable launch bundle inventory')
    paths={};aliases=set();total=0
    for item in entries:
        require(type(item) is dict,'Invalid launch bundle entry')
        name=item.get('path');path=canonical_path(name);mode=item.get('mode');kind=item.get('type')
        alias=unicodedata.normalize('NFC',name).casefold()
        require(name not in paths and alias not in aliases and type(mode) is int and 0<=mode<=0o777,
                'Duplicate, ambiguous or unsafe launch bundle member/mode')
        aliases.add(alias);paths[name]=kind
        fields={'path','type','mode'}
        # Only a signed simulator .app is uploaded, never a private key,
        # provisioning profile, user keychain or an entire build directory.
        require(not any(part.lower().endswith(('.p8','.p12','.pfx','.jks','.keystore','.keychain','.keychain-db','.mobileprovision'))
                        for part in path.parts), 'Unexpected key or profile in simulator bundle')
        if kind=='file':
            require(set(item)==fields|{'size','sha256'} and type(item['size']) is int and
                    0<=item['size']<=MAX_TREE_BYTES and isinstance(item['sha256'],str) and
                    re.fullmatch(HEX,item['sha256']), 'Invalid launch regular member')
            total+=item['size'];require(total<=MAX_TREE_BYTES,'Launch bundle exceeds size limit')
        elif kind=='directory':
            require(set(item)==fields,'Invalid launch directory member')
        elif kind=='symlink':
            require(set(item)==fields|{'target'},'Invalid launch symlink member')
            relative_link(name,item['target'])
        else:raise ValueError('Unsupported launch bundle member')
    require(paths.get(BUNDLE)=='directory' and list(paths)==sorted(paths),'Unsorted or missing launch bundle root')
    for name in paths:
        if name!=BUNDLE:
            require(paths.get(canonical_path(name).parent.as_posix())=='directory',
                    'Launch bundle member parent is missing or not a real directory')
    return entries


def tree_digest(entries):
    validate_tree(entries)
    return hashlib.sha256(json.dumps(entries,sort_keys=True,separators=(',',':'),
                                     ensure_ascii=False,allow_nan=False).encode()).hexdigest()


def resolve_links(bundle,entries):
    root=bundle.resolve(strict=True)
    for item in entries:
        if item['type']!='symlink':continue
        link=bundle.parent/item['path']
        try:target=link.resolve(strict=True)
        except (OSError,RuntimeError) as error:raise ValueError('Dangling or cyclic launch bundle symlink') from error
        require(target.is_relative_to(root), 'Launch bundle symlink resolves outside root')


def bundle_tree(bundle):
    require(bundle.name==BUNDLE and bundle.is_dir() and not bundle.is_symlink(),'Missing real launch bundle')
    entries=[];total=0
    def visit(path):
        nonlocal total
        st=path.lstat();name=path.relative_to(bundle.parent).as_posix()
        item=dict(path=name,mode=stat.S_IMODE(st.st_mode))
        require(len(entries)<MAX_MEMBERS and item['mode']<=0o777,'Unsafe launch bundle size or mode')
        if stat.S_ISDIR(st.st_mode):
            item['type']='directory';entries.append(item)
            for child in sorted(path.iterdir(),key=lambda p:p.name):visit(child)
        elif stat.S_ISREG(st.st_mode):
            total+=st.st_size
            require(st.st_size<=MAX_TREE_BYTES and total<=MAX_TREE_BYTES,'Oversized launch bundle member')
            item.update(type='file',size=st.st_size,sha256=digest(path));entries.append(item)
        elif stat.S_ISLNK(st.st_mode):
            item.update(type='symlink',target=os.readlink(path));entries.append(item)
        else:raise ValueError('Unsupported launch bundle file type')
    visit(bundle)
    entries=validate_tree(sorted(entries,key=lambda r:r['path']))
    resolve_links(bundle,entries)
    return entries


def write_tar(bundle,path,entries):
    validate_tree(entries)
    # A plain PAX TAR preserves modes and relative links across upload-artifact
    # (which otherwise normalizes permissions). No symlink dereference, xattrs,
    # hard link, owner identity, or file from outside this bundle is archived.
    with tarfile.open(path,'x:',format=tarfile.PAX_FORMAT) as archive:
        for item in entries:
            info=tarfile.TarInfo(item['path']);info.mode=item['mode'];info.mtime=0
            source=bundle.parent/item['path']
            if item['type']=='directory':
                info.type=tarfile.DIRTYPE;archive.addfile(info)
            elif item['type']=='symlink':
                info.type=tarfile.SYMTYPE;info.linkname=item['target'];archive.addfile(info)
            else:
                info.type=tarfile.REGTYPE;info.size=item['size']
                with source.open('rb') as stream:archive.addfile(info,stream)
    require(archive_tree(path)==entries and bundle_tree(bundle)==entries,'Launch bundle changed while sealing TAR')


def stream_hash(stream):
    sha=hashlib.sha256()
    while chunk:=stream.read(1024*1024):sha.update(chunk)
    return sha.hexdigest()


def bounded_tar_headers(path):
    """Bound PAX parsing before tarfile reads a possibly hostile extension."""
    size=path.stat().st_size
    require(size%512==0,'Unaligned launch TAR')
    entries=0;pax=False
    with path.open('rb') as stream:
        while stream.tell()<size:
            header=stream.read(512)
            if not any(header):
                require(not pax and size-stream.tell()>=512,'Incomplete launch TAR terminator')
                while chunk:=stream.read(1024*1024):require(not any(chunk),'Unexpected launch TAR trailing content')
                return
            try:info=tarfile.TarInfo.frombuf(header,'utf-8','surrogateescape')
            except tarfile.HeaderError as error:raise ValueError('Invalid launch TAR header') from error
            require(info.type in (tarfile.XHDTYPE,tarfile.REGTYPE,tarfile.DIRTYPE,tarfile.SYMTYPE) and
                    type(info.size) is int and 0<=info.size<=MAX_TREE_BYTES,'Unsupported launch TAR header')
            if info.type==tarfile.XHDTYPE:
                require(not pax and 0<info.size<=65536,'Oversized or nested launch TAR PAX metadata');pax=True
            else:
                require(entries<MAX_MEMBERS,'Too many launch TAR headers');entries+=1;pax=False
            padded=(info.size+511)//512*512
            require(stream.tell()+padded<=size,'Truncated launch TAR record')
            stream.seek(info.size,os.SEEK_CUR)
            require(not any(stream.read(padded-info.size)),'Nonzero launch TAR member padding')
    raise ValueError('Missing launch TAR terminator')


def archive_tree(path):
    require(path.is_file() and not path.is_symlink() and 0<path.stat().st_size<=MAX_TAR_BYTES,
            'Missing or oversized launch TAR')
    bounded_tar_headers(path)
    entries=[];total=0
    with tarfile.open(path,'r:') as archive:
        for info in archive:
            require(len(entries)<MAX_MEMBERS and not info.sparse and
                    set(info.pax_headers)<={'path','linkpath'}, 'Unsafe launch TAR extensions')
            name=info.name;canonical_path(name)
            item=dict(path=name,mode=info.mode)
            if info.type==tarfile.DIRTYPE:
                require(info.size==0,'Nonempty launch TAR directory');item['type']='directory'
            elif info.type==tarfile.SYMTYPE:
                require(info.size==0,'Nonempty launch TAR symlink');item.update(type='symlink',target=info.linkname)
            elif info.type==tarfile.REGTYPE:
                total+=info.size
                require(type(info.size) is int and 0<=info.size<=MAX_TREE_BYTES and total<=MAX_TREE_BYTES,
                        'Oversized launch TAR file')
                with archive.extractfile(info) as stream:sha=stream_hash(stream)
                item.update(type='file',size=info.size,sha256=sha)
            else:raise ValueError('Unsupported launch TAR entry type')
            entries.append(item)
        end=archive.offset
    # Reject nonzero trailing records, not just the prefix read by tarfile.
    require(path.stat().st_size%512==0 and path.stat().st_size-end>=1024,'Incomplete launch TAR terminator')
    with path.open('rb') as stream:
        stream.seek(end)
        while chunk:=stream.read(1024*1024):require(not any(chunk),'Unexpected launch TAR trailing content')
    return validate_tree(sorted(entries,key=lambda r:r['path']))


def restore_tar(path,destination,expected):
    require(destination.is_dir() and not destination.is_symlink(), 'Missing real launch destination')
    root=destination/BUNDLE
    require(not root.exists() and not root.is_symlink(),'Refusing stale launch restore')
    require(archive_tree(path)==validate_tree(expected),'Launch TAR tree differs from sealed inventory')
    directories=[entry for entry in expected if entry['type']=='directory']
    for item in directories:
        (destination/item['path']).mkdir(mode=0o700)
    by={item['path']:item for item in expected}
    # Walk the tar once; no repeated getmember linear scans or extraction
    # through paths selected by untrusted metadata.
    with tarfile.open(path,'r:') as archive:
        for info in archive:
            item=by[info.name]
            if item['type']!='file':continue
            require(info.type==tarfile.REGTYPE and info.size==item['size'] and info.mode==item['mode'],
                    'Launch TAR regular member changed')
            location=destination/item['path']
            with archive.extractfile(info) as source, location.open('xb') as target:
                shutil.copyfileobj(source,target)
            location.chmod(item['mode'])
            require(location.stat().st_size==item['size'] and digest(location)==item['sha256'],
                    'Launch TAR member changed during restore')
    # No restored regular file can be created through an attacker-controlled
    # link. Add relative symlinks only after every real directory/file exists.
    for item in expected:
        if item['type']!='symlink':continue
        link=destination/item['path'];link.symlink_to(item['target'])
        if stat.S_IMODE(link.lstat().st_mode)!=item['mode']:
            # Darwin can preserve non-0777 symlink modes without following
            # the link. Never chmod its target or silently normalize modes.
            require(hasattr(os,'lchmod'),'Cannot preserve native symlink mode')
            os.lchmod(link,item['mode'])
    for item in reversed(directories):(destination/item['path']).chmod(item['mode'])
    require(bundle_tree(root)==expected,'Restored launch bundle tree changed')
    return root


def file_row(entries,name):
    return next((r for r in entries if r['path']==BUNDLE+'/'+name and r['type']=='file'),None)


def native_product(bundle,entries):
    from motion_review import IOS_KERNEL
    kernel=file_row(entries,IOS_KERNEL)
    info_row=file_row(entries,'Info.plist')
    require(kernel is not None and kernel['size']>0 and info_row is not None,'Missing exact debug launch kernel or plist')
    info=plistlib.loads((bundle/'Info.plist').read_bytes())
    require(info.get('CFBundleIdentifier')==PACKAGE and info.get('CFBundleExecutable')=='Runner' and
            info.get('CFBundleSupportedPlatforms')==['iPhoneSimulator'] and
            isinstance(info.get('CFBundleVersion'),str) and bool(info['CFBundleVersion']), 'Wrong native simulator bundle identity')
    # Build output is already signed by Xcode. Verify only; never re-sign or
    # claim this simulator signature is suitable for release/iPhone install.
    deadline=time.monotonic()+180
    def budget(limit):
        left=min(limit,deadline-time.monotonic());require(left>0,'Native launch bundle verification deadline expired');return left
    def codesign(*args,limit):
        try:
            return subprocess.run(['codesign',*args,str(bundle)],check=True,capture_output=True,text=True,timeout=budget(limit))
        except subprocess.CalledProcessError as error:
            if error.stderr:error.add_note('Native codesign stderr: '+error.stderr[:4000])
            raise
    codesign('--verify','--deep','--strict',limit=45)
    display=codesign('-d','--verbose=4',limit=30)
    signed=display.stdout+'\n'+display.stderr
    identifiers=re.findall(r'(?m)^Identifier=(.+)$',signed)
    hashes=re.findall(r'(?m)^CDHash=([a-fA-F0-9]{40,64})$',signed)
    require(identifiers==[PACKAGE] and len(hashes)==1,'Missing exact native code signature identifier/CDHash')
    macho=[]
    for row in entries:
        if row['type']!='file' or row['size']<4:continue
        file=bundle.parent/row['path']
        with file.open('rb') as stream:magic=stream.read(4)
        if magic not in MACHO_MAGIC:
            require(file.suffix!='.dylib','Packaged dylib has no Mach-O header')
            continue
        require(len(macho)<MAX_MACHO,'Too many launch Mach-O objects')
        arch=read('xcrun','lipo','-archs',str(file),timeout=budget(15)).split()
        require('x86_64' in arch and len(set(arch))==len(arch) and
                all(a in ('x86_64','arm64','arm64e','x86_64h') for a in arch),'Wrong native launch Mach-O architecture')
        macho.append(dict(path=row['path'],architectures=sorted(arch)))
    by={row['path'] for row in macho}
    required={}
    for logical in REQUIRED_MACHO:
        binary=(bundle/logical).resolve(strict=True)
        require(binary.is_relative_to(bundle.resolve()) and binary.is_file() and
                (logical!='Runner' or os.access(binary,os.X_OK)), 'Missing real launch Mach-O executable')
        name=BUNDLE+'/'+binary.relative_to(bundle.resolve()).as_posix()
        require(name in by,'Missing required launch Mach-O evidence');required[logical]=name
    require(time.monotonic()<deadline,'Native launch signature verification budget exceeded')
    return dict(package=PACKAGE,executable='Runner',platform='iPhoneSimulator',nativeVersion=info.get('CFBundleVersion'),
                infoSHA256=info_row['sha256'],binarySHA256=kernel['sha256'],macho=macho,requiredMachO=required,
                signing=dict(identifier=PACKAGE,cdhash=hashes[0].lower(),verifiedDeepStrict=True))


def native_toolchain(app):
    arch=read('uname','-m',timeout=10);os_version=read('sw_vers','-productVersion',timeout=10)
    xcode=read('xcodebuild','-version',timeout=30);sdk=read('xcrun','--sdk','iphonesimulator','--show-sdk-version',timeout=30)
    require(arch=='x86_64' and os.environ.get('RUNNER_ARCH')=='X64' and os_version.startswith('26.') and
            xcode=='Xcode 26.3\nBuild version 17C529' and sdk=='26.2', 'Wrong native launch toolchain')
    return dict(hostArch=arch,hostOS=os_version,runnerArch='X64',imageOS=os.environ.get('ImageOS','unknown'),
                imageVersion=os.environ.get('ImageVersion','unknown'),xcode=xcode,iosSimulatorSDK=sdk,
                flutter=flutter_toolchain(app))


def source_metadata(app):
    from motion_review import IOS_BUILD, LAUNCH, TARGET
    observer=digest(app/LAUNCH)
    require(observer==digest(HERE/'motion_review_launch.dart.in'),'Unexpected exact iOS launch observer')
    source_lock=subprocess.check_output(['git','show','HEAD:pubspec.lock'],cwd=app,timeout=30)
    return dict(command=IOS_BUILD,observerSHA256=observer,testSHA256=digest(app/TARGET),
                fixtureSHA256=digest(app/'integration_test/fixture.dart'),lockSHA256=digest(app/'pubspec.lock'),
                sourceLockSHA256=hashlib.sha256(source_lock).hexdigest(),fvmSHA256=digest(app/'.fvmrc'))


def manifest(app,bundle,archive,log,ctx,producer_attempt,tree):
    require(0<log.stat().st_size<=MAX_METADATA_BYTES,'Missing bounded original iOS launch build log')
    product=native_product(bundle,tree)
    return dict(role='debug-motion-launch-ios',schema=1,source=ctx['source'],recipe=ctx['recipe'],
                side=ctx['side'],run=ctx['run'],producerAttempt=producer_attempt,**source_metadata(app),
                toolchain=native_toolchain(app),tree=tree,treeSHA256=tree_digest(tree),
                archiveSHA256=digest(archive),archiveBytes=archive.stat().st_size,
                buildLogSHA256=digest(log),buildLogBytes=log.stat().st_size,
                product=product,binarySHA256=product['binarySHA256'])


def strict_json(data):
    def pairs(items):
        value={}
        for key,v in items:
            require(key not in value,'Duplicate launch receipt JSON key');value[key]=v
        return value
    return json.loads(data,object_pairs_hook=pairs)


def pack(app,out):
    from motion_review import IOS_BUNDLE
    ctx=context(app);bundle=app/IOS_BUNDLE
    log=Path(os.environ['RUNNER_TEMP'])/BUILD_DIR/BUILD_LOG
    tree=bundle_tree(bundle)
    out.mkdir(parents=True,exist_ok=False)
    archive=out/ARCHIVE;write_tar(bundle,archive,tree)
    shutil.copyfile(log,out/BUILD_LOG)
    require(digest(log)==digest(out/BUILD_LOG),'Original iOS launch log changed')
    value=manifest(app,bundle,archive,out/BUILD_LOG,ctx,ctx['attempt'],tree)
    dump(out/RECEIPT,value)
    require((out/RECEIPT).stat().st_size<=MAX_METADATA_BYTES,'Oversized launch receipt')


def consume(app,artifact_id,sha,producer_attempt):
    ctx=context(app)
    require(isinstance(artifact_id,str) and re.fullmatch(r'[1-9][0-9]*',artifact_id),'Missing iOS producer artifact ID')
    endpoint=f"repos/eugggeneee/journal/actions/artifacts/{artifact_id}"
    identity=artifact_identity(json.loads(read('gh','api',endpoint,timeout=30)),ctx,artifact_id,sha,producer_attempt)
    temp=Path(os.environ['RUNNER_TEMP']);directory=temp/CONSUMER_DIR;directory.mkdir(exist_ok=False)
    archive=directory/'artifact.zip'
    with archive.open('xb') as target:subprocess.run(['gh','api',endpoint+'/zip'],stdout=target,check=True,timeout=180)
    require(archive.stat().st_size==identity['bytes'] and digest(archive)==identity['sha256'],
            'Downloaded original iOS launch ZIP digest mismatch')
    with zipfile.ZipFile(archive) as z:
        safe_entries(z,{ARCHIVE,RECEIPT,BUILD_LOG})
        require(0<z.getinfo(RECEIPT).file_size<=MAX_METADATA_BYTES and
                0<z.getinfo(BUILD_LOG).file_size<=MAX_METADATA_BYTES and
                0<z.getinfo(ARCHIVE).file_size<=MAX_TAR_BYTES,'Oversized iOS launch artifact member')
        value=strict_json(z.read(RECEIPT))
        require(value['role']=='debug-motion-launch-ios' and value['schema']==1 and
                all(value[k]==ctx[k] for k in ('source','recipe','side','run')) and
                value['producerAttempt']==producer_attempt,'Wrong iOS launch producer checkout/role')
        for filename in (ARCHIVE,BUILD_LOG):
            with z.open(filename) as source,(directory/filename).open('xb') as destination:shutil.copyfileobj(source,destination)
    tar=directory/ARCHIVE;log=directory/BUILD_LOG
    require(value['archiveBytes']==tar.stat().st_size and value['archiveSHA256']==digest(tar) and
            value['buildLogBytes']==log.stat().st_size and value['buildLogSHA256']==digest(log) and
            value['treeSHA256']==tree_digest(value['tree']),'Wrong original iOS launch TAR/log/tree digest')
    bundle=restore_tar(tar,directory,value['tree'])
    expected=manifest(app,bundle,tar,log,ctx,producer_attempt,value['tree'])
    require(value==expected,'iOS launch producer source/SDK/Mach-O/signature/tree mismatch: '+
            ', '.join(sorted(k for k in set(value)|set(expected) if value.get(k)!=expected.get(k))))
    handoff=temp/HANDOFF
    require(not handoff.exists() and not handoff.is_symlink(),'Refusing stale iOS launch handoff')
    with handoff.open('x',encoding='utf-8') as stream:
        json.dump(dict(artifact=identity,manifest=value,consumerAttempt=ctx['attempt']),stream,sort_keys=True,indent=2)
        stream.write('\n')
    # Keep the verified launch bundle OUTSIDE the source build directory so the
    # later Flutter tour cannot reuse the launch observer's build products.
    # The verified original artifact remains immutable on Actions. Remove
    # only our two large local transfer copies before booting the simulator.
    archive.unlink();tar.unlink()
    print('Verified immutable current-run iOS launch artifact:',identity['name'],identity['sha256'])


def retain(app,out):
    ctx=context(app);temp=Path(os.environ['RUNNER_TEMP']);path=temp/HANDOFF
    handoff=strict_json(path.read_bytes());value=handoff['manifest'];directory=temp/CONSUMER_DIR
    bundle=directory/BUNDLE;log=directory/BUILD_LOG
    require(handoff['consumerAttempt']==ctx['attempt'] and
            all(value[k]==ctx[k] for k in ('source','recipe','side','run')) and
            all(value[k]==v for k,v in source_metadata(app).items()) and
            bundle.resolve(strict=True)==bundle and not bundle.is_relative_to(app.resolve()) and
            bundle_tree(bundle)==value['tree'] and tree_digest(value['tree'])==value['treeSHA256'] and
            log.stat().st_size==value['buildLogBytes'] and digest(log)==value['buildLogSHA256'],
            'Missing or changed admitted iOS launch handoff')
    shutil.copyfile(path,out/'launch-handoff.json')
    shutil.copyfile(log,out/BUILD_LOG)
    require(digest(out/BUILD_LOG)==value['buildLogSHA256'],'Admitted iOS launch log copy changed')
    return bundle,handoff


def verify(out,r):
    from motion_review import IOS_BUILD,IOS_KERNEL
    path=out/'launch-handoff.json'
    require(digest(path)==r['device']['launchHandoffSHA256'],'iOS launch handoff receipt changed')
    handoff=strict_json(path.read_bytes());value=handoff['manifest'];artifact=handoff['artifact'];product=value['product']
    ctx=dict(source=r['source'],recipe=r['recipe'],side='candidate' if r['changed'] else 'baseline',
             run=r['run'],attempt=r['attempt'])
    tree=value['tree'];validate_tree(tree)
    kernel=file_row(tree,IOS_KERNEL);info=file_row(tree,'Info.plist');tool=value['toolchain']
    require(value['role']=='debug-motion-launch-ios' and value['schema']==1 and
            all(value[k]==ctx[k] for k in ('source','recipe','side','run')) and handoff['consumerAttempt']==ctx['attempt'] and
            artifact['run']==ctx['run'] and artifact['recipe']==ctx['recipe'] and
            artifact['name']==artifact_name(ctx,value['producerAttempt']) and artifact['producerAttempt']==value['producerAttempt'] and
            type(artifact['id']) is int and artifact['id']>0 and type(artifact['bytes']) is int and
            0<artifact['bytes']<=MAX_TAR_BYTES+2*MAX_METADATA_BYTES and
            all(isinstance(v,str) and re.fullmatch(HEX,v) for v in (artifact['sha256'],value['treeSHA256'],
                value['archiveSHA256'],value['buildLogSHA256'],value['fvmSHA256'],value['sourceLockSHA256'])) and
            value['treeSHA256']==tree_digest(tree) and type(value['archiveBytes']) is int and 0<value['archiveBytes']<=MAX_TAR_BYTES and
            type(value['buildLogBytes']) is int and 0<value['buildLogBytes']<=MAX_METADATA_BYTES and
            (out/BUILD_LOG).stat().st_size==value['buildLogBytes'] and
            digest(out/BUILD_LOG)==value['buildLogSHA256'] and
            value['command']==r['launch']['command']==IOS_BUILD and value['observerSHA256']==r['launch']['observerSHA256'] and
            value['testSHA256']==r['testSHA256'] and value['fixtureSHA256']==r['fixtureSHA256'] and
            value['lockSHA256']==r['lockSHA256'] and tool['hostArch']=='x86_64' and tool['runnerArch']=='X64' and
            tool['hostOS'].startswith('26.') and tool['xcode']=='Xcode 26.3\nBuild version 17C529' and tool['iosSimulatorSDK']=='26.2' and
            set(tool['flutter'])=={'frameworkVersion','frameworkRevision','engineRevision','dartSdkVersion'} and
            all(isinstance(v,str) and v and r['toolchain'].get(k)==v for k,v in tool['flutter'].items()) and
            kernel is not None and kernel['size']>0 and value['binarySHA256']==product['binarySHA256']==kernel['sha256']==r['launch']['binarySHA256'] and
            info is not None and product['infoSHA256']==info['sha256'] and product['package']==PACKAGE and
            product['executable']=='Runner' and product['platform']=='iPhoneSimulator' and
            isinstance(product['nativeVersion'],str) and bool(product['nativeVersion']) and
            product['signing']['identifier']==PACKAGE and product['signing']['verifiedDeepStrict'] is True and
            re.fullmatch(r'[a-f0-9]{40,64}',product['signing']['cdhash']), 'Wrong iOS launch artifact/measurement provenance')
    binaries={row['path'] for row in product['macho']}
    require(len(binaries)==len(product['macho']) and 3<=len(binaries)<=MAX_MACHO and
            all(type(row['architectures']) is list and 'x86_64' in row['architectures'] and
                len(set(row['architectures']))==len(row['architectures']) and
                set(row['architectures'])<={'x86_64','arm64','arm64e','x86_64h'} and
                row['path'].startswith(BUNDLE+'/') and file_row(tree,row['path'].removeprefix(BUNDLE+'/')) is not None
                for row in product['macho']) and set(product['requiredMachO'])==set(REQUIRED_MACHO) and
            len(set(product['requiredMachO'].values()))==len(REQUIRED_MACHO) and
            set(product['requiredMachO'].values())<=binaries,'Wrong iOS launch Mach-O receipt')


if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('mode',choices=('pack','consume'))
    parser.add_argument('--app',type=Path,required=True)
    parser.add_argument('--out',type=Path)
    parser.add_argument('--artifact-id');parser.add_argument('--artifact-digest');parser.add_argument('--producer-attempt')
    args=parser.parse_args()
    if args.mode=='pack':pack(args.app.resolve(),args.out)
    else:
        try:consume(args.app.resolve(),args.artifact_id,args.artifact_digest,args.producer_attempt)
        except Exception as error:
            # No raw rejected ZIP/TAR is uploaded as evidence. Preserve only
            # the exact admission error on the ordinary failure-artifact path.
            try:
                out=Path(os.environ['RUNNER_TEMP'])/'motion-review';out.mkdir(exist_ok=False)
                (out/'failure.txt').write_text('launch-consumer: '+repr(error)+'\n'+
                    '\n'.join(getattr(error,'__notes__',[])))
            except Exception as diagnostic:error.add_note('Could not preserve failed admission receipt: '+repr(diagnostic))
            raise
