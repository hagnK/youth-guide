import '../models/user_profile.dart';

/// Which assistant a screen opens.
enum AiMode {
  /// General chat. It never receives policy data or saved conditions.
  guide,

  /// Policy recommendations based on the policy database.
  policy,
}

class AiAnswer {
  const AiAnswer(this.text, {this.policyIds = const []});

  final String text;

  /// Policies the server found in the database for this answer.
  final List<String> policyIds;
}

/// One completed question and answer, sent so follow-up questions make sense.
class AiExchange {
  const AiExchange({required this.question, required this.answer});

  final String question;
  final String answer;
}

class AiException implements Exception {
  const AiException([this.userMessage]);

  /// Shown to the user when set; otherwise a general message is used.
  final String? userMessage;
}

/// Server-backed and example implementations share this interface.
/// Do not put API credentials in a Flutter client.
abstract interface class AiRepository {
  bool get isExample;

  Future<AiAnswer> answer({
    required String question,
    PolicyFilter? filter,
    String? subject,
    List<AiExchange> history = const [],
  });
}

/// Deliberately does not represent generated advice or contact an AI service.
class ExampleAiRepository implements AiRepository {
  const ExampleAiRepository();

  @override
  bool get isExample => true;

  @override
  Future<AiAnswer> answer({
    required String question,
    PolicyFilter? filter,
    String? subject,
    List<AiExchange> history = const [],
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 350));
    final String body;
    if (question.contains('계약') || question.contains('월세')) {
      body =
          '계약 전 확인할 내용을 정리하는 예시예요.\n\n'
          '• 집 상태와 수리할 부분을 사진과 메모로 남기기\n'
          '• 보증금·월세·관리비와 포함 항목 구분하기\n'
          '• 계약 상대방과 권리관계 확인에 필요한 서류 알아보기\n'
          '• 특약과 입주 일정을 정리해 확인하기\n\n'
          '개별 계약의 안전성은 이 예시로 판단할 수 없어요.';
    } else if (question.contains('주거') || question.contains('지원')) {
      body =
          '주거 지원을 알아보는 순서의 예시예요.\n\n'
          '1. 정책 탭에서 주거 분야 살펴보기\n'
          '2. 공고의 지역·연령·소득·주거 조건 확인하기\n'
          '3. 모집 기간과 제출 서류 정리하기\n'
          '4. 공식 신청처에서 최신 공고 확인하기\n\n'
          '이 답변은 개인 조건을 반영한 추천이나 지원 자격 판정이 아니에요.';
    } else if (question.contains('월급') || question.contains('관리')) {
      body =
          '월급 사용 계획을 정리하는 예시예요.\n\n'
          '• 한 달 동안 들어오는 금액과 나가는 금액 기록하기\n'
          '• 월세·교통비 등 반복되는 지출 구분하기\n'
          '• 예상하지 못한 지출과 앞으로의 목표 적어 보기\n'
          '• 한 달이 끝나면 계획과 실제 지출 비교하기\n\n'
          '개인의 소득을 반영한 재무 상담은 제공하지 않아요.';
    } else if (question.contains('자취') || question.contains('준비')) {
      body =
          '첫 자취 준비를 세 단계로 나눠 보는 예시예요.\n\n'
          '1. 생활 계획\n통학·출퇴근 거리와 필요한 공간, 지출 항목을 적어 보세요.\n\n'
          '2. 집 살펴보기\n주변 환경, 채광, 소음, 시설 상태를 확인할 목록을 만들어요.\n\n'
          '3. 이사 준비\n입주 일정과 생활용품, 주소 변경 등 필요한 절차를 정리해요.';
    } else {
      body =
          '궁금한 내용을 주거·취업·생활·금융 중 한 분야로 나누고, '
          '현재 확인한 내용과 더 알아볼 내용을 적어 보세요.\n\n'
          '정책 탭에서 관련 공고를 확인할 수 있어요. '
          '현재는 자유 질문을 이해해 답하는 AI 서비스가 연결되지 않았어요.';
    }
    return AiAnswer('화면 시연용 예시 답변이에요.\n\n$body');
  }
}
