"""Обновить переносимый граф по зафиксированному дереву Git или проверить его."""
import argparse
import gzip
import hashlib
import io
import json
import os
from pathlib import Path
import re
import subprocess
import tarfile
import tempfile

ROOT = Path(__file__).resolve().parents[2]
DEST = ROOT/'graphify'
# The report was generated in older tags. Excluding that historical output
# keeps --check --ref compatible with their graph manifests; the current
# generator publishes only the two machine-readable files.
GENERATED = {
    'graphify/graph.json.gz',
    'graphify/manifest.json',
    'graphify/REPORT.md',
}


def git(*args):
    return subprocess.check_output(['git',*args],cwd=ROOT)


def inventory(ref):
    result = {}
    for entry in git('ls-tree','-rz',ref).decode().split('\0'):
        if entry:
            metadata,name = entry.split('\t',1)
            if name not in GENERATED:
                result[name] = metadata.split()[2]
    return result


def encode(obj):
    return json.dumps(obj,ensure_ascii=False,sort_keys=True,separators=(',',':')).encode()


def require(condition, message):
    # Validation must not be disabled by python -O or PYTHONOPTIMIZE.
    if not condition:
        raise AssertionError(message)


def validate(data, files):
    nodes = {n['id'] for n in data['nodes']}
    require(len(nodes) == len(data['nodes']), 'Повторяющийся идентификатор графа')
    require(all('file:'+path in nodes for path in files), 'Не все файлы дерева присутствуют в графе')
    for edge in data['links']:
        require(edge['source'] in nodes and edge['target'] in nodes, 'Ребро без конечной вершины')
    require(all(not n.get('source_file') or n['source_file'] in files for n in data['nodes']),
            'Неизвестный исходный файл графа')
    require(not re.search(rb'(?i)([A-Z]:[/\\\\](?:Users|Windows)|/home/runner/|/private/var/|/tmp/journal-graph-)',encode(data)), 'Абсолютный локальный путь в графе')


def canonicalize_entity_ids(nodes, edges, root_id):
    # Graphify's Dart part-of extractor can embed the resolved temporary root
    # in both a leading and an interior entity-ID component. Replace only the
    # normalized root used for this extraction, retaining its stable namespace.
    if not root_id:
        raise ValueError('Empty Graphify extraction root ID')
    pattern = re.compile(r'(^|_)' + re.escape(root_id) + r'(?=_|$)')
    ids = {old: pattern.sub(r'\1journal_source', old) for old in nodes}
    if len(set(ids.values())) != len(ids) or any(new.startswith('file:') for new in ids.values()):
        raise ValueError('Canonical Graphify entity IDs collide')
    return ({new: dict(nodes[old], id=new) for old, new in ids.items()},
            {(ids[source], ids[target], relation) for source, target, relation in edges})


def generate(ref, files):
    # Import lazily so snapshot verification does not require the generator.
    from graphify.ids import normalize_id
    with tempfile.TemporaryDirectory(prefix='journal-graph-') as temp:
        work = Path(temp).resolve()
        with tarfile.open(fileobj=io.BytesIO(git('archive','--format=tar',ref))) as archive:
            archive.extractall(work, members=[m for m in archive if m.isfile() and m.name in files],filter='data')
        subprocess.run(['graphify','update','.','--no-cluster'],cwd=work,env={**os.environ,'PYTHONUTF8':'1'},check=True)
        out = work/'graphify-out'
        candidates = [out/'graph.json',out/'.graphify_extract.json']
        extracted = next((p for p in candidates if p.is_file()),None)
        if not extracted:
            raise RuntimeError('Нет результата Graphify: '+', '.join(p.name for p in out.iterdir()))
        raw = json.loads(extracted.read_bytes())
        nodes = {}
        for node in raw['nodes']:
            source = str(node.get('source_file','')).replace('\\','/').removeprefix(work.as_posix()+'/').removeprefix('./')
            if source not in files:
                continue
            node = {key:node[key] for key in ('id','label','file_type','source_location') if key in node}
            node['source_file'] = source
            nodes[node['id']] = node
        if not nodes:
            raise ValueError('Graphify не извлёк ни одного узла')
        edges = {(e['source'],e['target'],e.get('relation','related')) for e in raw.get('links',raw.get('edges',[]))
                 if e['source'] in nodes and e['target'] in nodes}
        nodes, edges = canonicalize_entity_ids(nodes, edges, normalize_id(work.as_posix()))
        for node in nodes.values():
            edges.add(('file:'+node['source_file'],node['id'],'contains'))
        for path in files:
            nodes['file:'+path] = dict(id='file:'+path,label=path,source_file=path,file_type='file')
        result = dict(directed=True,multigraph=False,nodes=[nodes[k] for k in sorted(nodes)],
                      links=[dict(source=s,target=t,relation=r) for s,t,r in sorted(edges)])
        validate(result,files)
        return result


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--ref',default='HEAD')
    parser.add_argument('--check',action='store_true')
    args = parser.parse_args()
    files = inventory(args.ref)
    commit = git('rev-parse',args.ref).decode().strip()
    digest = hashlib.sha256(encode(files)).hexdigest()
    manifest = DEST/'manifest.json'
    packed = DEST/'graph.json.gz'
    if args.check:
        info = json.loads(manifest.read_bytes())
        require(info['treeSHA256'] == digest and info['files'] == files, 'Граф устарел')
        require(hashlib.sha256(packed.read_bytes()).hexdigest() == info['graphSHA256'],
                'Контрольная сумма графа не совпала')
        validate(json.loads(gzip.decompress(packed.read_bytes())),files)
        print(info['commit'],len(files))
        return
    result = generate(commit,files)
    DEST.mkdir(exist_ok=True)
    packed.write_bytes(gzip.compress(encode(result),compresslevel=9,mtime=0))
    date = git('show','-s','--format=%cI',commit).decode().strip()
    info = dict(commit=commit,date=date,tool='graphifyy 0.9.122',files=files,treeSHA256=digest,
                graphSHA256=hashlib.sha256(packed.read_bytes()).hexdigest())
    manifest.write_text(json.dumps(info,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')


if __name__ == '__main__':
    main()
