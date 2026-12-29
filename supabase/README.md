# Supabase 셋업 — Meow 실시간 알림

Meow 가 GitHub 이벤트를 실시간으로 받아 화면에 반영하고 맥 알림으로 띄우는 파이프라인.

```
GitHub Webhook  →  Supabase Edge Function (gh-webhook)
                          ↓ 즐겨찾기 레포(repo_subscriptions)의 알림만 INSERT
          Postgres · pr_events (리뷰 요청) / notify_events (그 밖의 알림)
                          ↓ Realtime Broadcast (사람별 채널)
                    Meow → 화면 반영 · 맥 알림

Meow  →  meow-subscriptions  →  즐겨찾기 목록 저장 + 웹훅이 없는 레포에 웹훅 등록
```

앱은 즐겨찾기가 바뀔 때마다 `meow-subscriptions` 에 목록을 보냅니다. 본인 확인과 웹훅 등록은 요청에 실린 GitHub 토큰으로 하고
(저장하지 않음), 응답으로 내 채널 이름을 받아 구독합니다. 알림 테이블은 공개 키(anon)로 읽을 수 없습니다.

| GitHub 이벤트 | 조건 | 저장 | 알림 받는 사람 |
| --- | --- | --- | --- |
| `pull_request` | `review_requested` | `pr_events` | 리뷰 요청받은 사람 |
| `pull_request` | `opened` / `edited` 본문의 `@멘션` | `notify_events` · `mentioned` | 멘션된 사람 (edited 는 새로 추가된 멘션만) |
| `issues` | `assigned` | `notify_events` · `assigned` | 할당된 사람 |
| `issues` | `opened` / `edited` 본문의 `@멘션` | `notify_events` · `mentioned` | 멘션된 사람 (edited 는 새로 추가된 멘션만) |
| `issue_comment` | `created` · 이슈 작성자 ≠ 댓글 작성자 | `notify_events` · `new_comment` | 이슈 작성자 |
| `issue_comment` | `created` · PR 작성자 ≠ 댓글 작성자 | `notify_events` · `pr_comment` | PR 작성자 |
| `issue_comment` | `created` · 앞서 댓글 · 리뷰를 남긴 스레드 | `notify_events` · `thread_comment` | 참여자 (댓글 작성자 · 스레드 작성자 제외) |
| `issue_comment` | `created` 댓글의 `@멘션` | `notify_events` · `mentioned` | 멘션된 사람 (작성자 본인 제외) |
| `pull_request_review` | `submitted` · `approved` / `changes_requested` | `notify_events` · `pr_review` | PR 작성자 |
| `pull_request_review` | `submitted` · `commented` · 본문 있음 | `notify_events` · `pr_review_comment` (+ 본문 `@멘션` 은 `mentioned`) | PR 작성자 |
| `pull_request_review_comment` | `created` · PR 작성자 ≠ 댓글 작성자 | `notify_events` · `line_comment` | PR 작성자 |
| `pull_request_review_comment` | `created` · 앞서 댓글을 단 코드 줄 대화 | `notify_events` · `line_reply` (+ `@멘션` 은 `mentioned`) | 대화 참여자 |

`notify_events.target_login` 은 소문자로 저장되고, 같은 delivery 의 재전송은 `(delivery_id, kind, target_login)` unique 로 무시됩니다.
같은 댓글 · 리뷰에서 멘션된 사람에게는 `new_comment` · `pr_comment` · `pr_review_comment` · `thread_comment` · `line_comment` · `line_reply` 대신 `mentioned` 한 건만 보냅니다.

참여한 스레드는 `thread_participants(repo_full_name, number, login, last_commented_at)` 에 웹훅으로 본 댓글 · 리뷰 작성자(봇 제외)를
기록해 판단합니다. 이 테이블이 생기기 전의 참여는 서버가 모르므로, 그런 스레드는 앱의 전체 조회(포그라운드 · 동기화 · 화면 진입 · 실시간 재연결)가 알립니다.
코드 줄 대화는 `line_thread_participants(repo_full_name, root_comment_id, login)` 로 같은 방식으로 판단합니다.

## 1. 사전 준비

