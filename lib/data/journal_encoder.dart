import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'models.dart';

/// In-memory fragments only. Each write still replaces one complete v3 value.
/// Records are immutable. Compare identity at every position, including after
/// reordering, deletion, undo and a restore with the same record IDs.
class JournalEncoder {
  static const _width = 128;
  Map<String, List<_Chunk>> _previous = {};

  static List<String> _encode(List<List<Object>> parts) => parts.map((part) {
    final encoded = jsonEncode(part);
    return encoded.substring(1, encoded.length - 1);
  }).toList();

  FutureOr<String> snapshot(
    Settings settings,
    List<Grade> grades,
    List<Absence> absences,
    List<DayMark> marks,
    List<Task> tasks,
  ) {
    final header = jsonEncode({
      'app': 'journal',
      'version': 3,
      'settings': settings.toJson(),
    });
    final pending = <_Chunk>[];
    List<_Chunk> split(String key, List<Object> records) {
      final old = _previous[key] ?? const [];
      final result = <_Chunk>[];
      for (var start = 0; start < records.length; start += _width) {
        final end = (start + _width).clamp(0, records.length);
        final i = result.length;
        if (i < old.length && old[i].matches(records, start, end)) {
          result.add(old[i]);
        } else {
          final chunk = _Chunk(records.sublist(start, end));
          pending.add(chunk);
          result.add(chunk);
        }
      }
      return result;
    }

    final next = {
      'grades': split('grades', grades),
      'absences': split('absences', absences),
      'marks': split('marks', marks),
      'tasks': split('tasks', tasks),
    };
    final parts = [for (final part in pending) part.rows];
    String finish(List<String> encoded) {
      for (var i = 0; i < pending.length; i++) {
        pending[i].json = encoded[i];
      }
      _previous = next;
      final out = StringBuffer(header.substring(0, header.length - 1));
      for (final section in next.entries) {
        out.write(',"${section.key}":[');
        out.writeAll(section.value.map((part) => part.json), ',');
        out.write(']');
      }
      return (out..write('}')).toString();
    }

    return parts.length >= 40
        ? compute(_encode, parts, debugLabel: 'journal_snapshot').then(finish)
        : finish(_encode(parts));
  }
}

class _Chunk {
  _Chunk(this.rows);
  final List<Object> rows;
  late final String json;

  bool matches(List<Object> input, int start, int end) {
    if (rows.length != end - start) return false;
    for (int i = start; i < end; i++) {
      if (!identical(rows[i - start], input[i])) return false;
    }
    return true;
  }
}
