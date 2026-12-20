part of 'settings_pages.dart';

class DataSettingsPage extends StatelessWidget {
  const DataSettingsPage({super.key});

  Future<String?> _approvedCopy(BuildContext context) async {
    final store = StoreScope.of(context);
    final approved = await _confirmSettingsAction(
      context,
      icon: Icons.privacy_tip_outlined,
      title: 'Передать копию?',
      message: 'В копии есть отметки и личные заметки. Файл и текст не защищены паролем.',
      confirmLabel: 'Продолжить',
    );
    if (!approved || !context.mounted) return null;
    try {
      return store.exportJson();
    } on FormatException {
      await _showBackupLimit(context);
      return null;
    }
  }

  Future<void> _clear(
    BuildContext context,
    String category,
    String label,
  ) async {
    final store = StoreScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final approved = await _confirmSettingsAction(
      context,
      icon: Icons.delete_outline_rounded,
      title: 'Удалить $label?',
      message: 'Все записи этой категории и связанные напоминания будут удалены с устройства. Настройки сохранятся. Для возврата потребуется резервная копия.',
      confirmLabel: 'Удалить',
    );
    if (!approved || !context.mounted) return;
    final ok = await store.clearRecords(category);
    if (ok && context.mounted) showSuccess(messenger, 'Записи удалены');
  }

