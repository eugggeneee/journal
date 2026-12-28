import 'package:material_ui/material_ui.dart';

import '../../data/store.dart';
import 'notification_sync.dart';
import '../../logic/schedule/schedule_service.dart';

/// Доступ к хранилищу и репозиторию из любого места дерева
/// (scope стоит над Navigator, поэтому работает и в диалогах/шторках).
class StoreScope extends InheritedNotifier<AppStore> {
  const StoreScope({
    super.key,
    required AppStore store,
    required this.repo,
    this.retryWidgets,
    this.prepareTracking,
    this.alerts,
    required super.child,
  }) : super(notifier: store);

  final ScheduleRepo repo;
  final NotificationSync? alerts;

  static NotificationSync? alertsOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<StoreScope>()!.alerts;
  final VoidCallback? retryWidgets;
  final Future<bool> Function()? prepareTracking;

  static Future<bool> Function()? prepareTrackingOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<StoreScope>()!.prepareTracking;

  static VoidCallback? retryWidgetsOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<StoreScope>()!.retryWidgets;

  static AppStore of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<StoreScope>()!.notifier!;

  static ScheduleRepo repoOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<StoreScope>()!.repo;
}
