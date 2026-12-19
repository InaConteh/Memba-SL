-- Phase 1, Block 1 (docs/phase-1-plan.md): sign-in moves to Clerk. Supabase
-- accepts Clerk session tokens through its third-party auth provider; the user
-- is the token's `sub` claim, a text id such as 'user_2abc…'. auth.uid() casts
-- `sub` to uuid and would fail on those, so the signed-in user becomes
-- (select auth.jwt()->>'sub') everywhere.
--
-- Supabase Auth tokens carry the user's uuid in the same claim, so this keeps
-- working for them too: existing uuid ids simply become their text form.

-- What depends on the columns below has to go first, and comes back unchanged
drop policy own_memberships on memberships;
drop policy pay_insert on payments;
drop policy ev_insert on events;
drop view customer_balances;
drop view invoice_balances;

-- Clerk users don't live in auth.users, so the links to it go
alter table memberships drop constraint memberships_user_id_fkey;
alter table invoices drop constraint invoices_created_by_fkey;
alter table payments drop constraint payments_recorded_by_fkey;
alter table reminders drop constraint reminders_actioned_by_fkey;

alter table memberships alter column user_id type text;
alter table invoices alter column created_by type text;
alter table payments alter column recorded_by type text;
alter table reminders alter column actioned_by type text;
alter table events alter column actor_id type text;

-- Same function as 0002, with the user taken from the token
create or replace function is_member(b uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from memberships m
    where m.business_id = b and m.user_id = (select auth.jwt()->>'sub')
  );
$$;

create policy own_memberships on memberships for select using (user_id = (select auth.jwt()->>'sub'));
create policy pay_insert on payments for insert with check (is_member(business_id) and recorded_by = (select auth.jwt()->>'sub'));
create policy ev_insert on events for insert with check (is_member(business_id) and actor_id = (select auth.jwt()->>'sub'));

-- Same definitions as 0005 and 0007
create view invoice_balances with (security_invoker = true) as
select i.*,
  coalesce(sum(p.amount_minor) filter (where p.voided_at is null), 0) as paid_minor,
  i.amount_minor - coalesce(sum(p.amount_minor) filter (where p.voided_at is null), 0) as balance_minor
from invoices i
left join payments p on p.invoice_id = i.id
group by i.id;

create view customer_balances with (security_invoker = true) as
select c.*,
  coalesce(sum(b.balance_minor) filter (where b.status = 'open'), 0)::bigint as owed_minor,
  coalesce(sum(b.balance_minor) filter (
    where b.status = 'open' and b.due_date < (now() at time zone 'Africa/Freetown')::date
  ), 0)::bigint as overdue_minor,
  min(b.due_date) filter (where b.status = 'open' and b.balance_minor > 0) as oldest_due_date,
  count(b.id) filter (where b.status = 'open') as open_invoices
from customers c
left join invoice_balances b on b.customer_id = c.id
group by c.id;
