import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:hoda/models/daily_content.dart';
import 'package:hoda/screens/content_detail_screen.dart';
import 'package:hoda/screens/favorites_screen.dart';
import 'package:hoda/screens/search_screen.dart';
import 'package:hoda/theme/hoda_theme.dart';
import 'package:hoda/widgets/content_card.dart';
import 'package:hoda/services/content_repository.dart';
import 'package:hoda/services/database_helper.dart';
import 'package:hoda/services/favorites_store.dart';
import 'package:hoda/services/reader_settings.dart';
import 'package:hoda/services/salawat_store.dart';
import 'package:hoda/services/theme_controller.dart';
import 'package:hoda/utils/fa_num.dart';
import 'package:hoda/utils/fa_search.dart';
import 'package:hoda/utils/notification_text.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late Database db;
  late SharedPreferences prefs;
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({
      'hoda_theme_is_dark': true,
      'hoda_reader_scale_v1': 4.0,
      'hoda_favorites_v1': <String>['zekr:7'],
      'hoda_salawat_total': 41,
      'hoda_salawat_today': 5,
      'hoda_salawat_day': '2000-01-01',
    });
    prefs = await SharedPreferences.getInstance();
    dir = Directory.systemTemp.createTempSync('hoda-library-');
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    await databaseFactory.setDatabasesPath(dir.path);
    final opens =
        await Future.wait(List.generate(4, (_) => DatabaseHelper.database));
    db = opens.first;
    expect(opens.every((d) => identical(d, db)), isTrue);
  });
  tearDownAll(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });

  test('all shipped rows map to non-link content and stable IDs offline',
      () async {
    expect((await db.rawQuery('PRAGMA integrity_check')).single.values.single,
        'ok');
    final c = await ContentRepository.loadAll();
    expect([
      c.verses.length,
      c.hadiths.length,
      c.martyrs.length,
      c.nahj.length,
      c.zekrs.length
    ], [
      305,
      314,
      313,
      313,
      7
    ]);
    final items = [
      ...c.verses,
      ...c.hadiths,
      ...c.martyrs,
      ...c.nahj,
      ...c.zekrs
    ];
    expect(items.map((e) => e.uid).toSet().length, items.length);
    for (final item in items) {
      expect(item.uid, isNotNull);
      expect(NotificationText.body(item.notifPersian, item.persian), isNotEmpty,
          reason: item.uid);
      for (final field in [
        item.arabic,
        item.persian,
        item.source,
        item.title,
        item.notifPersian
      ]) {
        if (field != null && field.isNotEmpty) {
          expect(NotificationText.field(field), isNotEmpty, reason: item.uid);
        }
      }
    }
    expect(c.findByUid('martyrs:223')!.notifPersian, isNull);
    final counter = await DatabaseHelper.getAllSalawat();
    expect(counter.length, 12);
    expect(counter.first['id'], 1);
    expect(counter.every((e) => NotificationText.field(e['arabic']).isNotEmpty),
        isTrue);
  });

  test(
      'daily-only snapshot has counts and repeat reads do not rewrite rotation',
      () async {
    final daily = await ContentRepository.loadDaily();
    expect(daily.isEmpty, isFalse);
    expect(daily.dailyItems, hasLength(4));
    expect(daily.dailyZekr, isNotNull);
    expect(daily.collectionSizes, {
      'verses': 305,
      'hadiths': 314,
      'martyrs': 313,
      'nahj_wisdoms': 313,
    });
    expect(daily.verses, isEmpty);
    Future<Object?> changes() async =>
        (await db.rawQuery('SELECT total_changes()')).single.values.single;
    final count = await changes();
    final again = await ContentRepository.loadDaily();
    expect(
        again.dailyItems.map((e) => e.uid), daily.dailyItems.map((e) => e.uid));
    expect(await changes(), count);
  });

  test('cached decks preserve legacy epoch, changed seed and preview selection',
      () async {
    await ContentRepository.loadDaily();
    final original = await db.query('shuffle_state');
    Future<void> update(Map<String, Object?> values) async {
      await db.update('shuffle_state', values, where: "table_name='martyrs'");
    }

    try {
      await update({'shown_ids': '289', 'last_index': 1});
      final now = DateTime.now();
      final today = await ContentRepository.loadDailyFor(now);
      expect(today.dailyMartyr!.uid, 'martyrs:377');
      final next = await ContentRepository.loadDailyFor(
          DateTime(now.year, now.month, now.day + 1));
      expect(next.dailyMartyr!.uid, isNot(today.dailyMartyr!.uid));
      expect((await ContentRepository.loadDaily()).dailyMartyr!.uid,
          today.dailyMartyr!.uid);
      expect((await ContentRepository.shuffleDaily()).dailyMartyr!.uid,
          next.dailyMartyr!.uid);
    } finally {
      for (final row in original) {
        await db.update('shuffle_state', row,
            where: 'table_name = ?', whereArgs: [row['table_name']]);
      }
    }
  });

  test('lazy readers share pending and ready results and retry failed reads',
      () async {
    final library = ContentLibrary();
    final pending = library.items('verses');
    expect(library.items('verses'), same(pending));
    final verses = await pending;
    expect(verses, hasLength(305));
    expect(await library.findByUid(verses.last.uid!), same(verses.last));
    expect(await library.findByUid('unknown:432'), isNull);
    // Only the disposable test copy is modified.
    await db.execute('ALTER TABLE hadiths RENAME TO unavailable_hadiths');
    try {
      await expectLater(
          library.items('hadiths'), throwsA(isA<DatabaseException>()));
    } finally {
      await db.execute('ALTER TABLE unavailable_hadiths RENAME TO hadiths');
    }
    final all = await library.loadAll(await ContentRepository.loadDaily());
    expect(all.verses, same(verses));
    expect(all.hadiths, hasLength(314));
    expect(all.zekrs, hasLength(7));
  });

  test('future snapshots rotate all weekdays without mutating the deck',
      () async {
    final today = await ContentRepository.loadDaily();
    final before = await db.query('shuffle_state', orderBy: 'table_name');
    final now = DateTime.now();
    final days = <String?>{};
    final cards = List.generate(4, (_) => <String?>{});
    for (var i = 0; i < 31; i++) {
      final date = DateTime(now.year, now.month, now.day + i);
      final c = await ContentRepository.loadDailyFor(date);
      if (i == 0) {
        expect(
            c.dailyItems.map((e) => e.uid), today.dailyItems.map((e) => e.uid));
      }
      expect(c.dailyZekr!.title, endsWith(FaNum.weekDay(date)));
      days.add(c.dailyZekr!.uid);
      for (var j = 0; j < 4; j++) {
        cards[j].add(c.dailyItems[j].uid);
      }
    }
    expect(days.length, 7);
    expect(cards.map((s) => s.length), everyElement(31));
    expect(await db.query('shuffle_state', orderBy: 'table_name'), before);
  });

  test('shuffle advances once and the next preview follows the same deck',
      () async {
    final now = DateTime.now();
    final next = await ContentRepository.loadDailyFor(
        DateTime(now.year, now.month, now.day + 1));
    final changed = await ContentRepository.shuffleDaily();
    final preview = await ContentRepository.loadDailyFor(now);
    expect(changed.dailyItems.map((e) => e.uid),
        next.dailyItems.map((e) => e.uid));
    expect(preview.dailyItems.map((e) => e.uid),
        changed.dailyItems.map((e) => e.uid));
  });

  test(
      'link fields never replace text and the original source remains readable',
      () {
    const item = DailyContent(
        title: 'حدیث',
        persian: 'متن فارسی',
        source: 'https://example.org/source');
    for (final text in [
      '//defapress.ir/…',
      'https://example.org',
      'http://example.com/a',
      'WWW.Example.IR/x',
      'example.org',
      '%2F%2Fexample%2Eir',
      '\u200f//example.ir',
      '[لینک](https://example.ir)',
      '   '
    ]) {
      expect(NotificationText.body(text, item.persian), item.persian,
          reason: text);
    }
    expect(NotificationText.body('متن کوتاه', item.persian), 'متن کوتاه');
    expect(NotificationText.field(item.source), isEmpty);
    expect(item.source, 'https://example.org/source');
    expect(NotificationText.body(null, '//example.ir'), isEmpty);
    expect(NotificationText.field('الف\nب'), 'الف ب');
  });

  test(
      'Persian search matches Arabic marks, alternative letters, digits and actual references',
      () async {
    expect(FaSearch.fold('كِتابِ يَك\u200cساله ٢۳'), 'کتاب یک ساله 23');
    const item =
        DailyContent(title: 'حکمت ۲۵', arabic: 'اللّٰه', persian: 'نیکی');
    expect(FaSearch.matches(item, 'الله ٢٥ نيكي'), isTrue);
    expect(FaSearch.matches(item, 'الله ۲۶'), isFalse);
    final c = await ContentRepository.loadAll();
    expect(FaSearch.filter(c.verses, 'عمران ۲۶').map((e) => e.uid),
        contains('verses:37'));
    expect(FaSearch.filter(c.martyrs, 'پاکدامن').map((e) => e.uid),
        contains('martyrs:246'));
  });

  test('shared deck follows today, manual shuffle and future across all tables',
      () async {
    final now = DateTime.now();
    for (final shuffle in [false, true]) {
      final day = shuffle
          ? await ContentRepository.shuffleDaily()
          : await ContentRepository.loadDaily();
      final decks = DatabaseHelper.widgetDecks;
      expect(decks.length, 4);
      for (final item in day.dailyItems) {
        final table = item.uid!.split(':').first;
        final state = (await db.query('shuffle_state',
                where: 'table_name=?', whereArgs: [table]))
            .single;
        final packed = decks[table]!.split('|');
        expect(packed.first, state['last_index'].toString());
        final deck = packed.last.split(',');
        final cursor =
            int.parse(state['shown_ids'].toString().split('|').first);
        expect(item.uid, '$table:${deck[cursor % deck.length]}');
        final future = await ContentRepository.loadDailyFor(
            DateTime(now.year, now.month, now.day + 12));
        expect(future.dailyItems.map((v) => v.uid),
            contains('$table:${deck[(cursor + 12) % deck.length]}'));
      }
    }
  });

  test('bookmarks resolve every weekday and survive persistence', () async {
    await FavoritesStore.ensureLoaded();
    final c = await ContentRepository.loadAll();
    expect(FavoritesStore.contains('zekr:7'), isTrue);
    for (var i = 1; i <= 7; i++) {
      expect(c.findByUid('zekr:$i'), isNotNull);
    }
    expect(await FavoritesStore.toggle('martyrs:223'), isTrue);
    expect(prefs.getStringList('hoda_favorites_v1'), ['zekr:7', 'martyrs:223']);
    await FavoritesStore.remove('zekr:7');
    expect(prefs.getStringList('hoda_favorites_v1'), ['martyrs:223']);
    await FavoritesStore.clear();
    expect(prefs.getStringList('hoda_favorites_v1'), isEmpty);
  });

  test('reader bounds, justification and legacy theme persist', () async {
    await ReaderSettings.ensureLoaded();
    expect(ReaderSettings.percent, 160);
    ReaderSettings.setScale(0.1);
    ReaderSettings.setJustify(false);
    await ThemeController.load();
    expect(ThemeController.mode.value, ThemeMode.dark);
    ThemeController.setMode(ThemeMode.system);
    await Future<void>.delayed(Duration.zero);
    await prefs.reload();
    expect(prefs.getDouble('hoda_reader_scale_v1'), 0.9);
    expect(prefs.getBool('hoda_reader_justify_v1'), isFalse);
    expect(prefs.getString('hoda_theme_mode_v2'), 'system');
  });

  test('legacy totals, per-dhikr reset, undo, selection and next day',
      () async {
    await SalawatStore.load();
    expect(SalawatStore.value, const SalawatCounts(today: 0, total: 41));
    SalawatStore.increment();
    SalawatStore.increment();
    SalawatStore.decrement();
    await SalawatStore.resetToday();
    expect(SalawatStore.value, const SalawatCounts(today: 0, total: 42));
    SalawatStore.decrement();
    expect(SalawatStore.value.total, 42);
    SalawatStore.select(12);
    for (var i = 0; i < 30; i++) {
      SalawatStore.increment();
    }
    await SalawatStore.flush();
    SalawatStore.selectedId.value = 1;
    await prefs.reload();
    await SalawatStore.load();
    expect(SalawatStore.selectedId.value, 12);
    expect(SalawatStore.value, const SalawatCounts(today: 30, total: 30));
    expect(SalawatStore.counts.value[1]!.total, 42);
    final now = DateTime.now();
    SalawatStore.refreshDay(DateTime(now.year, now.month, now.day + 1));
    expect(SalawatStore.value, const SalawatCounts(today: 0, total: 30));
    await SalawatStore.resetTotal();
    expect(SalawatStore.value, SalawatCounts.zero);
    expect(SalawatStore.counts.value[1]!.total, 42);
  });

  testWidgets(
      'offline RTL search, reader and bookmark actions on a narrow screen',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final content = (await tester.runAsync(ContentRepository.loadAll))!;
    Widget app(Widget page) => MaterialApp(
          theme: HodaTheme.dark,
          locale: const Locale('fa', 'IR'),
          supportedLocales: const [Locale('fa', 'IR')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: page,
        );
    await FavoritesStore.ensureLoaded();
    await FavoritesStore.clear();
    await tester.pumpWidget(app(SearchScreen(content: content)));
    await tester.pumpAndSettle();
    final box = find.byType(TextField);
    expect(Directionality.of(tester.element(box)), TextDirection.rtl);
    await tester.enterText(box, 'سیدرضا پاکدامن');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    final card = find.byType(ContentCard);
    expect(tester.widget<ContentCard>(card).content.uid, 'martyrs:246');
    await tester.tap(card);
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<ContentDetailScreen>(find.byType(ContentDetailScreen))
            .content
            .uid,
        'martyrs:246');
    await tester.tap(find.byTooltip('نشان‌گذاری').first);
    await tester.pumpAndSettle();
    expect(prefs.getStringList('hoda_favorites_v1'), ['martyrs:246']);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('پاک کردن'));
    await tester.pumpAndSettle();
    expect(card, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(app(FavoritesScreen(content: content)));
    await tester.pumpAndSettle();
    expect(tester.widget<ContentCard>(card).content.uid, 'martyrs:246');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
  });
}
