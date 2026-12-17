import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart'
    show MissingPluginException, PlatformException;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../core/dates.dart';
import '../../data/store.dart';
import '../../logic/reminders.dart';
import '../../logic/schedule/check_coordinator.dart';

enum AlertStatus { off, ready, approximate, blocked, failed }

/// Один владелец системной очереди. Новое изменение во время записи
/// запускает ещё один проход с актуальным состоянием хранилища.
class NotificationSync extends ChangeNotifier {
  NotificationSync(
    this.store, {
    FlutterLocalNotificationsPlugin? plugin,
    DateTime Function()? clock,
  }) : _plugin = plugin ?? FlutterLocalNotificationsPlugin(),
       _clock = clock ?? journalNow;

  final AppStore store;
  final FlutterLocalNotificationsPlugin _plugin;
  final DateTime Function() _clock;
  AlertStatus status = AlertStatus.off;
  DateTime? next;
  String? nextTitle;
  late final checks = ScheduleCheckCoordinator(store, deliver: publish);
  int _checkRevision = 0;
  int get checkRevision => _checkRevision;
  void checked() {
    if (_disposed) return;
    _checkRevision++;
    notifyListeners();
  }

  int scheduled = 0;
  String? deliveryNotice;
  bool restricted = false;
  void backgroundStatus(bool failed) {
    if (_disposed || restricted == failed) return;
    restricted = failed;
    notifyListeners();
  }

  void open(String target) {
    if (!_disposed) {
      _route = target;
      notifyListeners();
    }
  }

  bool Function(DateTime)? showingDay;

  Future<bool> publish(
    CheckEvent event, {
    Future<bool> Function()? stillCurrent,
  }) async {
    final group = store.settings.group;
    final generation = store.watchGeneration;
    bool eligible() =>
        !_disposed &&
        store.checkSchedule &&
        store.settings.group == group &&
        store.watchGeneration == generation &&
        (event.changed ? store.changeAlerts : store.publishedAlerts) &&
        !(event.changed && showingDay?.call(event.day) == true);
    Future<bool> current() async =>
        eligible() && (await stillCurrent?.call() ?? true) && eligible();

    if (!eligible()) return false;
    await _ready();
    if (!await current()) return false;
    final now = _clock();
    if (dayDiff(event.day, minskClock(now)) < 0) return false;
    if (!await _allowPublication()) {
      // Не подтверждаем отправку в outbox, если ОС её не разрешает.
      throw StateError('Системное разрешение на уведомления отключено');
    }
    if (await _scheduleChannelMuted() || !await current()) return false;
    final deferredId = 700000000 + dayDiff(event.day, DateTime(1970));
    final quiet = store.quietHours;
    final at = quiet ? afterQuiet(now) : now;
    final title = event.changed
        ? 'Расписание изменилось'
        : 'Расписание опубликовано';
    final summary =
        '${weekdayShort(event.day)}, ${shortDate(event.day)} · ${event.changed ? 'Изменено пар: ${event.count}' : pairsText(event.count)}';
    final schedule = store.cachedSchedule(group, event.day);
    final slots = [...?schedule?.slots]
      ..removeWhere((slot) => slot.entries.isEmpty)
      ..sort((a, b) => a.number.compareTo(b.number));
    final lines = <String>[
      for (final slot in slots.take(7))
        _scheduleLine(event.day, slot.number, [
          for (final entry in slot.entries)
            [
              entry.subject,
              if (entry.room.isNotEmpty) 'каб. ${entry.room}',
              entry.teacher,
            ].where((part) => part.trim().isNotEmpty).join(' · '),
        ]),
    ];
    final expanded = lines.isEmpty ? summary : [summary, ...lines].join('\n');
    final payload =
        'journal:watch:$generation-${event.id}:${event.changed ? 'diff/' : ''}${ymd(event.day)}';
    if (at.isAfter(now)) {
      if (store.quietSkip || dayDiff(event.day, minskClock(at)) < 0) {
        await _plugin.cancel(id: deferredId);
        return false;
      }
      await _plugin.zonedSchedule(
        id: deferredId,
        title: title,
        body: _ios == null ? summary : expanded,
        payload: payload,
        scheduledDate: tz.TZDateTime.from(at, tz.UTC),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        notificationDetails: _scheduleDetails(expanded),
      );
    } else {
      await _plugin.cancel(id: deferredId);
      if (!await current()) return false;
      if (store.quietHours != quiet) {
        throw StateError('Настройки тишины изменились во время доставки');
      }
      // Повтор одной записи не звонит заново, но новое изменение той же
      // даты получает отдельный ID и не подавляется onlyAlertOnce.
      await _plugin.show(
        id: 800000000 + event.id,
        title: title,
        body: _ios == null ? summary : expanded,
        payload: payload,
        notificationDetails: _scheduleDetails(expanded),
      );
    }
    return true;
  }

