# Build log

A running diary of building Prairie Iron Ops. Add a entry each working session, newest at the bottom.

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
- The Claude Code install failed with "ECONNRESET". Cause: the Screen Time web content filter on my account. Turning it off fixed it.
- "command not found: claude" after installing: its folder (~/.local/bin) wasn't on my PATH. Added it to ~/.zshrc.
- "no such user or named directory: claude": a stray ~ was typed before the command. Control+C clears the line.
- The production Supabase project was created in US East instead of Canada (Central). To fix before the first production push.
- Claude's first fake data gave every product the same stock level, so nothing was low. Its checks caught it and it was fixed.

**What I learned**
- I run day to day as a standard user, and installs need my wife's admin approval. That's least privilege in practice.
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
