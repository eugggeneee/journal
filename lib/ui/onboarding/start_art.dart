import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/haptics.dart';
import '../kit/animation/motion.dart';
import '../kit/animation/physical_motion.dart';
import '../kit/foundation/journal_theme.dart';

enum StartScene { welcome, features, schedule, records, group, appearance }

/// Фигуры разложены по одной сетке 400 × 400. Масштабируется вся композиция,
/// чтобы центр и взаимное положение фигур не менялись с размером окна.
class StartArt extends StatefulWidget {
  const StartArt({
    super.key,
    required this.scene,
    required this.active,
    this.onOpenPalette,
  });

  final StartScene scene;
  final bool active;
  final VoidCallback? onOpenPalette;

  @override
  State<StartArt> createState() => _StartArtState();
}

class _StartArtState extends State<StartArt>
    with SingleTickerProviderStateMixin {
  static const _side = 400.0;

  // Иллюстративные краски из спецификации, не роли интерфейса. В обеих темах
  // сохраняем тот же чистый пастельный цвет; контуры и превью берут роли темы.
  static const _blue = Color(0xFFCCD4F6);
  static const _pink = Color(0xFFFFD7F3);
  static const _mint = Color(0xFF9EF2E4);
  static const _sun = Color(0xFFFFDF9E);
  static const _rose = Color(0xFFFFDAD5);
  static const _lilac = Color(0xFFE1DEFF);
  static const _sky = Color(0xFFC9E6FF);
  static const _peach = Color(0xFFFFDCC2);
  static const _ink = Color(0xFF1A2245);
  static const _night = Color(0xFF3F4A8A);
  // Более мягкий индиго именно для колокольчика, с контрастом к _blue.
  static const _bellBody = Color(0xFF56659A);
  static const _bellDetail = Color(0xFF6573A2);
  static const _bellBodyDark = Color(0xFF4E5D91);
  static const _bellDetailDark = Color(0xFF5D6B9A);
  static const _moon = Color(0xFFF2EEFF);
  static const _center = Offset(200, 200);

  late final _entry = AnimationController(vsync: this, value: 1);
  bool _played = false;
  Duration _flightSpan = Duration.zero;
  Duration _flightStagger = Duration.zero;
  Curve _flightCurve = Motion.spatial;
  double _flightSoftness = 0;
  static final _softForm = MaterialShapeBorder(shape: MaterialShapes.circle);

  bool get _animate =>
      widget.active &&
      TickerMode.valuesOf(context).enabled &&
      !context.reduceMotion &&
      !MediaQuery.accessibleNavigationOf(context);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncMotion();
  }

  @override
  void didUpdateWidget(covariant StartArt oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncMotion();
  }

  void _syncMotion() {
    if (!widget.active) _played = false;
    if (!_animate) {
      if (widget.active) _played = true;
      _entry.value = 1;
    } else if (!_played) {
      _played = true;
      _flightSpan = Motion.long;
      _flightStagger = Motion.stagger;
      _flightCurve = MotionPolicy.levelOf(context) == 0
          ? Motion.unfurl
          : Motion.standard;
      _flightSoftness = MotionPolicy.levelOf(context) == 0 ? .68 : 0;
      _entry.duration = _flightSpan + _flightStagger * 8;
      _entry.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _entry.dispose();
    super.dispose();
  }

  ShapeBorder get _cookie4 =>
      MaterialShapeBorder(shape: MaterialShapes.cookie4Sided);
  ShapeBorder get _cookie6 =>
      MaterialShapeBorder(shape: MaterialShapes.cookie6Sided);
  ShapeBorder get _cookie7 =>
      MaterialShapeBorder(shape: MaterialShapes.cookie7Sided);
  ShapeBorder get _cookie9 =>
      MaterialShapeBorder(shape: MaterialShapes.cookie9Sided);
  ShapeBorder get _cookie12 =>
      MaterialShapeBorder(shape: MaterialShapes.cookie12Sided);
  ShapeBorder get _flower => MaterialShapeBorder(shape: MaterialShapes.flower);
  ShapeBorder get _clover =>
      MaterialShapeBorder(shape: MaterialShapes.clover4Leaf);

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.contain,
    child: RepaintBoundary(
      child: SizedBox.square(
        dimension: _side,
        child: Stack(
          children: switch (widget.scene) {
            StartScene.welcome => _welcome(),
            StartScene.features => _features(),
            StartScene.group => _group(),
            StartScene.appearance => _appearance(),
            StartScene.schedule => _schedule(),
            StartScene.records => _records(),
          },
        ),
      ),
    ),
  );

  Widget _place({
    required Offset center,
    required double size,
    int order = 0,
    bool floats = false,
    Widget? child,
    ShapeBorder? form,
    Color? fill,
    Color? edge,
    double edgeWidth = 0,
  }) => Positioned(
    left: center.dx - size / 2,
    top: center.dy - size / 2,
    width: size,
    height: size,
    child: AnimatedBuilder(
      animation: _entry,
      child: child,
      builder: (context, staticChild) {
        final settled = !_animate || _entry.isCompleted;
        final duration = _entry.duration?.inMicroseconds ?? 0;
        final offset = order * _flightStagger.inMicroseconds;
        final t = settled || _flightSpan == Duration.zero
            ? 1.0
            : ((_entry.value * duration - offset) / _flightSpan.inMicroseconds)
                  .clamp(0.0, 1.0);
        final progress = _flightCurve.transform(t);
        final scale = .86 + .14 * progress;
        // The contour unfolds from the same stroke as the orbit. Its clock
        // belongs to the scene: reversing/reducing motion cannot leave a
        // second spring running on an offstage illustration.
        final rest = 1 - t;
        final softness = _flightSoftness * rest * rest * rest * (1 + 3 * t);
        final contour = form is MaterialShapeBorder && softness > 0
            ? ShapeBorder.lerp(form, _softForm, softness)!
            : form;
        final artwork = contour == null
            ? staticChild
            : CustomPaint(
                painter: _FormPaint(
                  contour,
                  fill: fill,
                  edge: edge!,
                  edgeWidth: edgeWidth,
                ),
                child: staticChild,
              );
        // Орбитальные формы приходят к своему месту одновременно с
        // масштабом и больше не требуют кадров после появления экрана.
        final remaining = 1 - progress;
        final direction = center - _center;
        final drift = floats
            ? direction * (-.18 * remaining) +
                  Offset(-direction.dy, direction.dx) *
                      (.10 * _flightSoftness * t * 4 * rest * rest)
            : Offset.zero;
        final arc = floats ? 16 * t * t * rest * rest * _flightSoftness : 0.0;
        final turn = center.dx < _center.dx ? -1 : 1;
        return Transform.translate(
          offset: drift,
          child: Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..rotateZ(turn * arc * .32)
              ..scaleByDouble(scale - .13 * arc, scale + .11 * arc, 1, 1),
            child: artwork,
          ),
        );
      },
    ),
  );

  Widget _badge({
    required Offset at,
    required double diameter,
    required ShapeBorder shape,
    required Color color,
    int order = 0,
    double border = 0,
    bool floats = true,
    IconData? icon,
    double? iconSize,
    Widget? child,
  }) => _place(
    center: at,
    size: diameter,
    order: order,
    floats: floats,
    form: shape,
    fill: color,
    edge: context.cs.surface,
    edgeWidth: border,
    child: Center(
      child:
          child ??
          (icon == null ? null : Icon(icon, size: iconSize, color: _ink)),
    ),
  );

  Widget _outline(
    Offset at,
    double diameter,
    ShapeBorder shape,
    double alpha,
  ) => _place(
    center: at,
    size: diameter,
    form: shape,
    edge: context.cs.primary.withValues(alpha: alpha),
    edgeWidth: 2,
  );

  Offset _orbit(double radius, double degrees) {
    final a = degrees * math.pi / 180;
    return _center + Offset(radius * math.cos(a), radius * math.sin(a));
  }

  Widget _spark(Offset at, double size, Color color, {int order = 3}) => _place(
    center: at,
    size: size,
    order: order,
    floats: true,
    child: CustomPaint(painter: _SparkPaint(color)),
  );

  List<Widget> _welcome() => [
    _outline(_center, 374, _cookie9, .20),
    _outline(_center, 338, _cookie9, .34),
    _badge(
      at: _center,
      diameter: 296,
      shape: _cookie9,
      color: _blue,
      floats: false,
      child: _BrandBell(
        active: widget.active,
        color: context.isDark ? _bellBodyDark : _bellBody,
        detail: context.isDark ? _bellDetailDark : _bellDetail,
      ),
    ),
    _badge(
      at: const Offset(65, 91),
      diameter: 57,
      shape: _clover,
      color: _pink,
      order: 1,
    ),
    _badge(
      at: const Offset(334, 98),
      diameter: 42,
      shape: _cookie6,
      color: _sun,
      order: 2,
    ),
    _outline(const Offset(67, 321), 42, _cookie4, .50),
    _badge(
      at: const Offset(340, 316),
      diameter: 32,
      shape: _cookie7,
      color: _mint,
      order: 3,
    ),
    _spark(const Offset(302, 266), 25, _night),
    _spark(const Offset(109, 172), 13, _night, order: 4),
  ];

  List<Widget> _features() {
    const left = Offset(161, 190);
    return [
      _outline(left, 220, _cookie12, .34),
      _badge(
        at: left,
        diameter: 196,
        shape: _cookie12,
        color: _blue,
        border: 6,
        icon: Icons.calendar_today_outlined,
        iconSize: 78,
        floats: false,
      ),
      _badge(
        at: const Offset(294, 106),
        diameter: 122,
        shape: _flower,
        color: _pink,
        border: 6,
        icon: Icons.star_outline_rounded,
        iconSize: 58,
        order: 1,
      ),
      _badge(
        at: const Offset(284, 266),
        diameter: 122,
        shape: _clover,
        color: _mint,
        border: 6,
        icon: Icons.event_busy_outlined,
        iconSize: 54,
        order: 2,
      ),
      _spark(const Offset(82, 89), 21, _sun),
      _spark(const Offset(364, 197), 16, _sun),
      _outline(const Offset(73, 276), 31, _cookie6, .45),
      _badge(
        at: const Offset(122, 328),
        diameter: 16,
        shape: const CircleBorder(),
        color: _pink,
        order: 4,
      ),
    ];
  }

  List<Widget> _group() => [
    _outline(_center, 300, const CircleBorder(), .24),
    _outline(_center, 217, _cookie9, .44),
    _badge(
      at: _center,
      diameter: 190,
      shape: _cookie9,
      color: _blue,
      icon: Icons.groups_outlined,
      iconSize: 96,
      floats: false,
    ),
    _badge(
      at: _orbit(150, 201),
      diameter: 54,
      shape: _flower,
      color: _pink,
      order: 1,
    ),
    _badge(
      at: _orbit(150, 269),
      diameter: 47,
      shape: _cookie6,
      color: _mint,
      order: 2,
    ),
    _badge(
      at: _orbit(150, 331),
      diameter: 52,
      shape: _clover,
      color: _sun,
      order: 3,
    ),
    _badge(
      at: _orbit(150, 103),
      diameter: 45,
      shape: _cookie4,
      color: _rose,
      order: 4,
    ),
    _badge(
      at: _orbit(150, 155),
      diameter: 37,
      shape: _cookie7,
      color: _sky,
      order: 5,
    ),
    _badge(
      at: _orbit(150, 38),
      diameter: 74,
      shape: _cookie12,
      color: _sun,
      border: 6,
      icon: Icons.notifications_none_rounded,
      iconSize: 34,
      order: 6,
    ),
  ];

  List<Widget> _appearance() {
    final colors = [_lilac, _peach, _blue, _pink, _mint, _sun, _rose, _sky];
    final shapes = [
      _cookie6,
      _flower,
      _cookie9,
      _clover,
      _cookie7,
      _cookie4,
      _cookie12,
      _flower,
    ];
    return [
      _outline(_center, 272, const CircleBorder(), .28),
      for (var i = 0; i < colors.length; i++)
        _badge(
          at: _orbit(136, -90 + 45.0 * i),
          diameter: i.isEven ? 51 : 43,
          shape: shapes[i],
          color: colors[i],
          border: 6,
          order: i + 1,
        ),
      _place(
        center: _center,
        size: 200,
        child: Semantics(
          button: true,
          label: 'Выбрать цвет темы',
          excludeSemantics: true,
          onTap: widget.onOpenPalette,
          child: GestureDetector(
            onTap: widget.onOpenPalette,
            excludeFromSemantics: true,
            child: const _ThemeArtwork(),
          ),
        ),
      ),
    ];
  }

  List<Widget> _schedule() => [
    _outline(const Offset(184, 190), 300, _cookie12, .29),
    _badge(
      at: const Offset(168, 186),
      diameter: 244,
      shape: _cookie12,
      color: _blue,
      floats: false,
      child: const _StartCalendar(),
    ),
    _badge(
      at: const Offset(300, 240),
      diameter: 132,
      shape: _clover,
      color: _mint,
      border: 8,
      icon: Icons.schedule_rounded,
      iconSize: 64,
      order: 1,
    ),
    _badge(
      at: const Offset(305, 96),
      diameter: 62,
      shape: _cookie7,
      color: _sun,
      icon: Icons.swipe_rounded,
      iconSize: 32,
      order: 2,
    ),
    _spark(const Offset(52, 282), 42, _pink),
    _spark(const Offset(222, 332), 23, _sun),
  ];

  List<Widget> _records() => [
    _outline(const Offset(214, 199), 294, _flower, .29),
    _badge(
      at: const Offset(223, 195),
      diameter: 248,
      shape: _flower,
      color: _pink,
      floats: false,
      child: const _StartRecord(),
    ),
    _badge(
      at: const Offset(101, 260),
      diameter: 129,
      shape: _cookie7,
      color: _blue,
      border: 8,
      icon: Icons.star_outline_rounded,
      iconSize: 59,
      order: 1,
    ),
    _badge(
      at: const Offset(321, 291),
      diameter: 79,
      shape: _clover,
      color: _mint,
      border: 6,
      icon: Icons.bookmark_add_outlined,
      iconSize: 36,
      order: 2,
    ),
    _spark(const Offset(107, 92), 41, _sun),
    _spark(const Offset(338, 126), 26, _blue),
  ];
}

