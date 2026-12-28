part of 'widgets.dart';

/// Ограничивает ширину содержимого на планшетах и учитывает боковые вырезы экрана.
class ContentFrame extends StatelessWidget {
  const ContentFrame({super.key, required this.child, this.maxWidth});
  final Widget child;
  final double? maxWidth;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    bottom: false,
    child: Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: maxWidth ?? (usesExpandedLandscape(context) ? 1120 : 840),
        ),
        child: child,
      ),
    ),
  );
}

/// Высота шапки страницы: у всех вкладок заголовок стоит на одном и том же месте — вверху.
const double kHeaderHeight = 72;
const double kCompactHeaderHeight = 56;

double pageToolbarHeight(BuildContext context) =>
    usesLandscapeLayout(context) ||
        hasCompactLandscapeHeight(MediaQuery.sizeOf(context))
    ? kCompactHeaderHeight
    : kHeaderHeight;

/// Заголовок страницы: крупное название и маленькая подпись под ним.
class PageTitle extends StatelessWidget {
  const PageTitle(this.title, {super.key, this.subtitle, this.maxLines = 1});
  final String title;
  final String? subtitle;
  final int maxLines;

  /// Однострочный текст шапки при нехватке места уменьшается, а не обрезается.
  static Widget _shrink(Widget text) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: AlignmentDirectional.centerStart,
    child: text,
  );

  @override
  Widget build(BuildContext context) {
    final tt = context.tt;
    // Длинное название (например, предмета) занимает до двух строк и берёт шрифт помельче, поэтому читается целиком.
    final long = maxLines > 1 && title.length > 26;
    final style = (long ? tt.headlineMedium : tt.headlineLarge)?.copyWith(
      fontWeight: JournalType.heading,
      height: maxLines > 1 ? 1.1 : null,
    );
    Widget labels([TextStyle? multilineStyle]) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        maxLines > 1
            ? Text(
                title,
                maxLines: maxLines,
                overflow: TextOverflow.ellipsis,
                style: multilineStyle ?? style,
              )
            : _shrink(Text(title, maxLines: 1, softWrap: false, style: style)),
        if (subtitle != null)
          _shrink(
            Text(
              subtitle!,
              maxLines: 1,
              softWrap: false,
              style: tt.bodyMedium?.copyWith(
                color: context.cs.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
    return NavigationTitleHandoff(
      child: Semantics(
        header: true,
        child: LayoutBuilder(
          builder: (context, constraints) {
            // Без переноса шапки под заголовок или соседнее действие:
            // крупный шрифт и две строки должны влезть и в короткую
            // панель при повороте устройства.
            if (!constraints.hasBoundedHeight || !constraints.hasBoundedWidth) {
              return labels();
            }
            var fittedStyle = style;
            if (maxLines > 1 &&
                style != null &&
                style.fontSize != null &&
                constraints.maxWidth > 0) {
              final painter = TextPainter(
                maxLines: maxLines,
                textDirection: Directionality.of(context),
                textScaler: MediaQuery.textScalerOf(context),
              );
              bool fits(double factor) {
                painter.text = TextSpan(
                  text: title,
                  style: style.copyWith(fontSize: style.fontSize! * factor),
                );
                painter.layout(maxWidth: constraints.maxWidth);
                return !painter.didExceedMaxLines;
              }

              try {
                if (!fits(1)) {
                  // Две строки сохраняем читаемыми. Полное название
                  // остаётся доступно при удержании и для VoiceOver.
                  var lower = 14 / style.fontSize!;
                  var upper = 1.0;
                  if (fits(lower)) {
                    for (var i = 0; i < 8; i++) {
                      final middle = (lower + upper) / 2;
                      if (fits(middle)) {
                        lower = middle;
                      } else {
                        upper = middle;
                      }
                    }
                  }
                  fittedStyle = style.copyWith(
                    fontSize: style.fontSize! * lower,
                  );
                }
              } finally {
                painter.dispose();
              }
            }
            final fitted = FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: constraints.maxWidth),
                child: labels(fittedStyle),
              ),
            );
            return maxLines > 1
                ? Tooltip(
                    message: title,
                    excludeFromSemantics: true,
                    child: fitted,
                  )
                : fitted;
          },
        ),
      ),
    );
  }
}

/// Шапка вложенного экрана (настройки, предмет): та же высота, шрифт и положение названия, что и у вкладок,
/// слева кнопка «Назад».
class SubHeader extends StatelessWidget {
  const SubHeader(
    this.title, {
    super.key,
    this.subtitle,
    this.maxLines = 1,
    this.actions,
  });
  final List<Widget>? actions;
  final String title;
  final String? subtitle;
  final int maxLines;

  @override
  Widget build(BuildContext context) => SliverAppBar(
    pinned: true,
    toolbarHeight: pageToolbarHeight(context),
    titleSpacing: 0,
    backgroundColor: context.cs.surface,
    title: ConstrainedBox(
      constraints: BoxConstraints(maxHeight: pageToolbarHeight(context) - 4),
      child: PageTitle(title, subtitle: subtitle, maxLines: maxLines),
    ),
    actions: actions,
  );
}