  Future<void> _exportFile(BuildContext context) async {
    final copy = await _approvedCopy(context);
    if (copy == null || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final d = journalNow();
    final name =
        'journal-${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}.json';
    final box = context.findRenderObject()! as RenderBox;
    final viewport = Offset.zero & MediaQuery.sizeOf(context);
    final origin = (box.localToGlobal(Offset.zero) & box.size).intersect(
      viewport,
    );
    final ok = await FileIo.shareText(name, copy, origin: origin);
    if (!context.mounted) return;
    Haptics.medium();
    if (!ok)
      showProblem(
        messenger,
        'Не удалось открыть меню отправки. Скопируйте копию в буфер обмена.',
      );
  }

  Future<void> _exportClipboard(BuildContext context) async {
    final copy = await _approvedCopy(context);
    if (copy == null || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await Clipboard.setData(ClipboardData(text: copy));
    } catch (_) {
      if (context.mounted)
        showProblem(messenger, 'Не удалось скопировать копию');
      return;
    }
    if (!context.mounted) return;
    Haptics.medium();
    showSuccess(messenger, 'Копия в буфере обмена');
  }

  Future<void> _importFile(BuildContext context) async {
    final result = await FileIo.pickText(
      maxBytes: AppStore.maxBackupInputBytes,
    );
    if (!context.mounted) return;
    switch (result.status) {
      case PickTextStatus.cancelled:
        return;
      case PickTextStatus.tooLarge:
        await _showBackupLimit(context);
        return;
      case PickTextStatus.unreadable:
        await _showUnreadableBackup(context);
        return;
      case PickTextStatus.selected:
        final text = result.text!;
        if (text.trim().isEmpty) {
          await _showUnreadableBackup(context);
          return;
        }
        await _restore(context, text);
    }
  }

  Future<void> _importClipboard(BuildContext context) async {
    String text;
    try {
      text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    } catch (_) {
      if (context.mounted) {
        await infoDialog(
          context,
          'Не удалось прочитать буфер обмена',
          'Попробуйте восстановить копию из файла.',
          problem: true,
        );
      }
      return;
    }
    if (!context.mounted) return;
    if (AppStore.exceedsBackupInputLimit(text)) {
      await _showBackupLimit(context);
      return;
    }
    if (text.trim().isEmpty) {
      await infoDialog(
        context,
        'Буфер обмена пуст',
        'Сначала скопируйте текст резервной копии.',
        problem: true,
      );
      return;
    }
    await _restore(context, text);
  }

  Future<void> _showBackupLimit(BuildContext context) => infoDialog(
    context,
    'Копия слишком большая',
    'Поддерживаются резервные копии до 8 МиБ. Текущие данные не изменены.',
    problem: true,
  );

  Future<void> _showUnreadableBackup(BuildContext context) => infoDialog(
    context,
    'Не удалось прочитать файл',
    'Выберите непустой файл .json с резервной копией Journal.',
    problem: true,
  );

  Future<void> _restore(BuildContext context, String text) async {
    final store = StoreScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final ok = await _confirmSettingsAction(
      context,
      icon: Icons.file_download_outlined,
      title: 'Восстановить данные?',
      message: 'Копия заменит отметки, пропуски, пометки, задания, звонки и настройки, включая группу, тему и экран «Главная». Личные напоминания и список пропущенных оповещений будут очищены.',
      confirmLabel: 'Восстановить',
    );
    if (!ok || !context.mounted) return;
    final err = store.importJson(text);
    if (err != null) {
      showFeedbackAction(
        messenger,
        Text('Не удалось прочитать копию. $err'),
        tone: FeedbackTone.problem,
        label: 'Закрыть',
        action: () {},
      );
    } else if (await store.flushData() && context.mounted) {
      showSuccess(messenger, 'Данные копии загружены в журнал');
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final recovery = store.recoveryRequired;
    final tiles = <(IconData, String, String, ValueChanged<BuildContext>)>[
      if (!recovery)
        (
          Icons.ios_share_rounded,
          'Сохранить в файл',
          'Файл .json: отметки, пропуски, пометки, задания и звонки',
          _exportFile,
        ),
      (
        Icons.file_download_outlined,
        'Восстановить из файла',
        'Выбрать файл .json с копией',
        _importFile,
      ),
      if (!recovery)
        (
          Icons.content_copy_rounded,
          'Скопировать в буфер обмена',
          'Копия текстом, если файл не подходит',
          _exportClipboard,
        ),
      (
        Icons.folder_outlined,
        'Вставить из буфера обмена',
        'Восстановить из скопированного текста',
        _importClipboard,
      ),
      if (!recovery)
        for (final item in [
          if (store.tasks.isNotEmpty) ('tasks', 'задания'),
          if (store.grades.isNotEmpty) ('grades', 'отметки'),
          if (store.marks.isNotEmpty) ('marks', 'пометки'),
          if (store.absences.isNotEmpty) ('absences', 'пропуски'),
        ])
          (
            Icons.delete_outline_rounded,
            'Удалить ${item.$2}',
            'Только после подтверждения',
            (c) => _clear(c, item.$1, item.$2),
          ),
    ];
    return SettingsScaffold(
      title: recovery ? 'Восстановление журнала' : 'Данные',
      children: [
        if (recovery)
          Text(
            store.originalProtected
                ? 'Журнал повреждён. Оригинал сохранён отдельно. Выберите резервную копию для восстановления.'
                : 'Журнал не удалось прочитать. Оригинал не изменён. Освободите место и перезапустите Journal.',
          ),
        for (var i = 0; i < tiles.length; i++)
          Builder(
            builder: (rowContext) => SegmentCard(
              index: i,
              count: tiles.length,
              onTap: () => tiles[i].$4(rowContext),
              child: SettingsTile(
                icon: tiles[i].$1,
                title: tiles[i].$2,
                subtitle: tiles[i].$3,
                showChevron: true,
              ),
            ),
          ),
        Padding(
          padding: const JournalInsets.fromLTRB(12, 16, 12, 0),
          child: Text(
            'Отметки, пропуски и пометки Journal хранит локально и не синхронизирует. Системная копия зависит от настроек устройства. Файл и текст копии не защищены паролем.',
            style: context.tt.bodySmall?.copyWith(
              color: context.cs.onSurfaceVariant,
              height: 1.4,
            ),
          ),
        ),
      ],
    );
  }
}
