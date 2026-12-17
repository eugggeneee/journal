"""Локальная сводка измерений из «История расписания». Ничего не отправляет."""
import argparse
from datetime import datetime, timedelta, timezone
from math import ceil
import json
from pathlib import Path
from statistics import median

MINSK = timezone(timedelta(hours=3))


def stats(values):
    sample = sorted(values)
    if not sample:
        return None
    return dict(n=len(sample), median_ms=median(sample),
                p95_ms=sample[ceil(.95 * len(sample)) - 1])


def summarize(report):
    checks = [r for r in report['checks'] if r.get('automatic') == 1]
    result = {'platform': report['platform']}
    windows = {}
    for r in checks:
        time = datetime.fromtimestamp(r['at'] / 1000, MINSK)
        if 10 <= time.hour < 15:
            windows.setdefault(time.date().isoformat(), set()).add((time.hour, time.minute // 15))
    # Две даты в одной попытке не удваивают число покрытых интервалов.
    result['empty_slots_on_observed_days'] = {d: 20 - len(slots) for d, slots in sorted(windows.items())}
    for bg, name in [(0, 'foreground'), (1, 'background')]:
        rows = [r for r in checks if r['background'] == bg]
        result[name] = {
            'slot_to_request': stats(r['lag'] for r in rows if r.get('lag') is not None),
            'verified_document': stats(r['elapsed'] for r in rows if r['status'] in
                                       ('Актуально', 'Опубликовано', 'Есть изменения')),
        }
    result['event_to_callback'] = stats(
        r['requested'] - r['detected'] for r in report['events']
        if r.get('requested') is not None and r['requested'] >= r['detected'])
    return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('report', type=Path)
    args = parser.parse_args()
    print(json.dumps(summarize(json.loads(args.report.read_text(encoding='utf-8'))), indent=2))
