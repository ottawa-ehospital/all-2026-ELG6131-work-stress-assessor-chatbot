import 'dart:convert';

class Item {
  final String id, area, role, wording, format;
  final String? domain;
  Item(Map<String, dynamic> row)
      : id = row['id'], area = row['area'], role = row['role'],
        wording = row['wording'], format = row['format'], domain = row['domain'];
}

class Assessment {
  final List<Item> bank;
  Assessment(String json) : bank = (jsonDecode(json) as List)
      .map((row) => Item(row)).toList();

  List<Item> get screens => bank.where((q) => q.format == 'work' && q.role == 'screener').toList();
  List<Item> ranked(List<Item> items, num Function(Item) score) =>
      [...items]..sort((a,b) {
        final difference = score(b).compareTo(score(a));
        return difference == 0 ? bank.indexOf(a).compareTo(bank.indexOf(b)) : difference;
      });

  List<Item> sequence(Map<String,int> answers) {
    final base = bank.where((q) => q.role == 'screener').toList();
    if (!screens.every((q) => answers.containsKey(q.id))) return base;
    final flags = screens.where((q) => answers[q.id]! >= 3).toList();
    for (final s in ranked(flags, (q) => answers[q.id]!).take(2)) {
      base.addAll(bank.where((q) => q.area == s.area && q.role == 'follow-up').take(2));
    }
    return base;
  }

  int stress(Map<String,int> a) => bank.where((q) => q.format == 'pss')
      .fold<int>(0,(sum,q) => sum + (['PSS-4','PSS-5'].contains(q.id) ? 4-a[q.id]! : a[q.id]!));

  double areaScore(Item s, Map<String,int> a) {
    final items = sequence(a).where((q) => q.area == s.area);
    return items.fold<int>(0,(sum,q) => sum+a[q.id]!) / items.length;
  }
  List<Item> concerns(Map<String,int> a) => ranked(
    screens.where((q) => areaScore(q,a) >= 1.5).toList(), (q) => areaScore(q,a));
  String? suggestion(Map<String,int> a) => concerns(a).firstOrNull?.domain;
  double work(Map<String,int> a) => screens.fold<int>(0,(sum,q) => sum+a[q.id]!) / screens.length;
  String areaLabel(double v) => v >= 2.5 ? 'main concern' : v >= 1.5 ? 'possible concern' : 'not a concern';
}
