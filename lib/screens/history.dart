import 'package:flutter/material.dart';
import '../services/day_log.dart';
import '../services/content_repository.dart';
import '../models/daily_content.dart';
import '../utils/jalali_date.dart';
import 'content_detail_screen.dart';

class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key});
  @override
  State<HistoryPage> createState() => _HistoryState();
}

class _HistoryState extends State<HistoryPage> {
  final days = DayLog.previous(DateTime.now());
  final library = ContentLibrary();
  Future<List<DailyContent?>> load(DateTime d) async =>
      Future.wait((await DayLog.read(d)).map(library.findByUid));
  late final pages = days.map(load).toList();
  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('دیروز چی بود؟')),
      body: ListView.builder(
          itemCount: 7,
          itemBuilder: (_, i) => Card(
              margin: const EdgeInsets.all(10),
              child: ExpansionTile(
                  initiallyExpanded: i == 0,
                  title: Text(
                      '${i == 0 ? "دیروز • " : ""}${JalaliDate.dateFa(days[i])}'),
                  children: [
                    FutureBuilder<List<DailyContent?>>(
                        future: pages[i],
                        builder: (_, s) {
                          if (s.hasError) {
                            return const Text('خواندن سابقه ممکن نشد');
                          }
                          if (!s.hasData) {
                            return const LinearProgressIndicator();
                          }
                          if (s.data!.isEmpty) {
                            return const ListTile(
                                title:
                                    Text('برای این روز سابقه‌ای ثبت نشده است'));
                          }
                          return Column(children: [
                            for (final item in s.data!)
                              if (item == null)
                                const ListTile(
                                    title: Text('این مورد دیگر موجود نیست'))
                              else
                                ListTile(
                                    title: Text(item.title),
                                    subtitle: Text(item.persian),
                                    onTap: () => Navigator.push(
                                        context,
                                        MaterialPageRoute<void>(
                                            builder: (_) => ContentDetailScreen(
                                                content: item))))
                          ]);
                        })
                  ]))));
}
