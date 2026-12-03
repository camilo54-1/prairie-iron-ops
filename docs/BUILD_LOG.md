# Build log

A running diary of building Prairie Iron Ops. Add an entry each working session, newest at the bottom.

**No secrets here.** Don't paste keys, passwords, tokens, connection strings or real personal data,
even inside error messages. Replace them with `[REDACTED]`.

## 2026-12-01: Mac setup, Stage 0 and database design

**What I did**
- Installed Git, Node.js, GitHub CLI, Docker Desktop, Claude Code and VS Code on my Intel MacBook Pro (macOS Sequoia).
- Created the public repo and opened my first pull request: rules for Claude (CLAUDE.md), Claude Code permission settings, this build log and the access register.
- Created the Supabase production project and started a local copy of Supabase in Docker.
- Designed the database with Claude in plan mode and answered its four business questions (order source, claim transitions, who approves, who sees what).
- Claude built the schema, fake data and security checks. Pull request #2 opened.

**What broke, and how I fixed it**
- Homebrew dropped Intel Macs to its lowest support tier in September 2026, so I used each tool's official installer instead.
- The Claude Code install failed with "ECONNRESET". Cause: a web content filter on my Mac account blocked the download. Turning it off for the install fixed it.
- "command not found: claude" after installing: its folder (~/.local/bin) wasn't on my PATH. Added it to ~/.zshrc.
- "no such user or named directory: claude": a stray ~ was typed before the command. Control+C clears the line.
- The production Supabase project was created in US East instead of Canada (Central). To fix before the first production push. (Decided later to keep it in US East; see the first production release entry.)
- Claude's first fake data gave every product the same stock level, so nothing was low. Its checks caught it and it was fixed.

**What I learned**
- I work day to day as a standard (non-admin) user, so software installs need separate admin approval. That's least privilege in practice.
- Network filters can break developer tools in ways that look like server errors. Test the connection with curl before blaming the tool.
- Local Supabase is for building; production only receives reviewed migrations.
- Read every approval request. Never choose "don't ask again" for commands that change or delete things.

## 2026-12-02: Tests, data dictionary and a branch lesson

**What I did**
- Found that my Stage 0 pull request had never been merged, so the schema branch was missing CLAUDE.md and the docs. Reviewed and merged PR #1, then brought main into the schema branch.
- Claude turned its one-off checks into 88 automated tests, all passing. To prove the tests work, it broke the security on purpose and watched 4 tests fail.
- Removed the fake password from the seed data. Local staff now sign in with magic links caught by Mailpit.
- Added the data dictionary: descriptions on every table and column, plus business definitions for open claim, claim rate and days to resolve.
- Part E: Claude wrote four queries; I ran and checked them against known totals and was quizzed on joins, GROUP BY, CTEs and window functions.

**Index test: one customer's orders in the last 90 days (50,000 orders)**

| | Scan type | Rows read and discarded | Time |
| --- | --- | --- | --- |
| Before index | Seq Scan | 50,500 | 7.0 ms |
| After index | Bitmap Index Scan on orders_customer_id_placed_at_idx | 0 | 0.158 ms |   

**What broke, and how I fixed it**
- The schema branch was created from an old main, before PR #1 was merged. Fixed with git fetch and git merge origin/main.
- Opened the GitHub "compare" page instead of the pull request. Pull requests live at /pull/<number>.

**What I learned**
- A branch is a copy of main at the moment it's made. Merge first, then branch.
- Anything pushed to a public repo stays in its history. Delete isn't enough; a real secret must be changed.
- A test that can't fail proves nothing. Break things on purpose to check the tests catch it.
- Lint, type check and tests are the three automatic gates every pull request passes before a human reviews it.

## 2026-12-02: First production release (Stage 1)

- Reviewed and merged PR #2 (schema, seed, 106 tests). Checked the branch with git grep: RLS on all 9 tables, no `drop table`, no keys, seed uses example.com only.
- Pushed 4 migrations to production myself: dry run first, then `npx supabase db push --remote`. Production has 9 empty tables; the seed data stays local.
- Production checks: Security Advisor shows 0 errors and the same 2 accepted warnings (SECURITY DEFINER functions guarded by staff-role checks and tests). The Migrations page lists all 4. Public sign-up is off.
- Learned: this CLI version targets the local database by default, so production needs `--remote`. The CLI reached production with my Supabase login token alone, no database password, so I log out after every release.
- Decision: kept the production database in US East (Virginia). All data is fake, and speed is the same as Canada Central. With real customer data, I'd choose the region based on privacy obligations first, since a region can't be changed after creation.

## 2026-12-02: Stage 2, scaffold and claim form

- Scaffold (PR #4): Next.js 16 app connected to the local database. The secret key stays server-side: no NEXT_PUBLIC_ prefix, a build guard and a bundle scan. Reviewed the AGENTS.md file Next.js generates, kept it, and added two guardrails to CLAUDE.md.
- Claim form (PR #5): public /claim page. A wrong email and an unknown order get the same response; order items are returned only when the order number and email both match; photos are type-checked from their contents, re-encoded to remove GPS data, and stored in a private bucket. 141 database tests and 88 app tests. I reran every check myself and submitted a claim through the browser.
- Decisions: only admins manage staff (least privilege); kept the database's WC- reference format; photo required except for "other".
- Production not updated yet: the claim form migration ships with the app when it goes online.
- Before going live: rate limiting, a CAPTCHA if spam appears, direct-to-Storage photo uploads (Vercel's 4.5 MB request limit), and a photo retention period.
- Learned: auto mode runs commands without asking, so I use manual or accept-edits mode. Instruction files like AGENTS.md get reviewed like code.

## 2026-12-02: Stage 3, review, release and rollback

- Protected main with a GitHub ruleset: pull request required (0 approvals, since I'm the only reviewer), force pushes and deletion blocked, no bypass. Tested it: a direct push to main was rejected.
- Wrote the review process down: a pull request template, docs/REVIEW_CHECKLIST.md with the checks I run, and docs/RELEASE_PROCESS.md. Reviewed PR #7 with its own checklist and asked for one change: the migration check now looks only at lines a pull request adds.
- Released the claim form migration to production: dry run, push with --remote, logout. The Security Advisor still shows 0 errors and the 2 accepted warnings.
- Connected Vercel: its GitHub access is limited to this repo; it has its own Supabase secret key (vercel-production), marked Sensitive; database settings are set for Production only, so preview sites can't reach the database. The live /claim page answers "not found" for any order, because production holds no data.
- Rollback drill: merged a deliberate "Claims are temporarily closed" banner (PR #8), then used Vercel Instant Rollback. Time to recover: under 5 minutes from clicking rollback to the banner disappearing. Fixed forward with a revert (PR #9) and promoted it, which turned automatic deployments back on.
- Learned: a rule in CLAUDE.md is a request; a ruleset is enforcement. After a rollback, production and main are out of step until you fix forward.
