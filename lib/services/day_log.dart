import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'content_repository.dart';
import '../utils/jalali_date.dart';

class DayLog {
  static const bridge = MethodChannel('hoda/cards');
  static String key(DateTime d) => d.toIso8601String().substring(0, 10);
  static List<DateTime> previous(DateTime d) =>
      List.generate(7, (i) => DateTime(d.year, d.month, d.day - i - 1));
  static Future<void> record(DateTime day, HodaContent c) async {
    final ids = c.dailyItems.map((e) => e.uid).whereType<String>().toList();
    if (ids.length != 4) return;
    final p = await SharedPreferences.getInstance();
    final valid = {day, ...previous(day)}.map((d) => 'seen.${key(d)}').toSet();
    await p.setStringList('seen.${key(day)}', ids);
    for (final k in p
        .getKeys()
        .where((k) => k.startsWith('seen.') && !valid.contains(k))
        .toList()) {
      await p.remove(k);
    }
  }

  static Future<List<String>> read(DateTime day) async =>
      (await SharedPreferences.getInstance())
          .getStringList('seen.${key(day)}') ??
      [];
  static Map<String, String>? entry(DateTime day, HodaContent c) {
    final item = c.dailyVerse;
    if (item == null || item.uid == null || !item.hasPersian) return null;
    final text = item.persian.replaceAll(RegExp(r'\s+'), ' ').trim();
    return {
      'day': key(day),
      'label': JalaliDate.dateFa(day),
      'uid': item.uid!,
      'text': text.runes.length > 110
          ? '${String.fromCharCodes(text.runes.take(109))}…'
          : text
    };
  }

  static int _version = 0;
  static Future<void> publish(DateTime day, HodaContent c) async {
    final version = ++_version;
    try {
      final today = entry(day, c);
      final active = await bridge.invokeMethod<bool>('today', today);
      if (active != true) return;
      final rows = <Map<String, String>>[];
      for (var i = 1; i <= 7; i++) {
        final date = DateTime(day.year, day.month, day.day + i);
        final row = entry(date, await ContentRepository.loadDailyFor(date));
        if (version != _version) return;
        if (row != null) rows.add(row);
      }
      await bridge.invokeMethod('future', rows);
    } catch (_) {/* Optional launcher integration. */}
  }
}
