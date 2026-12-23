import { assertEquals } from "jsr:@std/assert@1";
import { lineThreadOf, notifyRows } from "./notify.ts";

const user = (login: string, type = "User") => ({ login, type });
const payload = (over: Record<string, unknown> = {}, prAuthor = "Author") => ({
  action: "created",
  repository: { full_name: "Team/repo" },
  sender: user("Replier"),
  pull_request: { number: 7, title: "t", html_url: "https://x/pull/7", user: user(prAuthor) },
  comment: { id: 11, in_reply_to_id: 10, body: "넵", html_url: "https://x/pull/7#discussion_r11", user: user("Replier"), ...over },
});
const E = "pull_request_review_comment";
const kinds = (p: unknown, participants: string[] = []) =>
  notifyRows(E, p, "d", participants).map((r) => [r.kind, r.target_login, r.url]);

Deno.test("코드 줄 답글은 PR 작성자와 대화 참여자에게 간다", () => {
  assertEquals(kinds(payload(), ["me", "replier", "author"]), [
    ["line_comment", "author", "https://x/pull/7#discussion_r11"],
    ["line_reply", "me", "https://x/pull/7#discussion_r11"],
  ]);
});

Deno.test("멘션된 사람은 멘션으로 한 번만 받는다", () => {
  assertEquals(kinds(payload({ body: "@me 넵" }, "Replier"), ["me"]), [["mentioned", "me", "https://x/pull/7"]]);
});

Deno.test("클로드 댓글과 수정 이벤트는 알리지 않는다", () => {
  assertEquals(kinds(payload({ user: user("claude[bot]", "Bot") }), ["me"]), []);
  assertEquals(kinds({ ...payload(), action: "edited" }, ["me"]), []);
});

Deno.test("대화 기준은 첫 댓글 id 이고 봇은 참여자로 남기지 않는다", () => {
  assertEquals(lineThreadOf(E, payload()), { root: 10, login: "replier" });
  assertEquals(lineThreadOf(E, payload({ in_reply_to_id: undefined })), { root: 11, login: "replier" });
  assertEquals(lineThreadOf(E, payload({ user: user("x[bot]", "Bot") })), { root: 10, login: null });
});
