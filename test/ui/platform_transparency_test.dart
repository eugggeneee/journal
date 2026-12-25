import 'dart:async';

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/ui/kit/foundation/platform_transparency.dart';
import 'package:material_ui/material_ui.dart';

class _Readout extends StatelessWidget {
  const _Readout();

  @override
  Widget build(BuildContext context) =>
      Text(PlatformTransparency.reduceOf(context) ? 'opaque' : 'matte allowed');
}

const _app = MaterialApp(home: PlatformTransparency(child: _Readout()));

Future<void> _nativeChange(WidgetTester tester, Object? reduced) async {
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    PlatformTransparency.channel.name,
    const StandardMethodCodec().encodeMethodCall(
      MethodCall('changed', reduced),
    ),
    (_) {},
  );
  await tester.pump();
}

void main() {
  testWidgets('iOS: native Reduce Transparency overrides live, fail closed', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final messenger = tester.binding.defaultBinaryMessenger;
    var current = false;
    messenger.setMockMethodCallHandler(PlatformTransparency.channel, (
      call,
    ) async {
      expect(call.method, 'get');
      return current;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        PlatformTransparency.channel,
        null,
      ),
    );
    await tester.pumpWidget(_app);
    await tester.pumpAndSettle();
    expect(find.text('matte allowed'), findsOneWidget);
    await _nativeChange(tester, true);
    expect(find.text('opaque'), findsOneWidget);
    await _nativeChange(tester, false);
    expect(find.text('matte allowed'), findsOneWidget);
    await _nativeChange(tester, 'invalid');
    expect(find.text('opaque'), findsOneWidget);

    current = false;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('matte allowed'), findsOneWidget);

    current = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('opaque'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  testWidgets('iOS: late reads never undo new accessibility events', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final messenger = tester.binding.defaultBinaryMessenger;
    final stale = Completer<bool>();
    messenger.setMockMethodCallHandler(
      PlatformTransparency.channel,
      (_) => stale.future,
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        PlatformTransparency.channel,
        null,
      ),
    );
    await tester.pumpWidget(_app);
    expect(find.text('opaque'), findsOneWidget);
    await _nativeChange(tester, true);
    stale.complete(false);
    await tester.pumpAndSettle();
    expect(find.text('opaque'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('missing UIKit bridge is opaque; Android never queries it', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    var calls = 0;
    messenger.setMockMethodCallHandler(PlatformTransparency.channel, (_) async {
      calls++;
      throw MissingPluginException();
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        PlatformTransparency.channel,
        null,
      ),
    );
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await tester.pumpWidget(_app);
    await tester.pumpAndSettle();
    expect(find.text('opaque'), findsOneWidget);
    expect(calls, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await tester.pumpWidget(_app);
    await tester.pumpAndSettle();
    expect(find.text('matte allowed'), findsOneWidget);
    expect(calls, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
