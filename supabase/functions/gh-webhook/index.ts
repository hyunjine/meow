// deno-lint-ignore-file no-explicit-any
// Meow · GitHub → Supabase 웹훅 수신기
// - GitHub 이 `pull_request` action=`review_requested` 를 POST 하면
//   서명 검증 후 pr_events 테이블에 INSERT.
// - #3 그 밖의 알림(멘션 · 내 이슈 새 댓글 · 할당 · 내 PR 리뷰)은 notify_events 테이블에 사람 단위로 INSERT.
//   issue_comment · issues · pull_request_review · pull_request(opened / edited) 이벤트를 처리한다.
// - #84 내 PR 댓글 · Comment 리뷰 · 참여한 스레드 댓글도 notify_events 에 INSERT.
//   참여 여부는 thread_participants 에 웹훅으로 본 댓글 · 리뷰 작성자를 기록해 판단한다 (배포 이전 참여는 앱 조회가 담당).
// - #189 pull_request_review_comment(코드 줄 댓글 · 답글)도 처리한다.
// - #189 받는 사람이 체크한 레포(repo_subscriptions)의 알림만 저장하고, 나머지는 저장 없이 버린다.
// - 저장한 행은 받는 사람의 Broadcast 채널(notify_channels.topic)로 앱에 push.
//
// Deploy: supabase functions deploy gh-webhook --no-verify-jwt
// Secrets: supabase secrets set GITHUB_WEBHOOK_SECRET=... (프로젝트 SERVICE_ROLE_KEY / URL 은 자동 주입)

import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { HANDLED_EVENTS, lineThreadOf, type NotifyRow, notifyRows, participantOf } from "./notify.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const GITHUB_WEBHOOK_SECRET = Deno.env.get("GITHUB_WEBHOOK_SECRET")!;

