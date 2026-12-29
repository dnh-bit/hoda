import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

/// Thin data-access layer over the bundled read-only content database.
class DatabaseHelper {
  DatabaseHelper._();

  static Future<Database>? _opening;
  static const String dbName = 'hoda.db';
  static const String assetPath = 'assets/hoda.db';

  /// Revision 8 updates the wills and preserves retired IDs in the archive.
  /// The stamp is an optimization. Check the installed schema too.
  static const int dbContentVersion = 8;

  static const String _stampKey = 'hoda_db_content_version';

  static Future<Database> get database async {
    // Do not copy and open the file twice when startup requests overlap.
    final opening = _opening ??= _initDatabase();
    try {
      return await opening;
    } catch (_) {
      if (identical(_opening, opening)) _opening = null;
      rethrow;
    }
  }

  static Future<Database> _initDatabase() async {
    final path = join(await getDatabasesPath(), dbName);

    final fresh = !await File(path).exists();
    if (fresh) await _copyAsset(path);
    final db = await openDatabase(path, version: 1);
    try {
      final prefs = await SharedPreferences.getInstance();
      final stamp = prefs.getInt(_stampKey) ?? 0;
      if (!fresh && (stamp < dbContentVersion || !await _ready(db))) {
        await _refresh(db, path, earlier: stamp < 5);
      }
      if (fresh && !await _ready(db)) throw StateError('Invalid content asset');
      if (stamp < dbContentVersion) {
        await prefs.setInt(_stampKey, dbContentVersion);
      }
      return db;
    } catch (_) {
      await db.close();
      rethrow;
    }
  }

  static Future<bool> _ready(DatabaseExecutor db) async {
    final tables = await db.rawQuery(
        "SELECT COUNT(*) FROM sqlite_master WHERE type='table' AND name IN ('nahj_legacy','martyr_legacy','martyrs','nahj_wisdoms','verses')");
    if (Sqflite.firstIntValue(tables) != 5) return false;
    final columns = await db.rawQuery('PRAGMA table_info(martyrs)');
    final names = columns.map((row) => row['name']).toSet();
    if (!names.containsAll(['stable_slot', 'attribution', 'publisher'])) {
      return false;
    }
    final archived = await db.rawQuery('PRAGMA table_info(martyr_legacy)');
    if (!archived.any((row) => row['name'] == 'attribution')) return false;
    return Sqflite.firstIntValue(await db.rawQuery(
            'SELECT EXISTS(SELECT 1 FROM verses) AND (SELECT COUNT(*) FROM nahj_wisdoms)=313 AND (SELECT COUNT(*) FROM martyrs)=313 '
            'AND (SELECT COUNT(DISTINCT stable_slot) FROM martyrs)=313 '
            'AND (SELECT COUNT(*) FROM martyr_legacy)=190 '
            'AND NOT EXISTS(SELECT 1 FROM martyrs JOIN martyr_legacy USING(id)) '
            'AND NOT EXISTS(SELECT 1 FROM martyrs WHERE excerpt IS NULL OR notif_excerpt IS NULL '
            'OR length(trim(notif_excerpt))=0 OR length(notif_excerpt)>115 '
            'OR (length(excerpt)<=115 AND notif_excerpt<>excerpt) '
            'OR instr(excerpt,notif_excerpt)=0)')) ==
        1;
  }

  /// Only replace app-owned content. A failed import rolls back the entire
  /// transaction, preserving rotation state, other tables and preferences.
  static Future<void> _refresh(Database installed, String path,
      {required bool earlier}) async {
    final next = '$path.incoming';
    await _copyAsset(next);
    final source =
        await openDatabase(next, readOnly: true, singleInstance: false);
    try {
      if (!await _ready(source)) throw StateError('Invalid upgrade asset');
      await installed.transaction((txn) async {
        for (final table in [
          if (earlier) ...const ['verses', 'hadiths', 'zekr', 'salawat'],
          'nahj_wisdoms',
          'nahj_legacy',
          'martyrs',
          'martyr_legacy',
        ]) {
          final schema = await source.rawQuery(
              "SELECT sql FROM sqlite_master WHERE tbl_name=? AND type IN ('table','index') AND sql IS NOT NULL ORDER BY type DESC",
              [table]);
          await txn.execute('DROP TABLE IF EXISTS $table');
          for (final row in schema) {
            await txn.execute(row['sql'] as String);
          }
          final batch = txn.batch();
          for (final row in await source.query(table)) {
            batch.insert(table, row);
          }
          await batch.commit(noResult: true);
        }
        if (!await _ready(txn)) throw StateError('Incomplete content upgrade');
      });
    } finally {
      await source.close();
      await deleteDatabase(next);
    }
  }

