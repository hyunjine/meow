import { assertEquals } from "jsr:@std/assert@1";
import { HANDLED_EVENTS } from "../gh-webhook/notify.ts";
import { ensureWebhook, type Github, isRepoName, WEBHOOK_EVENTS } from "./webhooks.ts";

const options = { url: "https://s/functions/v1/gh-webhook", secret: "s", coveredByOrg: false };
const hook = (events: string[], url = options.url) => ({ id: 5, active: true, events, config: { url } });

function fake(admin: boolean, hooks: unknown[], calls: string[] = []): Github {
  return (path, init) => {
    const method = init?.method ?? "GET";
    if (method !== "GET") calls.push(`${method} ${path} ${init?.body}`);
    if (path === "/repos/o/r") return Promise.resolve(Response.json({ permissions: { admin } }));
    return Promise.resolve(Response.json(method === "GET" ? hooks : {}));
  };
}

Deno.test("등록 이벤트는 gh-webhook 이 처리하는 이벤트와 같다", () => {
  assertEquals(new Set(WEBHOOK_EVENTS), HANDLED_EVENTS);
});

Deno.test("웹훅이 없으면 등록한다 (다른 서비스 웹훅은 무시)", async () => {
  const calls: string[] = [];
  assertEquals(await ensureWebhook(fake(true, [hook(["issues"], "https://notion")], calls), "o/r", options), "created");
  assertEquals(calls.length, 1);
  assertEquals(calls[0].startsWith("POST /repos/o/r/hooks "), true);
});

Deno.test("이미 있으면 그대로, 이벤트가 모자라면 더한다", async () => {
  const calls: string[] = [];
  assertEquals(await ensureWebhook(fake(true, [hook(WEBHOOK_EVENTS)], calls), "o/r", options), "ok");
  assertEquals(calls, []);
  assertEquals(await ensureWebhook(fake(true, [hook(WEBHOOK_EVENTS.slice(0, 4))], calls), "o/r", options), "updated");
  assertEquals(calls, ['PATCH /repos/o/r/hooks/5 {"active":true,"add_events":["pull_request_review_comment"]}']);
});

Deno.test("권한이 없거나 조직 웹훅이 있으면 등록하지 않는다", async () => {
  const calls: string[] = [];
  assertEquals(await ensureWebhook(fake(false, [], calls), "o/r", options), "no_admin");
  assertEquals(await ensureWebhook(fake(true, [], calls), "o/r", { ...options, coveredByOrg: true }), "org");
  assertEquals(await ensureWebhook(() => Promise.resolve(new Response("", { status: 404 })), "o/r", options), "not_found");
  assertEquals(calls, []);
});

Deno.test("레포 이름 형식", () => {
  assertEquals(["a/b", "Team-AIVN/x.y_z"].every(isRepoName), true);
  assertEquals(["a", "a/b/c", "a/..", "a/b?x", 1].some(isRepoName), false);
});
