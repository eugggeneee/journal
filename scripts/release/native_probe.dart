// CI-only entry point. Never linked into the published default entry point.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/main.dart' as journal;
import 'package:shared_preferences/shared_preferences.dart';

const _channel = MethodChannel('eugggeneee.journal/tracking');

void require(bool ok, String what) {
  if (!ok) throw StateError(what);
}

Future<T?> call<T>(String method, [Map<String, int>? args]) =>
    _channel.invokeMethod<T>(method, args).timeout(const Duration(seconds: 15));

Future<({bool supported, bool active})> status() async {
  final fields = await _channel
      .invokeMapMethod<String, Object?>('trackingStatus')
      .timeout(const Duration(seconds: 15));
  if (fields case {'supported': bool supported, 'active': bool active}) {
    return (supported: supported, active: active);
  }
  throw StateError('Unexpected trackingStatus');
}

Future<
  ({bool supported, bool posted, Map<String, Object?>? androidEligibility})
>
exercise(int epoch) async {
  // Keep the synthetic lesson inside a single Minsk civil day. If a probe
  // lands at midnight, wait for the next day rather than invent a cross-day pair.
  const day = Duration.millisecondsPerDay;
  const offset = 3 * Duration.millisecondsPerHour;
  var now = DateTime.now().millisecondsSinceEpoch;
  var elapsed = (now + offset) % day;
  if (day - elapsed < 90000) {
    await Future<void>.delayed(Duration(milliseconds: day - elapsed + 100));
    now = DateTime.now().millisecondsSinceEpoch;
    elapsed = (now + offset) % day;
  }
  final start = now - (elapsed < 1000 ? elapsed : 1000);
  final args = <String, int>{
    'epoch': epoch,
    'number': 2,
    'startMs': start,
    'segmentStartMs': start,
    'endMs': now + 85000,
    'segmentEndMs': now + 80000,
    // Proof expires 70s from now, before the next bell at 80s. The newer
    // observation below extends that effective deadline by 5s, exercising
    // Android's genuine notification replacement, not just a cached timestamp.
    'verifiedAtMs': now - (20 * 60000 - 70000),
  };
  // Distinct already-confirmed observations. Replays/future datetimes are not refreshes.
  final fresher = {...args, 'verifiedAtMs': args['verifiedAtMs']! + 5000};
  final newest = {...args, 'verifiedAtMs': now};
  require(await call<bool>('syncTracking', args) == true, 'sync');
  final initial = await status();
  require(!initial.active, 'Sync must never start tracking');
  require(
    await call<bool>('refreshActiveTracking', fresher) == false &&
        !(await status()).active,
    'Background refresh must not start a session',
  );
  require(
    await call<bool>('trackNow', {...args, 'number': 0}) == false,
    'Malformed opt-in accepted',
  );
  require(!(await status()).active, 'Malformed opt-in started tracking');
  Map<String, Object?>? androidEligibility;
  var eligible = initial.supported;
  if (Platform.isAndroid) {
    // This method exists only in the generated disposable test host. It
    // uses the exact production builder, never posts either control, and
    // independently measures the framework's own shape and entitlement.
    final proof = await _channel
        .invokeMapMethod<String, Object?>('nativeGateEligibility', args)
        .timeout(const Duration(seconds: 15));
    require(
      proof != null &&
          initial.supported &&
          proof['manifestPromotion'] == true &&
          proof['ordinaryPermission'] == true &&
          proof['ordinaryEnabled'] == true &&
          proof['modernFields'] == true &&
          proof['distinctControl'] == true &&
          proof['channelImportance'] is int &&
          (proof['channelImportance'] as int) > 1 &&
          proof['eligibleShape'] is bool &&
          proof['legacyEligible'] is bool &&
          proof['promotionPermission'] is bool &&
          proof['eligibleShape'] == proof['productionEligibility'] &&
          proof['promotionPermission'] == proof['productionPermission'],
      'Invalid Android production shape/permission: $proof',
    );
    androidEligibility = proof!;
    final modern = proof['eligibleShape'] == true;
    require(
      modern || proof['legacyEligible'] == true,
      'Unexplained Android framework rejection: $proof',
    );
    eligible = modern && proof['promotionPermission'] == true;
    require(
      !const bool.fromEnvironment('NATIVE_GATE_REQUIRE_PROMOTED') || eligible,
      'Modern Android positive-control host unavailable: $proof',
    );
    require(!(await status()).active, 'Eligibility controls posted tracking');
  }
  if (eligible) {
    require(
      await call<bool>('trackNow', args) == true,
      'Authorized start failed: $androidEligibility',
    );
    require((await status()).active, 'Start was not observable');
    require(
      await call<bool>('refreshActiveTracking', args) == false &&
          await call<bool>('refreshActiveTracking', {
                ...fresher,
                'number': 3,
              }) ==
              false,
      'Replay or cross-lesson refresh accepted',
    );
    // Android also exposes the strictly constrained refresh on this engine.
    // Apple accepts it only on a background Workmanager engine; the Swift
    // boundary test covers its same-segment authorized refresh separately.
    final refreshed = await call<bool>('refreshActiveTracking', fresher);
    require(refreshed == Platform.isAndroid, 'Unexpected refresh authority');
    require((await status()).active, 'Refresh changed the active session');
    if (Platform.isAndroid) {
      require(
        await call<bool>('syncTracking', args) == false &&
            (await status()).active,
        'Stale foreground downgraded active tracking',
      );
    }
    require(
      await call<bool>('refreshActiveTracking', fresher) == false,
      'A confirmation may only be consumed once',
    );
    require(await call<bool>('stopTracking') == true, 'Explicit stop failed');
  } else {
    require(
      await call<bool>('trackNow', args) == false,
      'Unsupported start accepted',
    );
  }
  require(!(await status()).active, 'Tracking remained active');
  require(
    await call<bool>('refreshActiveTracking', newest) == false &&
        !(await status()).active,
    'Refresh revived a stopped or unsupported session',
  );
  require(
    await call<bool>('syncTracking', {'epoch': epoch}) == true,
    'Invalidate',
  );
  require(
    await call<bool>('trackNow', args) == false,
    'Invalidated window used',
  );
  return (
    supported: initial.supported,
    posted: eligible,
    androidEligibility: androidEligibility,
  );
}