- [Supabase CLI](https://supabase.com/docs/guides/cli) (`brew install supabase/tap/supabase`)
- Supabase 계정 (free tier 로 충분)
- 즐겨찾기할 레포의 **admin 권한** (웹훅 자동 등록용)

## 2. Supabase 프로젝트 생성

```bash
supabase login
supabase projects create meow --region ap-northeast-2
supabase link --project-ref <프로젝트 ref>
```

## 3. DB 스키마 적용

```bash
# 로컬 개발용
supabase db reset

# 또는 원격 배포
supabase db push
```

`migrations/` 의 SQL(`pr_events` · 라벨 컬럼 · `notify_events` · `thread_participants` · 구독 목록과 채널)이 순서대로 실행됩니다.

## 4. Edge Function 배포

먼저 GitHub 웹훅 시크릿을 만들고 (openssl rand -hex 32) 환경변수로 등록:

```bash
export GH_SECRET=$(openssl rand -hex 32)
supabase secrets set GITHUB_WEBHOOK_SECRET="$GH_SECRET"
supabase functions deploy gh-webhook --no-verify-jwt
supabase functions deploy meow-subscriptions --no-verify-jwt
```

배포되면 Function URL 이 나옵니다: `https://<ref>.supabase.co/functions/v1/gh-webhook`

## 5. 웹훅 등록 (자동)

앱에서 레포를 즐겨찾기에 넣으면 웹훅이 자동으로 등록됩니다. 이미 있으면 모자란 이벤트만 더합니다.
admin 권한이 없는 레포는 등록하지 못하고, GitHub 화면 위에 안내가 뜹니다.

조직 웹훅을 따로 등록했다면 중복 알림을 막기 위해 그 owner 의 레포별 등록을 끕니다:
`supabase secrets set ORG_WEBHOOK_OWNERS=Team-AIVN`

## 6. 앱 설정

앱 **설정 › 실시간 알림**에 Supabase URL 과 anon key 를 넣습니다 (맥 · 아이폰 같음).

맥은 처음 실행할 때 한 번 아래 파일이 있으면 가져옵니다. 그 뒤로는 파일을 고쳐도 반영되지 않으니 설정 화면에서 바꿉니다.

```bash
mkdir -p ~/.config/meow
printf '%s' 'https://<ref>.supabase.co' > ~/.config/meow/supabase_url
printf '%s' '<anon key — Supabase dashboard → Project Settings → API>' > ~/.config/meow/supabase_anon
chmod 600 ~/.config/meow/supabase_*
```

또는 환경변수:

```bash
export MEOW_SUPABASE_URL=https://<ref>.supabase.co
export MEOW_SUPABASE_ANON_KEY=<anon key>
```

연결되면 즐겨찾기 목록을 등록하고 내 채널을 구독합니다. 설정이 없으면 실시간 알림 없이 전체 조회만 합니다.

## 4~6단계 자동화 스크립트

1~3단계(프로젝트 생성, link, `db push`)를 마쳤다면 `supabase/scripts/setup.sh` 로
4~6단계(Edge Function 배포, 앱 설정 파일 작성)를 한 번에 진행할 수 있습니다.
웹훅은 앱이 등록하므로 기본으로 건너뛰고, `--repos` 를 주면 스크립트로도 등록합니다. 단계별로 무엇을 할지 출력한 뒤 y/N 확인을 받습니다. 이미 같은 URL 의 웹훅이 등록된 저장소는 새로 만들지 않고,
구독 이벤트가 `pull_request, pull_request_review, pull_request_review_comment, issue_comment, issues` 와 다르면 PATCH 로 events 만 갱신합니다.

```bash
supabase/scripts/setup.sh \
  --project-ref <프로젝트 ref> \
  --anon-key <anon key> \
  --generate-secret
```

주요 옵션 (값은 `--project-ref` 대신 `PROJECT_REF` 같은 환경변수로도 지정 가능):

| 옵션 | 설명 |
| --- | --- |
| `--project-ref` | Supabase 프로젝트 ref |
| `--anon-key` | Supabase anon key |
| `--webhook-secret` | GitHub 웹훅 시크릿 (생략 시 `--generate-secret` 로 자동 생성) |
| `--owner` | 웹훅을 등록할 GitHub owner (기본: `Team-AIVN`) |
| `--repos` | 스크립트로 웹훅을 등록할 저장소 목록 (콤마 구분, 없으면 건너뜀) |
| `--skip-deploy` / `--skip-webhooks` / `--skip-config` | 해당 단계 건너뛰기 |
| `--update-events-only` | 새 웹훅은 만들지 않고 기존 웹훅의 events 만 갱신 (시크릿 불필요) |

이미 `pull_request` 만으로 등록해 둔 웹훅을 새 이벤트로 넓히려면:

```bash
supabase/scripts/setup.sh \
  --project-ref <프로젝트 ref> \
  --skip-deploy --skip-config \
  --repos "repo1,repo2" \
  --update-events-only
```

`--help` 로 전체 옵션을 확인할 수 있습니다. 이 스크립트는 `supabase`, `gh` CLI 로그인이 되어 있어야
동작하며, 시크릿/anon key 를 파일에 저장하지 않고 그 실행 범위 안에서만 사용합니다.

## 7. 동작 확인

1. 다른 계정으로 즐겨찾기한 저장소에 PR 생성 → hyunjine 에게 리뷰 요청
2. Supabase Dashboard → Table Editor → `pr_events` 에 새 행 뜨는지 확인
3. macOS 알림 배너 팝업 (5초 안팎)
4. 다른 계정으로 내 이슈 · PR 에 댓글 · 내 PR 에 Comment 리뷰 · 내가 댓글 단 스레드에 댓글 · `@hyunjine` 멘션 · 이슈 할당 · 내 PR 승인을 해 보고
   `notify_events` 에 행이 생기고 알림이 뜨는지 확인.
   이어지는 전체 조회에서 같은 항목 알림이 한 번 더 뜨지 않아야 한다.

## 로그 확인

```bash
supabase functions logs gh-webhook --tail
```

## 롤백

- Edge Function 삭제: `supabase functions delete gh-webhook`, `supabase functions delete meow-subscriptions`
- 웹훅 삭제: 각 저장소 Settings → Webhooks → Delete
- 테이블 삭제: `drop table public.pr_events cascade;`, `drop table public.notify_events cascade;`, `drop table public.thread_participants, public.line_thread_participants, public.repo_subscriptions, public.notify_channels;`
