import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoda/app.dart';
import 'package:hoda/services/day_log.dart';
import 'package:hoda/models/notification_schedule.dart';
import 'package:hoda/screens/content_detail_screen.dart';
import 'package:hoda/screens/content_list_view.dart';
import 'package:hoda/screens/home_tab.dart';
import 'package:hoda/screens/onboarding_screen.dart';
import 'package:hoda/screens/settings_screen.dart';
import 'package:hoda/services/content_repository.dart';
import 'package:hoda/services/database_helper.dart';
import 'package:hoda/services/notification_service.dart';
import 'package:hoda/services/salawat_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _channel = MethodChannel('dexterous.com/flutter/local_notifications');
const _permission = MethodChannel('flutter.baseflow.com/permissions/methods');
const _link =
    '//defapress.ir/fa/news/45236/%D9%81%D8%B1%D8%A7%D8%B2%DB%8C-%D8%A7%D8%B2-%D9%88%D8%B5%DB%8C%D8%AA-%D9%86%D8%A7%D9%85%D9%87-%D8%B4%D9%87%DB%8C%D8%AF-%D9%85%D8%AD%D9%85%D9%88%D8%AF-%D8%AF%D8%A7%DB%8C%D9%87-%D8%B9%D9%84%DB%8C';
const _slot = NotificationSchedule(id: 3, type: 'martyr', hour: 16);
const _master = 'hoda_notif_master_v2';
const _schedules = 'hoda_notif_schedules_v2';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory temp;
  late Database db;
  final pending = <int, Map>{};
  final shown = <Map>[];
  final canceled = <int>[];
  var allowed = true;
  var exact = true;
  var failFirst = false;
  String? launch;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    temp = Directory.systemTemp.createTempSync('hoda-test-');
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    await databaseFactory.setDatabasesPath(temp.path);
    db = await DatabaseHelper.database;
  });

  tearDownAll(() async {
    if (db.isOpen) await db.close().timeout(const Duration(seconds: 8));
    temp.deleteSync(recursive: true);
  });

  setUp(() async {
    pending.clear();
    shown.clear();
    canceled.clear();
    launch = null;
    allowed = true;
    exact = true;
    failFirst = false;
    NotificationService.onNotificationOpen.value = null;
    NotificationService.onNotificationTap.value = null;
    SharedPreferences.setMockInitialValues({
      _master: true,
      _schedules: NotificationSchedule.encodeList([_slot]),
      kOnboardingDoneKey: true,
    });
    messenger.setMockMethodCallHandler(_permission, (call) async {
      if (call.method == 'checkPermissionStatus') return allowed ? 1 : 0;
      if (call.method == 'requestPermissions') return {17: allowed ? 1 : 0};
      throw UnsupportedError(call.method);
    });
    messenger.setMockMethodCallHandler(_channel, (call) async {
      final args = call.arguments;
      switch (call.method) {
        case 'initialize':
          return true;
        case 'createNotificationChannel':
          return null;
        case 'canScheduleExactNotifications':
        case 'requestExactAlarmsPermission':
          return exact;
        case 'pendingNotificationRequests':
          return pending.values.toList();
        case 'cancel':
          canceled.add(args['id']);
          pending.remove(args['id']);
          return null;
        case 'zonedSchedule':
          if (failFirst) {
            failFirst = false;
            throw PlatformException(code: 'exact_alarms_not_permitted');
          }
          pending[args['id']] = args;
          return null;
        case 'show':
          shown.add(args);
          return null;
        case 'getNotificationAppLaunchDetails':
          return {
            'notificationLaunchedApp': launch != null,
            if (launch != null)
              'notificationResponse': {
                'payload': launch,
                'notificationResponseType': 0,
                'notificationId': 2150,
              },
          };
        default:
          throw UnsupportedError(call.method);
      }
    });
  });

  // The active IDs have gaps. Position 289 in the seed-1 deck is ID
  // 377. Only the temporary installed database is modified by this test.
  Future<String> storedDay() async {
    final state =
        (await db.query('shuffle_state', where: "table_name='martyrs'")).single;
    return (state['shown_ids'] as String).split('|').last;
  }

  // With seed 1, row 377 sits at index 289 of the 313-entry deck.
  const legacyIndex = 289;
  Future<void> useLegacyRow() async {
    await ContentRepository.loadDaily();
    final today = await storedDay();
    await db.rawInsert(
        "INSERT OR REPLACE INTO shuffle_state (table_name,shown_ids,last_index) VALUES ('martyrs',?,1)",
        ['$legacyIndex|$today']);
    final row = (await db.query('martyrs', where: 'id = 377')).single;
    await db.update('martyrs', {'notif_excerpt': _link}, where: 'id = 377');
    addTearDown(() async {
      if (!db.isOpen) return; // Final widget test already disposed the temporary DB.
      await db.update('martyrs', {'notif_excerpt': row['notif_excerpt']},
          where: 'id = 377');
    });
    final daily = await ContentRepository.loadDaily();
    expect(daily.dailyMartyr!.uid, 'martyrs:377');
  }

  void checkBody(Map args) {
    expect(args['payload'], endsWith('|martyr|martyrs:377'));
    expect(args['body'], contains('خدايا توفيق شناخت'));
    expect(args['body'], isNot(contains('defapress.ir')));
    final android = args['platformSpecifics'];
    expect(
        android['styleInformation']['bigText'], contains('خدايا توفيق شناخت'));
    expect(android['styleInformation']['bigText'],
        isNot(contains('defapress.ir')));
    for (final line in (args['body'] as String).split('\n')) {
      expect(line, startsWith('\u202b'));
      expect(line, endsWith('\u202c'));
    }
  }

  test('new source is readable in app and absent from preview and OS body',
      () async {
    await ContentRepository.loadDaily();
    final today = await storedDay();
    await db.rawInsert(
        "INSERT OR REPLACE INTO shuffle_state VALUES ('martyrs',?,1)",
        ['208|$today']);
    final item = (await ContentRepository.loadDaily()).dailyMartyr!;
    expect(item.uid, 'martyrs:246');
    expect(item.note, contains('navideshahed.com'));
    expect(await NotificationService.showPreview(_slot), isTrue);
    expect(await NotificationService.showTestNotification('martyr'), isTrue);
    for (final args in shown) {
      expect(args['payload'], endsWith('|martyr|martyrs:246'));
      for (final body in [
        args['body'],
        args['platformSpecifics']['styleInformation']['bigText']
      ]) {
        const expected = 'از شما میخواهم که مسجد را ترک نکنید.';
        expect(item.persian, expected);
        expect(item.notifPersian, expected);
        expect(body, contains(expected));
        expect(body, isNot(contains('http')));
        expect(body, isNot(contains('navideshahed')));
        expect(body, isNot(contains('خلاصه')));
      }
    }
  });

  test('long will sends only an exact passage and keeps the full reader text',
      () async {
    await ContentRepository.loadDaily();
    final today = await storedDay();
    await db.rawInsert(
        "INSERT OR REPLACE INTO shuffle_state VALUES ('martyrs',?,1)",
        ['270|$today']);
    const passage =
        'نمازتان را با جدیت تمام بخوانید و سعی کنید نماز اول وقت بخوانید و در جماعت شرکت کنید';
    const remainder = 'در نماز جمعه، نماز جماعت و دعاها شرکت کنید.';
    final item = (await ContentRepository.loadDaily()).dailyMartyr!;
    expect(item.uid, 'martyrs:361');
    expect(item.persian, '$passage، $remainder');
    expect(item.notifPersian, passage);
    expect(await NotificationService.showPreview(_slot), isTrue);
    expect(await NotificationService.showTestNotification('martyr'), isTrue);
    expect(shown, hasLength(2));
    for (final args in shown) {
      expect(args['payload'], endsWith('|martyr|martyrs:361'));
      for (final body in [
        args['body'],
        args['platformSpecifics']['styleInformation']['bigText']
      ]) {
        expect(body, contains(passage));
        expect(body, isNot(contains(remainder)));
        expect(body, isNot(contains('http')));
      }
    }
  });

  test('installed row 377 produces readable test and preview notifications',
      () async {
    await useLegacyRow();
    expect(await NotificationService.showTestNotification('martyr'), isTrue);
    expect(await NotificationService.showPreview(_slot), isTrue);
    expect(shown.map((a) => a['id']), [1100, 1203]);
    for (final args in shown) {
      checkBody(args);
      expect(args['platformSpecifics']['channelId'], 'hoda_reminders');
    }
  });

  test('unusable primary and secondary fields yield a neutral notification',
      () async {
    await useLegacyRow();
    final previous = (await db.query('martyrs', where: 'id=377')).single;
    try {
      await db.update('martyrs',
          {'excerpt': 'https://example.org/text', 'name': 'www.example.org'},
          where: 'id=377');
      expect(await NotificationService.showTestNotification('martyr'), isTrue);
      final args = shown.single;
      expect(args['body'], contains('امروز هم همراه تو هستیم'));
      expect(args['payload'], 'martyr|random');
      expect(args.toString(), isNot(contains('example.org')));
      expect(args.toString(), isNot(contains('defapress.ir')));
    } finally {
      await db.update(
          'martyrs', {'excerpt': previous['excerpt'], 'name': previous['name']},
          where: 'id=377');
    }
  });

  test('random previews can resolve to the same row with its UID', () async {
    await useLegacyRow();
    for (var i = 0; i < 4; i++) {
      await NotificationService.showPreview(NotificationSchedule(id: i));
    }
    expect(
        shown
            .map((a) => NotificationService.typeFromPayload(a['payload']))
            .toSet(),
        {'hadith', 'verse', 'nahj', 'martyr'});
    checkBody(
        shown.singleWhere((a) => a['payload'] == 'random|martyr|martyrs:377'));
  });

  test(
      'restore replaces old alarms with distinct dated one-shots and correct rows',
      () async {
    await useLegacyRow();
    for (final id in [1003, 2150, 2179, 1100]) {
      pending[id] = {'id': id, 'body': _link};
    }
    // Put the known row on the first fire date, even after 16:00.
    final now = DateTime.now();
    if (now.hour >= _slot.hour) {
      final today = await storedDay();
      await db.update(
          'shuffle_state', {'shown_ids': '${legacyIndex - 1}|$today'},
          where: "table_name='martyrs'");
    }
    await NotificationService.restoreSchedule();
    expect(canceled, containsAll([1003, 2150, 2179]));
    expect(canceled, isNot(contains(1100)));
    expect(pending.remove(1100), isNotNull);
    expect(pending.length, 30);
    checkBody(pending[2150]!);
    final dates = <DateTime>{};
    for (final args in pending.values) {
      final date = DateTime.parse(args['scheduledDateTimeISO8601']).toLocal();
      dates.add(date);
      expect(date.hour, 16);
      expect(date.minute, 0);
      final daily = await ContentRepository.loadDailyFor(date);
      expect(args['payload'], 'martyr|martyr|${daily.dailyMartyr!.uid}');
      expect(args.containsKey('matchDateTimeComponents'), isFalse);
      expect(args['body'], isNot(contains('defapress.ir')));
    }
    expect(dates.length, 30);
    expect(pending.values.map((a) => a['payload']).toSet().length, 30);
  });

  test('exact alarm refusal retries inexact without doubling the queue',
      () async {
    failFirst = true;
    await NotificationService.restoreSchedule();
    expect(pending.length, 30);
    expect(
        pending.values.every((a) =>
            a['platformSpecifics']['scheduleMode'] == 'inexactAllowWhileIdle'),
        isTrue);
  });

  test('revocation removes stale bodies without changing user preferences',
      () async {
    allowed = false;
    pending[2150] = {'id': 2150, 'body': _link};
    await NotificationService.restoreSchedule();
    expect(pending, isEmpty);
    expect(await NotificationService.isMasterEnabled(), isTrue);
    expect(await NotificationService.showPreview(_slot), isFalse);
    expect(await NotificationService.showTestNotification('verse'), isFalse);
    expect(shown, isEmpty);
  });

  test('overlapping diagnostics see complete queues, never a partial restore',
      () async {
    final reports = await Future.wait([
      NotificationService.scheduleAll(),
      NotificationService.scheduleAll(),
    ]);
    for (final report in reports) {
      expect(report['armedCount'], 1);
      expect(report['pendingCount'], 30);
    }
    expect(pending, hasLength(30));
  });

  test('switching off while restoring leaves no stale alarm', () async {
    await Future.wait<void>([
      NotificationService.restoreSchedule(),
      NotificationService.setMasterEnabled(false).then<void>((_) {}),
    ]);
    expect(pending, isEmpty);
    expect(await NotificationService.isMasterEnabled(), isFalse);
  });

  test('cold launch consumes superseded background tap exactly once', () async {
    await NotificationService.recordBackgroundTap('random|verse|verses:9');
    launch = 'random|martyr|martyrs:223';
    await NotificationService.handleAppLaunchTap();
    expect(NotificationService.onNotificationOpen.value, 'martyrs:223');
    NotificationService.onNotificationOpen.value = null;
    launch = null;
    await NotificationService.handleAppLaunchTap();
    expect(NotificationService.onNotificationOpen.value, isNull);
  });

  test('master toggle preserves an explicit 08:00 random slot', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _schedules,
        NotificationSchedule.encodeList([
          const NotificationSchedule(id: 4),
        ]));
    await NotificationService.setMasterEnabled(true);
    final saved = await NotificationService.schedules();
    expect(saved.single.id, 4);
    expect(saved.single.type, 'random');
    expect(pending.length, 30);
  });

  test('first enable creates four default schedules, with no repeated alarms',
      () async {
    SharedPreferences.setMockInitialValues({});
    expect(await NotificationService.isMasterEnabled(), isFalse);
    await NotificationService.setMasterEnabled(true);
    final slots = await NotificationService.schedules();
    expect(slots.map((s) => s.hour), [7, 10, 13, 16]);
    expect(pending.length, 120);
    expect(
        pending.values
            .any((entry) => entry.containsKey('matchDateTimeComponents')),
        isFalse);
    for (final slot in slots) {
      final scheduled = pending[slot.notificationIdForDay(0)]!;
      expect(scheduled['payload'], startsWith('${slot.type}|${slot.type}|'));
    }
  });

  test('legacy preference migration and explicit disable', () async {
    SharedPreferences.setMockInitialValues({
      'hoda_notif_enabled': true,
      'hoda_notif_hour': 9,
      'hoda_notif_minute': 35,
      'hoda_notif_type': 'hadith',
    });
    await NotificationService.setMasterEnabled(false);
    expect(await NotificationService.isMasterEnabled(), isFalse);
    final slot = (await NotificationService.schedules()).single;
    expect(slot.type, 'hadith');
    expect(slot.timeLabelFa, '۰۹:۳۵');
    expect(pending, isEmpty);
  });

  testWidgets('cold widget launch reaches the exact verse in the real shell',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_master, false);
    addTearDown(() => messenger.setMockMethodCallHandler(DayLog.bridge, null));
    messenger.setMockMethodCallHandler(DayLog.bridge,
        (call) async => call.method == 'launch' ? 'verses:17' : false);
    tester.binding.addPostFrameCallback((_) {
      NotificationService.handleAppLaunchTap();
    });
    await tester.pumpWidget(const HodaApp());
    for (int i = 0;
        i < 200 && find.byType(ContentDetailScreen).evaluate().isEmpty;
        i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 3)));
      await tester.pump(const Duration(milliseconds: 40));
    }
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<ContentDetailScreen>(find.byType(ContentDetailScreen))
            .content
            .uid,
        'verses:17');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'cold launch, settings buttons, warm and legacy taps, then daily counter reset',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.runAsync(useLegacyRow);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_master, false);
    // Match main()'s post-frame callback while the gate/DB are loading.
    launch = 'random|martyr|martyrs:223';
    tester.binding.addPostFrameCallback((_) {
      NotificationService.handleAppLaunchTap();
    });
    await tester.pumpWidget(const HodaApp());
    // SQLite runs outside the test clock. Allow both real IO and widget
    // microtasks to advance, without waiting for the skeleton to settle.
    Future<void> until(bool Function() done) async {
      for (var i = 0; i < 250 && !done(); i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 3)));
        await tester.pump(const Duration(milliseconds: 40));
      }
    }

    await until(() => find.byType(ContentDetailScreen).evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<ContentDetailScreen>(find.byType(ContentDetailScreen))
            .content
            .uid,
        'martyrs:223');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('خانه').last);
    await tester.pumpAndSettle();
    await until(() => find.byType(HomeTab).evaluate().isNotEmpty);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(HomeTab), findsOneWidget);
    expect(Directionality.of(tester.element(find.byType(HomeTab))),
        TextDirection.rtl);
    await prefs.setBool(_master, true);
    await tester.tap(find.byTooltip('تنظیمات'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);
    final preview = find.byTooltip('پیش‌نمایش');
    await tester.scrollUntilVisible(preview, 250,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(preview);
    await tester.pumpAndSettle();
    await tester.tap(preview);
    await until(() => shown.isNotEmpty);
    await tester.pumpAndSettle();
    final send = find.text('ارسال اعلان تستی');
    await tester.scrollUntilVisible(send, 200,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(send);
    await tester.pumpAndSettle();
    await tester.tap(send);
    await until(() => shown.length == 2);
    await tester.pumpAndSettle();
    expect(shown.length, 2);
    for (final args in shown) {
      checkBody(args);
    }

    Future<void> tapPayload(String payload) async {
      await messenger.handlePlatformMessage(
          _channel.name,
          _channel.codec
              .encodeMethodCall(MethodCall('didReceiveNotificationResponse', {
            'notificationResponseType': 0,
            'payload': payload,
            'notificationId': 1203,
          })),
          (_) {});
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      if (payload == 'random|hadith') {
        // First visit now starts a real SQLite read for this tab.
        await until(() => find.byType(ContentListView).evaluate().isNotEmpty);
        expect(
            tester.widget<ContentListView>(find.byType(ContentListView)).items,
            hasLength(314));
      }
      await tester.pumpAndSettle();
    }

    await tapPayload(shown.first['payload']);
    final detail =
        tester.widget<ContentDetailScreen>(find.byType(ContentDetailScreen));
    expect(detail.content.uid, 'martyrs:377');
    expect(detail.content.persian, contains('خدايا توفيق شناخت'));
    await tapPayload('random|hadith');
    expect(find.byType(ContentDetailScreen), findsNothing);
    expect(
        tester.widget<IndexedStack>(find.byType(IndexedStack).first).index, 2);
    await tester.tap(find.text('ذکر').last);
    await until(() => find.text('از ۱۰۰').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    final dial = find.text('از ۱۰۰');
    await tester.ensureVisible(dial);
    await tester.tap(dial);
    await tester.pumpAndSettle();
    expect(SalawatStore.value.today, 1);
    final reset = find.text('صفر کردن شمارندهٔ امروز');
    await tester.ensureVisible(reset);
    await tester.pumpAndSettle();
    await tester.tap(reset);
    await tester.pumpAndSettle();
    await tester.tap(find.text('صفر کن'));
    await tester.pumpAndSettle();
    expect(SalawatStore.value, const SalawatCounts(today: 0, total: 1));
    await tester.pumpWidget(const SizedBox.shrink());
    // Drain SQLite work in the zone that last used the connection before
    // the widget test's fake clock is disposed.
    var closed = false;
    db.close().then((_) => closed = true);
    await until(() => closed);
    expect(closed, isTrue);
  });
}