async function hmacHex(secret: string, body: string): Promise<string> {
  const enc = new TextEncoder();
  const key = await crypto.subtle.importKey(
    "raw",
    enc.encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const sig = await crypto.subtle.sign("HMAC", key, enc.encode(body));
  return Array.from(new Uint8Array(sig))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

function timingSafeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

async function verifySignature(body: string, header: string | null): Promise<boolean> {
  if (!header) return false;
  const expected = "sha256=" + (await hmacHex(GITHUB_WEBHOOK_SECRET, body));
  return timingSafeEqual(expected, header);
}

function db() {
  return createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, {
    auth: { persistSession: false },
  });
}

/** #84 스레드에 앞서 참여한 login 목록. 실패하면 빈 목록 (참여 알림만 빠지고 나머지는 그대로). */
async function threadParticipants(repo: string, number: number): Promise<string[]> {
  const { data, error } = await db()
    .from("thread_participants")
    .select("login")
    .eq("repo_full_name", repo)
    .eq("number", number);
  if (error) {
    console.error(`thread_participants select failed: ${error.message}`);
    return [];
  }
  return (data ?? []).map((row: any) => row.login as string);
}

/** #84 참여 기록. retry 로 같은 이벤트가 다시 와도 같은 행을 덮어쓸 뿐이다. 실패는 기록만 하고 응답에 영향 주지 않는다. */
async function recordParticipant(repo: string, participant: { number: number; login: string; at: string }) {
  const { error } = await db().from("thread_participants").upsert(
    {
      repo_full_name: repo,
      number: participant.number,
      login: participant.login,
      last_commented_at: participant.at,
    },
    { onConflict: "repo_full_name,number,login" },
  );
  if (error) console.error(`thread_participants upsert failed: ${error.message}`);
}

/** #189 코드 줄 대화에 앞서 참여한 login 목록. 실패하면 빈 목록. */
async function lineThreadParticipants(repo: string, root: number): Promise<string[]> {
  const { data, error } = await db()
    .from("line_thread_participants")
    .select("login")
    .eq("repo_full_name", repo)
    .eq("root_comment_id", root);
  if (error) {
    console.error(`line_thread_participants select failed: ${error.message}`);
    return [];
  }
  return (data ?? []).map((row: any) => row.login as string);
}

/** #189 코드 줄 대화 참여 기록. 실패는 기록만 한다. */
async function recordLineThread(repo: string, root: number, login: string) {
  const { error } = await db().from("line_thread_participants").upsert(
    { repo_full_name: repo, root_comment_id: root, login },
    { onConflict: "repo_full_name,root_comment_id,login" },
  );
  if (error) console.error(`line_thread_participants upsert failed: ${error.message}`);
}

/** #189 이 레포를 체크한 login (소문자). 조회 실패는 던져서 500 으로 드러나게 한다. */
async function subscribersOf(repo: string): Promise<Set<string>> {
  const { data, error } = await db()
    .from("repo_subscriptions")
    .select("login")
    .eq("repo_full_name", repo.toLowerCase());
  if (error) throw new Error(`repo_subscriptions select failed: ${error.message}`);
  return new Set((data ?? []).map((row: any) => row.login as string));
}

/** #189 저장한 행을 받는 사람의 채널로 보낸다. 실패해도 저장은 끝났으니 기록만 한다 (앱은 다음 전체 조회에서 보여준다). */
async function broadcast(event: "review_request" | "notify", rows: { login: string; payload: any }[]) {
  if (rows.length === 0) return;
  const { data, error } = await db()
    .from("notify_channels")
    .select("login, topic")
    .in("login", [...new Set(rows.map((row) => row.login))]);
  if (error) return console.error(`notify_channels select failed: ${error.message}`);
  const topics = new Map((data ?? []).map((row: any) => [row.login as string, row.topic as string]));
  const messages = rows
    .filter((row) => topics.has(row.login))
    .map((row) => ({ topic: topics.get(row.login), event, payload: row.payload }));
  if (messages.length === 0) return;
  try {
    const res = await fetch(`${SUPABASE_URL}/realtime/v1/api/broadcast`, {
      method: "POST",
      headers: {
        apikey: SUPABASE_SERVICE_ROLE_KEY,
        Authorization: `Bearer ${SUPABASE_SERVICE_ROLE_KEY}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({ messages }),
    });
    if (!res.ok) console.error(`broadcast failed: HTTP ${res.status} ${await res.text()}`);
  } catch (e) {
    console.error(`broadcast failed: ${e}`);
  }
}

/** 기존 리뷰 요청 처리 — pr_events 에 INSERT. */
async function insertReviewRequest(
  event: string,
  payload: any,
  delivery: string,
  subscribers: Set<string>,
): Promise<Response> {
  const reviewer =
    payload.requested_reviewer?.login ??
    payload.requested_team?.name ??
    null;
  if (!reviewer) return new Response("no reviewer", { status: 200 });
  if (!subscribers.has(reviewer.toLowerCase())) return new Response("ignored", { status: 200 });

  const pr = payload.pull_request;
  const labels = Array.isArray(pr.labels)
    ? pr.labels.map((label: any) => ({ name: label.name, color: label.color }))
    : [];

  const row = {
    delivery_id: delivery,
    event_type: event,
    action: payload.action,
    requested_reviewer: reviewer,
    pr_url: pr.html_url,
    pr_number: pr.number,
    pr_title: pr.title,
    repo_full_name: payload.repository.full_name,
    author: pr.user?.login ?? null,
    is_draft: !!pr.draft,
    labels,
  };
  const { data, error } = await db().from("pr_events").insert(row).select().single();

  if (error) {
    // 중복 delivery 는 무시 (retry 방어)
    if (error.code === "23505") return new Response("duplicate", { status: 200 });
    return new Response(`db error: ${error.message}`, { status: 500 });
  }
  await broadcast("review_request", [{ login: reviewer.toLowerCase(), payload: data }]);

  return new Response("ok", { status: 200 });
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return new Response("method not allowed", { status: 405 });

  const body = await req.text();
  const sigHeader = req.headers.get("x-hub-signature-256");
  if (!(await verifySignature(body, sigHeader))) {
    return new Response("invalid signature", { status: 401 });
  }

  const event = req.headers.get("x-github-event");
  const delivery = req.headers.get("x-github-delivery") ?? crypto.randomUUID();

  if (event === "ping") return new Response("pong", { status: 200 });
  if (!event || !HANDLED_EVENTS.has(event)) return new Response("ignored", { status: 200 });

  let payload: any;
  try {
    payload = JSON.parse(body);
  } catch {
    return new Response("invalid json", { status: 400 });
  }

  const repo = payload.repository?.full_name as string;
  if (!repo) return new Response("ignored", { status: 200 });
  // #189 체크한 사람이 없는 레포는 참여 기록도 남기지 않고 버린다.
  const subscribers = await subscribersOf(repo);
  if (subscribers.size === 0) return new Response("ignored", { status: 200 });

  if (event === "pull_request" && payload.action === "review_requested") {
    return await insertReviewRequest(event, payload, delivery, subscribers);
  }

  const participant = participantOf(event, payload);
  const lineThread = lineThreadOf(event, payload);
  // 참여자 목록은 이번 작성자를 기록하기 전에 읽는다 (작성자 본인은 어차피 알림 대상에서 빠진다).
  const participants = event === "issue_comment" && payload.action === "created"
    ? await threadParticipants(repo, payload.issue.number)
    : lineThread
    ? await lineThreadParticipants(repo, lineThread.root)
    : [];
  const rows: NotifyRow[] = notifyRows(event, payload, delivery, participants)
    .filter((row) => subscribers.has(row.target_login));
  if (participant) await recordParticipant(repo, participant);
  if (lineThread?.login) await recordLineThread(repo, lineThread.root, lineThread.login);
  if (rows.length === 0) return new Response("ignored", { status: 200 });

  // 한 문장으로 INSERT 하므로 retry 로 같은 delivery 가 다시 오면 전체가 unique 위반 → 무시.
  const { data, error } = await db().from("notify_events").insert(rows).select();
  if (error) {
    if (error.code === "23505") return new Response("duplicate", { status: 200 });
    return new Response(`db error: ${error.message}`, { status: 500 });
  }

  await broadcast("notify", (data ?? []).map((row: any) => ({ login: row.target_login, payload: row })));

  return new Response(`ok (${rows.length})`, { status: 200 });
});
