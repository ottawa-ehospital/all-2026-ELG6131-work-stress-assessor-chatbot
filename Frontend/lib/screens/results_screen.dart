import 'package:flutter/material.dart';

import '../models.dart';

const Map<String, Map<String, String>> domainMeta = {
  'anxiety': {
    'title': 'Anxiety',
    'meaning':
        'Mental pressure and worry signals (e.g., tension, racing thoughts, feeling on-edge) that can affect focus and performance at work.',
  },
  'mood': {
    'title': 'Mood',
    'meaning':
        'Emotional balance and energy (e.g., irritability, low motivation, emotional exhaustion) that can influence engagement and resilience at work.',
  },
  'info': {
    'title': 'Information / Clarity',
    'meaning':
        'Clarity and predictability (e.g., uncertainty, unclear expectations, missing information) that can increase stress and reduce confidence in tasks.',
  },
  'coping': {
    'title': 'Coping / Resources',
    'meaning':
        'Coping capacity and resources (e.g., sense of control, recovery, support-seeking, workload management) used to handle job demands.',
  },
  'safety': {
    'title': 'Psychological Safety',
    'meaning':
        'Sense of trust and safety to speak up (e.g., feeling supported, comfortable asking questions, reporting issues) that impacts teamwork and risk management.',
  },
};

Map<String, int> domainCounts(List<QuestionnaireItem> questions) {
  final counts = {
    'anxiety': 0,
    'mood': 0,
    'info': 0,
    'coping': 0,
    'safety': 0,
  };
  for (final q in questions) {
    if (counts.containsKey(q.domain)) {
      counts[q.domain] = counts[q.domain]! + 1;
    }
  }
  return counts;
}

Map<String, int> domainMaxes(List<QuestionnaireItem> questions) {
  final counts = domainCounts(questions);
  return counts.map((key, value) => MapEntry(key, value * 4));
}

Map<String, List<String>> theoriesByDomain(List<QuestionnaireItem> questions) {
  final map = {
    'anxiety': <String>{},
    'mood': <String>{},
    'info': <String>{},
    'coping': <String>{},
    'safety': <String>{},
  };

  for (final q in questions) {
    if (map.containsKey(q.domain) && q.theory.isNotEmpty) {
      map[q.domain]!.add(q.theory);
    }
  }
  return map.map((key, value) => MapEntry(key, value.toList()..sort()));
}

String scoreMeaning(num score, num max) {
  if (max <= 0) return 'Not assessed (no items generated for this domain).';
  final p = score / max;
  if (p <= 0.15) return 'Very low signal in this domain.';
  if (p <= 0.35) return 'Mild signal in this domain.';
  if (p <= 0.60) return 'Moderate signal in this domain.';
  if (p <= 0.80) return 'Elevated signal in this domain.';
  return 'High signal in this domain.';
}

String formatTheoriesList(List<String> list) {
  if (list.isEmpty) return 'Not specified for this domain.';
  final arr = list.take(8).join(' • ');
  return list.length > 8 ? '$arr • …' : arr;
}

String riskLabel(String color) {
  switch (color.toLowerCase()) {
    case 'green':
      return 'Low (Green)';
    case 'yellow':
      return 'Moderate (Yellow)';
    case 'orange':
      return 'High (Orange)';
    default:
      return 'Critical (Red)';
  }
}

class ResultsScreen extends StatelessWidget {
  final String staffId;
  final String organization;
  final String role;
  final SubmitResult result;
  final List<QuestionnaireItem> questions;
  final VoidCallback onContinueToChat;
  final VoidCallback onNew;

  const ResultsScreen({
    super.key,
    required this.staffId,
    required this.organization,
    required this.role,
    required this.result,
    required this.questions,
    required this.onContinueToChat,
    required this.onNew,
  });

  @override
  Widget build(BuildContext context) {
    final maxes = domainMaxes(questions);
    final theoryMap = theoriesByDomain(questions);
    const domains = ['anxiety', 'mood', 'info', 'coping', 'safety'];

    return Scaffold(
      appBar: AppBar(title: const Text('Results')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 980),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Center(
                  child: Text(
                    'Result Summary',
                    style: TextStyle(fontSize: 42, fontWeight: FontWeight.bold, fontFamily: 'Georgia'),
                  ),
                ),
                const SizedBox(height: 12),
                Center(
                  child: Text(
                    'Staff ID: $staffId | Organization: $organization | Role: $role',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 16, color: Colors.black54),
                  ),
                ),
                const SizedBox(height: 22),
                Text(
                  'AI Risk: ${riskLabel(result.aiRiskColor)} (${result.aiRiskPercent.toStringAsFixed(1)}%)',
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    border: Border.all(color: const Color(0xFFE6E6E6)),
                    borderRadius: BorderRadius.circular(12),
                    color: const Color(0xFFFAFAFA),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Domain Scores (dynamic max)', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 8),
                      const Text(
                        'Each score is the sum of your answers (0–4 per question). The maximum differs because OpenAI may generate more or fewer questions per domain depending on your organization and role. If a domain shows 0 / 0, it means no questions were generated for that domain in this screening.',
                        style: TextStyle(fontSize: 14, color: Colors.black54, height: 1.6),
                      ),
                      const SizedBox(height: 12),
                      ...domains.map((d) {
                        final score = (result.aiScores[d] as num?)?.toInt() ?? 0;
                        final max = maxes[d] ?? 0;

                        return Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            border: Border.all(color: const Color(0xFFEEEEEE)),
                            borderRadius: BorderRadius.circular(10),
                            color: Colors.white,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                runSpacing: 8,
                                spacing: 10,
                                alignment: WrapAlignment.spaceBetween,
                                children: [
                                  Text(
                                    '${domainMeta[d]!['title']}: $score/$max',
                                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                                  ),
                                  Text(
                                    'Meaning: ${scoreMeaning(score, max)}',
                                    style: const TextStyle(fontSize: 14, color: Colors.black87),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'What this domain means in work context: ${domainMeta[d]!['meaning']}',
                                style: const TextStyle(fontSize: 13, color: Colors.black54, height: 1.55),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Theories that contributed questions to this domain (from this questionnaire): ${formatTheoriesList(theoryMap[d] ?? [])}',
                                style: const TextStyle(fontSize: 13, color: Colors.black54, height: 1.55),
                              ),
                            ],
                          ),
                        );
                      }),
                      const SizedBox(height: 12),
                      const Text(
                        'Why only these domains appear in the summary: OpenAI may use many psychological theories to design questions, but the summary intentionally aggregates them into a small set of stable domains so the results stay interpretable, comparable across roles/organizations, and easy to discuss.',
                        style: TextStyle(fontSize: 14, color: Colors.black54, height: 1.65),
                      ),
                    ],
                  ),
                ),
                if (result.usedTheories.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: Text(
                      'AI-selected theories used for this screening: ${result.usedTheories.take(12).join(' • ')}${result.usedTheories.length > 12 ? ' • …' : ''}',
                      style: const TextStyle(fontSize: 15, color: Colors.black54, height: 1.6),
                    ),
                  ),
                const SizedBox(height: 22),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    ElevatedButton(
                      onPressed: onContinueToChat,
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                        child: Text('Continue to AI Conversation', style: TextStyle(fontSize: 18)),
                      ),
                    ),
                    OutlinedButton(
                      onPressed: onNew,
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                        child: Text('New Screening', style: TextStyle(fontSize: 18)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}