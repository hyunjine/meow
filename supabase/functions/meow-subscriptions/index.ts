// deno-lint-ignore-file no-explicit-any
// Meow · #189 사이드바 체크 목록 등록기
// - 앱이 체크 목록을 보내면 repo_subscriptions 를 그 목록으로 바꾸고, 웹훅이 없는 레포에는 웹훅을 등록한다.
// - 본인 확인과 웹훅 등록은 요청에 실린 GitHub 토큰으로 한다. 토큰은 저장하거나 로그에 남기지 않는다.
// - 웹훅 시크릿은 서버에만 있어 앱에 넣지 않는다.
//
// 요청: POST { client: "mac", repos: ["owner/name", …] }, 헤더 X-GitHub-Token
// 응답: { topic, repos: [{ repo, status }] }  status 는 RepoStatus 참고
//
// Deploy: supabase functions deploy meow-subscriptions --no-verify-jwt
// Secrets: GITHUB_WEBHOOK_SECRET (gh-webhook 과 공유), ORG_WEBHOOK_OWNERS (선택, 조직 웹훅이 있는 owner 콤마 목록)

import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { ensureWebhook, isRepoName, type RepoStatus } from "./webhooks.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const GITHUB_WEBHOOK_SECRET = Deno.env.get("GITHUB_WEBHOOK_SECRET")!;
const ORG_WEBHOOK_OWNERS = new Set(
  (Deno.env.get("ORG_WEBHOOK_OWNERS") ?? "").split(",").map((o) => o.trim().toLowerCase()).filter(Boolean),
);
const WEBHOOK_URL = `${SUPABASE_URL}/functions/v1/gh-webhook`;
const MAX_REPOS = 100;

function reply(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return reply(405, { error: "method not allowed" });
  const token = req.headers.get("x-github-token");
  if (!token) return reply(401, { error: "missing token" });

  let body: any;
  try {
    body = await req.json();
  } catch {
    return reply(400, { error: "invalid json" });
  }
  const client = body?.client;
  const repos = body?.repos;
  if (typeof client !== "string" || !/^[a-z]{1,20}$/.test(client)) return reply(400, { error: "invalid client" });
  if (!Array.isArray(repos) || repos.length > MAX_REPOS || !repos.every(isRepoName)) {
    return reply(400, { error: "invalid repos" });
  }

  const github = (path: string, init: RequestInit = {}) =>
    fetch(`https://api.github.com${path}`, {
      ...init,
      headers: {
        Authorization: `Bearer ${token}`,
        Accept: "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28",
        "User-Agent": "meow-subscriptions",
      },
    });

  const me = await github("/user");
  if (me.status === 401) return reply(401, { error: "invalid token" });
  if (!me.ok) return reply(502, { error: `github HTTP ${me.status}` });
  const login = ((await me.json()).login as string).toLowerCase();

  const names = [...new Set((repos as string[]).map((r) => r.toLowerCase()))];
  const results: { repo: string; status: RepoStatus }[] = await Promise.all(names.map(async (repo) => ({
    repo,
    status: await ensureWebhook(github, repo, {
      url: WEBHOOK_URL,
      secret: GITHUB_WEBHOOK_SECRET,
      coveredByOrg: ORG_WEBHOOK_OWNERS.has(repo.split("/")[0]),
    }),
  })));

  const db = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, { auth: { persistSession: false } });
  // 볼 수 없는 레포는 구독하지 않는다. 웹훅을 못 붙인 레포는 나중에 붙을 수 있으니 구독은 남긴다.
  const visible = results.filter((r) => r.status !== "not_found").map((r) => r.repo);
  const saved = await db.rpc("replace_repo_subscriptions", { p_login: login, p_client: client, p_repos: visible });
  if (saved.error) return reply(500, { error: saved.error.message });

  await db.from("notify_channels").upsert({ login }, { onConflict: "login", ignoreDuplicates: true });
  const channel = await db.from("notify_channels").select("topic").eq("login", login).single();
  if (channel.error) return reply(500, { error: channel.error.message });

  return reply(200, { topic: channel.data.topic, repos: results });
});
