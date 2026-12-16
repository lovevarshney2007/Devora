// Generates a multiple-choice quiz with Gemini for a signed-in user.
// Secrets: GEMINI_API_KEY (required), GEMINI_MODEL (optional),
// QUIZ_DAILY_LIMIT (optional, default 20). The key never reaches the app.
import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

const MODES: Record<string, string> = {
  understand:
    "Check real understanding of the concepts, from basics to tricky edge cases.",
  interview:
    "Ask the way a technical interviewer would: definitions, trade-offs, complexity, why/when.",
  placement:
    "Match campus placement tests: aptitude style, DSA output/complexity, CS core (OS, DBMS, CN, OOP).",
};

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });

type Question = {
  question: string;
  options: string[];
  answer: number;
  explanation: string;
};

function validQuestions(raw: unknown): Question[] {
  const list = (raw as { questions?: unknown })?.questions;
  if (!Array.isArray(list)) return [];
  return list.filter((q): q is Question =>
    typeof q?.question === "string" &&
    Array.isArray(q.options) &&
    q.options.length === 4 &&
    q.options.every((o: unknown) => typeof o === "string") &&
    Number.isInteger(q.answer) &&
    q.answer >= 0 &&
    q.answer < 4 &&
    typeof q.explanation === "string"
  );
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "Use POST" }, 405);

  const url = Deno.env.get("SUPABASE_URL")!;
  const auth = req.headers.get("Authorization") ?? "";
  const userClient = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, {
    global: { headers: { Authorization: auth } },
  });
  const { data: { user } } = await userClient.auth.getUser();
  if (!user) return json({ error: "Sign in to use the AI quiz." }, 401);

  let body: { topic?: string; mode?: string; count?: number; format?: string };
  try {
    body = await req.json();
  } catch {
    return json({ error: "Bad request" }, 400);
  }
  if (!body || typeof body !== "object") return json({ error: "Bad request" }, 400);
  const sheet = body.format === "sheet";
  const topic = (body.topic ?? "").toString().trim().slice(0, 120);
  const mode = typeof body.mode === "string" && Object.hasOwn(MODES, body.mode)
    ? body.mode : "understand";
  const count = Math.min(10, Math.max(3, Math.trunc(Number(body.count) || 5)));
  if (topic.length < 2) return json({ error: "Enter a topic." }, 400);

  const key = Deno.env.get("GEMINI_API_KEY");
  if (!key) {
    return json({ error: "The AI quiz isn't set up yet (missing API key)." }, 503);
  }

  const admin = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  const limit = Number(Deno.env.get("QUIZ_DAILY_LIMIT") ?? "20");
  const { data: allowed, error: usageErr } = await admin.rpc(
    "bump_quiz_usage",
    { p_user: user.id, p_limit: limit },
  );
  if (usageErr) return json({ error: "Try again in a moment." }, 500);
  if (!allowed) {
    return json({ error: `Daily limit reached (${limit} quizzes). Try again tomorrow.` }, 429);
  }

  const model = Deno.env.get("GEMINI_MODEL") ?? "gemini-3.5-flash-lite";
  const prompt = sheet
    ? `Write ${count} open-ended practice questions about "${topic}" for a computer science student. ${MODES[mode]} Arrange questions from fundamentals to the selected level. Include a concise sample answer for each. Return an empty questions array for non-study topics.`
    : `Write ${count} multiple-choice questions for a computer science student ` +
    `on the topic: "${topic}". ${MODES[mode]} ` +
    `Each question has exactly 4 options and one correct answer. Keep ` +
    `questions self-contained and under 60 words; put any code inline. ` +
    `Give a short explanation of why the answer is right. ` +
    `If the topic is not a study topic, return {"questions": []}.`;

  const res = await fetch(
    `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`,
    {
      method: "POST",
      headers: { "Content-Type": "application/json", "x-goog-api-key": key },
      body: JSON.stringify({
        contents: [{ role: "user", parts: [{ text: prompt }] }],
        generationConfig: {
          temperature: 0.7,
          responseMimeType: "application/json",
          responseSchema: {
            type: "OBJECT",
            properties: {
              questions: {
                type: "ARRAY",
                items: {
                  type: "OBJECT",
                  properties: sheet ? {
                    question: { type: "STRING" },
                    sample_answer: { type: "STRING" },
                  } : {
                    question: { type: "STRING" },
                    options: { type: "ARRAY", items: { type: "STRING" } },
                    answer: { type: "INTEGER" },
                    explanation: { type: "STRING" },
                  },
                  required: sheet ? ["question", "sample_answer"] : ["question", "options", "answer", "explanation"],
                },
              },
            },
            required: ["questions"],
          },
        },
      }),
    },
  );
  if (!res.ok) {
    console.error("gemini", res.status, (await res.text()).slice(0, 500));
    return json({ error: "The AI service is busy. Try again." }, 502);
  }
  const out = await res.json();
  const text = out?.candidates?.[0]?.content?.parts?.[0]?.text ?? "";
  if (sheet) {
    try {
      const list = (JSON.parse(text) as { questions?: unknown })?.questions;
      if (Array.isArray(list)) {
        const questions = list.filter((q) =>
          typeof q?.question === "string" && q.question.trim() &&
          typeof q?.sample_answer === "string" && q.sample_answer.trim()
        ).slice(0, count);
        if (questions.length) return json({ topic, mode, questions });
      }
    } catch {
      // Invalid model output is handled below.
    }
    return json({ error: "Couldn't make a question sheet. Try a clearer topic." }, 422);
  }
  let questions: Question[] = [];
  try {
    questions = validQuestions(JSON.parse(text));
  } catch {
    // fall through
  }
  if (questions.length === 0) {
    return json({ error: "Couldn't make a quiz on that. Try a clearer topic." }, 422);
  }
  return json({ topic, mode, questions });
});
