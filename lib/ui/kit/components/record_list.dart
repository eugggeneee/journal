import 'package:material_ui/material_ui.dart';

import '../foundation/journal_theme.dart';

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

/// Те же поля, что у Inset, но строки создаются только по запросу viewport.
class RecordSliver<T> extends StatelessWidget {
  const RecordSliver({
    super.key,
    required this.rows,
    required this.itemBuilder,
    this.header,
    this.top = 0,
  });

  final RecordRows<T> rows;
  final Widget Function(BuildContext, int, T, Key) itemBuilder;
  final Widget? header;
  final double top;

  @override
  Widget build(BuildContext context) {
    final leading = header == null ? 0 : 1;
    return SliverPadding(
      padding: JournalInsets.fromLTRB(16, top, 16, 0),
      sliver: SliverList(
        delegate: SliverChildBuilderDelegate(
          (context, index) {
            if (index < leading) return header;
            final i = index - leading;
            return itemBuilder(
              context,
              i,
              rows.entries[i],
              ValueKey(rows.keys[i]),
            );
          },
          childCount: leading + rows.entries.length,
          // После вставки или удаления Flutter сохраняет состояние видимых
          // элементов по ключу, а не переиспользует его для соседней строки.
          findChildIndexCallback: (key) {
            if (key is! ValueKey<String>) return null;
            final index = rows._indices[key.value];
            return index == null ? null : index + leading;
          },
        ),
      ),
    );
  }
}
