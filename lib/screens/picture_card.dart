import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/daily_content.dart';
import '../services/day_log.dart';
import '../utils/content_actions.dart';

Future<void> _send(BuildContext context, DailyContent item,
    [Uint8List? png]) async {
  try {
    if (png == null) {
      await DayLog.bridge
          .invokeMethod('shareText', ContentActions.plainText(item));
    } else {
      await DayLog.bridge.invokeMethod('share', png);
    }
  } on Exception {
    if (context.mounted) {
      ContentActions.toast(context, 'اشتراک‌گذاری ممکن نشد',
          icon: Icons.error_outline);
    }
  }
}

Future<void> showShareOptions(BuildContext context, DailyContent item) async {
  if (!item.supportsImage) return _send(context, item);
  final image = await showModalBottomSheet<bool>(
    context: context,
    useSafeArea: true,
    builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
      ListTile(
          leading: const Icon(Icons.text_snippet_outlined),
          title: const Text('اشتراک متن'),
          onTap: () => Navigator.pop(sheet, false)),
      ListTile(
          leading: const Icon(Icons.image_outlined),
          title: const Text('پیش‌نمایش تصویر'),
          onTap: () => Navigator.pop(sheet, true)),
    ]))),
  );
  if (!context.mounted || image == null) return;
  if (image) {
    await Navigator.push(
        context, MaterialPageRoute<void>(builder: (_) => PictureCard(item)));
  } else {
    await _send(context, item);
  }
}

class PictureCard extends StatefulWidget {
  const PictureCard(this.content, {super.key});
  final DailyContent content;

  static List<(String, double, bool)> lines(DailyContent item,
          {bool onlyPersian = false}) =>
      [
        (item.title, 38.0, false),
        if (!onlyPersian) (item.arabic, 56.0, true),
        (
          item.hasPersian ? item.persian : 'مفهوم • ${item.tafsir!}',
          43.0,
          false
        ),
        if (item.translationCredit != null)
          (item.translationCredit!, 34.0, false),
        (
          item.hasSource ? 'منبع • ${item.source}' : 'منبع ثبت نشده است',
          34.0,
          false
        ),
      ];

  static Future<Uint8List> render(DailyContent item,
      {bool onlyPersian = false}) async {
    if (!item.hasArabic || (!item.hasPersian && !item.hasTafsir)) {
      throw StateError('missing text');
    }
    const green = Color(0xff005d54);
    const gold = Color(0xffb89c54);
    final painters = <TextPainter>[];
    TextPainter paragraph(String text, double size, bool arabic,
        {double width = 900}) {
      final p = TextPainter(
          text: TextSpan(
              text: text,
              style: TextStyle(
                  fontFamily: arabic ? 'Amiri' : 'Vazirmatn',
                  fontSize: size,
                  height: arabic ? 1.85 : 1.65,
                  color: arabic ? green : const Color(0xff17383a))),
          textDirection: TextDirection.rtl,
          textAlign: TextAlign.right);
      painters.add(p);
      return p..layout(minWidth: width, maxWidth: width);
    }

    ui.Image? logo;
    try {
      final blocks = [
        for (final (text, size, ar) in lines(item, onlyPersian: onlyPersian))
          paragraph(text, size, ar)
      ];
      final name = paragraph('هُدا؛ همراه معنوی روزانه', 40, false, width: 728);
      final motto = paragraph('هر روز یک لقمهٔ معنوی', 34, false, width: 728);
      final footer = blocks.fold<double>(74, (y, p) => y + p.height + 32);
      final height = (footer + 38 + name.height + motto.height + 80).ceil();
      if (height > 4096) throw RangeError('long');

      final data = await rootBundle.load('assets/brand/app-profile.png');
      final codec = await ui.instantiateImageCodec(Uint8List.sublistView(data),
          targetWidth: 144);
      try {
        logo = (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec);
      canvas.drawColor(const Color(0xfffffbef), BlendMode.src);
      canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(28, 28, 1024, height - 56.0),
              const Radius.circular(40)),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 5
            ..color = gold);
      double y = 74;
      for (final p in blocks) {
        p.paint(canvas, Offset(90, y));
        y += p.height + 32;
      }
      canvas.drawLine(
          Offset(90, footer),
          Offset(990, footer),
          Paint()
            ..color = gold
            ..strokeWidth = 3);
      final badge = Rect.fromLTWH(854, footer + 35, 136, 136);
      canvas.save();
      canvas.clipPath(Path()..addOval(badge));
      canvas.drawImageRect(
          logo,
          Rect.fromLTWH(0, 0, logo.width.toDouble(), logo.height.toDouble()),
          badge,
          Paint()..filterQuality = FilterQuality.high);
      canvas.restore();
      name.paint(canvas, Offset(90, footer + 38));
      motto.paint(canvas, Offset(90, footer + 38 + name.height));
      final pic = rec.endRecording();
      try {
        final img = await pic.toImage(1080, height);
        try {
          return Uint8List.sublistView(
              (await img.toByteData(format: ui.ImageByteFormat.png))!);
        } finally {
          img.dispose();
        }
      } finally {
        pic.dispose();
      }
    } finally {
      logo?.dispose();
      for (final p in painters) {
        p.dispose();
      }
    }
  }

  @override
  State<PictureCard> createState() => _PictureCardState();
}

