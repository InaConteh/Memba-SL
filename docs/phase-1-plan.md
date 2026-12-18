# Phase 1 plan: pilot release with Clerk sign-in

Draft, 18 Dec 2026. Phase 1 is Release A from `docs/blueprint.md`: the version five pilot businesses (schools and wholesalers) use. The blueprint still wins on scope, money, phones, reminders and RLS. This plan changes one decision, sign-in, and resets the dates, because the blueprint's 14 Nov first setup has passed.

## 1. Where we are

**Built and tested on `main` (054142d), CI green**

| Area | State |
| --- | --- |
| Database | Migrations 0001–0007 on `memba-dev`; 89 pgTAP checks; daily reminder job running since 31 Oct |
| Sign-in | Supabase email + password, proxy, signed-in layout (replaced by Clerk in Block 1) |
| Customers, invoices, payments | Screens to the new designs, record/void/write off/archive, change 1 (reference) and change 2 (payment sheet) |
| Setup | `scripts/create-business.ts` |
| Tests | 77 unit, 4 Playwright, live onboarding run 30/30 on 25 Nov |

**Not built:** Today queue (reminders + WhatsApp), CSV import, Dashboard, Settings, data export, segment feature, password change, production project.

## 2. The Clerk decision

### What changes

Clerk owns accounts, sign-in, sessions and password reset. Supabase keeps the data and the row-level security. Supabase now accepts Clerk session tokens directly ("third-party auth"); Clerk's older JWT template is deprecated and is **not** used. Sources: [Clerk + Supabase](https://clerk.com/docs/integrations/databases/supabase), [Supabase + Clerk](https://supabase.com/docs/guides/auth/third-party/clerk).

- The signed-in user is `auth.jwt()->>'sub'`, a text id like `user_2abc…`, not a UUID. `auth.uid()` stops working for our users.
- Clerk adds the `role: authenticated` claim once its Supabase integration is switched on, so the existing grants and policies keep applying.
- The server's Supabase client passes the Clerk token: `createClient(url, key, { accessToken: async () => (await auth()).getToken() })`.
- `@supabase/ssr` session cookies and `src/lib/supabase/proxy.ts` go away; `src/proxy.ts` runs `clerkMiddleware` (Clerk documents `proxy.ts` for Next.js 16).

### Why it's worth it for the pilot

- **Closes the password gap.** Owners can set or change their own password and reset a forgotten one without a screen we build.
- **Email codes** as a fallback sign-in for owners who forget passwords.
- **Path to phone sign-in** (design screens 02–03) later, without building OTP ourselves.
- Bot protection and session handling maintained by Clerk.

### What it costs

