# Release process

## App releases

1. **Merge to main.** Merge the reviewed pull request on GitHub. Vercel deploys main to production.
2. **Check production.** Open the live site and try the feature that changed, plus one core flow (for example, submitting a warranty claim).
3. **Tag a version.** One version per finished stage (v0.1.0, v0.2.0, …), released on a fixed weekday:

   ```sh
   gh release create v0.2.0 --generate-notes
   ```

4. **Rewrite the notes.** Edit the release on GitHub and replace the generated notes with plain language for staff: what's new, what changed, and anything they need to do.

## Database releases

Run these from the project folder. Read the dry-run output before running the real push.

```sh
npx supabase login
npx supabase link                       # choose the production project
npx supabase db push --remote --dry-run # lists the migrations that would run
npx supabase db push --remote           # applies them
npx supabase logout
```

**Every migration must keep the previous release working (expand, then contract).**
First add the new column or table and ship code that uses it (expand). Only remove the
old one in a later release, once nothing uses it (contract). Never drop or rename in one step.

## Freeze rule

No releases during peak weeks. If something is urgent, fix it on a branch and release when the freeze ends, unless production is broken.

## Rollback

1. **App:** In Vercel, use Instant Rollback to put the previous deployment back.
2. **Fix forward:** Fix the problem in a new pull request, review and merge it, then promote that deployment to production.
3. **Database:** Migrations are not rolled back automatically. Because of expand-then-contract, the previous release should still work. If a migration itself is wrong, write a new migration that corrects it.
