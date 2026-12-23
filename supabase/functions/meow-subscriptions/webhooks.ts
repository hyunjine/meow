// deno-lint-ignore-file no-explicit-any
// Meow · #189 레포 웹훅 확인 · 등록. GitHub 호출은 [Github] 로 받아 테스트에서 바꿔 끼운다.

/** gh-webhook 이 처리하는 이벤트 (notify.ts 의 HANDLED_EVENTS 와 같게 유지, webhooks_test.ts 가 확인). */
export const WEBHOOK_EVENTS = [
  "issue_comment",
  "issues",
  "pull_request",
  "pull_request_review",
  "pull_request_review_comment",
];

/**
 * ok: 이미 있음 · created: 새로 등록 · updated: 이벤트를 넓힘 · org: 조직 웹훅이 담당
 * no_admin: 관리자 권한이 없어 등록 불가 · not_found: 볼 수 없는 레포 · error: 그 밖의 실패
 */
export type RepoStatus = "ok" | "created" | "updated" | "org" | "no_admin" | "not_found" | "error";

export type Github = (path: string, init?: RequestInit) => Promise<Response>;

export function isRepoName(value: unknown): value is string {
  return typeof value === "string" && /^[A-Za-z0-9-]+\/[A-Za-z0-9._-]+$/.test(value) && !/\/\.{1,2}$/.test(value);
}

export async function ensureWebhook(
  github: Github,
  repo: string,
  options: { url: string; secret: string; coveredByOrg: boolean },
): Promise<RepoStatus> {
  try {
    const info = await github(`/repos/${repo}`);
    if (info.status === 404) return "not_found";
    if (!info.ok) return "error";
    const permissions = (await info.json()).permissions;
    if (options.coveredByOrg) return "org";
    if (!permissions?.admin) return "no_admin";

    const list = await github(`/repos/${repo}/hooks?per_page=100`);
    // 관리자여도 토큰에 웹훅 권한이 없으면 403 · 404.
    if (list.status === 403 || list.status === 404) return "no_admin";
    if (!list.ok) return "error";
    const hook = (await list.json()).find((h: any) => h.config?.url === options.url);
    if (hook) {
      const missing = WEBHOOK_EVENTS.filter((e) => !hook.events.includes(e) && !hook.events.includes("*"));
      if (missing.length === 0 && hook.active) return "ok";
      const patched = await github(`/repos/${repo}/hooks/${hook.id}`, {
        method: "PATCH",
        body: JSON.stringify({ active: true, add_events: missing }),
      });
      return patched.ok ? "updated" : "error";
    }
    const created = await github(`/repos/${repo}/hooks`, {
      method: "POST",
      body: JSON.stringify({
        name: "web",
        active: true,
        events: WEBHOOK_EVENTS,
        config: { url: options.url, content_type: "json", secret: options.secret, insecure_ssl: "0" },
      }),
    });
    return created.ok ? "created" : "error";
  } catch {
    return "error";
  }
}
