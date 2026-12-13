-- ============================================================
-- schema-paste-writes.sql
--
-- Restores the anonymous write path on public.pastes.
--
-- The HukoDB_Paste MUSHclient plugin (hukodb_paste.xml) posts a
-- coloured paste with Ctrl+P:
--
--   POST https://mm-gear-relay.mm-gear.workers.dev/rest/v1/pastes
--   {"id":"<7 char base62>","content":"<html>"}
--   Prefer: return=representation        -> expects 201
--
-- The relay forwards /rest/v1/* to project fpvwpxtsrmrmdvnswrzx with its
-- own anon key, so the row is inserted as the anon role. paste.html reads
-- the paste back with the public anon key, and admin.html deletes pastes
-- with it too.
--
-- The same security pass that closed equipment also closed this table:
-- anon kept SELECT (so existing pastes still open at
-- hukodb.com/paste.html?id=...) but lost INSERT, so the plugin prints
--
--   HukoDB_Paste: Failed to post. HTTP 401
--
-- and the response carries the reason:
--
--   {"code":"42501","message":"permission denied for table pastes"}
--
-- Reading the table still returns rows, which is why old paste links
-- look fine and only creating new ones fails.
--
-- Live table shape for reference (the id column is text, not uuid,
-- despite what schema-v5.sql declares, so the plugin's 7 character ids
-- fit):
--
--   id          text primary key
--   content     text not null
--   created_at  timestamptz not null default now()
--
-- Run it in the Supabase SQL editor of fpvwpxtsrmrmdvnswrzx.
-- Safe to re-run: every statement is idempotent.
--
-- Scope note: this reopens public insert (and the delete that
-- admin.html already relies on) on pastes only.
-- ============================================================

begin;


-- ------------------------------------------------------------
-- 1. Table privileges
-- ------------------------------------------------------------
grant select, insert, update, delete on public.pastes to anon, authenticated;


-- ------------------------------------------------------------
-- 2. Policies, in case RLS is enabled on the table
--
-- schema-v5.sql already created select_all / insert_all; these are
-- named differently so they never collide. Permissive policies are
-- OR-ed together, so having both is harmless.
-- ------------------------------------------------------------
drop policy if exists pastes_select_open on public.pastes;
create policy pastes_select_open on public.pastes
  for select to anon, authenticated
  using (true);

drop policy if exists pastes_insert_open on public.pastes;
create policy pastes_insert_open on public.pastes
  for insert to anon, authenticated
  with check (true);

drop policy if exists pastes_delete_open on public.pastes;
create policy pastes_delete_open on public.pastes
  for delete to anon, authenticated
  using (true);


commit;


-- ------------------------------------------------------------
-- 3. Verification
--
-- Expect DELETE, INSERT, SELECT, UPDATE for anon and authenticated.
-- ------------------------------------------------------------
select grantee,
       string_agg(privilege_type, ', ' order by privilege_type) as privileges
  from information_schema.role_table_grants
 where table_schema = 'public'
   and table_name = 'pastes'
   and grantee in ('anon', 'authenticated')
 group by grantee
 order by grantee;
