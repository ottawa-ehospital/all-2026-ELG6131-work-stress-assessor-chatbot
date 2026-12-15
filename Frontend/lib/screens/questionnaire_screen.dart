import 'package:flutter/material.dart';

import '../models.dart';

const Map<String, List<Map<String, dynamic>>> scaleOptions = {
  'frequency': [
    {'label': 'Never', 'value': 0},
    {'label': 'Rarely', 'value': 1},
    {'label': 'Sometimes', 'value': 2},
    {'label': 'Often', 'value': 3},
    {'label': 'Always', 'value': 4},
  ],
  'agreement': [
    {'label': 'Strongly disagree', 'value': 0},
    {'label': 'Disagree', 'value': 1},
    {'label': 'Neutral', 'value': 2},
    {'label': 'Agree', 'value': 3},
    {'label': 'Strongly agree', 'value': 4},
  ],
  'impact': [
    {'label': 'No impact', 'value': 0},
    {'label': 'Low impact', 'value': 1},
    {'label': 'Moderate impact', 'value': 2},
    {'label': 'High impact', 'value': 3},
    {'label': 'Very high impact', 'value': 4},
  ],
  'clarity': [
    {'label': 'Not clear at all', 'value': 0},
    {'label': 'Slightly clear', 'value': 1},
    {'label': 'Somewhat clear', 'value': 2},
    {'label': 'Mostly clear', 'value': 3},
    {'label': 'Completely clear', 'value': 4},
  ],
  'support': [
    {'label': 'Not supported at all', 'value': 0},
    {'label': 'Slightly supported', 'value': 1},
    {'label': 'Somewhat supported', 'value': 2},
    {'label': 'Mostly supported', 'value': 3},
    {'label': 'Fully supported', 'value': 4},
  ],
};

const List<Map<String, dynamic>> defaultOptions = [
  {'label': 'Not at all', 'value': 0},
  {'label': 'A little', 'value': 1},
  {'label': 'Moderately', 'value': 2},
  {'label': 'Quite a bit', 'value': 3},
  {'label': 'Extremely', 'value': 4},
];

List<Map<String, dynamic>> optionsForQuestion(QuestionnaireItem q) {
  return scaleOptions[q.scaleType.toLowerCase().trim()] ?? defaultOptions;
}

String scaleLabel(String scaleType) {
  switch (scaleType.toLowerCase().trim()) {
    case 'frequency':
      return 'Frequency';
    case 'agreement':
      return 'Agreement';
    case 'impact':
      return 'Impact';
    case 'clarity':
      return 'Clarity';
    case 'support':
      return 'Support';
    default:
      return 'Intensity';
  }
}

class QuestionnaireScreen extends StatelessWidget {
  final String staffId;
  final String organization;
  final String role;
  final String unit;
  final String shift;
  final List<QuestionnaireItem> questions;
  final Map<int, int> responses;
  final String error;
  final void Function(int questionId, int value) onChanged;
  final Future<void> Function() onSubmit;

  const QuestionnaireScreen({
    super.key,
    required this.staffId,
    required this.organization,
    required this.role,
    required this.unit,
    required this.shift,
    required this.questions,
    required this.responses,
    required this.error,
    required this.onChanged,
    required this.onSubmit,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Questionnaire')),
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
                    'Questionnaire',
                    style: TextStyle(fontSize: 42, fontWeight: FontWeight.bold, fontFamily: 'Georgia'),
                  ),
                ),
                const SizedBox(height: 10),
                Center(
                  child: Text(
                    'Staff ID: $staffId\n'
                    'Organization: $organization | Role: $role'
                    '${unit.isNotEmpty ? '\nUnit: $unit' : ''}'
                    '${shift.isNotEmpty ? ' | Shift: $shift' : ''}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 16, color: Colors.black54, height: 1.6),
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  'How to answer: choose the option that best fits each item (0–4). The label style may change depending on the question (frequency/agreement/impact/clarity/support).',
                  style: TextStyle(fontSize: 16, height: 1.7),
                ),
                const SizedBox(height: 6),
                Text('Total questions: ${questions.length}', style: const TextStyle(fontSize: 16, color: Colors.black54)),
                if (error.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Center(
                      child: Text(
                        error,
                        style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                const SizedBox(height: 18),
                ...questions.asMap().entries.map((entry) {
                  final idx = entry.key;
                  final q = entry.value;
                  final opts = optionsForQuestion(q);

                  return Container(
                    margin: const EdgeInsets.only(bottom: 20),
                    padding: const EdgeInsets.only(bottom: 14),
                    decoration: const BoxDecoration(
                      border: Border(bottom: BorderSide(color: Color(0xFFEEEEEE))),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${idx + 1}. ${q.text}',
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0B5ED7),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Theory: ${q.theory} | Domain: ${q.domain} | Scale: ${scaleLabel(q.scaleType)}',
                          style: const TextStyle(fontSize: 13, color: Colors.black54),
                        ),
                        const SizedBox(height: 10),
                        DropdownButtonFormField<int>(
                          value: responses[q.id],
                          decoration: const InputDecoration(
                            border: OutlineInputBorder(),
                            hintText: 'Select…',
                          ),
                          items: opts
                              .map((op) => DropdownMenuItem<int>(
                                    value: op['value'] as int,
                                    child: Text(op['label'].toString()),
                                  ))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) onChanged(q.id, v);
                          },
                        ),
                      ],
                    ),
                  );
                }),
                const SizedBox(height: 10),
                ElevatedButton(
                  onPressed: onSubmit,
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                    child: Text('Submit', style: TextStyle(fontSize: 18)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}