  static Future<void> _copyAsset(String path) async {
    final file = File(path);
    await file.parent.create(recursive: true);
    final data = await rootBundle.load(assetPath);
    final temp = File('$path.tmp');
    await temp.writeAsBytes(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      flush: true,
    );
    await temp.rename(path);
  }

  /// Count dates rather than hours. Anchor the old convention at a fixed
  /// local midnight so the Tehran rotation survives updating the app.
  static int _dayIndex([DateTime? now]) {
    final d = now ?? DateTime.now();
    final anchor =
        DateTime(2024).millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;
    return anchor +
        DateTime.utc(d.year, d.month, d.day)
            .difference(DateTime.utc(2024))
            .inDays;
  }

  // Only the bundled row IDs are immutable. Read the user's rotation state
  // and the selected body again for every pick, including notification previews.
  static final _decks = <String, ({int seed, List<int> ids})>{};

  // Share only the permutation. The widget reads the current cursor from
  // SQLite, including changes made by a manual shuffle, even after process exit.
  static Map<String, String> get widgetDecks => {
        for (final entry in _decks.entries)
          entry.key: '${entry.value.seed}|${entry.value.ids.join(',')}',
      };

  static Map<String, int> get collectionSizes => Map.unmodifiable(
      _decks.map((table, deck) => MapEntry(table, deck.ids.length)));

  static Future<List<int>> _deck(
      DatabaseExecutor db, String table, int seed) async {
    final cached = _decks[table];
    if (cached != null && cached.seed == seed) return cached.ids;
    // Keep the previous rotation position, never substitute a stored UID.
    final order = table == 'martyrs' ? 'stable_slot' : 'id';
    // Private, fixed table names only. Return a compact string per table
    // across the platform channel. IDs have gaps, and order affects the shuffle.
    final result = await db.rawQuery(
      'SELECT group_concat(id) AS ids FROM (SELECT id FROM $table ORDER BY $order)',
    );
    final raw = result.single['ids'] as String?;
    final ids = raw == null ? <int>[] : raw.split(',').map(int.parse).toList();
    final deck = _shuffledIds(ids, seed);
    _decks[table] = (seed: seed, ids: deck);
    return deck;
  }

  /// A scheduled preview and the home screen must use the same rotation.
  /// Only the latter persists the epoch. Advancing the epoch keeps the same
  /// permutation so the shuffle button cannot immediately repeat an item.
  static Future<Map<String, dynamic>?> _pickDaily(
    DatabaseExecutor db,
    String table, {
    required int day,
    required bool persist,
    bool advance = false,
  }) async {
    final rows = await db
        .query('shuffle_state', where: 'table_name = ?', whereArgs: [table]);
    final state = rows.isEmpty ? null : rows.single;
    final savedSeed = (state?['last_index'] as num?)?.toInt();
    final seed =
        savedSeed != null && savedSeed > 0 ? savedSeed : _stableSeed(table);
    final deck = await _deck(db, table, seed);
    if (deck.isEmpty) return null;

    int epoch = day;
    if (state != null) {
      final parts = ((state['shown_ids'] as String?) ?? '').split('|');
      final parsed = int.tryParse(parts.first);
      epoch = parsed != null && parsed >= 0 ? parsed : 0;
      // Treat a legacy bare epoch as stamped today, also for future previews.
      final stamp = (parts.length > 1 ? int.tryParse(parts[1]) : null) ??
          (persist ? day : _dayIndex());
      if (day > stamp) epoch += day - stamp;
    }
    if (advance) epoch++;
    if (persist) {
      final shown = '$epoch|$day';
      final values = {'shown_ids': shown, 'last_index': seed};
      if (state == null) {
        await db.insert('shuffle_state', {'table_name': table, ...values});
      } else if (shown != state['shown_ids'] || savedSeed != seed) {
        await db.update('shuffle_state', values,
            where: 'table_name = ?', whereArgs: [table]);
      }
    }

    final selected = await db.query(table,
        where: 'id = ?', whereArgs: [deck[epoch % deck.length]], limit: 1);
    return selected.isEmpty ? null : selected.single;
  }