class _PictureCardState extends State<PictureCard> {
  bool onlyPersian = false;
  late Future<Uint8List> image = PictureCard.render(widget.content);
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final item = widget.content;
    return Scaffold(
        appBar: AppBar(
            backgroundColor: colors.surface,
            foregroundColor: colors.onSurface,
            iconTheme: IconThemeData(color: colors.onSurface),
            titleTextStyle:
                theme.textTheme.titleLarge?.copyWith(color: colors.onSurface),
            systemOverlayStyle:
                ThemeData.estimateBrightnessForColor(colors.surface) ==
                        Brightness.dark
                    ? SystemUiOverlayStyle.light
                    : SystemUiOverlayStyle.dark,
            title: const Text('پیش‌نمایش تصویر')),
        body: SafeArea(
            child: FutureBuilder<Uint8List>(
                key: ValueKey(onlyPersian),
                future: image,
                builder: (context, s) {
                  final bytes = s.data;
                  return Column(children: [
                    Expanded(
                        child: SingleChildScrollView(
                            padding: const EdgeInsets.all(12),
                            child: Column(children: [
                              if (item.hasArabic && item.hasPersian)
                                Wrap(spacing: 10, children: [
                                  for (final choice in [false, true])
                                    ChoiceChip(
                                        showCheckmark: true,
                                        checkmarkColor: colors.onSurface,
                                        label: Text(choice
                                            ? 'فقط فارسی'
                                            : 'عربی و فارسی'),
                                        selected: choice == onlyPersian,
                                        onSelected: bytes == null && !s.hasError
                                            ? null
                                            : (selected) {
                                                if (selected) {
                                                  setState(() {
                                                    onlyPersian = choice;
                                                    image = PictureCard.render(
                                                        item,
                                                        onlyPersian: choice);
                                                  });
                                                }
                                              }),
                                ]),
                              const SizedBox(height: 12),
                              if (s.hasError)
                                Text(s.error is RangeError
                                    ? 'متن برای یک تصویر خوانا بلند است. متن کامل را به‌صورت متنی بفرستید.'
                                    : 'ساخت تصویر ممکن نشد. می‌توانید متن را به اشتراک بگذارید.')
                              else if (bytes == null)
                                const CircularProgressIndicator()
                              else
                                ConstrainedBox(
                                    constraints:
                                        const BoxConstraints(maxWidth: 540),
                                    child: Image.memory(bytes,
                                        width: double.infinity,
                                        semanticLabel: linesForReader(item))),
                            ]))),
                    Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                        child: FilledButton.icon(
                            icon: const Icon(Icons.share_outlined),
                            label: Text(
                                s.hasError ? 'اشتراک متن' : 'اشتراک تصویر'),
                            onPressed: bytes == null && !s.hasError
                                ? null
                                : () => _send(context, item, bytes))),
                  ]);
                })));
  }

  String linesForReader(DailyContent item) =>
      PictureCard.lines(item, onlyPersian: onlyPersian)
          .map((e) => e.$1)
          .join('\n');
}
