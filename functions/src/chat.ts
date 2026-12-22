import type {
  Content,
  FunctionCall,
  GenerateContentParameters,
} from "@google/genai";

/** The part of a Gemini response this app uses; lets tests supply a fake. */
export interface ModelReply {
  text?: string;
  functionCalls?: FunctionCall[];
  candidates?: { content?: Content }[];
}

export type Generate = (
  request: Omit<GenerateContentParameters, "model">,
) => Promise<ModelReply>;

export interface ChatTurn {
  question: string;
  answer: string;
}

export interface ChatRequest {
  question: string;
  subject: string;
  history: ChatTurn[];
}

export class InvalidRequest extends Error {}

const MAX_QUESTION = 1000;
const MAX_ANSWER = 4000;
const MAX_HISTORY = 6;

export function readString(value: unknown, max: number): string {
  if (value === undefined || value === null) return "";
  if (typeof value !== "string" || value.length > max) {
    throw new InvalidRequest("요청 형식이 올바르지 않아요.");
  }
  return value.trim();
}

export function parseChatRequest(data: any): ChatRequest {
  const question = readString(data?.question, MAX_QUESTION);
  if (!question) throw new InvalidRequest("질문을 입력해 주세요.");
  const history = data?.history ?? [];
  if (!Array.isArray(history) || history.length > MAX_HISTORY) {
    throw new InvalidRequest("대화 형식이 올바르지 않아요.");
  }
  return {
    question,
    subject: readString(data?.subject, 200),
    history: history
      .map((turn) => ({
        question: readString(turn?.question, MAX_QUESTION),
        answer: readString(turn?.answer, MAX_ANSWER),
      }))
      .filter((turn) => turn.question && turn.answer),
  };
}

export function toContents(request: ChatRequest, notes: string[] = []): Content[] {
  const contents: Content[] = request.history.flatMap((turn) => [
    { role: "user", parts: [{ text: turn.question }] },
    { role: "model", parts: [{ text: turn.answer }] },
  ]);
  const prefix = [
    ...(request.subject ? [`상담 주제: ${request.subject}`] : []),
    ...notes,
  ];
  contents.push({
    role: "user",
    parts: [{ text: [...prefix, `질문: ${request.question}`].join("\n") }],
  });
  return contents;
}