void verifyRecords(AppStore store, int generation) {
  require(
    !store.recoveryRequired &&
        store.watchGeneration == generation &&
        store.settings.group == '0000' &&
        store.settings.themeColor == 'teal' &&
        store.grades.single.id == 'qa-grade' &&
        store.grades.single.value == 9 &&
        store.tasks.single.id == 'qa-task' &&
        store.tasks.single.text == 'Задание' &&
        store.absences.single.id == 'qa-absence' &&
        store.absences.single.hours == 2,
    'Synthetic journal data changed',
  );
}

Future<journal.JournalApp> launchedJournal() async {
  // journal.main also completes its initialization future after a failed
  // store load. A receipt must wait for the real production application,
  // not merely its first (possibly error) bootstrap frame.
  final timer = Stopwatch()..start();
  while (timer.elapsed < const Duration(seconds: 15)) {
    await WidgetsBinding.instance.endOfFrame.timeout(
      const Duration(seconds: 3),
    );
    journal.JournalApp? found;
    void visit(Element node) {
      if (node.widget case final journal.JournalApp app) found = app;
      if (found == null) node.visitChildren(visit);
    }

    final root = WidgetsBinding.instance.rootElement;
    if (root != null) visit(root);
    if (found != null) return found!;
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  throw StateError('Production Journal did not appear');
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const stage = String.fromEnvironment('NATIVE_GATE_STAGE');
  const nonce = String.fromEnvironment('NATIVE_GATE_NONCE');
  final marker = File(
    '${Directory.systemTemp.path}/journal-native-$nonce-$stage.json',
  );
  try {
    require(
      ['baseline', 'upgrade', 'clean'].contains(stage) && nonce.isNotEmpty,
      'Bad stage',
    );
    runApp(const SizedBox.shrink());
    await WidgetsBinding.instance.endOfFrame;
    final stamp = DateTime(2026, 11, 18);
    final prefs = await SharedPreferences.getInstance();
    final generation = DateTime.utc(2026, 11, 18).microsecondsSinceEpoch;
    if (stage != 'upgrade') {
      require(
        await prefs.setString('nativeGateSentinel', nonce),
        'Neighbor setting seed',
      );
      require(
        await prefs.setInt('watchGeneration', generation),
        'Schedule generation seed',
      );
      final seed = {
        'version': 3,
        'settings': {
          'group': '0000',
          'onb': true,
          'tc': 'teal',
          'theme': 2,
          'auto': false,
        },
        'grades': [
          Grade(
            id: 'qa-grade',
            date: stamp,
            subject: 'Тест',
            value: 9,
          ).toJson(),
        ],
        'tasks': [Task(id: 'qa-task', text: 'Задание', due: stamp).toJson()],
        'absences': [
          Absence(
            id: 'qa-absence',
            date: stamp,
            lesson: 2,
            subject: 'Тест',
            hours: 2,
          ).toJson(),
        ],
        'marks': <Object>[],
      };
      require(await prefs.setString('data_v1', jsonEncode(seed)), 'Seed');
    }
    final store = await AppStore.load();
    await prefs.reload();
    require(
      prefs.getString('nativeGateSentinel') == nonce &&
          prefs.getInt('watchGeneration') == generation &&
          store.watchGeneration == generation,
      'Unrelated preference changed',
    );
    verifyRecords(store, generation);
    // Exact retired beta.28 names and value types. This envelope has synthetic
    // private data so the upgrade also proves removal rather than disclosure.
    final retired = <String, Object>{
      'widgetHighlight': true,
      'widgetV2Personal': true,
      'widgetV2Rooms': false,
      'widgetV2Schema': 2,
      'widgetEpoch': 7,
      'widgetV2Background': jsonEncode({
        'home': jsonEncode({'privateSentinel': nonce}),
        'lock': '{}',
        'config': '{}',
      }),
    };
    if (stage == 'upgrade') {
      for (final key in retired.keys) {
        require(!prefs.containsKey(key), 'Retired setting survived: $key');
      }
    }
    final tracking = stage == 'baseline'
        ? null
        : await exercise(store.watchGeneration);
    await journal.main();
    final actual = await launchedJournal();
    await prefs.reload();
    verifyRecords(actual.store, generation);
    require(
      prefs.getString('nativeGateSentinel') == nonce,
      'Production startup changed preference',
    );
    if (stage != 'baseline') {
      for (final key in retired.keys) {
        require(
          !prefs.containsKey(key),
          'Production startup recreated retired setting: $key',
        );
      }
    }
    if (stage == 'baseline') {
      for (final entry in retired.entries) {
        final written = await switch (entry.value) {
          bool v => prefs.setBool(entry.key, v),
          int v => prefs.setInt(entry.key, v),
          String v => prefs.setString(entry.key, v),
          _ => throw StateError('Unexpected fixture type'),
        };
        require(written, 'Baseline setting ${entry.key}');
      }
      await prefs.reload();
      for (final entry in retired.entries) {
        require(
          prefs.get(entry.key) == entry.value,
          'Missing old setting ${entry.key}',
        );
      }
    }
    final temp = File('${marker.path}.tmp');
    await temp.writeAsString(
      jsonEncode({
        'ok': true,
        'stage': stage,
        'nonce': nonce,
        'trackingSupported': tracking?.supported,
        if (tracking?.androidEligibility case final proof?) ...{
          'androidEligibility': proof,
          'trackingPosted': tracking!.posted,
        },
        'os': Platform.operatingSystem,
      }),
      flush: true,
    );
    await temp.rename(marker.path);
  } catch (error, stack) {
    await marker.writeAsString(
      jsonEncode({
        'ok': false,
        'stage': stage,
        'nonce': nonce,
        'error': error.toString(),
        'stack': stack.toString(),
      }),
      flush: true,
    );
    rethrow;
  }
}