| | |
| --- | --- |
| Price | Free (Hobby) up to 50,000 monthly retained users. Pro is $25/month ([pricing](https://clerk.com/pricing)) |
| Free-plan limits that matter | **No SMS codes.** Sessions **fixed at 7 days**, so owners sign in again weekly. Clerk branding on sign-in |
| SMS later | Pro only, "per SMS fees", international at market rate. **Sierra Leone (+232) coverage isn't stated anywhere; ask Clerk before promising phone sign-in** |
| New dependencies | `@clerk/nextjs`; `@clerk/testing` (dev, for Playwright) |
| Where user data lives | Not stated on the pages read. Owner names, emails and phones would sit with Clerk. Read Clerk's data-processing terms before pilots |
| Work | About three days (Block 1), mostly the database change and tests |

**Recommendation:** Clerk Hobby during build and the first weeks of the pilot, with **email + password and email codes**, and sign-up closed (invite only). Move to Pro if owners find weekly sign-in annoying, or when phone sign-in is wanted and +232 SMS is confirmed.

### Database change (new migration 0008, nothing existing is edited)

0001–0007 are applied on `memba-dev` and in CI, so they stay untouched.

1. Drop the two views (`customer_balances`, `invoice_balances`) and the three policies that use `auth.uid()` (`own_memberships`, `pay_insert`, `ev_insert`). The views must go because they depend on `invoices.created_by`.
2. Change `memberships.user_id`, `invoices.created_by`, `payments.recorded_by`, `reminders.actioned_by` and `events.actor_id` from `uuid` to `text`, and drop their links to `auth.users`.
3. `is_member()` and the three policies use `(select auth.jwt()->>'sub')`.
4. Recreate both views unchanged.

Triggers, the reminder generator and the column grants from 0006 need no change. No real users exist yet, so there is nothing to migrate: `memba-dev` is re-seeded.

### Things to confirm in the Block 1 spike (first half-day)

1. A Clerk token reaches Supabase and RLS returns only that owner's business, end to end on `memba-dev`.
2. Sign-up can be closed so only invited owners get accounts (Clerk's restricted / invitation mode).
3. How `create-business.ts` should make the owner: an invitation the owner accepts (sets their own password), or a created user who signs in first with an email code. The membership needs the Clerk user id, so the invitation route needs a hook on acceptance.
4. Ask Clerk support: SMS delivery to +232, price per SMS, and where user data is stored.

If step 1 fails, we stop and keep Supabase Auth.

## 3. Phase 1 scope

**In:** everything in blueprint section 1, plus change 1 (reference), change 2 (one-tap record payment on Today), Clerk sign-in with owner-managed passwords, duplicate-payment protection, the new designs.

**Out (unchanged from the blueprint):** pay links, automatic SMS, staff roles, offline mode, AI, billing. **Also out:** phone sign-in, Krio templates until a native speaker writes them, sign-in audit events (Clerk keeps its own sign-in history; writing ours would need the secret key in a webhook in `src`).

## 4. Build schedule

One block per working day or two, each ending with green CI and a merge to `main` after your OK. Dates assume work over the holidays except 25 Dec and 1 Jan; move them if you're away.

| Block | Dates | What | Done when |
| --- | --- | --- | --- |
| 0. Housekeeping | Mon 21 Dec | Next.js security update (16.4.6+); you create the Clerk app and add its keys; `CLAUDE.md` update (see §6) | Build passes without the security notice |
| 1. Clerk sign-in | Tue 22 – Thu 24 Dec | Spike (§2), migration 0008, pgTAP rewrite, `proxy.ts`, sign-in page in Memba colours, Account page (Clerk profile: password, email), `requireMember` on Clerk, `create-business.ts` on Clerk's API, seed, Playwright on `@clerk/testing` | All pgTAP + Playwright pass; owner invited by script signs in, sets a password, sees only their business |
| 2. Today queue | Mon 28 – Wed 30 Dec | Reminder cards (prepared/opened, oldest first), Open in WhatsApp, I sent it / I didn't, Skip, Record payment on every card (change 2), search by name/phone/reference, "Nobody to remind today" state. **Duplicate-payment guard**: each sheet sends a one-time key; migration 0009 adds a unique key per business so a retried Save can't record twice | Playwright: generator → open → confirm → full payment → reminder cancelled; double Save records one payment |
| 3. CSV import | Mon 4 Jan | Upload, map columns, preview every row with its error, import valid rows in one transaction (Postgres function), max 2,000 rows | Fixture with 5 good / 5 bad rows; nothing saved until Import |
| 4. Settings | Tue 5 Jan | Business name, payment instructions, reminder schedule, the three templates with live preview, support number | Template typo `{custmer}` is refused before saving |
| 5. Dashboard + export | Wed 6 Jan | Owed, overdue, collected this month, paid within 7 days of a confirmed reminder (zeros, not blanks); CSV export of customers, invoices, payments | Numbers match the database on seed data |
| 6. Segment feature | Thu 7 Jan | Needs the Nov 1 gate result: schools get bulk term invoices for a class; wholesalers get 3-tap invoice from the customer screen | Playwright for the chosen flow |
| 7. Hardening | Fri 8 – Mon 11 Jan | Security review of the full diff, Supabase advisors, indexes on the screens' filters, real Android phone on 3G (every screen under 3 s), Lighthouse mobile, accessibility pass | No high findings open |
| 8. Production | Tue 12 – Wed 13 Jan | Supabase paid project (London), migrations, pg_cron; Clerk production instance (**needs your own domain**); Vercel (`lhr1`); Sentry; backup restored into a scratch project | Blueprint section 7 checklist ticked |
| 9. Dry run + buffer | Thu 14 – Fri 15 Jan | Full run with a fictional business on a real phone; fix what it finds | Clean dry run |
| First pilot setup | **Mon 18 Jan** | Invite owner 1, install on their phone, import their list | Owner sends a real reminder |

If school Term 2 fees fall due in January, a mid-January start lands at a good moment for schools: confirm with the pilot schools.

## 5. How each block is tested

- **Database:** pgTAP for every rule (CI runs it after loading the seed). Block 1 rewrites the five files to impersonate Clerk-style ids and adds a check that a token with no `sub` sees nothing.
- **Logic:** Vitest for pure helpers and zod schemas.
- **Flows:** Playwright on a phone viewport against `memba-dev`, each run in its own throwaway business that is removed afterwards.
- **Live:** before production, the onboarding run on the production build, plus a real Android phone on 3G.

## 6. Decisions I need from you

1. **Go with Clerk Hobby** (email + password, email codes, invite only), moving to Pro later if needed? Or Pro from the start (longer sessions, SMS)?
2. **Update `CLAUDE.md`.** It is blueprint section 9 word for word and says "`auth.getUser()`" and "Supabase (Postgres, Auth, pg_cron)". Proposed: "Clerk (auth) + Supabase (Postgres, pg_cron)" and "every server action: zod-validate input, `auth()` from Clerk, write an `events` row".
3. **Drop sign-in audit events** (Clerk keeps sign-in history)? Keeping them needs a Clerk webhook with the secret key outside `scripts/`.
4. **The Nov 1 gate:** which segment won, and are the deposits in? Block 6 depends on it.
5. **A domain** for production (Clerk's production instance requires one), and the **support phone number** shown in the app.
6. **Dates:** is Mon 18 Jan right for the first owner? The launch plan's Gate B (3 paying by 18 Dec) has passed, so `docs/launch-plan.md` needs new dates too.

## 7. Risks

| Risk | Mitigation |
| --- | --- |
| Clerk token doesn't satisfy RLS as documented | Spike first; stop and keep Supabase Auth if it fails |
| Weekly re-sign-in annoys owners (Hobby) | Email codes make it quick; Pro if needed |
| +232 SMS not supported or costly | Phone sign-in stays out of phase 1 |
| Clerk outage blocks sign-in | Accept for pilot; note in support script |
| Slow link to Supabase in development | Tests already allow for it; production is London to London |
| Pilot owners away over the holidays | Book first setups now for the week of 18 Jan |
| Next.js advisory (moderate) | Fixed in Block 0 |
