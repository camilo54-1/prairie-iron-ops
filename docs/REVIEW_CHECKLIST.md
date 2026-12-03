# Review checklist

Go through this before approving any pull request, whoever (or whatever) wrote it.

## Checks

- [ ] **Scope:** Does it do only what the description says? Any files changed that shouldn't be?
- [ ] **Secrets:** Any secret, key or `.env` value in the diff? Is the secret key used only on the server?
- [ ] **Database:** Is there a migration? Do new tables have RLS, policies and grants? Does anything drop or rename a column? Will the previous release still work after the migration?
- [ ] **API routes:** Does every API route validate its input? Do error messages give anything away?
- [ ] **Tests:** Do the tests check the actual rule, or only the happy path?
- [ ] **New packages:** Why are they needed, and are they maintained?
- [ ] **Instruction files:** Did `CLAUDE.md` or `AGENTS.md` change? Read them line by line.
- [ ] **Understanding:** Can I explain each changed file in one sentence?

## Commands

Replace `BRANCH` with the pull request's branch. Each command should print nothing, unless noted.

```sh
# Get the latest branches from GitHub
git fetch

# 1. Files containing something that looks like a Supabase key or JWT
git grep -l -I -E "sb_(secret|publishable)_[A-Za-z0-9_-]{10,}|eyJ[A-Za-z0-9_-]{20,}" origin/BRANCH

# 2. Files that should never be committed (.env.example is the one expected hit)
git ls-tree -r --name-only origin/BRANCH | grep -E "\.env|node_modules|\.next/|snippets"

# 3. Secret or service keys exposed to the browser through NEXT_PUBLIC_
git grep -n -i -E "NEXT_PUBLIC_[A-Z_]*(SECRET|SERVICE)" origin/BRANCH

# 4. Risky lines this pull request adds to migrations: drops, public storage buckets, RLS turned off
#    (only added lines, so older migrations already on main don't show up)
git diff origin/main...origin/BRANCH -- supabase/migrations | grep -i -E "^\+.*(drop |public *= *true|disable row level security)"
```

Expected result for check 4: nothing. Any line it prints must be explained in the pull request description.

If `package-lock.json` is the only hit for check 1, see which fields matched without printing their values:

```sh
git show origin/BRANCH:package-lock.json \
  | grep -E "sb_(secret|publishable)_[A-Za-z0-9_-]{10,}|eyJ[A-Za-z0-9_-]{20,}" \
  | cut -d: -f1 | sort | uniq -c
```

Expect only `"integrity"` (package checksums that happen to look like tokens). Anything else: stop and look closely.
