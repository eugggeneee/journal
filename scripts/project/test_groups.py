"""Balance two complete Flutter test shards by observed CI completion intervals.

Weights are estimates from GitHub job 156256848170. Parallel tests can finish
out of order. They influence placement only, never discovery or failure status.
"""
import argparse
import json
from pathlib import Path
import statistics
import subprocess

def groups(paths, weights):
    costs = [0, 0]
    result = [[], []]
    fallback = int(statistics.median(weights.values())) if weights else 1000
    def cost(path):
        return max(1, weights.get(path, fallback))
    for path in sorted(paths, key=lambda p: (-cost(p), p)):
        i = min(range(2), key=lambda n: (costs[n],n))
        result[i].append(path)
        costs[i] += cost(path)
    if not all(result) or sorted(result[0]+result[1]) != sorted(set(paths)):
        raise ValueError('Incomplete test discovery')
    return result

if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('index',type=int,choices=[0,1])
    parser.add_argument('--list',action='store_true')
    args = parser.parse_args()
    weights = json.loads(Path(__file__).with_name('test_weights.json').read_text())
    files = [str(path) for path in Path('test').rglob('*_test.dart') if path.is_file()]
    batch = groups(files,weights)[args.index]
    print(*batch,sep='\n',flush=True)
    if not args.list:
        # Legacy exact-render regression uses the original deterministic art.
        # The independent CI variant step exercises every motif without a seed.
        subprocess.run(['flutter','test','--no-pub','--dart-define=JOURNAL_ARTWORK_VARIANT=0',*batch],check=True)
