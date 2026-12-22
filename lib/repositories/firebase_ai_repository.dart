import 'package:firebase_auth/firebase_auth.dart';

import '../models/user_profile.dart';
import 'ai_repository.dart';
import 'function_call.dart';

/// Calls one Cloud Function. Gemini is only ever called from the server.
class FirebaseAiRepository implements AiRepository {
  FirebaseAiRepository.guide() : _functionName = 'guideChat';
  FirebaseAiRepository.policy() : _functionName = 'recommendPolicies';

  // Limits checked by functions/src/chat.ts.
  static const _maxHistory = 6;
  static const _maxAnswerLength = 4000;

  final String _functionName;

  @override
  bool get isExample => false;

  @override
  Future<AiAnswer> answer({
    required String question,
    PolicyFilter? filter,
    String? subject,
    List<AiExchange> history = const [],
  }) async {
    try {
      // An anonymous account, used only for the daily request limit.
      final auth = FirebaseAuth.instance;
      if (auth.currentUser == null) await auth.signInAnonymously();

      final recent = history.length > _maxHistory
          ? history.sublist(history.length - _maxHistory)
          : history;
      final result = await callFunction(_functionName, {
        'question': question,
        'subject': ?subject,
        if (filter != null)
          'filter': {'age': filter.age, 'districtCode': filter.districtCode},
        'history': [
          for (final turn in recent)
            {
              'question': turn.question,
              'answer': turn.answer.length > _maxAnswerLength
                  ? turn.answer.substring(0, _maxAnswerLength)
                  : turn.answer,
            },
        ],
      }, timeout: const Duration(seconds: 120));
      final data = Map<String, dynamic>.from(result! as Map);
      return AiAnswer(
        data['text'] as String,
        policyIds: (data['policyIds'] as List? ?? const []).cast<String>(),
      );
    } on FunctionCallException catch (error) {
      // Only usage limits have a message the user can act on.
      throw AiException(
        error.code == 'resource-exhausted' ? error.message : null,
      );
    }
  }
}
