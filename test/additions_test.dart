import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoda/models/daily_content.dart';
import 'package:hoda/screens/content_detail_screen.dart';
import 'package:hoda/screens/picture_card.dart';
import 'package:hoda/services/content_repository.dart';
import 'package:hoda/services/day_log.dart';
import 'package:hoda/services/notification_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late HodaContent all;
  setUpAll(() async {
    sqfliteFfiInit();
    final db = await databaseFactoryFfiNoIsolate.openDatabase(
        File('assets/hoda.db').absolute.path,
        options: OpenDatabaseOptions(readOnly: true));
    all = HodaContent(
        dailyVerse:
            ContentRepository.verseFrom((await db.query('verses')).first),
        dailyNahj:
            ContentRepository.nahjFrom((await db.query('nahj_wisdoms')).first),
        dailyMartyr:
            ContentRepository.martyrFrom((await db.query('martyrs')).first),
        dailyHadith:
            ContentRepository.hadithFrom((await db.query('hadiths')).first));
    await db.close();
    for (final family in ['Amiri', 'Vazirmatn']) {
      final font = FontLoader(family)
        ..addFont(rootBundle.load('assets/fonts/$family-Regular.ttf'));
      await font.load();
    }
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('seven prior calendar days retain actual selections only', () async {
    final now = DateTime(2026, 1, 1);
    final days = DayLog.previous(now);
    expect(days.length, 7);
    expect(days.first, DateTime(2025, 12, 31));
    expect(await DayLog.read(days.first), isEmpty);
    await DayLog.record(DateTime(2025, 12, 24), all);
    await DayLog.record(days.first, all);
    await DayLog.record(now, all);
    expect(await DayLog.read(DateTime(2025, 12, 24)), isEmpty);
    expect(await DayLog.read(days.first), all.dailyItems.map((e) => e.uid));
    expect(await DayLog.read(days.last), isEmpty);
  });
  test('widget routes all four tables and rejects foreign or malformed IDs',
      () {
    for (final e in {
      'verses:12': 'verse',
      'hadiths:167': 'hadith',
      'nahj_wisdoms:77': 'nahj',
      'martyrs:297': 'martyr'
    }.entries) {
      expect(NotificationService.openWidget(e.key), isTrue);
      expect(NotificationService.onNotificationTap.value, e.value);
      expect(NotificationService.onNotificationOpen.value, e.key);
    }
    for (final id in [
      null,
      'zekr:3',
      'martyrs:0',
      'hadiths:1|x',
      'verses:-1'
    ]) {
      expect(NotificationService.openWidget(id), isFalse);
    }
  });
  test('widget validated warm UID and cold launch replay', () async {
    final row = {'uid': all.dailyVerse!.uid};
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        DayLog.bridge, (call) async => row['uid']);
    await NotificationService.handleAppLaunchTap();
    expect(NotificationService.onNotificationOpen.value, row['uid']);
    await messenger.handlePlatformMessage(
        DayLog.bridge.name,
        DayLog.bridge.codec
            .encodeMethodCall(const MethodCall('open', 'verses:55')),
        (_) {});
    expect(NotificationService.onNotificationOpen.value, 'verses:55');
  });
  test('offline PNG for wisdom, rejects excessive text', () async {
    final bytes = await PictureCard.render(all.dailyNahj!);
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    expect(frame.image.width, 1080);
    expect(frame.image.height, lessThanOrEqualTo(4096));
    frame.image.dispose();
    codec.dispose();
    await expectLater(
        PictureCard.render(
            DailyContent(title: 'آیه', arabic: 'اصل', persian: 'بلند ' * 1200)),
        throwsRangeError);
  });
  testWidgets('verse detail opens PNG preview and sends the same PNG',
      (tester) async {
    Uint8List? sent;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(DayLog.bridge, (call) async {
      sent = call.arguments as Uint8List;
      return null;
    });
    await tester.pumpWidget(
        MaterialApp(home: ContentDetailScreen(content: all.dailyVerse!)));
    await tester.pumpAndSettle();
    expect(find.textContaining('کارت تصویری'), findsNothing);
    final button = find.byTooltip('اشتراک‌گذاری');
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.tap(find.text('پیش‌نمایش تصویر'));
    await tester.pump();
    for (var i = 0; i < 150 && find.byType(Image).evaluate().isEmpty; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    await tester.tap(find.text('اشتراک تصویر'));
    await tester.pump();
    expect(sent!.take(4), [137, 80, 78, 71]);
    expect(sent,
        (tester.widget<Image>(find.byType(Image)).image as MemoryImage).bytes);
  });
}
