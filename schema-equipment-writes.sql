-- ============================================================
-- schema-equipment-writes.sql
--
-- Restores the anonymous write path on public.equipment.
--
-- The MM Gear Capture plugin (mmgearcap.xml) never talks to Supabase
-- directly. It POSTs to the relay
--
--   https://mm-gear-relay.mm-gear.workers.dev/rest/v1/equipment
--
-- and the relay forwards /rest/v1/* to project fpvwpxtsrmrmdvnswrzx with
-- its own key. That key belongs to the anon role (a bogus apikey sent by
-- the client is ignored, and a direct request with the public anon key
-- behaves identically), so every plugin write arrives as anon.
--
-- After the casino security work anon kept SELECT on equipment but lost
-- INSERT, UPDATE and DELETE, so the plugin's upload fails:
--
--   POST /rest/v1/equipment   -> 401 Unauthorized
--   Proxy-Status: PostgREST; error=42501   (insufficient_privilege)
--   WWW-Authenticate: Bearer
--
-- mmgearcap.xml prints that status as "Failed: 401" and re-queues the
-- item, so nothing is ever stored. Reads still work, which is why the
-- plugin's "EQDB version already in DB" check and the website look fine.
--
-- DELETE with a non-existent id and PATCH with a non-existent id both
-- return the same 42501, which is how we know this is a table-level
-- GRANT and not a row level security filter: row level security filters
-- rows silently, it does not raise insufficient_privilege for them.
--
-- This file gives anon and authenticated the four verbs back. It also
-- installs permissive policies under distinctive names so the write path
-- keeps working if row level security is ever switched on for the table,
-- and it deliberately does not change whether RLS is enabled: grants
-- alone restore the old behaviour when it is off, the policies carry it
-- when it is on.
--
-- Run it in the Supabase SQL editor of fpvwpxtsrmrmdvnswrzx.
-- Safe to re-run: every statement is idempotent.
--
-- Scope note: this reopens public writes on equipment only. Anyone
-- holding the publishable key can then insert, edit and delete equipment
-- rows, which is the behaviour the plugin has always relied on. If that
-- is too open later, the fix is a shared plugin token checked by the
-- relay, not another revoke here.
-- ============================================================

begin;


-- ------------------------------------------------------------
-- 1. Table privileges
--
-- GRANT is additive, so running this on a table that already has some
-- of the verbs changes nothing for those.
-- ------------------------------------------------------------
grant select, insert, update, delete on public.equipment to anon, authenticated;


-- ------------------------------------------------------------
-- 2. Policies for the case where RLS is enabled
--
-- Creating a policy on a table with RLS disabled is allowed; the policy
-- simply never runs. So this section is a no-op today if RLS is off, and
-- the thing that makes the writes work if it is on.
--
-- Permissive policies are OR-ed together, so these cannot conflict with
-- an existing permissive policy.
-- ------------------------------------------------------------
drop policy if exists equipment_select_open on public.equipment;
create policy equipment_select_open on public.equipment
  for select to anon, authenticated
  using (true);

drop policy if exists equipment_insert_open on public.equipment;
create policy equipment_insert_open on public.equipment
  for insert to anon, authenticated
  with check (true);

drop policy if exists equipment_update_open on public.equipment;
create policy equipment_update_open on public.equipment
  for update to anon, authenticated
  using (true)
  with check (true);

drop policy if exists equipment_delete_open on public.equipment;
create policy equipment_delete_open on public.equipment
  for delete to anon, authenticated
  using (true);


commit;


-- ------------------------------------------------------------
-- 3. Verification
--
-- Expect four rows per grantee (DELETE, INSERT, SELECT, UPDATE) and
-- rls_enabled = false or true — either is fine, the plugin works in both
-- states after this script.
-- ------------------------------------------------------------
select grantee,
       string_agg(privilege_type, ', ' order by privilege_type) as privileges
  from information_schema.role_table_grants
 where table_schema = 'public'
   and table_name = 'equipment'
   and grantee in ('anon', 'authenticated')
 group by grantee
 order by grantee;

select c.relrowsecurity as rls_enabled
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public'
   and c.relname = 'equipment';


-- ------------------------------------------------------------
-- 4. Optional: the website's own import pages
--
-- import.html, batch.html and import-locations.html write items_db,
-- itemsloc_db and the *_queue tables with the public anon key. If those
-- pages also report permission errors, uncomment the matching line. Left
-- commented because those tables may have been closed on purpose.
-- ------------------------------------------------------------
-- grant select, insert, update, delete on public.items_db    to anon, authenticated;
-- grant select, insert, update, delete on public.itemsloc_db to anon, authenticated;
