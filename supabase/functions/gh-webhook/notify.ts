// deno-lint-ignore-file no-explicit-any
// Meow · GitHub 웹훅 payload → 알림 행. DB · 네트워크를 쓰지 않는 순수 함수만 둔다 (notify_test.ts).

/** 처리하는 GitHub 이벤트. 나머지는 200 ignored. */
export const HANDLED_EVENTS = new Set([
  "pull_request",
  "pull_request_review",
  "pull_request_review_comment",
  "issue_comment",
  "issues",
]);

/** 알림 미리보기로 저장하는 본문 길이. */
const EXCERPT_LENGTH = 120;

type NotifyKind =
  | "mentioned"
  | "new_comment"
  | "assigned"
  | "pr_review"
  | "pr_comment"
  | "pr_review_comment"
  | "thread_comment"
  | "line_comment"
  | "line_reply";

export interface NotifyRow {
  delivery_id: string;
  kind: NotifyKind;
  target_login: string;
  repo_full_name: string;
  number: number;
  title: string;
  url: string;
  actor: string | null;
  excerpt: string | null;
  review_state: string | null;
}

/** 이슈 · PR 하나에 대한 알림 행의 공통 부분. */
interface Thread {
  repo: string;
  number: number;
  title: string;
  url: string;
}

/** 공백을 한 칸으로 줄인 본문 앞 [EXCERPT_LENGTH] 자. 본문이 없으면 null. */
function excerptOf(body: string | null | undefined): string | null {
  const text = (body ?? "").replace(/\s+/g, " ").trim();
  if (!text) return null;
  return Array.from(text).slice(0, EXCERPT_LENGTH).join("");
}

