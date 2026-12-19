import 'dart:math' as math;

import 'package:flutter/gestures.dart' show LongPressGestureRecognizer;
import 'package:material_ui/material_ui.dart';

import '../animation/scene.dart';
import '../../../core/dates.dart';
import '../../../core/haptics.dart';
import '../animation/motion.dart';
import '../animation/reveal.dart';
import '../foundation/journal_theme.dart';
import '../foundation/window_layout.dart';
import 'expressive.dart';
import 'fab_scope.dart';
import 'shapes.dart';

part 'page_layout.dart';
part 'badges.dart';
part 'grouped_cards.dart';

/// Время удержания карточки до срабатывания (отметка пропуска): короче системных 500 мс.
const Duration kQuickHold = Motion.quickHold;

/// Запас снизу под плавающую кнопку, чтобы она не закрывала последние элементы списка.
const double kFabClearance = 88;
