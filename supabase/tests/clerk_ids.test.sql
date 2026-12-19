-- Migration 0008: the signed-in user is the token's `sub` claim, as text (Clerk ids).
begin;
create extension if not exists pgtap with schema extensions;
select plan(12);

-- Start from empty tables: `supabase db start` loads seed.sql first. Undone by the rollback.
truncate businesses cascade;

select col_type_is('public', 'memberships', 'user_id', 'text', 'memberships.user_id is text');
select col_type_is('public', 'invoices', 'created_by', 'text', 'invoices.created_by is text');
select col_type_is('public', 'payments', 'recorded_by', 'text', 'payments.recorded_by is text');
select col_type_is('public', 'reminders', 'actioned_by', 'text', 'reminders.actioned_by is text');
select col_type_is('public', 'events', 'actor_id', 'text', 'events.actor_id is text');
select is(
  (select count(*)::int from pg_constraint where confrelid = 'auth.users'::regclass and connamespace = 'public'::regnamespace),
  0, 'nothing in public links to auth.users');

insert into businesses (id, name, segment) values
  ('00000000-0000-0000-0000-0000000000a2', 'Test School A', 'school'),
  ('00000000-0000-0000-0000-0000000000b2', 'Test Wholesaler B', 'wholesaler'),
  ('00000000-0000-0000-0000-0000000000c2', 'Test School C', 'school');
insert into memberships (business_id, user_id) values
  ('00000000-0000-0000-0000-0000000000a2', 'user_2abcDEFclerkA'),
  ('00000000-0000-0000-0000-0000000000b2', 'user_2xyzGHIclerkB'),
  -- A Supabase Auth user, whose id was a uuid before 0008
  ('00000000-0000-0000-0000-0000000000c2', '00000000-0000-0000-0000-0000000000c1');
insert into customers (id, business_id, name) values
  ('00000000-0000-0000-0000-0000000000a3', '00000000-0000-0000-0000-0000000000a2', 'Customer A');
insert into invoices (id, business_id, customer_id, description, amount_minor, due_date, created_by) values
  ('00000000-0000-0000-0000-0000000000a5', '00000000-0000-0000-0000-0000000000a2',
   '00000000-0000-0000-0000-0000000000a3', 'Fees', 100000, '2026-12-01', 'user_2abcDEFclerkA');

set local role authenticated;
set local request.jwt.claims = '{"sub":"user_2abcDEFclerkA","role":"authenticated"}';

select results_eq('select id from businesses', $$values ('00000000-0000-0000-0000-0000000000a2'::uuid)$$,
  'a Clerk user sees exactly their own business');
select results_eq('select user_id from memberships', $$values ('user_2abcDEFclerkA'::text)$$,
  'a Clerk user sees only their own membership');
select throws_ok($$insert into payments (business_id, invoice_id, amount_minor, method, recorded_by) values
  ('00000000-0000-0000-0000-0000000000a2', '00000000-0000-0000-0000-0000000000a5', 100, 'cash', 'user_2xyzGHIclerkB')$$,
  '42501', null, 'a payment cannot be recorded in someone else''s name');
select lives_ok($$insert into payments (business_id, invoice_id, amount_minor, method, recorded_by) values
  ('00000000-0000-0000-0000-0000000000a2', '00000000-0000-0000-0000-0000000000a5', 100, 'cash', 'user_2abcDEFclerkA')$$,
  'a payment is recorded in the signed-in user''s own name');

set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}';
select results_eq('select id from businesses', $$values ('00000000-0000-0000-0000-0000000000c2'::uuid)$$,
  'a Supabase Auth user (uuid id) still sees their business');

set local request.jwt.claims = '{"role":"authenticated"}';
select is((select count(*)::int from businesses), 0, 'a token without a user id sees nothing');

reset role;
select * from finish();
rollback;
