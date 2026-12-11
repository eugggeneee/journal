import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../kit/foundation/journal_theme.dart';
import 'tour_anchor.dart';
import 'tour_controller.dart';
import 'tour_steps.dart';

/// Панель тура занимает своё место над навигацией, не перекрывая экран.
class TourOverlay extends StatelessWidget {
  const TourOverlay({super.key, required this.controller});
  final TourController controller;

  @override
  Widget build(BuildContext context) {
    final step = controller.step;
    final busy = controller.busy;
    final done = controller.practiced;
    final count = '${controller.index + 1} из ${controller.count}';
    final cs = context.cs;
    final tt = context.tt;
    final body = busy || step == null ? 'Ищем нужный элемент…' : step.body;
    final title = busy || step == null ? 'Тур по Journal' : step.title;
    final announcement =
        '$count. $title. $body${done ? ' Действие выполнено.' : ''}';
    final compact = MediaQuery.sizeOf(context).height < 420;
    final bodyMax = math.max(
      48.0,
      math.min(112.0, MediaQuery.sizeOf(context).height * .18),
    );

    final instruction = Semantics(
      key: busy || step == null ? null : ValueKey('tour-${step.target.id}'),
      liveRegion: true,
      label: announcement,
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: bodyMax),
        child: SingleChildScrollView(
          primary: false,
          padding: const EdgeInsetsDirectional.fromSTEB(0, 1, 0, 1),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '$count  ·  ',
                      style: tt.labelMedium?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    TextSpan(text: title),
                  ],
                ),
                style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
              Text(
                body,
                style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );

    final controls = Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        IconButton(
          key: const ValueKey('tour-back'),
          tooltip: 'Назад в туре',
          onPressed: busy || controller.index == 0 ? null : controller.back,
          icon: const Icon(Icons.arrow_back_rounded, size: 20),
        ),
        if (done)
          const Padding(
            padding: EdgeInsetsDirectional.only(start: 2),
            child: Icon(Icons.check_rounded, size: 18),
          ),
        TextButton(
          key: const ValueKey('tour-next'),
          style: TextButton.styleFrom(
            padding: const JournalInsets.symmetric(horizontal: 12, vertical: 8),
            minimumSize: const Size(48, 48),
          ),
          onPressed: busy ? null : controller.next,
          child: Text(
            controller.isLast
                ? 'Готово'
                : done
                ? 'Далее'
                : 'Пропустить',
          ),
        ),
        IconButton(
          key: const ValueKey('tour-close'),
          tooltip: 'Закрыть тур',
          onPressed: controller.close,
          icon: const Icon(Icons.close_rounded, size: 20),
        ),
      ],
    );

    return ColoredBox(
      color: cs.surfaceContainer,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: cs.outlineVariant)),
        ),
        child: SafeArea(
          top: false,
          bottom: false,
          child: Align(
            heightFactor: 1,
            alignment: Alignment.center,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: LayoutBuilder(
                builder: (context, box) {
                  if (compact && box.maxWidth >= 500) {
                    return Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        16,
                        4,
                        8,
                        4,
                      ),
                      child: Row(
                        children: [
                          Expanded(child: instruction),
                          const SizedBox(width: 8),
                          controls,
                        ],
                      ),
                    );
                  }
                  return Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(16, 6, 8, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        instruction,
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: controls,
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Единственная подсветка: тонкий контур реальной цели, без затемнения,
/// пульса, перехвата касаний, копий экрана или демонстрационного пальца.
class TourHighlight extends StatefulWidget {
  const TourHighlight({super.key, required this.target, required this.anchors});

  final TourTarget? target;
  final TourAnchors anchors;

  @override
  State<TourHighlight> createState() => _TourHighlightState();
}

class _TourHighlightState extends State<TourHighlight> {
  final _surface = GlobalKey();
  TourTarget? _measured;
  Rect? _bounds;
  Path? _path;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(_track);
  }

  void _track(Duration _) {
    if (!mounted) return;
    final target = widget.target;
    final surface = _surface.currentContext?.findRenderObject();
    final rect = target != null && surface is RenderBox && surface.hasSize
        ? widget.anchors.rectFor(target, surface)
        : null;
    if (_measured != target || _bounds != rect) {
      final contour = rect == null
          ? null
          : widget.anchors.contourFor(target!, surface! as RenderBox);
      setState(() {
        _measured = target;
        _bounds = rect;
        _path =
            contour?.path ??
            (rect == null
                ? null
                : (Path()..addRRect(
                    RRect.fromRectAndRadius(
                      rect.deflate(2),
                      const Radius.circular(12),
                    ),
                  )));
      });
    }
    // Измеряем только во время реальных кадров (скролл, поворот, смена темы).
    WidgetsBinding.instance.addPostFrameCallback(_track);
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: CustomPaint(
        key: _surface,
        painter: _GuideOutline(
          path: _measured == widget.target ? _path : null,
          primary: context.cs.primary,
          surface: context.cs.surface,
        ),
      ),
    ),
  );
}

class _GuideOutline extends CustomPainter {
  const _GuideOutline({
    required this.path,
    required this.primary,
    required this.surface,
  });
  final Path? path;
  final Color primary, surface;

  @override
  void paint(Canvas canvas, Size size) {
    if (path case final shape?) {
      canvas.save();
      canvas.clipRect(Offset.zero & size);
      canvas.drawPath(
        shape,
        Paint()
          ..color = surface
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4,
      );
      canvas.drawPath(
        shape,
        Paint()
          ..color = primary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_GuideOutline old) =>
      old.path != path || old.primary != primary || old.surface != surface;
}
