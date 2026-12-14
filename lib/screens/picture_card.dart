import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/daily_content.dart';
import '../services/day_log.dart';

class PictureCard extends StatelessWidget {
  PictureCard(this.content, {super.key});
  final DailyContent content;
  late final image = render(content);
  static Future<Uint8List> render(DailyContent item) async {
    if (!item.hasArabic || (!item.hasPersian && !item.hasTafsir)) {
      throw StateError('missing text');
    }
    final parts = [
      ('هُدا   ◆   ${item.title}', 38.0, false),
      (item.arabic, 56.0, true),
      (item.hasPersian ? item.persian : item.tafsir!, 42.0, false),
      (
        item.hasSource ? 'منبع • ${item.source}' : 'منبع ثبت نشده است',
        34.0,
        false
      )
    ];
    final painters = <TextPainter>[];
    try {
      for (final part in parts) {
        painters.add(TextPainter(
            text: TextSpan(
                text: part.$1,
                style: TextStyle(
                    fontFamily: part.$3 ? 'Amiri' : 'Vazirmatn',
                    fontSize: part.$2,
                    height: 1.75,
                    color: part.$3
                        ? const Color(0xff005d54)
                        : const Color(0xff17383a))),
            textDirection: TextDirection.rtl,
            textAlign: TextAlign.center)
          ..layout(minWidth: 900, maxWidth: 900));
      }
      final height = painters.fold<double>(290, (h, p) => h + p.height).ceil();
      if (height > 4096) throw RangeError('long');
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec);
      canvas.drawColor(const Color(0xfffffbef), BlendMode.src);
      canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(28, 28, 1024, height - 56.0),
              const Radius.circular(40)),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 5
            ..color = const Color(0xffb89c54));
      double y = 85;
      for (final p in painters) {
        p.paint(canvas, Offset(90, y));
        y += p.height + 40;
      }
      final pic = rec.endRecording();
      try {
        final img = await pic.toImage(1080, height);
        try {
          return (await img.toByteData(format: ui.ImageByteFormat.png))!
              .buffer
              .asUint8List();
        } finally {
          img.dispose();
        }
      } finally {
        pic.dispose();
      }
    } finally {
      for (final p in painters) {
        p.dispose();
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('کارت تصویری')),
      body: SafeArea(
          child: FutureBuilder<Uint8List>(
              future: image,
              builder: (_, s) {
                if (s.hasError) {
                  return Center(
                      child: Text(s.error is RangeError
                          ? 'متن برای یک تصویر خوانا بلند است. از اشتراک متنی استفاده کنید.'
                          : 'ساخت تصویر ممکن نشد. متن را بررسی کنید.'));
                }
                if (!s.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                return Column(children: [
                  Expanded(
                      child: SingleChildScrollView(
                          child:
                              Image.memory(s.data!, width: double.infinity))),
                  FilledButton.icon(
                      icon: const Icon(Icons.share),
                      label: const Text('اشتراک تصویر'),
                      onPressed: () async {
                        try {
                          await DayLog.bridge.invokeMethod('share', s.data!);
                        } catch (_) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                    content: Text('اشتراک تصویر ممکن نشد')));
                          }
                        }
                      })
                ]);
              })));
}
