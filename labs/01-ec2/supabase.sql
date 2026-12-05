-- 교육용 프로젝트에서만 실행하며 모든 행은 공개 가능한 예시 데이터로 채운다.
create table if not exists public.infra_messages (
    id integer primary key,
    body text not null
);

alter table public.infra_messages enable row level security;
revoke all on table public.infra_messages from anon, authenticated;
grant select on table public.infra_messages to anon;

drop policy if exists "read demo messages" on public.infra_messages;
create policy "read demo messages" on public.infra_messages
    for select to anon using (true);

insert into public.infra_messages (id, body) values
    (1, 'HTML과 JS는 Vercel에서 응답해요.'),
    (2, '이 메시지는 Supabase Data API에서 응답해요.')
on conflict (id) do update set body = excluded.body;
