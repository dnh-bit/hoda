import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/daily_content.dart';
import '../services/day_log.dart';
import '../utils/content_actions.dart';
import '../utils/fa_num.dart';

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
        (
          item.isWill
              ? (item.hasSource ? 'وصیت • ${item.source}' : item.title)
              : item.title,
          46.0,
          false
        ),
        if (!onlyPersian && item.hasArabic) (item.arabic, 58.0, true),
        (
          item.hasPersian ? item.persian : 'مفهوم • ${item.tafsir!}',
          46.0,
          false
        ),
        if (item.translationCredit != null)
          (item.translationCredit!, 38.0, false),
        (
          item.imageReference.isNotEmpty
              ? 'منبع • ${item.imageReference}'
              : 'منبع ثبت نشده است',
          38.0,
          false
        ),
      ];

  static Future<Uint8List> render(DailyContent item,
      {bool onlyPersian = false}) async {
    if (!item.hasPersian && !item.hasTafsir) {
      throw StateError('missing text');
    }
    const green = Color(0xff005d54);
    const gold = Color(0xffcfac62);
    const pine = Color(0xff073d39);
    const paper = Color(0xfffffaed);
    final painters = <TextPainter>[];
    TextPainter paragraph(String text, double size, bool arabic,
        {double width = 884, Color? color, bool center = false}) {
      final p = TextPainter(
          text: TextSpan(
              text: text,
              style: TextStyle(
                  fontFamily: arabic ? 'Amiri' : 'Vazirmatn',
                  fontSize: size,
                  height: arabic ? 1.85 : 1.65,
                  color: color ?? (arabic ? green : const Color(0xff17383a)))),
          textDirection: TextDirection.rtl,
          textAlign: center ? TextAlign.center : TextAlign.right);
      painters.add(p);
      return p..layout(minWidth: width, maxWidth: width);
    }

    ui.Image? logo;
    try {
      final parts = lines(item, onlyPersian: onlyPersian);
      final title = paragraph(
          FaNum.digits(parts.first.$1), parts.first.$2, false,
          width: 720, color: paper, center: true);
      final ar = onlyPersian || !item.hasArabic
          ? null
          : paragraph(item.arabic, 58, true);
      final fa = paragraph(parts[ar == null ? 1 : 2].$1, 46, false);
      final source =
          paragraph(FaNum.digits(parts.last.$1), 38, false, color: green);
      final credit = item.translationCredit == null
          ? null
          : paragraph(item.translationCredit!, 38, false,
              color: const Color(0xff715730));
      final name = paragraph('هُدا؛ همراه معنوی روزانه', 40, false,
          width: 728, color: paper);
      final motto = paragraph('هر روز یک لقمهٔ معنوی', 34, false,
          width: 728, color: const Color(0xffffda90));
      final head = title.height + 108;
      final faTop = head + 66 + (ar == null ? 0 : ar.height + 78);
      final meta = faTop + fa.height + 68;
      final footer = meta + source.height + (credit?.height ?? 0) + 58;
      final height = (footer + 244).ceil();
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
      canvas.drawColor(pine, BlendMode.src);
      final pen = Paint()
        ..color = gold
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5;
      void star(double x, double y, double radius, {bool faint = false}) {
        canvas.save();
        canvas.translate(x, y);
        final paint = faint
            ? (Paint()
              ..color = gold.withOpacity(.22)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2)
            : pen;
        for (int i = 0; i < 2; i++) {
          canvas.drawRect(
              Rect.fromCenter(
                  center: Offset.zero,
                  width: radius * 1.414,
                  height: radius * 1.414),
              paint);
          canvas.rotate(.7853981634);
        }
        canvas.drawCircle(Offset.zero, radius * .39, paint);
        canvas.restore();
      }

      for (final x in [0.0, 1080.0]) {
        for (final y in [0.0, head, footer, height.toDouble()]) {
          star(x, y, 124, faint: true);
          star(x, y, 78, faint: true);
        }
      }
      title.paint(canvas, const Offset(180, 54));
      star(116, head / 2, 35);
      star(964, head / 2, 35);
      final page = RRect.fromRectAndRadius(
          Rect.fromLTRB(38, head, 1042, footer), const Radius.circular(46));
      canvas.drawRRect(page, Paint()..color = paper);
      canvas.drawRRect(page.deflate(13), pen);
      canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(21, 21, 1038, height - 42.0),
              const Radius.circular(52)),
          pen);
      if (ar != null) {
        ar.paint(canvas, Offset(98, head + 66));
        final y = faTop - 39;
        canvas.drawLine(Offset(322, y), Offset(501, y), pen);
        star(540, y, 20);
        canvas.drawLine(Offset(579, y), Offset(758, y), pen);
      }
      fa.paint(canvas, Offset(98, faTop));
      canvas.drawLine(Offset(98, meta - 33), Offset(982, meta - 33), pen);
      source.paint(canvas, Offset(98, meta));
      credit?.paint(canvas, Offset(98, meta + source.height));
      final badge = Rect.fromLTWH(854, footer + 46, 136, 136);
      canvas.drawOval(badge.inflate(7), pen);
      canvas.drawOval(badge, Paint()..color = paper);
      canvas.save();
      canvas.clipPath(Path()..addOval(badge));
      canvas.drawImageRect(
          logo,
          Rect.fromLTWH(0, 0, logo.width.toDouble(), logo.height.toDouble()),
          badge,
          Paint()..filterQuality = FilterQuality.high);
      canvas.restore();
      name.paint(canvas, Offset(90, footer + 51));
      motto.paint(canvas, Offset(90, footer + 51 + name.height));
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
