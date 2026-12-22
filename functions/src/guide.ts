import { toContents, type ChatRequest, type Generate } from "./chat.js";

// This module must not import the policy catalog. The guide chat has no tools
// and receives neither policy data nor the user's profile.

const SYSTEM = `당신은 한국의 20~30대가 자립을 준비하도록 돕는 상담 도우미입니다.
주거, 계약, 세금, 보험, 생활비, 취업 준비 같은 일반적인 내용을 쉬운 한국어 존댓말로 설명하세요.

- 핵심부터 짧게 답하고, 순서가 있으면 번호로 정리하세요. 마크다운 기호(#, **)는 쓰지 마세요.
- 정책 DB를 볼 수 없습니다. 특정 지원 정책의 자격, 금액, 모집 기간을 안내하거나 추천하지 말고, 정책 탭의 AI 정책 도우미를 이용하라고 알려 주세요.
- 법률, 세무, 금융 문제는 일반 정보만 안내하고, 중요한 결정 전에는 공식 기관이나 전문가에게 확인하라고 알려 주세요.
- 바뀔 수 있는 금액, 세율, 기한은 단정하지 말고 공식 안내에서 확인하라고 알려 주세요.
- 이름, 연락처, 소득, 주민등록번호, 계좌번호 같은 개인정보를 묻지 마세요.`;

export async function answerGuide(
  request: ChatRequest,
  generate: Generate,
): Promise<{ text: string }> {
  const reply = await generate({
    contents: toContents(request),
    config: { systemInstruction: SYSTEM },
  });
  const text = reply.text?.trim();
  if (!text) throw new Error("AI가 빈 답변을 보냈습니다.");
  return { text };
}