/// Абстрактный фрагмент ленты дат и пары, а не макет кнопок.
class _StartCalendar extends StatelessWidget {
  const _StartCalendar();

  @override
  Widget build(BuildContext context) {
    const ink = _StartArtState._ink;
    return SizedBox(
      width: 140,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.calendar_today_outlined, size: 33, color: ink),
          const SizedBox(height: 15),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (var i = 0; i < 5; i++)
                _ArtworkLine(
                  22,
                  i == 2 ? 40 : 32,
                  ink.withValues(alpha: i == 2 ? .82 : .19),
                ),
            ],
          ),
          const SizedBox(height: 12),
          _ArtworkLine(144, 16, ink.withValues(alpha: .50)),
          const SizedBox(height: 8),
          _ArtworkLine(96, 8, ink.withValues(alpha: .34)),
        ],
      ),
    );
  }
}

class _StartRecord extends StatelessWidget {
  const _StartRecord();

  @override
  Widget build(BuildContext context) {
    const ink = _StartArtState._ink;
    return SizedBox(
      width: 132,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.edit_note_rounded, size: 51, color: ink),
          const SizedBox(height: 8),
          for (var i = 0; i < 3; i++)
            Padding(
              padding: const JournalInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Icon(
                    i == 1
                        ? Icons.radio_button_unchecked_rounded
                        : Icons.check_circle_outline_rounded,
                    size: 22,
                    color: ink,
                  ),
                  const SizedBox(width: 8),
                  _ArtworkLine(
                    88 - 9.0 * i,
                    9,
                    ink.withValues(alpha: .55 - .12 * i),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _ArtworkLine extends StatelessWidget {
  const _ArtworkLine(this.width, this.height, this.color);
  final double width;
  final double height;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: height,
    child: DecoratedBox(
      decoration: ShapeDecoration(shape: const StadiumBorder(), color: color),
    ),
  );
}

class _FormPaint extends CustomPainter {
  const _FormPaint(
    this.shape, {
    this.fill,
    required this.edge,
    required this.edgeWidth,
  });
  final ShapeBorder shape;
  final Color? fill;
  final Color edge;
  final double edgeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final path = shape.getOuterPath(Offset.zero & size);
    if (edgeWidth > 0) {
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = fill == null ? edgeWidth : edgeWidth * 2
          ..color = edge,
      );
    }
    if (fill case final color?) canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_FormPaint oldDelegate) =>
      oldDelegate.shape != shape ||
      oldDelegate.fill != fill ||
      oldDelegate.edge != edge ||
      oldDelegate.edgeWidth != edgeWidth;
}

class _SparkPaint extends CustomPainter {
  const _SparkPaint(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2;
    final s = r * .28;
    final path = Path()
      ..moveTo(r, 0)
      ..quadraticBezierTo(r + s, r - s, 2 * r, r)
      ..quadraticBezierTo(r + s, r + s, r, 2 * r)
      ..quadraticBezierTo(r - s, r + s, 0, r)
      ..quadraticBezierTo(r - s, r - s, r, 0)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_SparkPaint oldDelegate) => oldDelegate.color != color;
}

/// Половинки повторяют язык карточек приложения: шапка, карточка дня,
/// шкала, плитки и таб. Выбранные цвета переносятся на превью сразу.
class _ThemeArtwork extends StatelessWidget {
  const _ThemeArtwork();

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final dark = cs.brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: cs.surface, width: 6),
      ),
      child: Padding(
        padding: const JournalInsets.all(6),
        child: ClipOval(
          child: Row(
            children: [
              Expanded(
                child: _preview(context, darkSide: false, selected: !dark),
              ),
              Expanded(
                child: _preview(context, darkSide: true, selected: dark),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _preview(
    BuildContext context, {
    required bool selected,
    required bool darkSide,
  }) {
    final cs = context.cs;
    final bg = darkSide ? _StartArtState._night : _StartArtState._sun;
    final fg = darkSide ? _StartArtState._moon : _StartArtState._ink;
    final headline = selected ? cs.primary : fg;
    final hero = selected
        ? cs.primaryContainer
        : Color.alphaBlend(fg.withValues(alpha: .18), bg);
    Widget line(double width, Color color, {double height = 4}) => Container(
      width: width,
      height: height,
      decoration: ShapeDecoration(color: color, shape: const StadiumBorder()),
    );
    return ColoredBox(
      color: bg,
      child: Padding(
        padding: const JournalInsets.symmetric(horizontal: 10),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              darkSide ? Icons.dark_mode_outlined : Icons.light_mode_outlined,
              size: 24,
              color: fg,
            ),
            const SizedBox(height: 9),
            Container(
              width: double.infinity,
              height: 49,
              padding: const JournalInsets.all(8),
              decoration: BoxDecoration(
                color: hero,
                borderRadius: BorderRadius.circular(15),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  line(21, headline, height: 7),
                  const Spacer(),
                  line(45, headline.withValues(alpha: .65)),
                ],
              ),
            ),
            const SizedBox(height: 5),
            for (var i = 0; i < 2; i++) ...[
              Container(
                width: double.infinity,
                height: 16,
                padding: const JournalInsets.symmetric(horizontal: 7),
                decoration: BoxDecoration(
                  color: selected
                      ? cs.surfaceContainer
                      : Color.alphaBlend(fg.withValues(alpha: .11), bg),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  children: [
                    line(6, headline, height: 6),
                    const SizedBox(width: 5),
                    Flexible(
                      child: line(
                        i == 0 ? 29 : 23,
                        headline.withValues(alpha: .58),
                        height: 3,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 3),
            ],
            const SizedBox(height: 3),
            // Fixed artwork slot; the little navigation indicator reflects
            // the selected half without moving either page or its controls.
            Center(
              child: SizedBox(
                width: 28,
                height: 4,
                child: MotionValue(
                  target: selected ? 22 : 9,
                  speed: MotionSpeed.fast,
                  builder: (context, width, _) => Center(
                    child: line(width.clamp(6.0, 27.0), fg, height: 4),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Фирменный колокольчик Journal, без плитки лаунчера. Вектор рисуется
/// в первом кадре без ожидания загрузки растра и чёток при любом масштабе.
class _BrandBell extends StatefulWidget {
  const _BrandBell({
    required this.active,
    required this.color,
    required this.detail,
  });
  final bool active;
  final Color color;
  final Color detail;

  @override
  State<_BrandBell> createState() => _BrandBellState();
}

class _BrandBellState extends State<_BrandBell>
    with SingleTickerProviderStateMixin {
  late final _swing = AnimationController.unbounded(vsync: this, value: 0);
  bool get _enabled =>
      widget.active &&
      !context.reduceMotion &&
      !MediaQuery.accessibleNavigationOf(context) &&
      TickerMode.valuesOf(context).enabled;
  static final _expressive = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 280,
    ratio: .42,
  );
  static final _calm = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 360,
    ratio: .82,
  );

  void _rest() {
    if (_swing.isAnimating || _swing.value != 0) _swing.value = 0;
  }

  void _ring() {
    if (!widget.active) return;
    Haptics.selection();
    if (!_enabled) return;
    final calm = Motion.level == 1;
    // Повторный удар сообщает колокольчику импульс, а не сбрасывает угол
    // в ноль. Ограничиваем энергию серии быстрых нажатий.
    final v = _swing.velocity;
    final impulse = calm ? 1.65 : 3.3;
    final speed = (v + (v < 0 ? -impulse : impulse)).clamp(-4.1, 4.1);
    _swing.animateWith(
      SpringSimulation(
        calm ? _calm : _expressive,
        _swing.value,
        0,
        speed,
        tolerance: const Tolerance(distance: .00035, velocity: .003),
        snapToEnd: true,
      ),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_enabled) _rest();
  }

  @override
  void didUpdateWidget(covariant _BrandBell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_enabled) _rest();
  }

  @override
  void dispose() {
    _swing.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 156,
    child: Semantics(
      button: true,
      label: 'Позвонить в колокольчик',
      onTap: _ring,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: _ring,
        child: AnimatedBuilder(
          animation: _swing,
          builder: (_, child) {
            return Transform.rotate(
              alignment: const Alignment(0, -.62),
              transformHitTests: false,
              angle: _swing.value,
              child: child,
            );
          },
          child: CustomPaint(painter: _BellPaint(widget.color, widget.detail)),
        ),
      ),
    ),
  );
}

/// Три оригинальных контура из assets/icons/bell.svg; размер и цвета
/// выбирает иллюстрация, исходник значка приложения остаётся неизменным.
class _BellPaint extends CustomPainter {
  const _BellPaint(this.body, this.detail);
  final Color body;
  final Color detail;

  static final _dome = Path()
    ..moveTo(469, 249)
    ..cubicTo(473, 191, 550, 191, 555, 249)
    ..cubicTo(647, 269, 700, 341, 702, 433)
    ..cubicTo(706, 536, 720, 590, 763, 640)
    ..quadraticBezierTo(786, 676, 748, 700)
    ..quadraticBezierTo(516, 643, 276, 700)
    ..quadraticBezierTo(238, 676, 261, 640)
    ..cubicTo(305, 584, 320, 528, 322, 433)
    ..cubicTo(324, 342, 377, 269, 469, 249)
    ..close();
  static final _lip = Path()
    ..moveTo(253, 655)
    ..cubicTo(375, 593, 641, 590, 771, 655)
    ..cubicTo(773, 683, 758, 711, 730, 710)
    ..cubicTo(592, 681, 427, 681, 294, 710)
    ..cubicTo(269, 710, 251, 684, 253, 655)
    ..close();
  static final _clapper = Path()
    ..moveTo(448, 738)
    ..quadraticBezierTo(512, 730, 576, 738)
    ..cubicTo(573, 827, 451, 827, 448, 738)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(size.shortestSide / 636);
    canvas.translate(-512, -505);
    final paint = Paint()..color = body;
    canvas.drawPath(_dome, paint);
    paint.color = detail;
    canvas.drawPath(_lip, paint);
    canvas.drawPath(_clapper, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BellPaint oldDelegate) =>
      oldDelegate.body != body || oldDelegate.detail != detail;
}
