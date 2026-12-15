import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const domains = ['Relationships', 'Work tasks', 'Organization'];

const formats = {
  'F': ['Never', 'Seldom', 'Sometimes', 'Often', 'Always'],
  'A': [
    'Strongly disagree',
    'Disagree',
    'Neutral',
    'Agree',
    'Strongly agree',
  ],
};

// Exact half-up rounding for nonnegative integer totals.
// For example, 575 / 10 rounds to 58.
int roundedRatio(int numerator, int denominator) {
  if (numerator < 0 || denominator <= 0) {
    throw ArgumentError('Expected a nonnegative total and positive divisor.');
  }
  return (2 * numerator + denominator) ~/ (2 * denominator);
}

int workDisplayFromTotal(int stressTotal, int itemCount) =>
    roundedRatio(stressTotal * 25, itemCount);

int generalDisplayScore(int rawScore) => roundedRatio(rawScore * 100, 16);
String generalStressLabel(int rawScore) {
  if (rawScore <= 5) return 'lower';
  if (rawScore <= 10) return 'moderate';
  return 'higher';
}

// Existing screen widgets receive an unrounded average from the scoring
// model. Recover the integer item total before converting to 0–100.
int workDisplayScore(double rawScore, {int itemCount = 1}) =>
    workDisplayFromTotal((rawScore * itemCount).round(), itemCount);

// Always classify the original 0–4 score before rounding it for display.
String level(double rawScore) {
  if (rawScore >= 2.5) return 'main concern';
  if (rawScore >= 1.5) return 'possible concern';
  return 'not a concern';
}

Color workScoreColor(double rawScore) {
  if (rawScore >= 2.5) return Colors.red.shade700;
  if (rawScore >= 1.5) return Colors.amber.shade800;
  return Colors.green.shade700;
}

Color generalScoreColor(int rawScore) {
  if (rawScore <= 5) return Colors.green.shade700;
  if (rawScore <= 10) return Colors.amber.shade800;
  return Colors.red.shade700;
}

class ExpertItem {
  final String id;
  final String domain;
  final String subset;
  final String wording;
  final String format;
  final bool reverse;

  ExpertItem(Map<String, dynamic> row)
      : id = row['id'],
        domain = row['domain'],
        subset = row['subset'],
        wording = row['wording'],
        format = row['format'],
        reverse = row['reverse'];

  int stress(int answer) {
    RangeError.checkValueInInterval(answer, 1, 5);
    final workingConditionsScore = reverse ? 6 - answer : answer;
    return 5 - workingConditionsScore;
  }
}

List<ExpertItem> parseExpertBank(String source) {
  final rows = jsonDecode(source) as List;
  return rows
      .map((row) => ExpertItem(row as Map<String, dynamic>))
      .toList();
}

class ExpertResult {
  // These values stay on the original 0–4 scale.
  final double score;
  final Map<String, double> subsets;

  ExpertResult(this.score, this.subsets);

  factory ExpertResult.calculate(
    List<ExpertItem> items,
    Map<String, int> answers,
  ) {
    final sums = <String, int>{};
    final counts = <String, int>{};
    var total = 0;

    for (final item in items) {
      final value = item.stress(answers[item.id]!);
      total += value;
      sums.update(item.subset, (n) => n + value, ifAbsent: () => value);
      counts.update(item.subset, (n) => n + 1, ifAbsent: () => 1);
    }

    return ExpertResult(
      total / items.length,
      {
        for (final entry in sums.entries)
          entry.key: entry.value / counts[entry.key]!,
      },
    );
  }

  String? get standout {
    String? best;

    // Subsets are inserted in bank order. A tie keeps the earlier subset.
    for (final entry in subsets.entries) {
      if (entry.value < 1.5) continue;
      if (best == null || entry.value > subsets[best]!) {
        best = entry.key;
      }
    }
    return best;
  }
}

class _LegendEntry extends StatelessWidget {
  final Color color;
  final String text;

  const _LegendEntry(this.color, this.text);

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.circle, size: 12, color: color),
        const SizedBox(width: 5),
        Text(text),
      ],
    );
  }
}

class WorkScoreLegend extends StatelessWidget {
  const WorkScoreLegend({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Wrap(
        spacing: 16,
        runSpacing: 6,
        children: [
          _LegendEntry(Colors.green.shade700, '0–37 · not a concern'),
          _LegendEntry(Colors.amber.shade800, '38–62 · possible concern'),
          _LegendEntry(Colors.red.shade700, '63–100 · main concern'),
        ],
      ),
    );
  }
}

class GeneralStressLegend extends StatelessWidget {
  const GeneralStressLegend({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Wrap(
        spacing: 16,
        runSpacing: 6,
        children: [
          _LegendEntry(Colors.green.shade700, '0–31 · lower'),
          _LegendEntry(Colors.amber.shade800, '38–63 · moderate'),
          _LegendEntry(Colors.red.shade700, '69–100 · higher'),
        ],
      ),
    );
  }
}

class ScoreBar extends StatelessWidget {
  final String title;
  final double score;
  final bool followed;
  final int? questionCount;

  const ScoreBar(
    this.title,
    this.score, {
    this.followed = false,
    this.questionCount,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final displayed = workDisplayScore(score, itemCount: questionCount ?? 1);    final label = level(score);
    final count = questionCount;

    final details = [
      title,
      '$displayed',
      label,
      if (count != null)
        'based on $count ${count == 1 ? "question" : "questions"}',
      if (followed) 'followed up',
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(details),
          const SizedBox(height: 4),
          LinearProgressIndicator(
            value: score / 4,
            color: workScoreColor(score),
            backgroundColor: Colors.grey.shade200,
            semanticsLabel: title,
            semanticsValue: '$displayed out of 100, $label',
          ),
        ],
      ),
    );
  }
}