// `@login` — 앞이 단어 문자 · 경로가 아니고(이메일 · URL 제외), 뒤에 `/team` 이 붙지 않은 것(팀 멘션 제외).
const MENTION_RE = /(^|[^A-Za-z0-9_`/@.-])@([A-Za-z0-9](?:[A-Za-z0-9-]{0,38}))(?![A-Za-z0-9-]|\/[A-Za-z0-9])/g;

/** 본문에서 멘션된 login (소문자, 중복 제거). 코드 블록 · 인라인 코드 · 인용(`>`) 줄은 제외한다. */
function mentionsIn(body: string | null | undefined): Set<string> {
  const text = (body ?? "")
    .replace(/```[\s\S]*?```/g, " ")
    .replace(/`[^`\n]*`/g, " ")
    .replace(/^\s*>.*$/gm, " ");
  const logins = new Set<string>();
  for (const match of text.matchAll(MENTION_RE)) logins.add(match[2].toLowerCase());
  return logins;
}

/** edited 이벤트는 수정 전 본문에 없던 멘션만 새로 알린다. 본문이 바뀌지 않았으면 빈 집합. */
function newMentions(payload: any, body: string | null | undefined): Set<string> {
  if (payload.action !== "edited") return mentionsIn(body);
  const before = payload.changes?.body?.from;
  if (typeof before !== "string") return new Set();
  const previous = mentionsIn(before);
  return new Set([...mentionsIn(body)].filter((login) => !previous.has(login)));
}

/** 대소문자를 무시한 login 비교. 한쪽이라도 없으면 false. */
function sameLogin(a: string | null | undefined, b: string | null | undefined): boolean {
  return !!a && !!b && a.toLowerCase() === b.toLowerCase();
}

/**
 * #104 Claude GitHub App(`claude[bot]`) 계정인지. login 이 `claude` · `claude[bot]` 이거나,
 * type 이 Bot 이고 login 이 `claude` 로 시작하면 봇. 앱의 `isClaudeBot` 과 같은 기준.
 */
function isClaudeBot(user: { login?: string | null; type?: string | null } | null | undefined): boolean {
  const login = (user?.login ?? "").trim().toLowerCase();
  if (!login) return false;
  if (login === "claude" || login === "claude[bot]") return true;
  return user?.type === "Bot" && login.startsWith("claude");
}

/** #104 claude[bot] 이 남긴 댓글 · 리뷰 이벤트인지 (보낸 사람 · 댓글 작성자 · 리뷰 작성자 중 하나라도). */
function isClaudeBotEvent(event: string, payload: any): boolean {
  if (event !== "issue_comment" && event !== "pull_request_review" && event !== "pull_request_review_comment") return false;
  return isClaudeBot(payload.sender) || isClaudeBot(payload.comment?.user) || isClaudeBot(payload.review?.user);
}

/**
 * 이벤트 하나에서 사람 · 종류별 알림 행을 만든다. 처리 대상이 아니면 빈 배열.
 * #104 claude[bot] 의 댓글 · 리뷰는 (그 안의 멘션까지) 알리지 않는다.
 * [participants] 는 issue_comment 스레드(thread_participants) 또는 코드 줄 대화(line_thread_participants)에
 * 앞서 댓글 · 리뷰를 남긴 login (소문자).
 * #84 같은 댓글로 멘션된 사람에게는 새 댓글 계열 알림 없이 멘션 한 번만 보낸다.
 */
export function notifyRows(event: string, payload: any, delivery: string, participants: string[] = []): NotifyRow[] {
  const rows: NotifyRow[] = [];
  if (isClaudeBotEvent(event, payload)) return rows;
  const repo = payload.repository?.full_name as string;
  const add = (
    kind: NotifyKind,
    target: string | null | undefined,
    thread: Thread,
    actor: string | null | undefined,
    body: string | null | undefined,
    reviewState: string | null = null,
  ) => {
    if (!target) return;
    rows.push({
      delivery_id: delivery,
      kind,
      target_login: target.toLowerCase(),
      repo_full_name: thread.repo,
      number: thread.number,
      title: thread.title,
      url: thread.url,
      actor: actor ?? null,
      excerpt: excerptOf(body),
      review_state: reviewState,
    });
  };
  /** 작성자 본인을 제외한 멘션마다 'mentioned'. */
  const addMentions = (
    mentions: Set<string>,
    thread: Thread,
    actor: string | null | undefined,
    body: string | null | undefined,
  ) => {
    for (const login of mentions) {
      if (login === actor?.toLowerCase()) continue;
      add("mentioned", login, thread, actor, body);
    }
  };

  switch (event) {
    case "issue_comment": {
      if (payload.action !== "created") break;
      const issue = payload.issue;
      const comment = payload.comment;
      const thread: Thread = { repo, number: issue.number, title: issue.title, url: issue.html_url };
      const commenter = comment.user?.login as string | undefined;
      const issueAuthor = issue.user?.login as string | undefined;
      const mentions = mentionsIn(comment.body);
      // 앱의 '새 댓글' 섹션과 같은 기준. url 은 댓글 url.
      const commentThread: Thread = { ...thread, url: comment.html_url };
      // 이슈 · PR 작성자: 이슈면 new_comment, PR 이면 pr_comment.
      if (issueAuthor && !sameLogin(issueAuthor, commenter) && !mentions.has(issueAuthor.toLowerCase())) {
        add(issue.pull_request ? "pr_comment" : "new_comment", issueAuthor, commentThread, commenter, comment.body);
      }
      // 참여한 스레드: 앞서 댓글 · 리뷰를 남긴 사람 (작성자 본인 · 스레드 작성자 · 멘션된 사람 제외).
      for (const login of new Set(participants.map((p) => p.toLowerCase()))) {
        if (sameLogin(login, commenter) || sameLogin(login, issueAuthor) || mentions.has(login)) continue;
        add("thread_comment", login, commentThread, commenter, comment.body);
      }
      addMentions(mentions, thread, commenter, comment.body);
      break;
    }
    case "pull_request_review_comment": {
      // #189 코드 줄 댓글 · 답글. url 은 댓글 url (앱의 '새 댓글' 조회와 같은 기준).
      if (payload.action !== "created") break;
      const pr = payload.pull_request;
      const comment = payload.comment;
      const thread: Thread = { repo, number: pr.number, title: pr.title, url: pr.html_url };
      const commentThread: Thread = { ...thread, url: comment.html_url };
      const commenter = comment.user?.login as string | undefined;
      const prAuthor = pr.user?.login as string | undefined;
      const mentions = mentionsIn(comment.body);
      if (prAuthor && !sameLogin(prAuthor, commenter) && !mentions.has(prAuthor.toLowerCase())) {
        add("line_comment", prAuthor, commentThread, commenter, comment.body);
      }
      for (const login of new Set(participants.map((p) => p.toLowerCase()))) {
        if (sameLogin(login, commenter) || sameLogin(login, prAuthor) || mentions.has(login)) continue;
        add("line_reply", login, commentThread, commenter, comment.body);
      }
      addMentions(mentions, thread, commenter, comment.body);
      break;
    }
    case "issues": {
      const issue = payload.issue;
      const thread: Thread = { repo, number: issue.number, title: issue.title, url: issue.html_url };
      if (payload.action === "assigned") {
        add("assigned", payload.assignee?.login, thread, payload.sender?.login, issue.body);
      } else if (payload.action === "opened" || payload.action === "edited") {
        const actor = payload.action === "opened" ? issue.user?.login : payload.sender?.login;
        addMentions(newMentions(payload, issue.body), thread, actor, issue.body);
      }
      break;
    }
    case "pull_request": {
      if (payload.action !== "opened" && payload.action !== "edited") break;
      const pr = payload.pull_request;
      const thread: Thread = { repo, number: pr.number, title: pr.title, url: pr.html_url };
      const actor = payload.action === "opened" ? pr.user?.login : payload.sender?.login;
      addMentions(newMentions(payload, pr.body), thread, actor, pr.body);
      break;
    }
    case "pull_request_review": {
      if (payload.action !== "submitted") break;
      const state = (payload.review?.state ?? "").toLowerCase();
      const pr = payload.pull_request;
      const reviewer = payload.review.user?.login as string | undefined;
      const prAuthor = pr.user?.login as string | undefined;
      if (sameLogin(prAuthor, reviewer)) break;
      const thread: Thread = { repo, number: pr.number, title: pr.title, url: pr.html_url };
      const body = payload.review.body as string | null | undefined;
      if (state === "approved" || state === "changes_requested") {
        add("pr_review", prAuthor, thread, reviewer, body, state);
      } else if (state === "commented" && (body ?? "").trim()) {
        // #84 'Comment' 리뷰. 본문 없는 리뷰(코드 줄 댓글 · 답글만)는 범위 밖이라 제외. url 은 리뷰 url.
        const mentions = mentionsIn(body);
        if (prAuthor && !mentions.has(prAuthor.toLowerCase())) {
          add("pr_review_comment", prAuthor, { ...thread, url: payload.review.html_url }, reviewer, body);
        }
        addMentions(mentions, thread, reviewer, body);
      }
      break;
    }
  }
  return rows;
}

/** #84 이 이벤트로 스레드에 참여한 사람 (새 댓글 · 리뷰 제출). 봇과 처리 대상이 아니면 null. */
export function participantOf(event: string, payload: any): { number: number; login: string; at: string } | null {
  let user: any = null;
  let number: number | undefined;
  let at: string | undefined;
  if (event === "issue_comment" && payload.action === "created") {
    user = payload.comment?.user;
    number = payload.issue?.number;
    at = payload.comment?.created_at;
  } else if (event === "pull_request_review" && payload.action === "submitted") {
    user = payload.review?.user;
    number = payload.pull_request?.number;
    at = payload.review?.submitted_at;
  }
  if (!user?.login || user.type === "Bot" || typeof number !== "number") return null;
  return { number, login: user.login.toLowerCase(), at: at ?? new Date().toISOString() };
}

/** #189 이 이벤트로 코드 줄 대화에 참여한 사람. root 는 대화의 첫 댓글 id. 봇과 처리 대상이 아니면 login 이 null. */
export function lineThreadOf(event: string, payload: any): { root: number; login: string | null } | null {
  if (event !== "pull_request_review_comment" || payload.action !== "created") return null;
  const comment = payload.comment;
  const root = comment?.in_reply_to_id ?? comment?.id;
  if (typeof root !== "number") return null;
  const user = comment.user;
  return { root, login: user?.login && user.type !== "Bot" ? user.login.toLowerCase() : null };
}
