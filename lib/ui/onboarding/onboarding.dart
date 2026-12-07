import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/haptics.dart';
import '../../data/store.dart';
import '../../data/models.dart';
import '../app/scope.dart';
import '../kit/animation/motion.dart';
import '../kit/animation/reveal.dart';
import '../kit/components/gesture_guide.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';
import '../kit/inputs/selectors.dart';
import '../kit/inputs/settings_tiles.dart';
import '../settings/bells_page.dart';
import '../settings/group_picker.dart';
import '../settings/theme_widgets.dart';

/// Приветствие при первом запуске: знакомство → возможности → жесты → группа → стартовые настройки.
class OnboardingFlow extends StatefulWidget {
  const OnboardingFlow({super.key});
  @override
  State<OnboardingFlow> createState() => _OnboardingFlowState();
}

class _OnboardingFlowState extends State<OnboardingFlow> {
  static const _count = 5;
  static const _groupPage = 3;

  PageController _pc = PageController();
  int _page = 0;
  bool _inited = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_inited) return;
    _inited = true;
    // приветствие уже проходили, но группы нет (например, после восстановления копии) — сразу к выбору группы
    if (StoreScope.of(context).onboarded || StoreScope.of(context).hasGroup) {
      _page = _groupPage;
      _pc.dispose();
      _pc = PageController(initialPage: _groupPage);
    }
  }

  @override
  void dispose() {
    _pc.dispose();
    super.dispose();
  }

  void _go(int p) {
    FocusManager.instance.primaryFocus?.unfocus();
    if (context.reduceMotion) {
      _pc.jumpToPage(p);
    } else {
      _pc.animateToPage(p, duration: Motion.page, curve: Motion.emphasized);
    }
  }

  void _next() {
    Haptics.selection();
    if (_page == _count - 1) {
      StoreScope.repoOf(context).prefetch(respectSetting: false);
      StoreScope.of(context).finishOnboarding();
    } else {
      _go(_page + 1);
    }
  }

  void _prev() {
    if (_page > 0) _go(_page - 1);
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final canNext = _page < _groupPage || (store.hasGroup && (store.onboarded || store.bellsReady));

    return PopScope(
      canPop: _page == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _prev();
      },
      child: Scaffold(
        body: Stack(children: [
          const Positioned.fill(child: IgnorePointer(child: _Backdrop())),
          SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Column(children: [
                  Expanded(
                    child: PageView(
                      controller: _pc,
                      physics: const NeverScrollableScrollPhysics(),
                      onPageChanged: (i) => setState(() => _page = i),
                      children: [_welcome(context), _features(context), _gestures(context), _group(context, store), _settings(context)],
                    ),
                  ),
                  Padding(
                    padding: const JournalInsets.fromLTRB(24, 8, 24, 12),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      _Dots(count: _count, index: _page),
                      const SizedBox(height: 18),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: canNext ? _next : null,
                          child: Swap(
                            alignment: Alignment.center,
                            child: Text(
                              _page == _count - 1 ? 'Начать' : 'Продолжить',
                              key: ValueKey(_page == _count - 1),
                            ),
                          ),
                        ),
                      ),
                      SizedBox(
                        height: 52,
                        child: Center(child: _page > 0 ? TextButton(onPressed: _prev, child: const Text('Назад')) : null),
                      ),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  // ───────────── страницы ─────────────

  Widget _fit(List<Widget> children) => Center(
    child: SingleChildScrollView(
      padding: const JournalInsets.symmetric(horizontal: 24, vertical: 12),
      child: Column(mainAxisSize: MainAxisSize.min, children: children),
    ),
  );

  Widget _title(BuildContext context, String title, String subtitle) => Column(children: [
        Text(title, textAlign: TextAlign.center, style: context.tt.headlineMedium?.copyWith(fontWeight: JournalType.heading)),
        const SizedBox(height: 10),
        Text(subtitle, textAlign: TextAlign.center, style: context.tt.bodyLarge?.copyWith(height: 1.4, color: context.cs.onSurfaceVariant)),
      ]);

  Widget _welcome(BuildContext context) {
    final cs = context.cs;
    return _fit([
      // Герой экрана «вырастает» с пружинкой: фигура-печенье, два мягких круга и колокольчик на куполе.
      _Pop(
        child: SizedBox(
          width: 240,
          height: 220,
          child: Stack(alignment: Alignment.center, clipBehavior: Clip.none, children: [
            Container(
              width: 214,
              height: 214,
              decoration: ShapeDecoration(
                color: cs.secondaryContainer.withValues(alpha: 0.75),
                shape: const StarBorder(points: 12, innerRadiusRatio: 0.88, pointRounding: 0.55, valleyRounding: 0.4),
              ),
            ),
            Positioned(right: 6, top: 6, child: _Blob(color: cs.tertiaryContainer, size: 46)),
            Positioned(left: 2, bottom: 16, child: _Blob(color: cs.primaryContainer, size: 32)),
            Container(
              width: 148,
              height: 132,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: cs.primaryContainer,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(66), topRight: Radius.circular(66),
                  bottomLeft: Radius.circular(36), bottomRight: Radius.circular(36),
                ),
              ),
              child: _BellSwing(active: _page == 0, size: 86, color: cs.onPrimaryContainer),
            ),
          ]),
        ),
      ),
      const SizedBox(height: 28),
      Appear(
        index: 1,
        child: Text('Journal', textAlign: TextAlign.center, style: context.tt.displayMedium?.copyWith(fontWeight: JournalType.heading, letterSpacing: -1.5)),
      ),
      const SizedBox(height: 8),
      Appear(
        index: 2,
        child: Container(
          padding: const JournalInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(color: cs.tertiaryContainer, borderRadius: BorderRadius.circular(100)),
          child: Text('Дневник студента МГТЭК', textAlign: TextAlign.center, style: context.tt.titleSmall?.copyWith(color: cs.onTertiaryContainer, fontWeight: JournalType.emphasis)),
        ),
      ),
      const SizedBox(height: 16),
      Appear(
        index: 3,
        child: Text(
          'Расписание вашей группы, отметки и пропуски.',
          textAlign: TextAlign.center,
          style: context.tt.titleMedium?.copyWith(height: 1.4, color: cs.onSurfaceVariant, fontWeight: FontWeight.w400),
        ),
      ),
      const SizedBox(height: 28),
      Appear(
        index: 4,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.lock_outline_rounded, size: 16, color: cs.onSurfaceVariant),
          const SizedBox(width: 6),
          Flexible(child: Text('Данные хранятся только на вашем устройстве', style: context.tt.bodySmall?.copyWith(color: cs.onSurfaceVariant))),
        ]),
      ),
    ]);
  }

  Widget _info(BuildContext context, String title, String subtitle, IconData icon, Widget rows) => ListView(
    padding: const JournalInsets.fromLTRB(24, 24, 24, 12),
    children: [
      Align(child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: context.motion(Motion.medium),
        curve: Motion.decelerate,
        builder: (_, t, child) => Transform.translate(
          offset: Offset(context.reduceMotion ? 0 : (1 - t) * 18, 0), child: child),
        child: Container(
          padding: const JournalInsets.symmetric(horizontal: 26, vertical: 12),
          decoration: ShapeDecoration(shape: const StadiumBorder(), color: context.cs.secondaryContainer),
          child: Icon(icon, size: 36, color: context.cs.onSecondaryContainer),
        ),
      )),
      const SizedBox(height: 20),
      _title(context, title, subtitle),
      const SizedBox(height: 24),
      rows,
    ],
  );

  Widget _features(BuildContext context) => _info(context, 'Всё под рукой',
    'Расписание и записи об учёбе.', Icons.menu_book_rounded, GuideRows(hues: const [kHueBlue, kHueAmber, kHueRose], const [
      (Icons.calendar_month_rounded, 'Расписание', 'Расписание группы на любую дату. Загруженные дни доступны без интернета.'),
      (Icons.star_rounded, 'Отметки', 'Отметки по 10-балльной шкале и средний балл по каждому предмету.'),
      (Icons.event_busy_rounded, 'Пропуски', 'Пропуск одним нажатием на пару или сразу на весь день.'),
    ]));

  Widget _gestures(BuildContext context) => _info(context, 'Жесты',
    'Как открыть действия пары и сменить день.', Icons.swipe_rounded, const GestureGuide());

  Widget _group(BuildContext context, AppStore store) {
    final cs = context.cs;
    final has = store.hasGroup;
    final group = store.settings.group;
    return _fit([
      _title(context, 'Ваша группа', 'Выберите группу из списка на сайте колледжа или введите её номер.'),
      const SizedBox(height: 28),
      Appear(
        child: PressScale(
          scale: 0.99,
          child: Material(
            color: has ? cs.primaryContainer : cs.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(JournalLayout.cardRadius),
            clipBehavior: Clip.antiAlias,
            child: ArtCircles(
              color: has ? cs.primary : cs.secondary,
              child: InkWell(
                onTap: () {
                  Haptics.selection();
                  showGroupSheet(
                    context,
                    selected: group,
                    onSelected: (g) {
                      Haptics.selection();
                      store.setGroup(g);
                    },
                  );
                },
                child: Padding(
                  padding: const JournalInsets.all(20),
                  child: Row(children: [
                    const IconBox(icon: Icons.groups_rounded, size: 64, glyphSize: 38),
                    const SizedBox(width: 18),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(
                          has ? 'Группа $group' : 'Выбрать группу',
                          style: context.tt.headlineSmall?.copyWith(
                            color: has ? cs.onPrimaryContainer : cs.onSurface,
                            fontWeight: JournalType.heading,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          has ? 'Нажмите, чтобы сменить' : 'Нажмите, чтобы открыть список',
                          style: context.tt.bodyMedium?.copyWith(color: has ? cs.onPrimaryContainer.withValues(alpha: 0.85) : cs.onSurfaceVariant),
                        ),
                      ]),
                    ),
                    Icon(Icons.expand_more_rounded, color: has ? cs.onPrimaryContainer : cs.onSurfaceVariant),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 12),
      Appear(
        index: 2,
        child: PressScale(
          scale: 0.99,
          child: Material(
            color: cs.surfaceContainerLow,
            borderRadius: BorderRadius.circular(JournalLayout.cardRadius),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () {
                Haptics.selection();
                final next = kBellKeys.firstWhere(
                  (key) => !store.settings.confirmedBells.contains(key),
                  orElse: () => kBellWeek,
                );
                Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => BellsPage(setup: !store.onboarded, initialKey: next),
                ));
              },
              child: BadgeRow(
                tone: hueTone(context, kHueAmber),
                icon: Icons.notifications_active_rounded,
                title: 'Время пар',
                subtitle: 'Подтверждено ${store.settings.confirmedBells.length} из 3',
                trailing: store.bellsReady
                    ? Icon(Icons.check_circle_rounded, color: cs.primary)
                    : Icon(Icons.chevron_right_rounded, color: cs.onSurfaceVariant),
              ),
            ),
          ),
        ),
      ),
      Padding(
        padding: const JournalInsets.fromLTRB(12, 14, 12, 0),
        child: Text(
          'Выберите время для будней, субботы и сокращённого дня. Расписания можно изменить позже.',
          textAlign: TextAlign.center,
          style: context.tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
        ),
      ),
    ]);
  }

  Widget _settings(BuildContext context) {
    final store = StoreScope.of(context);
    final s = store.settings;
    return _fit([
      _title(context, 'Настройте под себя', 'Всё это можно изменить позже в настройках.'),
      const SizedBox(height: 20),
      const ThemeSelector(),
      const SizedBox(height: 10),
      const ThemeColorField(),
      const SizedBox(height: 14),
      SegmentCard(
        index: 0,
        count: 2,
        onTap: () => store.setHaptics(!s.haptics),
        child: SettingsTile(
          plain: true,
          icon: Icons.vibration_rounded,
          title: 'Виброотклик',
          subtitle: 'Лёгкая вибрация при нажатиях и отметках',
          trailing: SettingsSwitch(value: s.haptics, onChanged: store.setHaptics),
        ),
      ),
      SegmentCard(
        index: 1,
        count: 2,
        onTap: () {
          Haptics.selection();
          store.setAutoRefresh(!s.autoRefresh);
        },
        child: SettingsTile(
          plain: true,
          icon: Icons.sync_rounded,
          title: 'Автообновление',
          subtitle: 'Подгружать расписание при запуске',
          trailing: SettingsSwitch(value: s.autoRefresh, onChanged: store.setAutoRefresh),
        ),
      ),
    ]);
  }
}

// ───────────────────────── оформление ─────────────────────────

class _Backdrop extends StatelessWidget {
  const _Backdrop();

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    return CustomPaint(painter: _BellWaves(
      cs.primaryContainer.withValues(alpha: .46),
      cs.tertiaryContainer.withValues(alpha: .58),
      cs.secondaryContainer.withValues(alpha: .42),
    ));
  }
}

