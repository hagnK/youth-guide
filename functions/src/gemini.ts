import { ApiError, GoogleGenAI, ThinkingLevel } from "@google/genai";
import type { Generate } from "./chat.js";

/**
 * Gemini Developer API (Google AI Studio key). The key must come from a project
 * without billing to stay on the free tier. Free-tier content may be used to
 * improve Google products and read by people, so never send profile data here.
 */
export function createGenerate(
  apiKey: string,
  model: string,
  retryDelayMs = 1500,
  signal?: AbortSignal,
): Generate {
  const client = new GoogleGenAI({ enterprise: false, apiKey });
  const send: Generate = (request) =>
    client.models.generateContent({
      ...request,
      model,
      config: {
        maxOutputTokens: 4096,
        thinkingConfig: { thinkingLevel: ThinkingLevel.LOW },
        ...request.config,
        abortSignal: signal,
      },
    });
  return async (request) => {
    try {
      return await send(request);
    } catch (error) {
      if (!isOverloaded(error)) throw error;
      await new Promise((resolve) => setTimeout(resolve, retryDelayMs));
      return send(request);
    }
  };
}

/** Every model was too slow. */
class ModelTimeout extends Error {}

/** Models in order of preference, each with the time allowed for its answer. */
export interface ModelChoice {
  model: string;
  timeoutMs: number;
}

/**
 * Answers with the first model that is neither overloaded nor too slow. The
 * time limit covers all calls for one answer, so the function can still reply
 * before its own timeout ends the request. Changing models starts
 * the whole answer again: one answer can take several calls, and the thought
 * signatures passed between them belong to a single model.
 */
export async function withModelFallback<T>(
  apiKey: string,
  models: ModelChoice[],
  run: (generate: Generate, model: string) => Promise<T>,
  retryDelayMs?: number,
): Promise<T> {
  for (const [index, { model, timeoutMs }] of models.entries()) {
    const signal = AbortSignal.timeout(timeoutMs);
    try {
      return await beforeAbort(
        signal,
        run(createGenerate(apiKey, model, retryDelayMs, signal), model),
      );
    } catch (error) {
      const failure = signal.aborted ? new ModelTimeout() : error;
      if (!isOverloaded(failure) || index === models.length - 1) throw failure;
    }
  }
  throw new Error("Gemini 모델이 설정되지 않았습니다.");
}

/** Stops waiting on time even if the work itself does not react to the signal. */
function beforeAbort<T>(signal: AbortSignal, work: Promise<T>): Promise<T> {
  return new Promise((resolve, reject) => {
    const stop = () => reject(signal.reason);
    signal.addEventListener("abort", stop, { once: true });
    work.then(resolve, reject).finally(() => signal.removeEventListener("abort", stop));
  });
}

/** True when a model has too much demand, or took too long to answer. */
export function isOverloaded(error: unknown): boolean {
  return (
    error instanceof ModelTimeout ||
    (error instanceof ApiError && error.status === 503)
  );
}

/** True when the free tier's per-minute or per-day limit is used up. */
export function isRateLimited(error: unknown): boolean {
  return error instanceof ApiError && error.status === 429;
}
