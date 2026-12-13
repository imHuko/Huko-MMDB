-- ============================================================
-- schema-quest-comments.sql
--
-- Player comments on quest phases for hukodb.com/quests.
--
-- The quest data itself is static JSON built from mm_quests.db
-- (see export-quests.py). Comments are the one part that players
-- write, so they live in Supabase, one row per comment, keyed by
-- the quest number and the phase number inside that quest.
--
-- The hint text that used to sit under each phase came from another
-- site, so it was deleted from mm_quests.db and is not exported.
-- Only comments posted here are shown on the site.
--
-- Run it in the Supabase SQL editor of fpvwpxtsrmrmdvnswrzx.
-- Safe to re-run: every statement is idempotent.
-- ============================================================

begin;

create table if not exists public.quest_comments (
  id            bigserial primary key,
  quest_number  integer not null,
  phase_number  integer not null,
  display_name  text    not null check (char_length(display_name) between 1 and 40),
  comment_text  text    not null check (char_length(comment_text) between 1 and 1000),
  created_at    timestamptz not null default now()
);

create index if not exists quest_comments_quest_phase_idx
  on public.quest_comments (quest_number, phase_number, created_at);


-- ------------------------------------------------------------
-- 1. Table privileges
--
-- The site reads and posts comments with the public anon key.
-- There is no update or delete path in the site yet, so anon does
-- not get those verbs. Remove bad rows from the SQL editor.
-- ------------------------------------------------------------
grant select, insert on public.quest_comments to anon, authenticated;
grant usage, select on sequence public.quest_comments_id_seq to anon, authenticated;


-- ------------------------------------------------------------
-- 2. Policies for the case where RLS is enabled
--
-- Creating a policy on a table with RLS disabled is allowed; the
-- policy simply never runs. This script does not change whether
-- RLS is on.
-- ------------------------------------------------------------
drop policy if exists quest_comments_select_open on public.quest_comments;
create policy quest_comments_select_open on public.quest_comments
  for select to anon, authenticated
  using (true);

drop policy if exists quest_comments_insert_open on public.quest_comments;
create policy quest_comments_insert_open on public.quest_comments
  for insert to anon, authenticated
  with check (true);


commit;


-- ------------------------------------------------------------
-- 3. Verification
--
-- Expect two rows for anon (INSERT, SELECT) and two for
-- authenticated. Then try a comment on any quest page.
-- ------------------------------------------------------------
select grantee,
       string_agg(privilege_type, ', ' order by privilege_type) as privileges
  from information_schema.role_table_grants
 where table_schema = 'public'
   and table_name = 'quest_comments'
   and grantee in ('anon', 'authenticated')
 group by grantee
 order by grantee;

select count(*) as comments_so_far from public.quest_comments;
