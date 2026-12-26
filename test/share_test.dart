import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoda/models/daily_content.dart';
import 'package:hoda/screens/content_detail_screen.dart';
import 'package:hoda/screens/picture_card.dart';
import 'package:hoda/services/content_repository.dart';
import 'package:hoda/services/day_log.dart';
import 'package:hoda/theme/hoda_theme.dart';
import 'package:hoda/utils/content_actions.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late DailyContent wisdom, short, long, verse, hadith, lengthy, will, noSource;
  const dir = String.fromEnvironment('HODA_QA_DIR');
  const screen = ValueKey('qa-screen');
  Future<void> capture(WidgetTester t, String name) async {
    if (dir.isEmpty) return;
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(screen));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      try {
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('$dir/$name.png')
            .writeAsBytes(Uint8List.sublistView(bytes!));
      } finally {
        image.dispose();
      }
    });
  }

  final calls = <MethodCall>[];
  setUpAll(() async {
    if (dir.isNotEmpty) {
      await (FontLoader('MaterialIcons')
            ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf')))
          .load();
    }
    sqfliteFfiInit();
    final db = await databaseFactoryFfiNoIsolate.openDatabase(
        File('assets/hoda.db').absolute.path,
        options: OpenDatabaseOptions(readOnly: true));
    Future<DailyContent> get(int n) async =>
        ContentRepository.nahjFrom((await db.query('nahj_wisdoms',
                where: 'reference_number=?', whereArgs: [n]))
            .single);
    verse = ContentRepository.verseFrom(
        (await db.query("verses", where: "id=12")).single,
        title: "آیهٔ قرآن");
    wisdom = await get(38);
    short = await get(1);
    long = await get(147);
    hadith = ContentRepository.hadithFrom(
        (await db.query('hadiths', where: 'id=167')).single);
    lengthy = ContentRepository.hadithFrom(
        (await db.query('hadiths', where: 'id=87')).single);
    will = ContentRepository.martyrFrom(
        (await db.query('martyrs', where: 'id=297')).single);
    noSource = ContentRepository.martyrFrom(
        (await db.query('martyrs', where: 'id=47')).single);
    await db.close();
    for (final family in ['Amiri', 'Vazirmatn']) {
      await (FontLoader(family)
            ..addFont(rootBundle.load('assets/fonts/$family-Regular.ttf')))
          .load();
    }
  });
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(DayLog.bridge, (call) async {
      calls.add(call);
      return null;
    });
  });

  test(
      'real wisdom 38 retains complete Persian, Arabic, source and separate credit',
      () {
    expect(wisdom.uid, 'nahj_wisdoms:77');
    expect(wisdom.title, 'حکمت ۳۸');
    final text = ContentActions.plainText(wisdom);
    expect(text, contains(wisdom.arabic));
    expect(text, contains(wisdom.persian));
    expect(text, contains('برگردان پیشنهادی هُدا'));
    expect(text, endsWith('— نهج‌البلاغه'));
    expect(text, isNot(contains('دشتی')));
    expect(PictureCard.lines(wisdom).map((e) => e.$1), [
      wisdom.title,
      wisdom.arabic,
      wisdom.persian,
      wisdom.translationCredit,
      'منبع • نهج‌البلاغه'
    ]);
    const other = DailyContent(
        uid: 'martyrs:1', title: 'نام', note: 'محل', persian: 'نمونه');
    expect(other.translationCredit, isNull);
    expect(other.supportsImage, isTrue);
    expect(PictureCard.lines(other).last.$1, 'منبع ثبت نشده است');
  });

  test('PNG samples have a painted logo at the bottom in both language modes',
      () async {
    for (final (name, item, fa) in [
      ('hoda-38', wisdom, false),
      ('hoda-38-fa', wisdom, true),
      ('hoda-1', short, false),
      ('hoda-verse', verse, false),
      ('hadith-167', hadith, false),
      ('hadith-87', lengthy, false),
      ('hadith-fa', hadith, true),
      ('will-297', will, false),
      ('will-47', noSource, false)
    ]) {
      final png = await PictureCard.render(item, onlyPersian: fa);
      final codec = await ui.instantiateImageCodec(png);
      final img = (await codec.getNextFrame()).image;
      expect(img.width, 1080);
      expect(img.height, inInclusiveRange(500, 4096));
      final pixels = (await img.toByteData())!;
      int painted = 0;
      for (int y = img.height - 193; y < img.height - 96; y++) {
        for (int x = 875; x < 969; x++) {
          if (pixels.getUint8((y * 1080 + x) * 4) < 220) painted++;
        }
      }
      expect(painted, greaterThan(2000));
      img.dispose();
      codec.dispose();
      if (dir.isNotEmpty) await File('$dir/$name.png').writeAsBytes(png);
    }
  });

  Future<void> enter(WidgetTester t, DailyContent item, ThemeData theme) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(360, 590);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(MaterialApp(
        theme: theme,
        home: Directionality(
            textDirection: TextDirection.rtl,
            child: ContentDetailScreen(content: item)),
        builder: (_, child) => RepaintBoundary(
            key: screen,
            child: Directionality(
                textDirection: TextDirection.rtl, child: child!))));
    await t.pumpAndSettle();
    expect(find.byTooltip('اشتراک‌گذاری'), findsOneWidget);
    await t.tap(find.byTooltip('اشتراک‌گذاری'));
    await t.pumpAndSettle();
  }

  Future<void> ready(WidgetTester t) async {
    for (int i = 0;
        i < 500 &&
            (find.byType(Image).evaluate().isEmpty ||
                t.getSize(find.byType(Image)).height == 0) &&
            find.textContaining("بلند است").evaluate().isEmpty;
        i++) {
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
      await t.pump(const Duration(milliseconds: 30));
    }
    await t.pumpAndSettle();
  }

  testWidgets(
      'text share from detail sends the complete wisdom through Android channel',
      (t) async {
    await enter(t, wisdom, HodaTheme.light);
    await capture(t, 'share-options');
    await t.tap(find.text('اشتراک متن'));
    await t.pumpAndSettle();
    expect(calls.single.method, 'shareText');
    expect(calls.single.arguments, ContentActions.plainText(wisdom));
  });

  testWidgets('dismiss share options without sending or rendering', (t) async {
    await enter(t, wisdom, HodaTheme.light);
    await t.tapAt(const Offset(30, 80));
    await t.pumpAndSettle();
    expect(calls, isEmpty);
    expect(find.byType(PictureCard), findsNothing);
    expect(find.byTooltip('اشتراک‌گذاری'), findsOneWidget);
  });
  for (final dark in [false, true]) {
    testWidgets(
        'scrollable preview keeps header and action visible, dark=$dark',
        (t) async {
      await enter(t, wisdom, dark ? HodaTheme.dark : HodaTheme.light);
      await t.tap(find.text('پیش‌نمایش تصویر'));
      await t.pump();
      await ready(t);
      await capture(t, dark ? 'preview-dark' : 'preview-light');
      final bar = t.widget<AppBar>(find.byType(AppBar));
      for (final color in [bar.iconTheme!.color!, bar.titleTextStyle!.color!]) {
        final l = [
          color.computeLuminance(),
          bar.backgroundColor!.computeLuminance()
        ]..sort();
        expect((l.last + 0.05) / (l.first + 0.05), greaterThanOrEqualTo(4.5));
      }
      final image = find.byType(Image);
      final share = find.text('اشتراک تصویر');
      final actionY = t.getCenter(share).dy;
      final top = t.getTopLeft(image).dy;
      expect(t.widget<Image>(image).semanticLabel, contains(wisdom.arabic));
      await t.dragFrom(const Offset(180, 300), const Offset(0, -460));
      await t.pumpAndSettle();
      expect(t.getTopLeft(image).dy, lessThan(top));
      expect(t.getCenter(share).dy, actionY);
      expect(t.getBottomLeft(image).dy, lessThan(t.getTopLeft(share).dy));
      if (!dark) await capture(t, 'preview-footer');
      await t.dragFrom(const Offset(180, 200), const Offset(0, 450));
      await t.pumpAndSettle();
      await t.tap(find.text('فقط فارسی'));
      await t.pump();
      await ready(t);
      final current = t.widget<Image>(image);
      expect(current.semanticLabel, isNot(contains(wisdom.arabic)));
      expect(current.semanticLabel, contains(wisdom.persian));
      await t.tap(share);
      await t.pump();
      expect(calls.single.method, 'share');
      expect(calls.single.arguments, (current.image as MemoryImage).bytes);
    });
  }
  testWidgets('oversized wisdom 147 offers full text instead of clipping',
      (t) async {
    await enter(t, long, HodaTheme.light);
    await t.tap(find.text('پیش‌نمایش تصویر'));
    await t.pump();
    await ready(t);
    await capture(t, 'long-147');
    expect(find.textContaining('بلند است'), findsOneWidget);
    await t.tap(find.text('اشتراک متن'));
    await t.pump();
    expect(calls.single.arguments, contains(long.persian));
    expect(calls.single.arguments, contains(long.arabic));
  });

  test('will excerpt, author and reference stay separate, no URL in PNG',
      () async {
    final parts = PictureCard.lines(will).map((e) => e.$1).toList();
    expect(parts.first, contains(will.source));
    expect(parts[1],
        'از شما می‌خواهم که این بنده حقیرتان را ببخشید و اگر ناراحتی از جانب من بوده است مرا حلال کنید.');
    expect(noSource.source, contains('نقل منتسب'));
    expect(parts.last, contains('نوید شاهد'));
    expect(parts.last, contains('634835'));
    expect(parts.join(), isNot(contains('http')));
    expect(ContentActions.plainText(will), contains(will.referenceUrl));
    expect(PictureCard.lines(noSource).last.$1, 'منبع ثبت نشده است');
    expect(PictureCard.lines(hadith).last.$1, contains(hadith.source));
    expect(PictureCard.lines(hadith, onlyPersian: true).map((e) => e.$1),
        isNot(contains(hadith.arabic)));
    const fa =
        DailyContent(uid: 'hadiths:1', title: 'حدیث', persian: 'متن آزمون');
    expect(PictureCard.lines(fa).length, 3);
    expect(await PictureCard.render(fa), isNotEmpty);
  });
  for (final isWill in [true, false]) {
    testWidgets('detail to exact PNG through Android channel, will=$isWill',
        (t) async {
      final item = isWill ? will : hadith;
      await enter(t, item, HodaTheme.light);
      await t.tap(find.text('پیش‌نمایش تصویر'));
      await t.pump();
      await ready(t);
      expect(find.text('فقط فارسی'), isWill ? findsNothing : findsOneWidget);
      final current = t.widget<Image>(find.byType(Image));
      expect(current.semanticLabel, contains(item.persian));
      await t.tap(find.text('اشتراک تصویر'));
      await t.pump();
      expect(calls.single.method, 'share');
      expect(calls.single.arguments, (current.image as MemoryImage).bytes);
    });
  }
  testWidgets('long will sends the entire text after explicit fallback',
      (t) async {
    final item = DailyContent(
        uid: 'martyrs:1', title: 'آزمون', persian: will.persian * 40);
    await enter(t, item, HodaTheme.dark);
    await t.tap(find.text('پیش‌نمایش تصویر'));
    await t.pump();
    await ready(t);
    expect(find.textContaining('بلند است'), findsOneWidget);
    await t.tap(find.text('اشتراک متن'));
    await t.pump();
    expect(calls.single.arguments, contains(item.persian));
  });
}