class _BellWaves extends CustomPainter {
  const _BellWaves(this.primary, this.accent, this.soft);
  final Color primary;
  final Color accent;

  /// Заливка большого мягкого круга внизу слева.
  final Color soft;

  @override
  void paint(Canvas canvas, Size size) {
    final unit = math.min(size.width, 640.0);
    final center = Offset(size.width - unit * .04, -unit * .18);
    canvas.drawCircle(Offset(-unit * .08, size.height + unit * .02), unit * .42, Paint()..color = soft);
    final paint = Paint()..style = PaintingStyle.stroke;
    for (var i = 0; i < 3; i++) {
      paint
        ..strokeWidth = unit * .05
        ..color = i == 1 ? accent : primary;
      canvas.drawCircle(center, unit * (.34 + i * .12), paint);
    }
    paint
      ..color = primary
      ..strokeWidth = unit * .035
      ..strokeCap = StrokeCap.round;
    final wave = Path()..moveTo(-unit * .06, size.height * .72);
    for (var i = 0; i < 3; i++) {
      wave.relativeQuadraticBezierTo(unit * .055, -unit * .1, unit * .11, 0);
      wave.relativeQuadraticBezierTo(unit * .055, unit * .1, unit * .11, 0);
    }
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, unit * .11, size.height));
    canvas.drawPath(wave, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BellWaves old) => old.primary != primary || old.accent != accent || old.soft != soft;
}