/// Непрозрачная шапка вложенного экрана отдельно от прокручиваемого
/// содержимого. Граница прокрутки мягко затухает, только когда за ней есть
/// строки. Поэтому при скролле заголовок не накрывает их жёстким слоем.
class SubPageScroll extends StatelessWidget {
  const SubPageScroll({
    super.key,
    required this.title,
    required this.slivers,
    this.subtitle,
    this.maxLines = 1,
    this.actions,
    this.contentMaxWidth,
  });

  final String title;
  final String? subtitle;
  final int maxLines;
  final List<Widget>? actions;
  final List<Widget> slivers;
  final double? contentMaxWidth;

  @override
  Widget build(BuildContext context) {
    final toolbar = pageToolbarHeight(context);
    return ContentFrame(
      maxWidth: contentMaxWidth,
      child: Column(
        children: [
          SizedBox(
            height: toolbar + MediaQuery.paddingOf(context).top,
            child: AppBar(
              toolbarHeight: toolbar,
              titleSpacing: 0,
              backgroundColor: context.cs.surface,
              surfaceTintColor: const Color(0x00000000),
              elevation: 0,
              scrolledUnderElevation: 0,
              title: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: toolbar - 4),
                child: PageTitle(title, subtitle: subtitle, maxLines: maxLines),
              ),
              actions: actions,
            ),
          ),
          Expanded(
            child: EdgeFade(
              extent: JournalLayout.space3,
              child: CustomScrollView(slivers: slivers),
            ),
          ),
        ],
      ),
    );
  }
}

/// Страница с закреплённой шапкой: название всегда в самом верху, при прокрутке шапка остаётся на месте.
class PageScroll extends StatelessWidget {
  const PageScroll({
    super.key,
    required this.header,
    required this.slivers,
    this.onRefresh,
    this.bottomGap,
  });
  final Widget header;
  final List<Widget> slivers;
  final Future<void> Function()? onRefresh;
  final double? bottomGap;

  @override
  Widget build(BuildContext context) {
    final view = CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        header,
        ...slivers,
        SliverToBoxAdapter(
          child: SizedBox(
            height:
                (bottomGap ??
                    (FabScope.of(context)
                        ? kFabClearance
                        : JournalLayout.sectionGap)) +
                (usesLandscapeLayout(context)
                    ? MediaQuery.paddingOf(context).bottom
                    : 0) +
                CoreChromeScope.bottomInsetOf(context),
          ),
        ),
      ],
    );
    return onRefresh == null
        ? view
        : RefreshIndicator(onRefresh: onRefresh!, child: view);
  }
}

class LargePage extends StatelessWidget {
  const LargePage({
    super.key,
    required this.title,
    required this.slivers,
    this.subtitle,
    this.actions = const [],
    this.onRefresh,
    this.bottomGap,
  });
  final String title;
  final String? subtitle;
  final List<Widget> slivers;
  final List<Widget> actions;
  final Future<void> Function()? onRefresh;

  /// Запас снизу: под плавающую кнопку нужен [kFabClearance], на страницах без кнопки достаточно небольшого.
  final double? bottomGap;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final chrome = CoreChromeScope.topModeOf(context);
    final view = PageScroll(
      bottomGap: bottomGap,
      onRefresh: onRefresh,
      header: SliverAppBar(
        pinned: true,
        toolbarHeight: pageToolbarHeight(context),
        titleSpacing: JournalLayout.gutter,
        backgroundColor: const Color(0x00000000),
        surfaceTintColor: const Color(0x00000000),
        elevation: 0,
        scrolledUnderElevation: 0,
        flexibleSpace: MatteChrome(
          mode: chrome,
          color: cs.surface,
          child: const SizedBox.expand(),
        ),
        title: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: pageToolbarHeight(context) - 4,
          ),
          child: PageTitle(title, subtitle: subtitle),
        ),
        actions: actions,
      ),
      slivers: slivers,
    );
    return ContentFrame(child: view);
  }
}

/// Горизонтальные поля списка.
class Inset extends StatelessWidget {
  const Inset({super.key, required this.children, this.top = 0});
  final List<Widget> children;
  final double top;

  @override
  Widget build(BuildContext context) => SliverPadding(
    padding: JournalInsets.fromLTRB(16, top, 16, 0),
    sliver: SliverList.list(children: children),
  );
}

class SectionHeader extends StatelessWidget {
  const SectionHeader(
    this.text, {
    super.key,
    this.trailing,
    this.top = 24,
    this.trailingColor,
    this.onTap,
  });
  final String text;
  final String? trailing;
  final double top;
  final Color? trailingColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final label = Text(
      text,
      style: context.tt.titleSmall?.copyWith(
        color: context.cs.primary,
        fontWeight: JournalType.emphasis,
      ),
    );
    final row = Semantics(
      header: true,
      child: Padding(
        padding: JournalInsets.fromLTRB(4, top, 4, 8),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 4,
          children: [
            label,
            if (trailing != null)
              MotionChange(
                value: trailing,
                role: MotionRole.detail,
                child: Text(
                  trailing!,
                  style: context.tt.labelLarge?.copyWith(
                    color: trailingColor ?? context.cs.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    return onTap == null
        ? row
        : InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(12),
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: JournalLayout.touchTarget,
              ),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                heightFactor: 1,
                child: SizedBox(
                  width: double.infinity,
                  child: PressScale(child: row),
                ),
              ),
            ),
          );
  }
}
