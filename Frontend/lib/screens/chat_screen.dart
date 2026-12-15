import 'dart:html' as html;

import 'package:flutter/material.dart';

import '../api_service.dart';
import '../models.dart';
import 'results_screen.dart';

class ChatScreen extends StatefulWidget {
  final String staffId;
  final String organization;
  final String role;
  final String unit;
  final String shift;
  final String background;
  final SubmitResult result;
  final List<QuestionnaireItem> questions;
  final Map<int, int> responses;
  final List<Map<String, dynamic>> history;
  final Future<void> Function(String message) onSend;
  final VoidCallback onBackToResults;
  final VoidCallback onNew;

  const ChatScreen({
    super.key,
    required this.staffId,
    required this.organization,
    required this.role,
    required this.unit,
    required this.shift,
    required this.background,
    required this.result,
    required this.questions,
    required this.responses,
    required this.history,
    required this.onSend,
    required this.onBackToResults,
    required this.onNew,
  });

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController controller = TextEditingController();

  String err = '';
  bool ended = false;
  bool isSending = false;
  bool started = false;
  bool closingMode = false;
  bool finalGuidanceDelivered = false;

  late List<Map<String, dynamic>> localHistory;
  late int followupTarget;
  int followupAsked = 0;
  int usefulAnswerCount = 0;

