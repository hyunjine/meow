-- Meow · 체크한 레포만 알림 받기 (#189)
-- 1) notify_channels: 사람마다 추측할 수 없는 Realtime Broadcast 채널 이름. meow-subscriptions 가 GitHub 토큰으로
--    본인을 확인한 뒤에만 알려준다. 알림은 이 채널로 보낸다.
-- 2) repo_subscriptions: 사이드바에서 체크한 레포. 기기(client)마다 체크 목록이 달라 따로 저장하고 합집합으로 쓴다.
-- 3) line_thread_participants: 코드 줄 대화(root_comment_id)에 댓글을 단 사람. 답글 알림 대상.
-- 세 테이블 모두 정책 없는 RLS → anon 은 읽기 · 쓰기 불가. Edge Function(service_role) 전용.

create table if not exists public.notify_channels (
    -- GitHub login 은 대소문자를 구분하지 않으므로 소문자로 저장한다 (아래 테이블도 같다).
    login       text        primary key,
    topic       text        not null unique default ('meow-' || gen_random_uuid()::text),
    created_at  timestamptz not null default now()
);
alter table public.notify_channels enable row level security;

create table if not exists public.repo_subscriptions (
    login           text        not null,
    client          text        not null,
    -- 소문자 `owner/name`.
    repo_full_name  text        not null,
    created_at      timestamptz not null default now(),
    primary key (login, client, repo_full_name)
);
create index if not exists repo_subscriptions_repo_idx on public.repo_subscriptions (repo_full_name);
alter table public.repo_subscriptions enable row level security;

create table if not exists public.line_thread_participants (
    repo_full_name   text        not null,
    root_comment_id  bigint      not null,
    login            text        not null,
    created_at       timestamptz not null default now(),
    primary key (repo_full_name, root_comment_id, login)
);
alter table public.line_thread_participants enable row level security;

-- 'line_comment' : 내 PR 의 코드 줄 댓글 (PR 작성자에게)
-- 'line_reply'   : 내가 참여한 코드 줄 대화의 답글 (참여자에게)
alter table public.notify_events drop constraint if exists notify_events_kind_check;
alter table public.notify_events add constraint notify_events_kind_check
    check (kind in (
        'mentioned', 'new_comment', 'assigned', 'pr_review',
        'pr_comment', 'pr_review_comment', 'thread_comment',
        'line_comment', 'line_reply'
    ));

-- 체크 목록을 한 트랜잭션에서 통째로 바꾼다 (지우고 넣는 사이에 온 이벤트가 버려지지 않게).
create or replace function public.replace_repo_subscriptions(p_login text, p_client text, p_repos text[])
returns void language plpgsql set search_path = '' as $$
begin
    delete from public.repo_subscriptions
        where login = p_login and client = p_client and repo_full_name <> all (p_repos);
    insert into public.repo_subscriptions (login, client, repo_full_name)
        select p_login, p_client, r from unnest(p_repos) as r
        on conflict do nothing;
end $$;
revoke execute on function public.replace_repo_subscriptions(text, text, text[]) from public, anon, authenticated;
grant execute on function public.replace_repo_subscriptions(text, text, text[]) to service_role;
