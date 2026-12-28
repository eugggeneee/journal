part of 'settings_pages.dart';

typedef _DataAction = (
  IconData,
  String,
  String,
  Future<void> Function(BuildContext),
);

class DataSettingsPage extends StatefulWidget {
  const DataSettingsPage({super.key});

  @override
  State<DataSettingsPage> createState() => _DataSettingsPageState();
}

class _DataSettingsPageState extends State<DataSettingsPage> {
  bool _busy = false;
  bool _committing = false;

  Future<void> _run(
    BuildContext rowContext,
    Future<void> Function(BuildContext) action,
  ) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action(rowContext);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _approvedCopy(BuildContext context) async {
    final store = StoreScope.of(context);
    final approved = await _confirmSettingsAction(
      context,
      icon: Icons.privacy_tip_outlined,
      title: 'Сохранить резервную копию?',
      message: 'В копии есть отметки и личные заметки. Файл не защищён паролем. Сохраните его в надёжном месте.',
      confirmLabel: 'Продолжить',
    );
    if (!approved || !context.mounted) return null;
    try {
      return store.exportJournal();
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
        'journal-${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}.journal';
    final box = context.findRenderObject()! as RenderBox;
    final viewport = Offset.zero & MediaQuery.sizeOf(context);
    final origin = (box.localToGlobal(Offset.zero) & box.size).intersect(
      viewport,
    );
    final result = await FileIo.saveBackup(name, copy, origin: origin);
    if (!context.mounted) return;
    switch (result) {
      case BackupSaveStatus.saved:
        showSuccess(messenger, 'Файл передан выбранному хранилищу');
      case BackupSaveStatus.failed:
        showProblem(
          messenger,
          'Не удалось сохранить файл. Проверьте место на устройстве и попробуйте ещё раз.',
        );
      case BackupSaveStatus.handedOff:
      case BackupSaveStatus.cancelled:
        return;
    }
  }

  Future<void> _importFile(BuildContext context) async {
    final result = await FileIo.pickText(
      maxBytes: AppStore.maxBackupInputBytes,
    );
    if (!context.mounted) return;
    switch (result.status) {
      case PickTextStatus.cancelled:
        return;
      case PickTextStatus.wrongType:
        await infoDialog(
          context,
          'Неподходящий файл',
          'Выберите копию Journal с расширением .journal или старую копию .json.',
          problem: true,
        );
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

  Future<void> _showBackupLimit(BuildContext context) => infoDialog(
    context,
    'Копия слишком большая',
    'Поддерживаются резервные копии до 8 МиБ. Текущие данные не изменены.',
    problem: true,
  );

  Future<void> _showUnreadableBackup(BuildContext context) => infoDialog(
    context,
    'Не удалось прочитать файл',
    'Выберите непустую резервную копию .journal или старую копию .json.',
    problem: true,
  );

  Future<void> _restore(BuildContext context, String text) async {
    final store = StoreScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final ok = await _confirmSettingsAction(
      context,
      icon: Icons.file_download_outlined,
      title: 'Восстановить данные?',
      message: 'Записи и настройки из копии заменят текущие. В старых копиях .json нет личных напоминаний и пропущенных оповещений: при восстановлении такой копии они будут очищены.',
      confirmLabel: 'Восстановить',
    );
    if (!ok || !context.mounted) return;
    setState(() => _committing = true);
    late final String? err;
    try {
      err = await store.importJournal(text);
    } finally {
      if (mounted) setState(() => _committing = false);
    }
    if (!mounted) return;
    if (err != null) {
      showFeedbackAction(
        messenger,
        Text('Не удалось восстановить копию. $err'),
        tone: FeedbackTone.problem,
        label: 'Закрыть',
        action: () {},
      );
    } else {
      showSuccess(messenger, 'Данные копии загружены в журнал');
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final recovery = store.recoveryRequired;
    final files = <_DataAction>[
      if (!recovery)
        (
          Icons.ios_share_rounded,
          'Сохранить в файл',
          'Копия записей, расписания и настроек в файле .journal',
          _exportFile,
        ),
      (
        Icons.file_download_outlined,
        'Восстановить из файла',
        'Выбрать копию .journal или старый файл .json',
        _importFile,
      ),
    ];
    final cleanup = <_DataAction>[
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
    List<Widget> actionRows(List<_DataAction> items) => [
      for (final (i, action) in items.indexed)
        JournalGroupSurface(
          child: Builder(
            builder: (rowContext) => SegmentCard(
              index: i,
              count: items.length,
              onTap: _busy ? null : () => _run(rowContext, action.$4),
              child: SettingsTile(
                icon: action.$1,
                title: action.$2,
                subtitle: action.$3,
                showChevron: true,
              ),
            ),
          ),
        ),
    ];
    final page = SettingsScaffold(
      title: recovery ? 'Восстановление журнала' : 'Данные',
      children: [
        if (recovery)
          Text(
            store.originalProtected
                ? 'Журнал повреждён. Оригинал сохранён отдельно. Выберите резервную копию для восстановления.'
                : 'Журнал не удалось прочитать. Оригинал не изменён. Освободите место и перезапустите Journal.',
          ),
        SettingsGroup(
          'Резервная копия',
          children: actionRows(files),
          footer: Text(
            'Journal хранит данные на устройстве. Для переноса на другое устройство сохраните файл .journal. Копия не защищена паролем.',
            style: context.tt.bodySmall?.copyWith(
              color: context.cs.onSurfaceVariant,
              height: 1.4,
            ),
          ),
        ),
        if (cleanup.isNotEmpty)
          SettingsGroup('Очистка записей', children: actionRows(cleanup)),
      ],
    );
    return PopScope(
      canPop: !_committing,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ExcludeFocus(
            excluding: _committing,
            child: ExcludeSemantics(excluding: _committing, child: page),
          ),
          if (_committing) ...[
            ModalBarrier(
              dismissible: false,
              color: context.cs.scrim.withValues(alpha: .32),
            ),
            Center(
              child: Material(
                color: context.cs.surface,
                borderRadius: BorderRadius.circular(20),
                child: const Padding(
                  padding: JournalInsets.all(20),
                  child: SettingsLoading('Восстановление журнала'),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
