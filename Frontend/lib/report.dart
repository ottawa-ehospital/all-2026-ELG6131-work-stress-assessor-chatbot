import 'dart:convert';

import 'expert.dart';
import 'part1.dart';
import 'report_platform.dart'
    if (dart.library.js_interop) 'report_web.dart';

const _pssAnswers = [
  'Never',
  'Almost never',
  'Sometimes',
  'Fairly often',
  'Very often',
];

const _workAnswers = [
  'Never',
  'Rarely',
  'Sometimes',
  'Often',
  'Always',
];

const _comparisonPairs = [
  ['Supervisor', 'Supervisor support'],
  ['Team togetherness', 'Colleague support'],
  ['Team support', 'Colleague support'],
  ['Rules and control', 'Control over my work'],
  ['Own work area', 'Control over my work'],
  ['Organization direction', 'Change at work'],
];

class _WorkScore {
  final String name;
  final int total;
  final int count;
  final bool expert;
  final int order;

  const _WorkScore(
    this.name,
    this.total,
    this.count, {
    required this.expert,
    required this.order,
  });

  int get display => workDisplayFromTotal(total, count);

  // Compare integer totals to the exact 1.5 and 2.5 cut-offs.
  String get label {
    if (2 * total >= 5 * count) return 'main concern';
    if (2 * total >= 3 * count) return 'possible concern';
    return 'not a concern';
  }

  Map<String, dynamic> get chartRow => {
        'name': name,
        'score': display,
        'label': label,
        'count': count,
      };
}

class _Answer {
  final String section;
  final String id;
  final String wording;
  final String choice;
  final int raw;
  final int itemStress;
  final bool noteworthy;

  const _Answer({
    required this.section,
    required this.id,
    required this.wording,
    required this.choice,
    required this.raw,
    required this.itemStress,
    required this.noteworthy,
  });
}

String _basis(int n) => 'based on $n ${n == 1 ? "question" : "questions"}';

bool _oppositeLabels(String a, String b) =>
    (a == 'main concern' && b == 'not a concern') ||
    (b == 'main concern' && a == 'not a concern');

int _highestFirst(_WorkScore a, _WorkScore b) {
  // Compare exact averages before rounding; 2.33 and 2.34 can display alike.
  final byScore = (b.total * a.count).compareTo(a.total * b.count);
  if (byScore != 0) return byScore;
  if (a.expert != b.expert) return a.expert ? -1 : 1;
  return a.order.compareTo(b.order);
}