/// Круглое пятно-украшение.
class _Blob extends StatelessWidget {
  const _Blob({required this.color, required this.size});
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) =>
      Container(width: size, height: size, decoration: BoxDecoration(color: color, shape: BoxShape.circle));
}

/// Появление с пружинкой: фигура вырастает из 60 % и слегка перелетает. Играет один раз.
class _Pop extends StatelessWidget {
  const _Pop({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: context.reduceMotion ? 1 : 0.6, end: 1),
        duration: context.motion(Motion.ms(700)),
        curve: Motion.spring,
        builder: (context, v, child) => Transform.scale(scale: v, child: child),
        child: child,
      );
}

class _Dots extends StatelessWidget {
  const _Dots({required this.count, required this.index});
  final int count;
  final int index;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    return Semantics(
      label: 'Шаг ${index + 1} из $count',
      excludeSemantics: true,
      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (var i = 0; i < count; i++)
          AnimatedContainer(
            duration: context.motion(Motion.short),
            curve: Motion.standard,
            margin: const JournalInsets.symmetric(horizontal: 4),
            width: i == index ? 26 : 8,
            height: 8,
            decoration: BoxDecoration(
              color: i == index ? cs.primary : cs.outlineVariant,
              borderRadius: BorderRadius.circular(100),
            ),
          ),
      ]),
    );
  }
}