  /// The `zekr` row for the weekday of [day] (Persian week, Saturday first).
  static Future<Map<String, dynamic>?> _zekrFor(
      DatabaseExecutor db, DateTime day) async {
    const daysFa = [
      'شنبه',
      'یکشنبه',
      'دوشنبه',
      'سه‌شنبه',
      'چهارشنبه',
      'پنجشنبه',
      'جمعه',
    ];
    final dayName = daysFa[(day.weekday + 1) % 7];
    // The `day` column was authored with ZWNJ («سه‌شنبه») and can drift in
    // spelling across content refreshes, so match on a normalized form.
    String normalize(String input) => input
        .replaceAll('\u200c', ' ') // ZWNJ -> space
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll('ي', 'ی')
        .replaceAll('ك', 'ک')
        .trim();
    final wanted = normalize(dayName);
    final allZekr = await db.query('zekr');
    for (final row in allZekr) {
      if (normalize((row['day'] ?? '') as String) == wanted) return row;
    }
    final any = await db.query('zekr', limit: 1);
    return any.isNotEmpty ? any.first : null;
  }

  /// Preview without writing rotation state, even for a future date.
  static Future<Map<String, dynamic>?> getDailyContentForDay(DateTime day) =>
      _getDailyContentImpl(preview: day);

  /// Deterministic seed per table (stable across launches for the same content).
  static int _stableSeed(String table) {
    var h = 0x811c9dc5;
    for (final code in table.codeUnits) {
      h = (h ^ code) & 0xffffffff;
      h = (h * 0x01000193) & 0xffffffff;
    }
    return h & 0x7fffffff;
  }

  /// Fisher–Yates shuffle of [ids] with [seed]; returns a new list.
  static List<int> _shuffledIds(List<int> ids, int seed) {
    final list = List<int>.of(ids);
    if (list.length < 2) return list;
    var state = seed & 0x7fffffff;
    int nextRandom(int max) {
      // xorshift32: small, fast, deterministic.
      var x = state;
      x ^= x << 13;
      x &= 0x7fffffff;
      x ^= x >> 17;
      x ^= x << 5;
      x &= 0x7fffffff;
      state = x;
      return x % max;
    }

    for (var i = list.length - 1; i > 0; i--) {
      final j = nextRandom(i + 1);
      final tmp = list[i];
      list[i] = list[j];
      list[j] = tmp;
    }
    return list;
  }

  /// Forces a fresh random pick for every daily slot and returns the new
  /// daily selection. Wired to the «تغییر محتوا» button on the home tab.
  static Future<Map<String, dynamic>?> getDailyContentShuffled() {
    return _getDailyContentImpl(advance: true);
  }

  /// Today's selection across all content tables. Returns `null` on failure so
  /// the caller can show a retry UI.
  static Future<Map<String, dynamic>?> getDailyContent() =>
      _getDailyContentImpl();

  static Future<Map<String, dynamic>?> _getDailyContentImpl(
      {DateTime? preview, bool advance = false}) async {
    try {
      final db = await database;

      final now = preview ?? DateTime.now();
      final day = _dayIndex(now);
      return await db.transaction((txn) async {
        Future<Map<String, dynamic>?> pick(String table) => _pickDaily(
              txn,
              table,
              day: day,
              persist: preview == null,
              advance: advance,
            );
        return {
          'verse': await pick('verses'),
          'hadith': await pick('hadiths'),
          'nahj': await pick('nahj_wisdoms'),
          'martyr': await pick('martyrs'),
          'zekr': await _zekrFor(txn, now),
        };
      });
    } catch (_) {
      return null;
    }
  }

  static Future<List<Map<String, dynamic>>> getAllVerses() => _all('verses');

  static Future<List<Map<String, dynamic>>> getAllHadiths() => _all('hadiths');

  static Future<List<Map<String, dynamic>>> getAllMartyrs() => _all('martyrs');

  static Future<List<Map<String, dynamic>>> getAllNahj() async =>
      (await database).query('nahj_wisdoms', orderBy: 'number');

  static Future<List<Map<String, dynamic>>> oldWisdoms() => _all('nahj_legacy');
  static Future<List<Map<String, dynamic>>> oldWills() => _all('martyr_legacy');

  static Future<List<Map<String, dynamic>>> getAllZekr() => _all('zekr');

  /// Rows for the dhikr counter: title, arabic, benefits, instruction,
  /// source and kind (salawat | dua). The salawat rows come first.
  static Future<List<Map<String, dynamic>>> getAllSalawat() async {
    final db = await database;
    return db.query('salawat',
        orderBy: "CASE WHEN kind = 'salawat' THEN 0 ELSE 1 END, id");
  }

  static Future<List<Map<String, dynamic>>> _all(String table) async {
    final db = await database;
    return db.query(table);
  }
}
