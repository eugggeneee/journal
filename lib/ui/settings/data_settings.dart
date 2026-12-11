part of 'settings_pages.dart';

class DataSettingsPage extends StatelessWidget {
  const DataSettingsPage({super.key});

  Future<void> _exportFile(BuildContext context) async {
    final store = StoreScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final d = journalNow();
    final name =
        'journal-${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}.json';
    final box = context.findRenderObject()! as RenderBox;
    final viewport = Offset.zero & MediaQuery.sizeOf(context);
    final origin = (box.localToGlobal(Offset.zero) & box.size).intersect(
      viewport,
    );
    final ok = await FileIo.shareText(name, store.exportJson(), origin: origin);
    if (!context.mounted) return;
    Haptics.medium();
    if (!ok)
      showNote(
        messenger,
        'Не удалось открыть меню отправки. Скопируйте копию в буфер обмена.',
      );
  }

  Future<void> _exportClipboard(BuildContext context) async {
    final store = StoreScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await Clipboard.setData(ClipboardData(text: store.exportJson()));
    } catch (_) {
      if (context.mounted) showNote(messenger, 'Не удалось скопировать копию');
      return;
    }
    if (!context.mounted) return;
    Haptics.medium();
    showNote(messenger, 'Копия в буфере обмена');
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
      );
      return;
    }
    await _restore(context, text);
  }

  Future<void> _showBackupLimit(BuildContext context) => infoDialog(
    context,
    'Копия слишком большая',
    'Поддерживаются резервные копии до 8 МиБ. Текущие данные не изменены.',
  );

  Future<void> _showUnreadableBackup(BuildContext context) => infoDialog(
    context,
    'Не удалось прочитать файл',
    'Выберите непустой файл .json с резервной копией Journal.',
  );

  Future<void> _restore(BuildContext context, String text) async {
    final store = StoreScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final ok = await _confirmSettingsAction(
      context,
      icon: Icons.file_download_outlined,
      title: 'Восстановить данные?',
      message: 'Текущие отметки, пропуски, пометки, задания и звонки будут заменены данными из копии.',
      confirmLabel: 'Восстановить',
    );
    if (!ok || !context.mounted) return;
    final err = store.importJson(text);
    if (err != null) {
      showFeedbackAction(
        messenger,
        Row(
          children: [
            const Icon(Icons.warning_amber_rounded, size: 20),
            const SizedBox(width: 12),
            Expanded(child: Text('Не удалось прочитать копию. $err')),
          ],
        ),
        label: 'Закрыть',
        action: () {},
      );
    } else {
      showNote(messenger, 'Данные копии загружены в журнал');
    }
  }

  @override
  Widget build(BuildContext context) {
    final tiles = <(IconData, String, String, ValueChanged<BuildContext>)>[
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
    ];
    return SettingsScaffold(
      title: 'Данные',
      children: [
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
            'Отметки, пропуски и пометки хранятся только на этом устройстве. Расписание берётся с сайта bseumtc.by.',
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