Map<String, dynamic> reportContents(
  Map<String, String> details,
  Assessment quick,
  Map<String, int> answers,
  List<ExpertItem> experts,
  Map<String, Map<String, int>> saved,
  String closing, {
  String readerNote = '',
}) {
  final blocks = <Map<String, dynamic>>[];
  final appendix = <_Answer>[];
  final areas = <String, _WorkScore>{};
  final parts = <String, _WorkScore>{};
  final domainScores = <String, _WorkScore>{};
  final domainParts = <String, List<_WorkScore>>{};

  void heading(String value) => blocks.add({'heading': value});
  void text(String value) => blocks.add({'text': value});
  void table(List<List<String>> rows) => blocks.add({'rows': rows});

  final path = quick.sequence(answers);
  final hasQuick = path.isNotEmpty &&
      path.every((item) => answers.containsKey(item.id));

  final completedDomains =
      domains.where((domain) => saved.containsKey(domain)).toList();

  int pss = 0;
  int pssCount = 0;
  int screenerSum = 0;

  if (hasQuick) {
    pss = quick.stress(answers);

    for (final q in path) {
      final raw = answers[q.id]!;
      final isPss = q.format == 'pss';
      final reverse = q.id == 'PSS-4' || q.id == 'PSS-5';
      final itemStress = isPss && reverse ? 4 - raw : raw;
      if (isPss) pssCount++;

      appendix.add(
        _Answer(
          section: isPss ? 'Part 1 - General stress' : 'Part 1 - ${q.area}',
          id: q.id,
          wording: q.wording,
          choice: (isPss ? _pssAnswers : _workAnswers)[raw],
          raw: raw,
          itemStress: itemStress * 25,
          noteworthy:
              (q.id == 'PSS-2' || q.id == 'PSS-10' || q.id == 'SUP-S') &&
                  raw >= 3,
        ),
      );
    }

    for (final screen in quick.screens) {
      final items = path.where((q) => q.area == screen.area).toList();
      final total = items.fold<int>(0, (sum, q) => sum + answers[q.id]!);
      screenerSum += answers[screen.id]!;
      areas[screen.area] = _WorkScore(
        screen.area,
        total,
        items.length,
        expert: false,
        order: areas.length,
      );
    }
  }

  for (final domain in completedDomains) {
    final responses = saved[domain]!;
    final items = experts.where((q) => q.domain == domain).toList();
    if (items.isEmpty || !items.every((q) => responses.containsKey(q.id))) {
      throw StateError('Incomplete saved questionnaire: $domain');
    }

    final totals = <String, int>{};
    final counts = <String, int>{};
    var domainTotal = 0;

    for (final q in items) {
      final raw = responses[q.id]!;
      final stress = q.stress(raw);
      domainTotal += stress;
      totals.update(q.subset, (n) => n + stress, ifAbsent: () => stress);
      counts.update(q.subset, (n) => n + 1, ifAbsent: () => 1);

      appendix.add(
        _Answer(
          section: 'Part 2 - $domain - ${q.subset}',
          id: q.id,
          wording: q.wording,
          choice: formats[q.format]![raw - 1],
          raw: raw,
          itemStress: stress * 25,
          noteworthy:
              (q.id == 'HSE-5' || q.id == 'HSE-21' || q.id == 'ERI-10') &&
                  raw >= 4,
        ),
      );
    }

    domainScores[domain] = _WorkScore(
      domain,
      domainTotal,
      items.length,
      expert: true,
      order: domainScores.length,
    );

    final scores = <_WorkScore>[];
    for (final entry in totals.entries) {
      final score = _WorkScore(
        entry.key,
        entry.value,
        counts[entry.key]!,
        expert: true,
        order: parts.length,
      );
      scores.add(score);
      parts[entry.key] = score;
    }
    domainParts[domain] = scores;
  }

  final completed = [
    if (hasQuick) 'Part 1 quick check',
    ...completedDomains.map((d) => 'Part 2 - $d'),
  ];

  // The renderer places title, report ID and local date/time above this.
  heading('Summary');
  text('Full name: ${details['Full name'] ?? ''}');
  final job = details['Job title'] ?? '';
  text('Job title: ${job.trim().isEmpty ? "Not provided" : job}');
  text('Completed: ${completed.isEmpty ? "None" : completed.join(", ")}');

  heading('Stress score (0–100)');
  if (hasQuick) {
    blocks.add({'legend': 'general'});
  }
  blocks.add({'legend': 'work'});

  if (hasQuick) {
    blocks.add({
      'bar': {
        'name': 'General stress',
        'score': generalDisplayScore(pss),
        'label': generalStressLabel(pss),
        'count': pssCount,
      },
    });
    for (final area in areas.values) {
      blocks.add({'bar': area.chartRow});
    }
  }

  for (final domain in completedDomains) {
    for (final part in domainParts[domain]!) {
      blocks.add({'bar': part.chartRow});
    }
  }

  heading('Highest scores');
  final ranked = [...areas.values, ...parts.values]..sort(_highestFirst);
  if (ranked.isEmpty) text('None');
  for (final score in ranked.take(3)) {
    final source = score.expert ? 'expert questionnaire' : 'quick check';
    text('${score.name} ($source): ${score.display} (${score.label}).');
  }

  heading('Where results differ');
  var differences = 0;
  for (final pair in _comparisonPairs) {
    final a = areas[pair[0]];
    final b = parts[pair[1]];
    if (a == null || b == null || !_oppositeLabels(a.label, b.label)) {
      continue;
    }

    differences++;
    text(
      '${a.name} scored ${a.display} (${a.label}) in the quick check, '
      '${_basis(a.count)}, while ${b.name} scored ${b.display} '
      '(${b.label}) in the expert questionnaire.',
    );
  }
  if (differences == 0) {
    text('No large differences between the quick check and the expert questionnaires.');
  }

  heading(
    'Answers to note (listed for the reader of this report; '
    'no interpretation is made)',
  );
  final noted = appendix.where((answer) => answer.noteworthy).toList();
  if (noted.isEmpty) text('None');
  for (final answer in noted) {
    text('${answer.wording}\nAnswer: ${answer.choice}');
  }

  heading('In your own words');
  if (readerNote.isEmpty) {
    text('None');
  } else {
    // Keep the original text, including repeated spaces and line breaks.
    blocks.add({'verbatim': readerNote});
  }

  // Details always start on a fresh page after the entire summary.
  blocks.add({'pageBreak': true});

  heading('Personal details');
  for (final key in ['Full name', 'Job title', 'Department', 'Shift pattern']) {
    final value = details[key] ?? '';
    text('$key: ${value.trim().isEmpty ? "Not provided" : value}');
  }

  heading('Part 1 - General Stress Assessor');
  if (hasQuick) {
    text(
      'General stress score (0–100): ${generalDisplayScore(pss)} '
      '(${generalStressLabel(pss)}).',
    );

    final n = quick.screens.length;
    final workLabel = 2 * screenerSum >= 5 * n
        ? 'high'
        : 2 * screenerSum >= 3 * n
            ? 'moderate'
            : 'low';

    text(
      'Overall work stress score (0–100): '
      '${workDisplayFromTotal(screenerSum, n)} ($workLabel).',
    );
    table([
      ['Area', 'Score', 'Label', 'Followed up'],
      for (final a in areas.values)
        [a.name, '${a.display}', a.label, a.count > 1 ? 'Yes' : 'No'],
    ]);
    text('Suggested expert domain: ${quick.suggestion(answers) ?? "None"}');
  } else {
    text('Quick check not completed.');
  }

  heading('Part 2 - Expert questionnaires');
  if (completedDomains.isEmpty) text('No expert questionnaires completed.');
  for (final domain in completedDomains) {
    final score = domainScores[domain]!;
    heading(domain);
    text('Domain stress score (0–100): ${score.display} (${score.label}).');
    table([
      ['Part', 'Score', 'Label'],
      for (final part in domainParts[domain]!)
        [part.name, '${part.display}', part.label],
    ]);
  }

  heading('Appendix - Questions and answers');
  var lastSection = '';
  for (final answer in appendix) {
    if (answer.section != lastSection) {
      heading(answer.section);
      lastSection = answer.section;
    }
    text('${answer.id}. ${answer.wording}');
    text(
      'Answer: ${answer.choice} (raw ${answer.raw}). '
      'Item stress value (0–100): ${answer.itemStress}.',
    );
  }

  heading('Scoring notes');
  text(
    'Work stress score (0–100): 0–37 not a concern; '
    '38–62 possible concern; 63–100 main concern. '
    'Labels use the original unrounded work score. '
    'Overall work stress uses low, moderate and high.',
  );
  text(
    'General stress score (0–100): lower 0–31; moderate 38–63; '
    'higher 69–100. Only certain displayed values are possible. '
    'Labels use the original PSS-4 total.',
  );
  text(
    'Each item stress value is 0, 25, 50, 75 or 100 after any required '
    'reverse scoring. Summary scores use the full item totals and are '
    'rounded once. The labels and cut-offs are demo choices.',
  );

  heading('Screening information');
  text('This is a screening demo.');
  text(
    closing.replaceFirst(
      'ILO-WHO Work Stress Scale)',
      'ILO-WHO Work Stress Scale; HSE Management Standards Indicator Tool; '
          'Effort–Reward Imbalance questionnaire)',
    ),
  );

  return {'name': details['Full name'], 'blocks': blocks};
}

Future<void> downloadReport(
  Map<String, String> details,
  Assessment quick,
  Map<String, int> answers,
  List<ExpertItem> experts,
  Map<String, Map<String, int>> saved,
  String closing, {
  String readerNote = '',
}) {
  final data = reportContents(
    details,
    quick,
    answers,
    experts,
    saved,
    closing,
    readerNote: readerNote,
  );
  return saveReport(jsonEncode(data));
}