  @override
  void initState() {
    super.initState();
    localHistory = List<Map<String, dynamic>>.from(widget.history);
    followupTarget = _targetForRisk(widget.result.aiRiskColor);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (localHistory.isEmpty && !started) {
        _startGuidedConversation();
      }
    });
  }

  int _targetForRisk(String color) {
    switch (color.toLowerCase()) {
      case 'green':
        return 4;
      case 'yellow':
        return 5;
      case 'orange':
        return 6;
      case 'red':
        return 7;
      default:
        return 5;
    }
  }

  bool _isShortOrVague(String text) {
    final trimmed = text.trim().toLowerCase();
    if (trimmed.isEmpty) return true;

    final words = trimmed.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;

    const vagueReplies = {
      'yes',
      'no',
      'maybe',
      'ok',
      'fine',
      'good',
      'bad',
      'sometimes',
      'not sure',
      'i dont know',
      "i don't know",
    };

    return trimmed.length < 10 || words < 3 || vagueReplies.contains(trimmed);
  }

  String _buildControlMessage({
    required String mode,
    String userText = '',
    int? followups,
    int? useful,
  }) {
    final f = followups ?? followupAsked;
    final u = useful ?? usefulAnswerCount;

    return '[[MODE:$mode]]'
        '[[RISK:${widget.result.aiRiskColor.toLowerCase()}]]'
        '[[FOLLOWUP_TARGET:$followupTarget]]'
        '[[FOLLOWUP_COUNT:$f]]'
        '[[USEFUL_COUNT:$u]]'
        '$userText';
  }

  Future<void> _startGuidedConversation() async {
    setState(() {
      isSending = true;
      err = '';
    });

    try {
      final res = await ApiService.aiChat(
        mrn: widget.staffId,
        message: _buildControlMessage(mode: 'START_GUIDED'),
        history: localHistory,
        questions: widget.questions,
        responses: widget.responses,
        usedTheories: widget.result.usedTheories,
        organization: widget.organization,
        role: widget.role,
        unit: widget.unit,
        shift: widget.shift,
        background: widget.background,
      );

      setState(() {
        localHistory.add({'role': 'assistant', 'content': res.answer});
        started = true;
        isSending = false;
        followupAsked = 1;
      });
    } catch (_) {
      setState(() {
        err = 'AI request failed. Check backend console.';
        isSending = false;
      });
    }
  }

  Future<void> _sendUserMessage() async {
    if (ended || isSending) return;

    final msg = controller.text.trim();
    if (msg.isEmpty) return;

    controller.clear();

    final nextHistory = [
      ...localHistory,
      {'role': 'user', 'content': msg}
    ];

    final isUseful = !_isShortOrVague(msg);
    final nextUsefulCount = isUseful ? usefulAnswerCount + 1 : usefulAnswerCount;
    final hardStop = followupAsked >= (followupTarget + 1);

    final shouldEnterClosing =
        hardStop ||
        followupAsked >= followupTarget ||
        nextUsefulCount >= (followupTarget - 1);

    setState(() {
      localHistory = nextHistory;
      usefulAnswerCount = nextUsefulCount;
      closingMode = shouldEnterClosing;
      isSending = true;
      err = '';
    });

    try {
      final mode = shouldEnterClosing ? 'CLOSING' : 'GUIDED';

      final res = await ApiService.aiChat(
        mrn: widget.staffId,
        message: _buildControlMessage(
          mode: mode,
          userText: msg,
          followups: followupAsked,
          useful: nextUsefulCount,
        ),
        history: localHistory,
        questions: widget.questions,
        responses: widget.responses,
        usedTheories: widget.result.usedTheories,
        organization: widget.organization,
        role: widget.role,
        unit: widget.unit,
        shift: widget.shift,
        background: widget.background,
      );

      setState(() {
        localHistory.add({'role': 'assistant', 'content': res.answer});
        if (!shouldEnterClosing) {
          followupAsked += 1;
        } else {
          closingMode = true;
        }
        isSending = false;
      });
    } catch (_) {
      setState(() {
        err = 'AI request failed. Check backend console.';
        isSending = false;
      });
    }
  }

  Future<void> _endConversationWithFinalGuidance() async {
    if (ended || isSending) return;

    if (finalGuidanceDelivered) {
      setState(() => ended = true);
      return;
    }

    setState(() {
      isSending = true;
      err = '';
    });

    try {
      final res = await ApiService.aiChat(
        mrn: widget.staffId,
        message: _buildControlMessage(
          mode: 'FINAL_GUIDANCE',
          userText: 'The user has chosen to end the conversation. Provide the final supportive wrap-up now.',
          followups: followupAsked,
          useful: usefulAnswerCount,
        ),
        history: localHistory,
        questions: widget.questions,
        responses: widget.responses,
        usedTheories: widget.result.usedTheories,
        organization: widget.organization,
        role: widget.role,
        unit: widget.unit,
        shift: widget.shift,
        background: widget.background,
      );

      setState(() {
        localHistory.add({'role': 'assistant', 'content': res.answer});
        finalGuidanceDelivered = true;
        ended = true;
        isSending = false;
      });
    } catch (_) {
      setState(() {
        err = 'AI request failed. Check backend console.';
        isSending = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final maxes = domainMaxes(widget.questions);
    final theoryMap = theoriesByDomain(widget.questions);
    const domains = ['anxiety', 'mood', 'info', 'coping', 'safety'];
    final showIntroSummary = true;

    return Scaffold(
      appBar: AppBar(title: const Text('AI Conversation')),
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
                    'AI Conversation',
                    style: TextStyle(fontSize: 42, fontWeight: FontWeight.bold, fontFamily: 'Georgia'),
                  ),
                ),
                const SizedBox(height: 10),
                const Center(
                  child: Text(
                    'Non-diagnostic screening explanation only. No medical diagnosis or treatment decisions.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 18, color: Colors.black54),
                  ),
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    border: Border.all(color: const Color(0xFFE6E6E6)),
                    borderRadius: BorderRadius.circular(12),
                    color: const Color(0xFFFAFAFA),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Staff ID: ${widget.staffId}\n'
                        'Organization: ${widget.organization} | Role: ${widget.role}'
                        '${widget.unit.isNotEmpty ? '\nUnit: ${widget.unit}' : ''}'
                        '${widget.shift.isNotEmpty ? ' | Shift: ${widget.shift}' : ''}\n'
                        'AI Risk: ${riskLabel(widget.result.aiRiskColor)} (${widget.result.aiRiskPercent.toStringAsFixed(1)}%)\n'
                        'Guided follow-ups: $followupAsked / $followupTarget',
                        style: const TextStyle(fontSize: 17, height: 1.6),
                      ),
                      if (showIntroSummary) ...[
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            border: Border.all(color: const Color(0xFFEEEEEE)),
                            borderRadius: BorderRadius.circular(12),
                            color: Colors.white,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('How to read the domain scores', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                              const SizedBox(height: 8),
                              const Text(
                                'OpenAI uses multiple psychological theories to design your questions. For clarity, the results are grouped into five stable domains. The max score is dynamic because it depends on how many questions were generated in each domain for your role/organization.',
                                style: TextStyle(fontSize: 14, color: Colors.black54, height: 1.6),
                              ),
                              const SizedBox(height: 10),
                              ...domains.map((d) {
                                final score = (widget.result.aiScores[d] as num?)?.toInt() ?? 0;
                                final max = maxes[d] ?? 0;
                                return Container(
                                  margin: const EdgeInsets.only(bottom: 10),
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    border: Border.all(color: const Color(0xFFF0F0F0)),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${domainMeta[d]!['title']}: $score/$max — ${scoreMeaning(score, max)}',
                                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        'Domain meaning: ${domainMeta[d]!['meaning']}',
                                        style: const TextStyle(fontSize: 13, color: Colors.black54, height: 1.55),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        'Theories feeding this domain (from your generated questions): ${formatTheoriesList(theoryMap[d] ?? [])}',
                                        style: const TextStyle(fontSize: 13, color: Colors.black54, height: 1.55),
                                      ),
                                    ],
                                  ),
                                );
                              }),
                              const SizedBox(height: 10),
                              const Text(
                                'Why only these domains: They act as a stable summary layer so the report stays interpretable and comparable across roles and organizations, while OpenAI remains free to choose and weight many different theories at the question level.',
                                style: TextStyle(fontSize: 13, color: Colors.black54, height: 1.6),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        const Text('AI Summary', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                        const SizedBox(height: 8),
                        Text(
                          widget.result.aiExplanation,
                          style: const TextStyle(fontSize: 17, height: 1.7),
                          textAlign: TextAlign.justify,
                        ),
                        if (widget.result.aiKeySignals.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          const Text('Key signals', style: TextStyle(fontWeight: FontWeight.w900)),
                          const SizedBox(height: 6),
                          ...widget.result.aiKeySignals.take(5).map(
                                (s) => Padding(
                                  padding: const EdgeInsets.only(bottom: 6),
                                  child: Text('• $s', textAlign: TextAlign.justify),
                                ),
                              ),
                        ],
                      ],
                      const SizedBox(height: 14),
                      ...localHistory.map((h) {
                        final isUser = h['role'] == 'user';
                        return Align(
                          alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
                          child: Container(
                            constraints: const BoxConstraints(maxWidth: 700),
                            margin: const EdgeInsets.only(top: 10),
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: isUser ? Colors.white : const Color(0xFFF0F6FF),
                              border: Border.all(color: isUser ? const Color(0xFFDDDDDD) : const Color(0xFFCFE2FF)),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(isUser ? 'You' : 'AI', style: const TextStyle(fontWeight: FontWeight.w900)),
                                const SizedBox(height: 6),
                                Text(
                                  h['content']?.toString() ?? '',
                                  textAlign: TextAlign.justify,
                                  style: const TextStyle(height: 1.6),
                                ),
                              ],
                            ),
                          ),
                        );
                      }),
                      if (isSending)
                        const Padding(
                          padding: EdgeInsets.only(top: 12),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2.2),
                              ),
                              SizedBox(width: 10),
                              Text('AI is thinking...'),
                            ],
                          ),
                        ),
                      if (err.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Text(err, style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
                        ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          SizedBox(
                            width: 600,
                            child: TextField(
                              controller: controller,
                              enabled: !ended && !isSending,
                              decoration: InputDecoration(
                                border: const OutlineInputBorder(),
                                hintText: ended
                                    ? 'Conversation ended.'
                                    : closingMode
                                        ? 'Ask anything else, or end the conversation...'
                                        : 'Respond to the AI follow-up...',
                              ),
                            ),
                          ),
                          ElevatedButton(
                            onPressed: ended || isSending ? null : _sendUserMessage,
                            child: const Text('Send'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          OutlinedButton(
                            onPressed: widget.onBackToResults,
                            child: const Text('Back to Results'),
                          ),
                          OutlinedButton(
                            onPressed: widget.onNew,
                            child: const Text('New Screening'),
                          ),
                          OutlinedButton(
                            onPressed: ended || isSending ? null : _endConversationWithFinalGuidance,
                            child: Text(
                              ended
                                  ? 'Conversation Ended'
                                  : finalGuidanceDelivered
                                      ? 'End Conversation'
                                      : 'End Conversation & Get Final Guidance',
                            ),
                          ),
                          if (ended)
                            ElevatedButton(
                              onPressed: () async {
                                try {
                                  final bytes = await ApiService.downloadDoctorReportPdf(
                                    mrn: widget.staffId,
                                    organization: widget.organization,
                                    role: widget.role,
                                    unit: widget.unit,
                                    shift: widget.shift,
                                    result: widget.result,
                                    questions: widget.questions,
                                    responses: widget.responses,
                                    conversation: localHistory,
                                  );
                                  final blob = html.Blob([bytes], 'application/pdf');
                                  final url = html.Url.createObjectUrlFromBlob(blob);
                                  final anchor = html.AnchorElement(href: url)
                                    ..setAttribute('download', 'staff_report_${widget.staffId}.pdf')
                                    ..click();
                                  html.Url.revokeObjectUrl(url);
                                } catch (_) {
                                  setState(() => err = 'PDF download failed. Check backend console.');
                                }
                              },
                              child: const Text('Download Staff Report (PDF)'),
                            ),
                        ],
                      ),
                    ],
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