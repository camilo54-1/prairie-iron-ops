# prairie-iron-ops

A learning project: a warranty and inventory app for Prairie Iron, a fictional gym-equipment
company with warehouses in Calgary and Toronto. All data is fake.

Stack: Next.js (App Router, TypeScript, Tailwind), Supabase (Postgres, Auth), Vitest.

## Run the app locally

You need Node.js, Docker (for the local Supabase stack) and Python 3.

1. Install packages:
   ```
   npm install
   ```
2. Start the local Supabase stack and load the fake data:
   ```
   npx supabase start
   npx supabase db reset
   ```
3. Create your settings file. Copy `.env.example` to `.env.local`, then run `npx supabase status`
   and paste in the **API URL**, **Publishable key** and **Secret key**. `.env.local` is
   git-ignored. Never commit it.
4. Start the app:
   ```
   npm run dev
   ```
   Open **http://127.0.0.1:3000**. Use `127.0.0.1`, not `localhost`: Supabase Auth is set up for
   that address, and login cookies only work on the address you signed in on.

## Checks

| Command | What it does |
|---|---|
| `npm run lint` | ESLint |
| `npm run typecheck` | TypeScript type check |
| `npm test` | Unit and component tests (Vitest) |
| `npx supabase test db` | Database tests (pgTAP); needs the local stack running |
| `npm run build` | Production build |
| `npm run check:secrets` | After a build: fails if a secret appears in files sent to browsers |

## Where the secret key may be used

`SUPABASE_SECRET_KEY` bypasses row level security, so it is only ever used on the server, in
`lib/supabase/admin.ts`:

- Its name has no `NEXT_PUBLIC_` prefix, so Next.js never puts it in browser code.
- `admin.ts` starts with `import "server-only"`, so the build fails if browser code imports it.
- A test checks that no other file reads it, and `npm run check:secrets` scans the build.

Staff pages use `lib/supabase/server.ts` instead: the logged-in user's own session, so the database
checks their role.

## More docs

- `docs/DATA_DICTIONARY.md`: every table and column, and how we define our numbers
- `docs/SECURITY_NOTES.md`: accepted security advisor warnings
- `docs/PERFORMANCE_NOTES.md`, `docs/BUILD_LOG.md`, `docs/ACCESS.md`
