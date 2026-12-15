import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'content_repository.dart';
import 'database_helper.dart';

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

  static Future<void> publish() async {
    try {
      final decks = DatabaseHelper.widgetDecks;
      if (decks.length == 4) await bridge.invokeMethod('rotation', decks);
    } on PlatformException {
      // A launcher failure must never block the home screen.
    } on MissingPluginException {
      // The widget is Android-only.
    }
  }
}