/// Колокольчик приветствия: после появления один раз «звонит» и затихает, по нажатию звонит снова.
class _BellSwing extends StatefulWidget {
  const _BellSwing({required this.active, required this.size, required this.color});
  final bool active;
  final double size;
  final Color color;

  @override
  State<_BellSwing> createState() => _BellSwingState();
}

class _BellSwingState extends State<_BellSwing> with SingleTickerProviderStateMixin {
  late final AnimationController _swing = AnimationController(vsync: this);
  Timer? _start;
  bool _introduced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_BellSwing oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    if (!widget.active || context.reduceMotion || Motion.off) {
      _start?.cancel();
      _swing.reset();
      return;
    }
    if (!_introduced) {
      _introduced = true;
      _start = Timer(Motion.ms(300), _play);
    }
  }

  void _play() {
    if (!mounted || !widget.active || context.reduceMotion || Motion.off) return;
    _swing.duration = Motion.ms(1250);
    _swing.forward(from: 0);
  }

  @override
  void dispose() {
    _start?.cancel();
    _swing.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget layer(String name) => Image.asset(
      'assets/icons/$name.png', height: widget.size, width: widget.size, color: widget.color,
      filterQuality: FilterQuality.medium, excludeFromSemantics: true,
    );
    final dome = layer('bell');
    final clapper = layer('clapper');
    return Semantics(
      button: true, label: 'Позвонить в колокольчик',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          Haptics.selection();
          _start?.cancel();
          _play();
        },
        child: AnimatedBuilder(
          animation: _swing,
          builder: (context, _) {
            final t = _swing.value;
            final amplitude = Motion.level == 1 ? .17 : .38;
            final angle = amplitude * math.sin(t * math.pi * 5) * (1 - t) * (1 - t);
            final lag = ((t - .05) / .95).clamp(0.0, 1.0);
            final response = amplitude * math.sin(lag * math.pi * 5) * (1 - lag) * (1 - lag);
            return Stack(alignment: Alignment.center, children: [
              Transform.rotate(angle: response, alignment: const Alignment(0, -.55), child: clapper),
              Transform.rotate(angle: angle, alignment: const Alignment(0, -.84), child: dome),
            ]);
          },
        ),
      ),
    );
  }
}
