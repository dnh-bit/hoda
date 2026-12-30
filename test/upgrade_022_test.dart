import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoda/services/content_repository.dart';
import 'package:hoda/services/database_helper.dart';
import 'package:hoda/services/day_log.dart';
import 'package:hoda/services/favorites_store.dart';
import 'package:hoda/utils/notification_text.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('upgrade keeps the installed state and resolves every old UID',
      () async {
    const previous = String.fromEnvironment('OLD_HODA_DB');
    final dir = await Directory.systemTemp.createTemp('hoda-upgrade-');
    addTearDown(() => dir.delete(recursive: true));
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    await databaseFactory.setDatabasesPath(dir.path);
    final path = '${dir.path}/hoda.db';
    await File(previous.isEmpty ? 'assets/hoda.db' : previous).copy(path);
    final old = await databaseFactory.openDatabase(path);
    final columns = await old.rawQuery('PRAGMA table_info(martyrs)');
    final stable23 = previous.isNotEmpty &&
        columns.any((row) => row['name'] == 'stable_slot');
    final stable22 =
        previous.isNotEmpty && (await old.query('martyrs')).length == 313;
    if (previous.isEmpty) {
      await old.execute('DROP TABLE nahj_legacy');
      await old.execute('DELETE FROM nahj_wisdoms WHERE number>200');
      await old.execute('DELETE FROM martyrs WHERE id>223');
    } else if (!stable22) {
      expect(await old.query('nahj_wisdoms'), hasLength(200));
      expect(await old.query('martyrs'), hasLength(183));
    }
    final verse = (await old.query('verses', limit: 1)).single['id'];
    final hadith = (await old.query('hadiths', limit: 1)).single['id'];
    final archived42 =
        stable23 ? (await old.query('martyrs', where: 'id=42')).single : null;
    final ids = [
      'verses:$verse',
      'hadiths:$hadith',
      'martyrs:160',
      if (stable23) 'martyrs:42',
      'nahj_wisdoms:57'
    ];
    final day = DateTime(2026, 12, 10);
    SharedPreferences.setMockInitialValues({
      'hoda_db_content_version':
          stable23 ? 7 : (previous.isEmpty || stable22 ? 6 : 5),
      'hoda_favorites_v1': ids,
      'seen.${DayLog.key(day)}': ids,
      'hoda_notif_master_v2': false,
      'hoda_salawat_total': 63,
      'hoda_theme_mode_v2': 'dark',
      'hoda_reader_scale_v1': 1.3,
    });
    await old.execute('CREATE TABLE custom_local (n INTEGER)');
    await old.insert('custom_local', {'n': 81});
    await old.rawInsert(
        "INSERT OR REPLACE INTO shuffle_state VALUES ('martyrs','12|21000',71)");
    final before = await old.query('shuffle_state');
    if (stable23) {
      await old.close();
    } else if (stable22) {
      // Leave the healthy revision-6 schema intact. The stamp must trigger refresh.
      expect((await old.query('martyrs', where: 'id=246')).single['excerpt'],
          startsWith('خلاصهٔ بخشی'));
      await old.close();
    } else {
      // Force a late DDL error after earlier content tables were refreshed.
      await old.execute('CREATE VIEW nahj_legacy AS SELECT id FROM verses');
      await old.close();
      await expectLater(
          DatabaseHelper.database, throwsA(isA<DatabaseException>()));
      final retry = await databaseFactory.openDatabase(path);
      expect(await retry.query('shuffle_state'), before);
      expect(await retry.query('nahj_wisdoms'), hasLength(200));
      expect(
          (await SharedPreferences.getInstance())
              .getInt('hoda_db_content_version'),
          stable23 ? 7 : (previous.isEmpty || stable22 ? 6 : 5));
      await retry.execute('DROP VIEW nahj_legacy');
      await retry.close();
    }
    final db = await DatabaseHelper.database;
    addTearDown(db.close);
    expect(await db.query('shuffle_state'), before);
    expect((await db.query('custom_local')).single['n'], 81);
    expect((await db.rawQuery('PRAGMA integrity_check')).single.values.single,
        'ok');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt('hoda_db_content_version'), 8);
    expect(prefs.getBool('hoda_notif_master_v2'), false);
    expect(prefs.getInt('hoda_salawat_total'), 63);
    expect(await DayLog.read(day), ids);
    expect(await FavoritesStore.ensureLoaded(), ids.toSet());
    final daily = await ContentRepository.loadDaily();
    expect(daily.dailyItems, hasLength(4));
    final library = ContentLibrary();
    final content = await library.loadAll(daily);
    expect(content.nahj, hasLength(313));
    expect(content.martyrs, hasLength(313));
    expect(content.legacy, hasLength(235));
    expect(prefs.getString('hoda_theme_mode_v2'), 'dark');
    expect(prefs.getDouble('hoda_reader_scale_v1'), 1.3);
    if (archived42 != null) {
      final archived = (await library.findByUid('martyrs:42'))!;
      expect(archived.title, archived42['name']);
      expect(archived.persian, archived42['excerpt']);
      expect(content.martyrs.map((e) => e.uid), isNot(contains('martyrs:42')));
      expect((await library.findByUid('martyrs:523'))!.title,
          'شهید شعبانعلی یاوری');
      expect((await library.findByUid('martyrs:54'))!.persian,
          startsWith('خدایا مرا علم و آگاهی ده'));
    }
    final deck =
        DatabaseHelper.widgetDecks['martyrs']!.split('|').last.split(',');
    expect(deck, hasLength(313));
    expect(deck, contains('523'));
    expect(deck, isNot(contains('42')));
    expect(deck, isNot(contains('511')));
    expect(deck, contains('556'));
    final previousWill = (await library.findByUid('martyrs:511'))!;
    expect(previousWill.title, 'شهید احمد طاقه باف');
    expect(previousWill.persian,
        'ای ملت مسلمان به داد مردم کردستان برسید خیلی مردم آن مستضعف هستند.');
    final replacementWill = (await library.findByUid('martyrs:556'))!;
    expect(replacementWill.title, 'شهید غلام ملاحی');
    expect(replacementWill.persian, contains('ولایت فقیه'));
    expect(replacementWill.notifPersian, replacementWill.persian);

    for (final entry in daily.dailyItems) {
      expect((await library.findByUid(entry.uid!))!.uid, entry.uid);
    }
    for (final uid in [
      ...ids,
      for (var i = 41; i <= 240; i++) 'nahj_wisdoms:$i',
      for (var i = 41; i <= 223; i++) 'martyrs:$i'
    ]) {
      expect(content.findByUid(uid)?.uid, uid);
      expect((await library.findByUid(uid))?.uid, uid);
    }
    expect(
        (await library.findByUid('nahj_wisdoms:223'))!.title, contains('۲۸۸'));
    expect((await library.findByUid('nahj_wisdoms:57'))!.source,
        contains('بایگانی'));
    for (final item in content.martyrs) {
      final quote = item.notifPersian!;
      expect(quote.trim(), isNotEmpty);
      expect(quote.runes.length, lessThanOrEqualTo(115));
      if (item.persian.runes.length <= 115) {
        expect(quote, item.persian);
      } else {
        expect(item.persian, contains(quote));
      }
      expect(NotificationText.body(quote, item.persian), quote);
      expect(item.persian, isNot(startsWith('خلاصهٔ')));
    }
    expect(content.findByUid('martyrs:246')!.persian,
        'از شما میخواهم که مسجد را ترک نکنید.');
    expect(content.findByUid('martyrs:215')!.source, contains('به روایت پدر'));
    expect(content.findByUid('martyrs:92')!.source, contains('حسن باقری'));
    expect(content.findByUid('martyrs:146')!.source, contains('محمد بروجردی'));
    expect(content.findByUid('martyrs:361')!.source, contains('جهان بیگی'));
    expect(content.findByUid('martyrs:368')!.source, contains('قنبر قنبری'));
    final rows =
        jsonDecode(await File('content/revision22/wisdoms.json').readAsString())
            as List;
    for (final r in rows) {
      final item = content.findByUid('nahj_wisdoms:${r['id']}')!;
      expect(item.arabic, r['arabic']);
      expect(item.persian, r['farsi']);
      expect(item.tafsir, isNotEmpty);
    }
  });
}
