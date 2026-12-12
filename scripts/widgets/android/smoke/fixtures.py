"""Generate demo records for the debuggable APK's preferences, never a production data source."""
from datetime import date
import json
import sys
import xml.etree.ElementTree as ET


def write(day: str, now: int, average: int) -> None:
    date.fromisoformat(day)
    if average not in (8, 9):
        raise ValueError('Only the two synthetic smoke stages are accepted')
    bell = {'s': {'1': [0, 1440, -1, -1]}}
    prefs = ET.Element('map')
    data = {
        'version': 3,
        'settings': {'group': '0000', 'onb': True, 'auto': False, 'mot': 2, 'theme': 1,
                     'tc': 'default', 'followThemeIcon': False,
                     'confirmedBells': ['week', 'sat', 'short'],
                     'bells': {kind: bell for kind in ('week', 'sat', 'short')}},
        'grades': [{'id': 'probe-grade', 's': 'ProbeSubject', 'v': average, 'd': day}],
        'tasks': [{'id': 'probe-task', 't': 'ProbeTask', 'due': day, 'ok': False}],
    }
    schedule = [{'d': day, 'g': '0000', 'f': now * 1000, 'slots': [
        {'n': 1, 'e': [{'s': 'ProbeSubject', 'r': '902', 't': 'ProbeTeacher'}]}]}]
    for key, value in {'data_v1': data, 'sched_v1': schedule}.items():
        ET.SubElement(prefs, 'string', name='flutter.' + key).text = json.dumps(value, ensure_ascii=False)
    sys.stdout.buffer.write(ET.tostring(prefs, encoding='utf-8', xml_declaration=True))


if __name__ == '__main__':
    write(sys.argv[1], int(sys.argv[2]), int(sys.argv[3]))