class DomainCards extends StatelessWidget {
  final String? suggested;
  final String? exclude;
  final ValueChanged<String> onPick;

  const DomainCards({
    required this.onPick,
    this.suggested,
    this.exclude,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final ordered = [
      if (suggested != null) suggested!,
      ...domains.where((d) => d != suggested),
    ];

    return Column(
      children: [
        for (final domain in ordered.where((d) => d != exclude))
          Card(
            color: domain == suggested
                ? Theme.of(context).colorScheme.primaryContainer
                : null,
            child: ListTile(
              title: Text(domain),
              subtitle: Align(
                alignment: Alignment.centerLeft,
                child: Chip(
                  label: Text(
                    domain == suggested ? 'Suggested for you' : 'Optional',
                  ),
                ),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => onPick(domain),
            ),
          ),
      ],
    );
  }
}

class ExpertScreen extends StatefulWidget {
  final String? initialDomain;

  // main.dart prepares the quick-check comparison text.
  final Map<String, String> quickScores;
  final String closing;
  final Map<String, ExpertResult> completed;
  final Map<String, Map<String, int>> completedAnswers;
  final Future<void> Function() exportReport;

  const ExpertScreen({
    super.key,
    this.initialDomain,
    required this.quickScores,
    required this.closing,
    required this.completed,
    required this.completedAnswers,
    required this.exportReport,
  });

  @override
  State<ExpertScreen> createState() => _ExpertState();
}

class _ExpertState extends State<ExpertScreen> {
  final bank = rootBundle.loadString('assets/part2.json').then(parseExpertBank);
  final answers = <String, int>{};

  String? domain;
  bool started = false;
  ExpertResult? result;

  @override
  void initState() {
    super.initState();
    domain = widget.initialDomain;
    result = widget.completed[domain];
  }

  void pick(String selected) {
    setState(() {
      domain = selected;
      started = false;
      answers.clear();
      result = widget.completed[selected];
    });
  }

  void backToSummary() {
    if (widget.quickScores.isNotEmpty) {
      Navigator.pop(context);
    } else {
      setState(() => domain = null);
    }
  }

  List<Widget> body(List<ExpertItem> allItems) {
    final selected = domain;

    if (selected == null) {
      return [
        if (widget.completed.isNotEmpty) ...[
          Text(
            'Completed questionnaires · stress score (0–100)',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const WorkScoreLegend(),
          for (final d in domains.where(widget.completed.containsKey))
            ScoreBar(
              d,
              widget.completed[d]!.score,
              questionCount: allItems.where((q) => q.domain == d).length,
            ),
        ],
        DomainCards(onPick: pick),
      ];
    }

    final items = allItems.where((q) => q.domain == selected).toList();
    final report = result;

    if (report != null) {
      final best = report.standout;

      return [
        Text(
          '$selected · stress score (0–100)',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const WorkScoreLegend(),
        ScoreBar(
          selected,
          report.score,
          questionCount: items.length,
        ),
        const SizedBox(height: 12),
        Text(
          best == null
              ? 'None of the parts of $selected stood out as a concern.'
              : 'The part that stood out most is $best '
                  '(${level(report.subsets[best]!)}).',
        ),
        for (final entry in report.subsets.entries)
          ScoreBar(
            entry.key,
            entry.value,
            questionCount: items.where((q) => q.subset == entry.key).length,
          ),
        if (widget.quickScores.containsKey(selected))
          Text(
            "In the quick check, this domain's areas scored: "
            '${widget.quickScores[selected]}.',
          ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: widget.exportReport,
          icon: const Icon(Icons.download),
          label: const Text('Download my report (PDF)'),
        ),
        DomainCards(exclude: selected, onPick: pick),
        OutlinedButton(
          onPressed: backToSummary,
          child: const Text('Back to my summary'),
        ),
        Text(widget.closing),
      ];
    }

    if (!started) {
      return [
        Text(
          'These questions are about your work in the last six months. '
          'There are ${items.length} questions and they take about '
          '${(items.length / 4).ceil()} minutes.',
        ),
        FilledButton(
          onPressed: () => setState(() => started = true),
          child: const Text('Begin questionnaire'),
        ),
      ];
    }

    final item = items[answers.length];

    return [
      Text(
        '${item.subset} · Question ${answers.length + 1} of ${items.length}',
      ),
      LinearProgressIndicator(value: (answers.length + 1) / items.length),
      const SizedBox(height: 20),
      Text(item.wording, style: Theme.of(context).textTheme.titleLarge),
      for (final (index, label) in formats[item.format]!.indexed)
        OutlinedButton(
          onPressed: () {
            if (answers.containsKey(item.id)) return;

            setState(() {
              answers[item.id] = index + 1;

              if (answers.length == items.length) {
                final finished = ExpertResult.calculate(items, answers);
                result = finished;
                widget.completed[selected] = finished;
                widget.completedAnswers[selected] =
                    Map<String, int>.unmodifiable(answers);
              }
            });
          },
          child: Text(label),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(domain ?? 'Expert questionnaires')),
      body: FutureBuilder<List<ExpertItem>>(
        future: bank,
        builder: (_, snapshot) {
          if (snapshot.hasError) {
            return const Center(
              child: Text('Could not load the expert questions.'),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: ListView(
                key: ValueKey((domain, started, result != null)),
                padding: const EdgeInsets.all(24),
                children: body(snapshot.requireData),
              ),
            ),
          );
        },
      ),
    );
  }
}