  Future<bool> _allowPublication() async {
    final android = _android;
    if (android != null) return await android.areNotificationsEnabled() == true;
    final apple = await _ios?.checkPermissions();
    return apple?.isEnabled == true || apple?.isProvisionalEnabled == true;
  }

  Future<bool> _scheduleChannelMuted() async {
    try {
      final channels = await _android?.getNotificationChannels();
      return channels?.any(
            (channel) =>
                channel.id == 'schedule' &&
                channel.importance == Importance.none,
          ) ??
          false;
    } on PlatformException {
      return false; // Каналы отсутствуют на старых версиях Android.
    } on MissingPluginException {
      return false;
    }
  }

  String _scheduleLine(DateTime day, int position, List<String> options) {
    final bell = store.bellFor(day, position);
    final time = bell != null && bell.valid
        ? fmtMin(bell.start)
        : '№ $position';
    final text = options.toSet().join(' / ').replaceAll(RegExp(r'\s+'), ' ');
    final short = text.runes.length > 115
        ? '${String.fromCharCodes(text.runes.take(114))}…'
        : text;
    return '$time · $short';
  }

  static NotificationDetails _scheduleDetails([String? preview]) =>
      NotificationDetails(
        android: AndroidNotificationDetails(
          'schedule',
          'Расписание',
          importance: Importance.high,
          priority: Priority.high,
          onlyAlertOnce: true,
          visibility: NotificationVisibility.private,
          styleInformation: preview == null
              ? null
              : BigTextStyleInformation(preview),
        ),
        iOS: const DarwinNotificationDetails(),
      );
  int _retries = 0;
  String? _route;
  bool _disposed = false;
  bool _dirty = false;
  bool _running = false;
  bool _clean = false;
  Future<void>? _init;
  Timer? _timer;

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();
  IOSFlutterLocalNotificationsPlugin? get _ios => _plugin
      .resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin
      >();

  void start() {
    store.addListener(_changed);
    refresh();
  }

  @override
  void dispose() {
    _disposed = true;
    checks.dispose();
    store.removeListener(_changed);
    _timer?.cancel();
    super.dispose();
  }

  String? takeRoute() {
    final route = _route;
    _route = null;
    return route;
  }

  void _open(NotificationResponse? response) {
    final payload = response?.payload;
    if (_disposed || payload == null || !payload.startsWith('journal:')) return;
    if (payload.startsWith('journal:watch:') &&
        (!store.checkSchedule ||
            !payload.startsWith('journal:watch:${store.watchGeneration}-')))
      return;
    _route = payload.split(':').skip(3).join(':');
    notifyListeners();
  }

