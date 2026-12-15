import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'models.dart';

const String apiBase = 'http://127.0.0.1:8000/api';

class ApiService {
  static Future<QuestionnaireResponseModel> getQuestionnaire({
    required String mrn,
    required String organization,
    required String role,
    String unit = '',
    String shift = '',
    String background = '',
    String surgery = '',
  }) async {
    final url = Uri.parse('$apiBase/questionnaire').replace(
      queryParameters: {
        if (mrn.isNotEmpty) 'mrn': mrn,
        if (organization.isNotEmpty) 'organization': organization,
        if (role.isNotEmpty) 'role': role,
        if (unit.isNotEmpty) 'unit': unit,
        if (shift.isNotEmpty) 'shift': shift,
        if (background.isNotEmpty) 'background': background,
        if (surgery.isNotEmpty) 'surgery': surgery,
      },
    );

    final res = await http.get(url);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('GET /questionnaire failed: ${res.statusCode} ${res.body}');
    }
    return QuestionnaireResponseModel.fromJson(jsonDecode(res.body));
  }

  static Future<SubmitResult> submitAnswers({
    required String mrn,
    required String questionnaireId,
    required List<QuestionnaireItem> questions,
    required Map<int, int> responses,
    required String organization,
    required String role,
    String unit = '',
    String shift = '',
    String background = '',
    String surgery = '',
  }) async {
    final body = {
      'mrn': mrn,
      'questionnaire_id': questionnaireId,
      'responses': questions
          .map((q) => {
                'question_id': q.id,
                'answer': responses[q.id],
              })
          .toList(),
      if (organization.isNotEmpty) 'organization': organization,
      if (role.isNotEmpty) 'role': role,
      if (unit.isNotEmpty) 'unit': unit,
      if (shift.isNotEmpty) 'shift': shift,
      if (background.isNotEmpty) 'background': background,
      if (surgery.isNotEmpty) 'surgery': surgery,
    };

    final res = await http.post(
      Uri.parse('$apiBase/submit'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(body),
    );

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('POST /submit failed: ${res.statusCode} ${res.body}');
    }
    return SubmitResult.fromJson(jsonDecode(res.body));
  }

  static Future<ChatResponse> aiChat({
    required String mrn,
    required String message,
    required List<Map<String, dynamic>> history,
    required List<QuestionnaireItem> questions,
    required Map<int, int> responses,
    required List<String> usedTheories,
    required String organization,
    required String role,
    String unit = '',
    String shift = '',
    String background = '',
  }) async {
    final payload = {
      'mrn': mrn,
      'organization': organization,
      'role': role,
      'unit': unit,
      'shift': shift,
      'background': background,
      'message': message,
      'context': {
        'used_theories': usedTheories,
        'items': questions
            .map((q) => {
                  'id': q.id,
                  'theory': q.theory,
                  'question': q.text,
                  'answer': responses[q.id],
                })
            .toList(),
      },
      'history': history,
    };

    final res = await http.post(
      Uri.parse('$apiBase/ai/chat'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(payload),
    );

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('POST /ai/chat failed: ${res.statusCode} ${res.body}');
    }
    return ChatResponse.fromJson(jsonDecode(res.body));
  }

  static Future<Uint8List> downloadDoctorReportPdf({
    required String mrn,
    required String organization,
    required String role,
    required String unit,
    required String shift,
    required SubmitResult result,
    required List<QuestionnaireItem> questions,
    required Map<int, int> responses,
    required List<Map<String, dynamic>> conversation,
  }) async {
    final payload = {
      'mrn': mrn,
      'organization': organization,
      'role': role,
      'unit': unit,
      'shift': shift,
      'used_theories': result.usedTheories,
      'ai_scores': result.aiScores,
      'ai_risk_color': result.aiRiskColor,
      'ai_risk_percent': result.aiRiskPercent,
      'ai_explanation': result.aiExplanation,
      'ai_key_signals': result.aiKeySignals,
      'conversation': conversation,
      'questions': questions.map((q) => q.toJson()).toList(),
      'responses': responses.map((k, v) => MapEntry('$k', v)),
    };

    final res = await http.post(
      Uri.parse('$apiBase/ai/report/pdf'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(payload),
    );

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('POST /ai/report/pdf failed: ${res.statusCode} ${res.body}');
    }
    return res.bodyBytes;
  }
}