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
    if (previous.isEmpty) {
      await old.execute('DROP TABLE nahj_legacy');
      await old.execute('DELETE FROM nahj_wisdoms WHERE number>200');
      await old.execute('DELETE FROM martyrs WHERE id>223');
    } else {
      expect(await old.query('nahj_wisdoms'), hasLength(200));
      expect(await old.query('martyrs'), hasLength(183));
    }
    final verse = (await old.query('verses', limit: 1)).single['id'];
    final hadith = (await old.query('hadiths', limit: 1)).single['id'];
    final ids = [
      'verses:$verse',
      'hadiths:$hadith',
      'martyrs:160',
      'nahj_wisdoms:57'
    ];
    final day = DateTime(2026, 12, 10);
    SharedPreferences.setMockInitialValues({
      'hoda_db_content_version': previous.isEmpty ? 6 : 5,
      'hoda_favorites_v1': ids,
      'seen.${DayLog.key(day)}': ids,
      'hoda_notif_master_v2': false,
      'hoda_salawat_total': 63,
    });
    await old.execute('CREATE TABLE custom_local (n INTEGER)');
    await old.insert('custom_local', {'n': 81});
    await old.rawInsert(
        "INSERT OR REPLACE INTO shuffle_state VALUES ('martyrs','12|21000',71)");
    final before = await old.query('shuffle_state');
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
        previous.isEmpty ? 6 : 5);
    await retry.execute('DROP VIEW nahj_legacy');
    await retry.close();
    final db = await DatabaseHelper.database;
    addTearDown(db.close);
    expect(await db.query('shuffle_state'), before);
    expect((await db.query('custom_local')).single['n'], 81);
    expect((await db.rawQuery('PRAGMA integrity_check')).single.values.single,
        'ok');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt('hoda_db_content_version'), 6);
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
    expect(content.legacy, hasLength(49));
    final widgetUid = DayLog.entry(day, daily)!['uid']!;
    expect((await library.findByUid(widgetUid))!.uid, daily.dailyVerse!.uid);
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
    for (final table in ['martyrs', 'nahj_wisdoms']) {
      final file = table == 'martyrs' ? 'wills' : 'wisdoms';
      final rows =
          jsonDecode(await File('content/revision22/$file.json').readAsString())
              as List;
      for (final r in rows) {
        final item = content.findByUid('$table:${r['id']}')!;
        if (table == 'martyrs') {
          expect(item.source, r['name']);
          expect(item.persian, r['excerpt']);
          expect(item.note, contains(Uri.decodeFull(r['source_url'])));
          expect(NotificationText.body(item.notifPersian, item.persian),
              r['notif_excerpt']);
        } else {
          expect(item.arabic, r['arabic']);
          expect(item.persian, r['farsi']);
          expect(item.tafsir, r['tafsir']);
        }
      }
    }
  });
}