  Future<void> _initialize() async {
    final ok = await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_journal_alert'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestSoundPermission: false,
          requestBadgePermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: _open,
    );
    // На iOS результат означает согласие на запрос при инициализации.
    // При отложенном запросе iOS возвращает false даже при успешном запуске.
    if (ok != true && _ios == null) {
      throw StateError('Не удалось подключить уведомления');
    }
    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp == true) {
      _open(launch?.notificationResponse);
    }
  }

  Future<void> _ready() async {
    try {
      await (_init ??= _initialize());
    } catch (_) {
      _init = null;
      rethrow;
    }
  }

  void _report(AlertStatus value, [DateTime? first]) {
    if (_disposed) return;
    status = value;
    next = first;
    if (first == null) {
      nextTitle = null;
      scheduled = 0;
    }
    notifyListeners();
  }

  Future<bool> request({bool exact = false}) async {
    try {
      await _ready();
      if (exact) {
        final android = _android;
        if (android == null) return false;
        await android.requestExactAlarmsPermission();
        refresh();
        return await android.canScheduleExactNotifications() == true;
      }
      final granted =
          await _android?.requestNotificationsPermission() ??
          await _ios?.requestPermissions(alert: true, sound: true) ??
          false;
      if (!granted) _report(AlertStatus.blocked);
      return granted;
    } catch (_) {
      _report(AlertStatus.failed);
      return false;
    }
  }

  Future<bool> testDelivery() async {
    if (!await request() || _disposed) return false;
    try {
      await _plugin.show(
        id: 1,
        title: 'Journal',
        body: 'Пробное уведомление',
        notificationDetails:
            store.checkSchedule &&
                !store.taskAlerts &&
                !store.lessonAlerts &&
                !store.endAlerts
            ? _scheduleDetails()
            : _details(
                store.taskAlerts && !store.lessonAlerts && !store.endAlerts,
              ),
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  void _changed() {
    if (_clean && !store.hasAlerts) return;
    refresh();
  }

  void refresh() {
    _clean = false;
    if (_disposed) return;
    _dirty = true;
    if (!_running) unawaited(_drain());
  }

  Future<void> _drain() async {
    _running = true;
    try {
      while (_dirty && !_disposed) {
        _dirty = false;
        _timer?.cancel();
        try {
          await _ready();
          if (!_disposed && !_dirty) await _sync();
        } catch (_) {
          _report(AlertStatus.failed);
          // Не теряем очередь из-за разового отказа платформы.
          if (!_disposed && !_dirty && _retries < 3) {
            _timer = Timer(
              Duration(seconds: [5, 30, 120][_retries++]),
              refresh,
            );
          }
        }
      }
    } finally {
      _running = false;
    }
  }

  NotificationDetails _details(bool tasks) => NotificationDetails(
    android: tasks
        ? const AndroidNotificationDetails('tasks', 'Задания')
        : const AndroidNotificationDetails(
            'lessons',
            'Занятия',
            importance: Importance.high,
            priority: Priority.high,
          ),
    iOS: const DarwinNotificationDetails(),
  );

  String _payload(Reminder r, bool exact) =>
      'journal:${r.at.millisecondsSinceEpoch}:$exact:${r.route}';

  Future<void> _sync({bool approximate = false}) async {
    final enabled = store.hasAlerts;
    final apple = enabled ? await _ios?.checkPermissions() : null;
    final allowed =
        enabled &&
        (await _android?.areNotificationsEnabled() ??
            ((apple?.isEnabled ?? false) ||
                (apple?.isProvisionalEnabled ?? false)));
    deliveryNotice = null;
    if (allowed && apple != null && !apple.isAlertEnabled) {
      deliveryNotice =
          'В настройках iOS отключены баннеры. Проверьте центр уведомлений.';
    }
    if (allowed && _android != null) {
      try {
        final channels = await _android?.getNotificationChannels();
        final active = {
          if (store.lessonAlerts ||
              store.digestAlerts ||
              store.endAlerts ||
              store.personal.keys.any((k) => k.startsWith('pair/')))
            'lessons',
          if (store.taskAlerts ||
              store.personal.keys.any((k) => !k.startsWith('pair/')))
            'tasks',
          if (store.checkSchedule) 'schedule',
        };
        final muted = channels
            ?.where(
              (c) => active.contains(c.id) && c.importance == Importance.none,
            )
            .map((c) => c.name);
        if (muted != null && muted.isNotEmpty)
          deliveryNotice = 'Отключены в системе: ${muted.join(', ')}';
      } catch (_) {
        // Отдельные каналы недоступны на старых версиях Android.
      }
    }
    final timed =
        store.lessonAlerts ||
        store.endAlerts ||
        store.digestAlerts ||
        store.taskAlerts ||
        store.personal.isNotEmpty;
    final exact =
        allowed &&
        timed &&
        !approximate &&
        (await _android?.canScheduleExactNotifications() ?? true);
    final pending = await _plugin.pendingNotificationRequests();
    if (_disposed || _dirty) return;
    final now = journalNow();
    final plan = allowed
        ? reminders(store, now).take(_ios == null ? 60 : 48).toList()
        : <Reminder>[];
    final ids = plan.map((r) => r.id).toSet();
    final existing = {for (final p in pending) p.id: p};
    // Android может отложить неточный будильник. Не отменяем его
    // при первом же обновлении очереди после назначенной минуты.
    if (allowed && !exact && pending.isNotEmpty) {
      for (final r in reminders(
        store,
        now.subtract(const Duration(minutes: 15)),
      )) {
        if (r.at.isAfter(now)) break;
        final old = existing[r.id];
        if (old?.payload == _payload(r, false) && old?.body == r.body) {
          ids.add(r.id);
        }
      }
    }
    bool failed = false;
    for (final p in pending) {
      if (_disposed || _dirty) return;
      if (allowed &&
          store.checkSchedule &&
          p.payload?.startsWith('journal:watch:${store.watchGeneration}-') ==
              true &&
          store.quietHours &&
          !store.quietSkip &&
          (p.payload!.contains(':diff/')
              ? store.changeAlerts
              : store.publishedAlerts))
        continue;
      if (p.payload?.startsWith('journal:') == true && !ids.contains(p.id)) {
        try {
          await _plugin.cancel(id: p.id);
        } on PlatformException {
          failed = true;
        }
      }
    }
    for (final r in plan) {
      if (_disposed || _dirty) return;
      final payload = _payload(r, exact);
      final old = existing[r.id];
      if (old?.payload == payload &&
          old?.title == r.title &&
          old?.body == r.body)
        continue;
      if (!r.at.isAfter(journalNow())) continue;
      try {
        await _plugin.zonedSchedule(
          id: r.id,
          title: r.title,
          body: r.body,
          payload: payload,
          scheduledDate: tz.TZDateTime.from(r.at, tz.UTC),
          androidScheduleMode: exact
              ? AndroidScheduleMode.exactAllowWhileIdle
              : AndroidScheduleMode.inexactAllowWhileIdle,
          notificationDetails: _details(
            r.route == 'tasks' ||
                r.route.startsWith('task/') ||
                r.route.startsWith('mark/'),
          ),
        );
      } on PlatformException catch (error) {
        // Разрешение могло измениться между проверкой и записью.
        if (exact && error.code == 'exact_alarms_not_permitted') {
          return _sync(approximate: true);
        }
        // Продолжаем сохранять остальные события, повторим только пропущенные.
        failed = true;
      }
    }
    if (_disposed || _dirty) return;
    if (failed) throw StateError('Не все уведомления обновлены');
    _retries = 0;
    _clean = !enabled;
    nextTitle = plan.firstOrNull?.title;
    scheduled = plan.length;
    final first = plan.firstOrNull?.at;
    if (first != null) {
      _timer = Timer(
        first.difference(journalNow()) + const Duration(seconds: 1),
        refresh,
      );
    }
    _report(
      !enabled
          ? AlertStatus.off
          : !allowed
          ? AlertStatus.blocked
          : exact || !timed
          ? AlertStatus.ready
          : AlertStatus.approximate,
      first,
    );
  }
}
