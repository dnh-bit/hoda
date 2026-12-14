import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/day_log.dart';
import '../services/content_repository.dart';
import '../models/daily_content.dart';
import '../theme/content_style.dart';
import '../utils/jalali_date.dart';
import '../utils/fa_num.dart';
import 'content_detail_screen.dart';

class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key});
  @override
  State<HistoryPage> createState() => _HistoryState();
}

class _HistoryState extends State<HistoryPage> {
  final days = DayLog.previous(DateTime.now());
  final library = ContentLibrary();
  final pages = <DateTime, Future<List<DailyContent?>>>{};

  Future<List<DailyContent?>> load(DateTime d) async {
    // Sort a copy for presentation only. The saved order predates this view.
    final ids = [...await DayLog.read(d)]..sort((a, b) => ContentStyle.forUid(a)
        .kind
        .index
        .compareTo(ContentStyle.forUid(b).kind.index));
    return Future.wait(ids.map(library.findByUid));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = theme.colorScheme;
    return Scaffold(
        appBar: AppBar(
            backgroundColor: c.surface,
            foregroundColor: c.onSurface,
            iconTheme: IconThemeData(color: c.onSurface),
            titleTextStyle: theme.textTheme.titleLarge
                ?.copyWith(color: c.onSurface, fontWeight: FontWeight.bold),
            systemOverlayStyle: theme.brightness == Brightness.dark
                ? SystemUiOverlayStyle.light
                : SystemUiOverlayStyle.dark,
            title: const Text('دیروز چی بود؟')),
        body: SafeArea(
            child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(14, 16, 14, 28),
                itemCount: days.length,
                itemBuilder: (context, i) {
                  final day = days[i];
                  final shape = RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20));
                  return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: ExpansionTile(
                          key: PageStorageKey(day),
                          initiallyExpanded: i == 0,
                          shape: shape,
                          collapsedShape: shape,
                          collapsedBackgroundColor: c.surface,
                          backgroundColor: c.primary.withOpacity(.08),
                          tilePadding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 2),
                          leading: Icon(Icons.calendar_month_outlined,
                              color: c.onSurface),
                          title: Text(
                              '${i == 0 ? "دیروز  ·  " : ""}${JalaliDate.dateFa(day)}',
                              style: theme.textTheme.titleMedium?.copyWith(
                                  color: c.onSurface,
                                  fontWeight: FontWeight.bold)),
                          childrenPadding:
                              const EdgeInsets.fromLTRB(8, 0, 8, 4),
                          children: [
                            Builder(
                                builder: (_) =>
                                    FutureBuilder<List<DailyContent?>>(
                                        future: pages.putIfAbsent(
                                            day, () => load(day)),
                                        builder: (_, s) {
                                          if (s.hasError) {
                                            return const _Notice(
                                                'خواندن سابقه ممکن نشد');
                                          }
                                          if (!s.hasData) {
                                            return const LinearProgressIndicator();
                                          }
                                          if (s.data!.isEmpty) {
                                            return const _Notice(
                                                'برای این روز سابقه‌ای ثبت نشده است');
                                          }
                                          return Column(children: [
                                            for (final item in s.data!)
                                              if (item == null)
                                                const _Notice(
                                                    'این مورد دیگر موجود نیست')
                                              else
                                                _Entry(item)
                                          ]);
                                        }))
                          ]));
                })));
  }
}

class _Notice extends StatelessWidget {
  const _Notice(this.message);
  final String message;
  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.all(16), child: Text(message));
}

class _Entry extends StatelessWidget {
  const _Entry(this.item);
  final DailyContent item;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = ContentStyle.forContent(item);
    final accent = Color.lerp(
        style.colorOf(context),
        theme.colorScheme.onSurface,
        theme.brightness == Brightness.light ? 0.34 : 0.05)!;
    final ink = theme.colorScheme.onSurface;
    final title = FaNum.digits(item.title);
    return Padding(
        padding: const EdgeInsets.only(bottom: 9),
        child: Material(
            color: theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(15),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
                onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                        builder: (_) => ContentDetailScreen(content: item))),
                child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 13),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(children: [
                            DecoratedBox(
                                decoration: BoxDecoration(
                                    color: accent.withOpacity(.10),
                                    shape: BoxShape.circle),
                                child: Padding(
                                    padding: const EdgeInsets.all(7),
                                    child: Icon(style.iconOutlined,
                                        color: accent, size: 19))),
                            const SizedBox(width: 8),
                            Expanded(
                                child: Text(
                                    title.startsWith(style.label)
                                        ? title
                                        : '${style.label}  ·  $title',
                                    style: theme.textTheme.titleSmall?.copyWith(
                                        color: accent,
                                        fontWeight: FontWeight.bold))),
                            Icon(Icons.arrow_forward_ios_rounded,
                                size: 14, color: ink.withOpacity(.65))
                          ]),
                          const SizedBox(height: 7),
                          Text(item.persian,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium
                                  ?.copyWith(color: ink, height: 1.85))
                        ])))));
  }
}
