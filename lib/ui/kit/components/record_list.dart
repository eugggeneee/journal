import 'package:material_ui/material_ui.dart';

import '../foundation/journal_theme.dart';
import 'widgets.dart';

/// Проекция неизменяемых записей из изменяемого списка AppStore.
class RecordProjection<T, P extends Object> {
  List<T>? _snapshot;
  P? _value;

  P read(List<T> records, P Function(List<T>) create) {
    final old = _snapshot;
    if (old != null && old.length == records.length) {
      var index = 0;
      while (index < old.length && identical(old[index], records[index])) {
        index++;
      }
      if (index == old.length) return _value!;
    }
    // Копируем только ссылки. Оригинальный список может изменяться на месте,
    // поэтому идентичности самого списка или его длины недостаточно.
    final snapshot = List<T>.unmodifiable(records);
    final value = create(snapshot);
    _snapshot = snapshot;
    return _value = value;
  }
}

/// Не виджеты, а данные и стабильные адреса строк для перестановок и удаления.
class RecordRows<T> {
  RecordRows(Iterable<T> entries, String Function(T) keyOf)
    : entries = List<T>.unmodifiable(entries) {
    keys = List<String>.unmodifiable(this.entries.map(keyOf));
    for (var i = 0; i < keys.length; i++) {
      _indices.putIfAbsent(keys[i], () => i);
    }
  }

  final List<T> entries;
  late final List<String> keys;
  final _indices = <String, int>{};
}

/// Одна ленивая лента и единое пространство ключей. Не создаёт отдельный
/// SliverList для каждой даты: иначе viewport строил бы первый ряд *всех* групп.
class RecordSliver<T> extends StatelessWidget {
  const RecordSliver({
    super.key,
    required this.rows,
    required this.itemBuilder,
    this.header,
    this.top = 0,
    this.groupOf,
    this.isGroupHeader,
  });
  final RecordRows<T> rows;
  final Widget Function(BuildContext, int, T, Key) itemBuilder;
  final Widget? header;
  final double top;

  /// Ряды одного ID должны идти подряд. Без callback оболочка одна на список.
  final Object? Function(T)? groupOf;
  final bool Function(T)? isGroupHeader;

  @override
  Widget build(BuildContext context) {
    final entries = rows.entries;
    final leading = header == null ? 0 : 1;
    final length = entries.length + leading;
    if (length == 0) return const SliverToBoxAdapter(child: SizedBox.shrink());
    final group = groupOf;
    final list = SliverList(
      delegate: SliverChildBuilderDelegate(
        (context, index) {
          final i = index - leading;
          final lead = i < 0;
          final entryHeader =
              !lead && (isGroupHeader?.call(entries[i]) ?? false);
          final groupFirst =
              lead ||
              i == 0 ||
              (group != null && group(entries[i - 1]) != group(entries[i]));
          final shellFirst = groupFirst && (index == 0 || i != 0);
          final shellLast =
              index == length - 1 ||
              (!lead &&
                  group != null &&
                  group(entries[i]) != group(entries[i + 1]));
          final Key? key = lead ? null : _RecordLayoutKey(rows.keys[i]);
          final child = lead
              ? header!
              : itemBuilder(context, i, entries[i], ValueKey(rows.keys[i]));
          Widget row;
          if (lead || entryHeader) {
            row = JournalGroupHeading(child: child);
          } else {
            row = JournalGroupRow(
              first:
                  groupFirst ||
                  (i > 0 && (isGroupHeader?.call(entries[i - 1]) ?? false)),
              last:
                  shellLast ||
                  (i + 1 < entries.length &&
                      (isGroupHeader?.call(entries[i + 1]) ?? false)),
              child: child,
            );
          }
          if (group == null) return KeyedSubtree(key: key, child: row);
          // For adjacent records, the plain edges paint a continuous shell. Only
          // true category boundaries receive outer corners and breathing space.
          final topRadius = shellFirst
              ? const Radius.circular(JournalLayout.groupRadius)
              : Radius.zero;
          final bottomRadius = shellLast
              ? const Radius.circular(JournalLayout.groupRadius)
              : Radius.zero;
          return Padding(
            key: key,
            padding: JournalInsets.only(
              top: shellFirst && index > 0 ? JournalLayout.groupSeparation : 0,
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: journalGroupShell(Theme.of(context).colorScheme),
                borderRadius: BorderRadius.vertical(
                  top: topRadius,
                  bottom: bottomRadius,
                ),
              ),
              child: Padding(
                padding: JournalInsets.fromLTRB(
                  JournalLayout.groupInset,
                  shellFirst ? JournalLayout.groupInset : 0,
                  JournalLayout.groupInset,
                  shellLast ? JournalLayout.groupInset : 0,
                ),
                child: row,
              ),
            ),
          );
        },
        childCount: length,
        findChildIndexCallback: (key) {
          if (key is! ValueKey<String>) return null;
          final i = rows._indices[key.value];
          return i == null ? null : i + leading;
        },
      ),
    );
    final margin = JournalInsets.fromLTRB(
      JournalLayout.inset,
      top,
      JournalLayout.inset,
      0,
    );
    return group == null
        ? JournalSliverGroup(sliver: list, margin: margin)
        : SliverPadding(padding: margin, sliver: list);
  }
}

/// The public key belongs to the original row; this key is used only by the
/// sliver's findChildIndexCallback to move the layout shell with its record.
class _RecordLayoutKey extends ValueKey<String> {
  const _RecordLayoutKey(super.value);
}
