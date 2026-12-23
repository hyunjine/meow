-- Meow · 알림 테이블을 공개 키(anon)로 읽지 못하게 한다 (#189)
-- 알림은 이제 사람별 Broadcast 채널(notify_channels.topic)로만 보내므로, 앱이 테이블을 직접 구독하지 않는다.
drop policy if exists "anon can read pr_events" on public.pr_events;
drop policy if exists "anon can read notify_events" on public.notify_events;
alter publication supabase_realtime drop table public.pr_events;
alter publication supabase_realtime drop table public.notify_events;
