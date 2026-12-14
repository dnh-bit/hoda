import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoda/app.dart';
import 'package:hoda/models/notification_schedule.dart';
import 'package:hoda/screens/content_list_view.dart';
import 'package:hoda/screens/home_tab.dart';
import 'package:hoda/screens/onboarding_screen.dart';
import 'package:hoda/screens/salawat_screen.dart';
import 'package:hoda/services/database_helper.dart';
import 'package:hoda/services/favorites_store.dart';
import 'package:hoda/services/notification_service.dart';
import 'package:hoda/services/reader_settings.dart';
import 'package:hoda/services/theme_controller.dart';
import 'package:hoda/widgets/content_card.dart';
import 'package:hoda/widgets/motion.dart';
import 'package:shared_preferences/shared_preferences.dart';
// The locked sqflite version exposes its result interceptor only here. This
// diagnostic is outside the app and normal test suite. Recheck on upgrades.
// ignore: implementation_imports, depend_on_referenced_packages
import 'package:sqflite_common/src/mixin/factory.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// Run once per fresh flutter_tester process with the same SDK, screen size,
// timezone and host for both trees. This is a debug host workload, not TTID.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final dir = Directory.systemTemp.createTempSync('hoda-startup-');
  const enabled = bool.fromEnvironment('HODA_SCHEDULE');
  final reads = <Map>[];
  final armed = <int, String>{};
  var inspections = 0;
  setUpAll(() async {
    sqfliteFfiInit();
    final ffi = databaseFactoryFfiNoIsolate as SqfliteInvokeHandler;
    databaseFactory = buildDatabaseFactory(invokeMethod: (name, [args]) async {
      final result = await ffi.invokeMethod<dynamic>(name, args);
      if (name == 'query' && result is Map && result['rows'] is List) {
        reads.add(result);
      }
      return result;
    });
    await databaseFactory.setDatabasesPath(dir.path);
    File('assets/hoda.db').copySync('${dir.path}/hoda.db');
    // Model an existing installation on a repeat visit with valid rotation
    // state. Do not use DatabaseHelper here, to keep both process caches cold.
    final db =
        await databaseFactoryFfiNoIsolate.openDatabase('${dir.path}/hoda.db');
    final now = DateTime.now();
    final today =
        DateTime(2024).millisecondsSinceEpoch ~/ Duration.millisecondsPerDay +
            DateTime.utc(now.year, now.month, now.day)
                .difference(DateTime.utc(2024))
                .inDays;
    for (final table in ['verses', 'hadiths', 'martyrs', 'nahj_wisdoms']) {
      await db.insert('shuffle_state', {
        'table_name': table,
        'last_index': 1,
        'shown_ids': '154|$today',
      });
    }
    await db.close();
    // This standalone flutter test lives outside test/ to keep it opt-in.
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({
      kOnboardingDoneKey: true,
      'hoda_db_content_version': DatabaseHelper.dbContentVersion,
      'hoda_notif_master_v2': enabled,
      'hoda_notif_schedules_v2': NotificationSchedule.encodeList(
          [const NotificationSchedule(id: 0, type: 'martyr', hour: 16)]),
    });
  });
  tearDownAll(() => dir.deleteSync(recursive: true));

  testWidgets('returning user to the first daily card', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        const MethodChannel('flutter.baseflow.com/permissions/methods'),
        (call) async => 1);
    messenger.setMockMethodCallHandler(
        const MethodChannel('dexterous.com/flutter/local_notifications'),
        (call) async {
      switch (call.method) {
        case 'initialize':
        case 'canScheduleExactNotifications':
          return true;
        case 'pendingNotificationRequests':
          inspections++;
          return [];
        case 'zonedSchedule':
          final args = call.arguments as Map;
          armed[args['id'] as int] = args['payload'] as String;
          return null;
        case 'getNotificationAppLaunchDetails':
          return {'notificationLaunchedApp': false};
        default:
          return null;
      }
    });
    Future<void> pumpIO() async {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 1)));
      await tester.pump(const Duration(milliseconds: 16));
    }

    final home = find.byType(HomeTab);
    int? firstFrameUs;
    int? dailyUs;
    int? readCount;
    final watch = Stopwatch();
    // Registered after Flutter's drawFrame. Capture the boundary before
    // post-frame callbacks and mock-channel microtasks drain in pump().
    tester.binding.addPersistentFrameCallback((_) {
      if (dailyUs != null || !watch.isRunning) return;
      final elapsed = watch.elapsedMicroseconds;
      firstFrameUs ??= elapsed;
      if (home.evaluate().isNotEmpty) {
        dailyUs = elapsed;
        readCount = reads.length;
      }
    });
    watch.start();
    // Match main's preferences and launch replay. Keep the test binding's
    // zone and error handlers intact instead of replacing them with main's.
    await ThemeController.load();
    await ReaderSettings.ensureLoaded();
    await FavoritesStore.ensureLoaded();
    tester.binding.addPostFrameCallback((_) {
      NotificationService.handleAppLaunchTap();
    });
    await tester.pumpWidget(const HodaApp());
    int pumps = 0;
    while (home.evaluate().isEmpty && pumps < 300) {
      await pumpIO();
      pumps++;
    }
    watch.stop();
    expect(dailyUs, isNotNull);
    final snapshot = reads.take(readCount!).toList();
    final c = tester.widget<HomeTab>(home).content;
    expect(c.dailyItems, hasLength(4));
    expect(c.dailyZekr, isNotNull);
    int count(Type t) => find.byType(t, skipOffstage: false).evaluate().length;
    final report = <String, Object?>{
      'schedule': enabled,
      'firstFrameUs': firstFrameUs,
      'hostUs': dailyUs,
      'pumpReturnedUs': watch.elapsedMicroseconds,
      'queries': snapshot.length,
      'pumps': pumps,
      'daily': c.dailyItems.map((e) => e.uid).toList(),
      'modelsInLists': c.verses.length +
          c.hadiths.length +
          c.nahj.length +
          c.martyrs.length +
          c.zekrs.length,
      'hiddenLists': count(ContentListView),
      'hiddenCounters': count(SalawatCounterView),
      'mountedReveals': count(Reveal),
      'elements': tester.allElements.length,
      'sqlResultRows':
          snapshot.fold<int>(0, (n, e) => n + (e['rows'] as List).length),
      'resultJsonBytes': utf8.encode(jsonEncode(snapshot)).length,
    };
    final first =
        find.descendant(of: home, matching: find.byType(ContentCard)).first;
    expect(first, findsOneWidget);
    bool opaque() => tester
        .widgetList<Opacity>(
            find.ancestor(of: first, matching: find.byType(Opacity)))
        .every((w) => w.opacity >= 0.999);
    int extra = 0;
    while (!opaque() && extra < 1200) {
      await tester.pump(const Duration(milliseconds: 16));
      extra += 16;
    }
    expect(opaque(), isTrue);
    report['simulatedFadeMs'] = extra;
    for (int i = 0;
        i < 500 && (inspections == 0 || (enabled && armed.length < 30));
        i++) {
      await pumpIO();
    }
    expect(inspections, greaterThan(0));
    expect(armed, hasLength(enabled ? 30 : 0));
    expect(armed.values.toSet(), hasLength(armed.length));
    for (int i = 0; i < 10; i++) {
      await pumpIO();
    }
    await tester.pump(const Duration(seconds: 2));
    report['armed'] = armed.length;
    report['queueInspections'] = inspections;
    report['totalSqlRows'] =
        reads.fold<int>(0, (n, e) => n + (e['rows'] as List).length);
    report['totalJsonBytes'] = utf8.encode(jsonEncode(reads)).length;
    debugPrint('HODA_METRICS ${jsonEncode(report)}', wrapWidth: 9999);
    await tester.pumpWidget(const SizedBox.shrink());
    var closed = false;
    DatabaseHelper.database.then((db) => db.close()).then((_) => closed = true);
    for (int i = 0; i < 200 && !closed; i++) {
      await pumpIO();
    }
    expect(closed, isTrue);
  });
}
