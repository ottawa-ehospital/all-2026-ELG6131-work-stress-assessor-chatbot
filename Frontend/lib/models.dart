class QuestionnaireItem {
  final int id;
  final String text;
  final String theory;
  final String domain;
  final String scaleType;
  final String polarity;

  QuestionnaireItem({
    required this.id,
    required this.text,
    required this.theory,
    required this.domain,
    required this.scaleType,
    required this.polarity,
  });

  factory QuestionnaireItem.fromJson(Map<String, dynamic> json) {
    return QuestionnaireItem(
      id: json['id'] is int ? json['id'] : int.tryParse('${json['id']}') ?? 0,
      text: json['text']?.toString() ?? '',
      theory: json['theory']?.toString() ?? '',
      domain: json['domain']?.toString() ?? '',
      scaleType: json['scale_type']?.toString() ?? 'frequency',
      polarity: json['polarity']?.toString() ?? 'higher_is_worse',
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'text': text,
        'theory': theory,
        'domain': domain,
        'scale_type': scaleType,
        'polarity': polarity,
      };
}

class QuestionnaireResponseModel {
  final String questionnaireId;
  final List<QuestionnaireItem> questions;
  final String? organization;
  final String? role;
  final List<String> usedTheories;
  final int totalQuestions;

  QuestionnaireResponseModel({
    required this.questionnaireId,
    required this.questions,
    required this.organization,
    required this.role,
    required this.usedTheories,
    required this.totalQuestions,
  });

  factory QuestionnaireResponseModel.fromJson(Map<String, dynamic> json) {
    return QuestionnaireResponseModel(
      questionnaireId: json['questionnaire_id']?.toString() ?? '',
      questions: (json['questions'] as List? ?? [])
          .map((e) => QuestionnaireItem.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      organization: json['organization']?.toString(),
      role: json['role']?.toString(),
      usedTheories:
          (json['used_theories'] as List? ?? []).map((e) => '$e').toList(),
      totalQuestions: json['total_questions'] is int
          ? json['total_questions']
          : int.tryParse('${json['total_questions']}') ?? 0,
    );
  }
}

class SubmitResult {
  final String mrn;
  final String questionnaireId;
  final Map<String, dynamic> aiScores;
  final String aiRiskColor;
  final double aiRiskPercent;
  final String aiExplanation;
  final List<String> aiKeySignals;
  final List<String> aiFollowupQuestions;
  final String disclaimer;
  final List<String> usedTheories;
  final String model;
  final String promptVersion;
  final String? organization;
  final String? role;
  final String? unit;
  final String? shift;

  SubmitResult({
    required this.mrn,
    required this.questionnaireId,
    required this.aiScores,
    required this.aiRiskColor,
    required this.aiRiskPercent,
    required this.aiExplanation,
    required this.aiKeySignals,
    required this.aiFollowupQuestions,
    required this.disclaimer,
    required this.usedTheories,
    required this.model,
    required this.promptVersion,
    this.organization,
    this.role,
    this.unit,
    this.shift,
  });

  factory SubmitResult.fromJson(Map<String, dynamic> json) {
    return SubmitResult(
      mrn: json['mrn']?.toString() ?? '',
      questionnaireId: json['questionnaire_id']?.toString() ?? '',
      aiScores: Map<String, dynamic>.from(json['ai_scores'] ?? {}),
      aiRiskColor: json['ai_risk_color']?.toString() ?? 'yellow',
      aiRiskPercent: (json['ai_risk_percent'] is num)
          ? (json['ai_risk_percent'] as num).toDouble()
          : double.tryParse('${json['ai_risk_percent']}') ?? 0.0,
      aiExplanation: json['ai_explanation']?.toString() ?? '',
      aiKeySignals:
          (json['ai_key_signals'] as List? ?? []).map((e) => '$e').toList(),
      aiFollowupQuestions: (json['ai_followup_questions'] as List? ?? [])
          .map((e) => '$e')
          .toList(),
      disclaimer: json['disclaimer']?.toString() ?? '',
      usedTheories:
          (json['used_theories'] as List? ?? []).map((e) => '$e').toList(),
      model: json['model']?.toString() ?? '',
      promptVersion: json['prompt_version']?.toString() ?? '',
      organization: json['organization']?.toString(),
      role: json['role']?.toString(),
      unit: json['unit']?.toString(),
      shift: json['shift']?.toString(),
    );
  }
}

class ChatResponse {
  final String answer;
  final String disclaimer;
  final List<String> usedTheories;
  final String model;
  final String promptVersion;

  ChatResponse({
    required this.answer,
    required this.disclaimer,
    required this.usedTheories,
    required this.model,
    required this.promptVersion,
  });

  factory ChatResponse.fromJson(Map<String, dynamic> json) {
    return ChatResponse(
      answer: json['answer']?.toString() ?? '',
      disclaimer: json['disclaimer']?.toString() ?? '',
      usedTheories:
          (json['used_theories'] as List? ?? []).map((e) => '$e').toList(),
      model: json['model']?.toString() ?? '',
      promptVersion: json['prompt_version']?.toString() ?? '',
    );
  }
}