import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:hoda/services/theme_controller.dart';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoda/app.dart';
import 'package:hoda/services/day_log.dart';
import 'package:hoda/screens/history.dart';
import 'package:hoda/screens/content_detail_screen.dart';
import 'package:hoda/screens/content_list_view.dart';
import 'package:hoda/screens/favorites_screen.dart';
import 'package:hoda/screens/home_tab.dart';
import 'package:hoda/screens/onboarding_screen.dart';
import 'package:hoda/screens/salawat_screen.dart';
import 'package:hoda/screens/search_screen.dart';
import 'package:hoda/services/database_helper.dart';
import 'package:hoda/services/notification_service.dart';
import 'package:hoda/widgets/content_card.dart';
import 'package:hoda/widgets/hoda_nav_bar.dart';
import 'package:hoda/widgets/motion.dart';
import 'package:hoda/widgets/quick_tile.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('reduced motion skips fades, press scaling and number tween',
      (tester) async {
    var taps = 0;
    Widget surface(bool reduced) => MediaQuery(
          data: MediaQueryData(disableAnimations: reduced),
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: Reveal(
              delay: const Duration(milliseconds: 500),
              child: PressableScale(
                onTap: () => taps++,
                child: const AnimatedFaNumber(value: 47),
              ),
            ),
          ),
        );
    await tester.pumpWidget(surface(false));
    expect(tester.widget<Opacity>(find.byType(Opacity)).opacity, 0);
    // A running delay is cancelled when Android's setting changes.
    await tester.pumpWidget(surface(true));
    expect(find.byType(Opacity), findsNothing);
    expect(find.byType(Transform), findsNothing);
    expect(find.text('۴۷'), findsOneWidget);
    await tester.tap(find.text('۴۷'));
    expect(taps, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(surface(true));
    expect(find.byType(Opacity), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'home displays daily cards immediately, then loads tabs, search and saved rows offline',
      (tester) async {
    const output = String.fromEnvironment('HODA_QA_DIR');
    const screen = ValueKey('qa-screen');
    Future<void> capture(WidgetTester t, String name) async {
      if (output.isEmpty) return;
      final boundary =
          t.renderObject<RenderRepaintBoundary>(find.byKey(screen));
      await t.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2);
        try {
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await File('$output/$name.png')
              .writeAsBytes(Uint8List.sublistView(bytes!));
        } finally {
          image.dispose();
        }
      });
    }

    if (output.isNotEmpty) {
      await tester.runAsync(() async {
        for (final family in [
          'MaterialIcons',
          'Vazirmatn',
          'Amiri',
          'Lalezar'
        ]) {
          final loader = (FontLoader(family)
            ..addFont(rootBundle.load(family == 'MaterialIcons'
                ? 'fonts/MaterialIcons-Regular.otf'
                : 'assets/fonts/$family-Regular.ttf')));
          if (family == 'Vazirmatn' || family == 'Amiri') {
            loader.addFont(rootBundle.load('assets/fonts/$family-Bold.ttf'));
          }
          await loader.load();
        }
      });
    }
    final dir = Directory.systemTemp.createTempSync('hoda-home-');
    addTearDown(() => dir.deleteSync(recursive: true));
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    await databaseFactory.setDatabasesPath(dir.path);
    File('assets/hoda.db').copySync('${dir.path}/hoda.db');
    SharedPreferences.setMockInitialValues({
      kOnboardingDoneKey: true,
      'hoda_db_content_version': DatabaseHelper.dbContentVersion,
      'hoda_favorites_v1': <String>['zekr:7'],
      'hoda_notif_master_v2': false,
      'hoda_notif_schedules_v2': '[]',
    });
    await tester.binding.setSurfaceSize(const Size(412, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final home = find.byType(HomeTab);
    final cards = find.byType(ContentCard);
    final lists = find.byType(ContentListView);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('dexterous.com/flutter/local_notifications');
    final published = <Map<String, String>>[];
    messenger.setMockMethodCallHandler(DayLog.bridge, (call) async {
      if (call.method == 'rotation') {
        published.add(Map<String, String>.from(call.arguments as Map));
      }
      return null;
    });
    final cancellations = <int>[];
    final checkedAfterHome = <bool>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'initialize':
          return true;
        case 'getNotificationAppLaunchDetails':
          return {'notificationLaunchedApp': false};
        case 'pendingNotificationRequests':
          checkedAfterHome.add(home.evaluate().isNotEmpty);
          if (cancellations.isEmpty) {
            return [
              {'id': 1000, 'title': 'old', 'body': '//example.org'}
            ];
          }
          return [];
        case 'cancel':
          cancellations.add(call.arguments['id'] as int);
      }
      return null;
    });
    tester.binding.addPostFrameCallback((_) {
      NotificationService.handleAppLaunchTap();
    });
    Future<void> until(bool Function() done) async {
      for (var i = 0; i < 250 && !done(); i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 2)));
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(done(), isTrue);
    }

    Future<void> tab(String label) async {
      await tester.tap(find.descendant(
          of: find.byType(HodaNavBar), matching: find.text(label)));
      await tester.pump();
    }

    Future<void> back() async {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }

    await tester
        .pumpWidget(const RepaintBoundary(key: screen, child: HodaApp()));
    await until(() => home.evaluate().isNotEmpty);
    expect(Directionality.of(tester.element(home)), TextDirection.rtl);
    final initial = tester.widget<HomeTab>(home).content;
    expect(initial.dailyItems, hasLength(4));
    expect(initial.dailyZekr, isNotNull);
    expect(initial.verses, isEmpty);
    expect(find.byType(ContentListView, skipOffstage: false), findsNothing);
    expect(find.byType(SalawatCounterView, skipOffstage: false), findsNothing);
    expect(find.ancestor(of: cards.first, matching: find.byType(Reveal)),
        findsNothing);
    await until(() => cancellations.isNotEmpty);
    expect(cancellations, [1000]);
    expect(checkedAfterHome, [true]);
    await until(() => published.isNotEmpty);
    expect(published.single, DatabaseHelper.widgetDecks);
    expect(published.single.length, 4);

    // Exercise the first visible card before settling any entrance animations.
    await tester.tap(cards.first);
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<ContentDetailScreen>(find.byType(ContentDetailScreen))
            .content
            .uid,
        initial.dailyZekr!.uid);
    await back();

    Future<void> pair(String page) async {
      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        ThemeController.mode.value = mode;
        await tester.pumpAndSettle();
        await capture(tester, 'tile-$page-${mode.name}');
      }
    }

    if (output.isNotEmpty && const bool.fromEnvironment('MOSAIC')) {
      await tester.runAsync(() async {
        for (final w in tester.widgetList<Image>(find.byType(Image))) {
          await precacheImage(w.image, tester.element(home));
        }
      });
      await tester.pumpAndSettle();
      await pair('home');
      await tab('حکمت');
      await until(() => lists.evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      await pair('wisdom');
      await tester.tap(cards.first);
      await tester.pumpAndSettle();
      expect(find.byType(ContentDetailScreen), findsOneWidget);
      await pair('detail');
      await back();
      await tab('ذکر');
      await tester.pumpAndSettle();
      await pair('counter');
      await tab('خانه');
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      return;
    }
    final yesterday = DayLog.previous(DateTime.now()).first;
    expect(await DayLog.read(DateTime.now()),
        initial.dailyItems.map((e) => e.uid));
    await DayLog.record(yesterday, initial);
    await tester.tap(find.text('محتوای تازه'));
    await until(() =>
        tester.widget<HomeTab>(home).content.dailyVerse!.uid !=
        initial.dailyVerse!.uid);
    final fresh = tester.widget<HomeTab>(home).content;
    await until(() => published.length >= 2);
    expect(published.last, published.first);
    for (int i = 0; i < 4; i++) {
      expect(fresh.dailyItems[i].uid, isNot(initial.dailyItems[i].uid));
    }
    await tester.pumpAndSettle();
    expect(
        await DayLog.read(DateTime.now()), fresh.dailyItems.map((e) => e.uid));
    expect(await DayLog.read(yesterday), initial.dailyItems.map((e) => e.uid));
    final history = find.text('دیروز چی بود؟');
    await tester.scrollUntilVisible(history, 300,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(history);
    await tester.pumpAndSettle();
    await tester.tap(history);
    await until(
        () => find.text(initial.dailyVerse!.persian).evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    expect(find.byType(HistoryPage), findsOneWidget);

    final entries = [
      initial.dailyVerse!,
      initial.dailyHadith!,
      initial.dailyNahj!,
      initial.dailyMartyr!
    ];
    final positions = entries
        .map((v) => tester.getTopLeft(find.text(v.persian).first).dy)
        .toList();
    expect(positions, orderedEquals([...positions]..sort()));
    for (final dark in [false, true]) {
      ThemeController.mode.value = dark ? ThemeMode.dark : ThemeMode.light;
      await tester.pumpAndSettle();
      final bar = tester.widget<AppBar>(find.byType(AppBar));
      for (final color in [bar.titleTextStyle!.color!, bar.iconTheme!.color!]) {
        final lum = [
          color.computeLuminance(),
          bar.backgroundColor!.computeLuminance()
        ]..sort();
        expect((lum.last + .05) / (lum.first + .05), greaterThanOrEqualTo(4.5));
      }
      await capture(tester, dark ? 'history-dark' : 'history-light');
    }
    await tester.binding.setSurfaceSize(const Size(320, 568));
    await tester.pumpAndSettle();
    await capture(tester, 'history-small');
    await tester.ensureVisible(find.text(initial.dailyMartyr!.persian));
    await tester.pumpAndSettle();
    await capture(tester, 'history-small-bottom');
    await tester.ensureVisible(find.byType(ExpansionTile).first);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('دیروز  ·'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ExpansionTile).at(1));
    await tester.pumpAndSettle();
    expect(find.text('برای این روز سابقه‌ای ثبت نشده است'), findsOneWidget);
    await capture(tester, 'history-empty');
    await tester.tap(find.byType(ExpansionTile).first);
    await tester.binding.setSurfaceSize(const Size(412, 900));
    await tester.pumpAndSettle();
    await tester.tap(find.text(initial.dailyVerse!.persian));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<ContentDetailScreen>(find.byType(ContentDetailScreen))
            .content
            .uid,
        initial.dailyVerse!.uid);
    await back();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(home, findsOneWidget);
    final tiles = find.byType(QuickTile);
    await tester.scrollUntilVisible(
        find.byWidgetPredicate((w) => w is QuickTile && w.title == 'آیات'), 400,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(tester.widgetList<QuickTile>(tiles).map((tile) => tile.count),
        [305, 314, 313, 313]);

    await tab('آیات');
    await until(() => lists.evaluate().isNotEmpty);
    expect(tester.widget<ContentListView>(lists).items, hasLength(305));
    expect(find.byType(ContentListView, skipOffstage: false), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'طه');
    await tester.pump(const Duration(milliseconds: 300));

    final nav = find.byType(HodaNavBar);
    double x(String name) => tester
        .getCenter(find.descendant(of: nav, matching: find.text(name)))
        .dx;
    expect(x('حکمت'), greaterThan(x('وصایا')));
    await tab('وصایا');
    await until(() => lists.evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    expect(tester.widget<HodaNavBar>(nav).currentIndex, 4);
    expect(tester.widget<ContentListView>(lists).items.first.uid,
        startsWith('martyrs:'));
    await capture(tester, 'nav-wills-dark');
    ThemeController.mode.value = ThemeMode.light;
    await tab('حکمت');
    await until(() => lists.evaluate().isNotEmpty);
    expect(tester.widget<ContentListView>(lists).items, hasLength(313));
    await tester.pumpAndSettle();
    expect(tester.widget<HodaNavBar>(nav).currentIndex, 3);
    expect(tester.widget<ContentListView>(lists).items.first.uid,
        startsWith('nahj_wisdoms:'));
    await capture(tester, 'nav-wisdom-light');
    await tab('آیات');
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'طه');

    for (final entry in [
      'verses:12',
      'hadiths:167',
      'nahj_wisdoms:77',
      'martyrs:297',
      'martyrs:523'
    ]) {
      expect(NotificationService.openWidget(entry), isTrue);
      await until(() => find.byType(ContentDetailScreen).evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<ContentDetailScreen>(find.byType(ContentDetailScreen))
              .content
              .uid,
          entry);
      await back();
    }
    // This UID belongs to a different day and an unvisited list.
    final oldUid =
        fresh.dailyMartyr!.uid == 'martyrs:223' ? 'martyrs:41' : 'martyrs:223';
    for (final target in [
      oldUid,
      'martyrs:160',
      'martyrs:42',
      'martyrs:246',
      'nahj_wisdoms:57',
      'nahj_wisdoms:223'
    ]) {
      final type = target.startsWith('martyrs:') ? 'martyr' : 'nahj';
      await messenger.handlePlatformMessage(
          channel.name,
          channel.codec
              .encodeMethodCall(MethodCall('didReceiveNotificationResponse', {
            'notificationResponseType': 0,
            'payload': 'random|$type|$target',
            'notificationId': 2001,
          })),
          (_) {});
      await until(() => find.byType(ContentDetailScreen).evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<ContentDetailScreen>(find.byType(ContentDetailScreen))
              .content
              .uid,
          target);
      if (target == 'martyrs:42') {
        expect(find.textContaining('محمدحسین یوسف'), findsWidgets);
        expect(find.textContaining('ای پدرو مادرعزیزم'), findsWidgets);
        expect(find.textContaining('شعبانعلی یاوری'), findsNothing);
      }
      if (target == 'martyrs:246') {
        expect(find.textContaining('از شما میخواهم که مسجد را ترک نکنید.'),
            findsWidgets);
        expect(find.textContaining('خلاصهٔ بخشی'), findsNothing);
        expect(find.textContaining('navideshahed.com'), findsWidgets);
      }
      await back();
    }
    await tab('خانه');
    await tester.tap(find.byTooltip('جست‌وجو').first);
    await until(() => find.byType(SearchScreen).evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    final all = tester.widget<SearchScreen>(find.byType(SearchScreen)).content;
    expect(all.hadiths, hasLength(314));
    expect(all.zekrs, hasLength(7));
    await tester.enterText(find.byType(TextField), 'سیدرضا پاکدامن');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(tester.widget<ContentCard>(cards).content.uid, 'martyrs:246');
    await back();
    await tester.tap(find.byTooltip('نشان‌شده‌ها').first);
    await until(() => find.byType(FavoritesScreen).evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    expect(tester.widget<ContentCard>(cards).content.uid, 'zekr:7');
    await tester.pumpWidget(const SizedBox.shrink());
    var closed = false;
    DatabaseHelper.database.then((db) => db.close()).then((_) => closed = true);
    await until(() => closed);
  });
}
