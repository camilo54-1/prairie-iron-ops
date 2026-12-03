# Security notes

Warnings from the Supabase security advisor that we have looked at and decided to accept, with the
reason and the tests that prove the risk is handled. Review this file whenever one of these
functions changes, and add new accepted risks here, never secrets.

The advisor shows **0 errors**. The warnings below are the only ones.

## Accepted risks

### 1. `authenticated` can execute SECURITY DEFINER function `public.transition_claim`

**The warning.** Any signed-in user can call this function, and it runs with its owner's rights,
which bypass row level security. If it trusted its caller, any signed-in account could change any
claim.

**Why we accept it.** Changing a claim's status has to bypass RLS. The function writes the audit
trail, which nobody can write to directly. When a replacement ships, it also marks the order
shipped and moves stock, which agents can't do themselves. Being callable is fine because the
function does its own checks before it touches anything:

- It refuses anyone without an **active** staff profile: `private.staff_role()` returns null unless
  the caller's `staff_profiles` row exists and `active` is true.
- Agents can only work claims that are unassigned or assigned to them (`private.can_work_claim`).
- Only managers and admins can approve, reject or reopen claims.
- `search_path` is fixed to `''` and every name is schema-qualified, so a caller can't trick it into
  using their own tables or functions.
- `public` and `anon` can't execute it, and neither can `service_role`, which has no reason to.

Where in `supabase/migrations/20261201120000_init_schema.sql`:

| Lines | What |
|---|---|
| 448–456 | `private.staff_role()`: role only for an active profile |
| 489–501 | `private.can_work_claim()`: managers and admins, or agents on unassigned or their own claims |
| 600–601 | `security definer` and `set search_path = ''` |
| 604, 608–610 | Not active staff: refused with `42501` |
| 617–619 | Claim assigned to someone else: refused |
| 621–625 | Approve, reject or reopen: managers and admins only |
| 756–759 | `execute` revoked from public, anon and service_role; granted to authenticated |

### 2. `authenticated` can execute SECURITY DEFINER function `public.create_replacement_order`

**The warning.** The same as above, for the function that creates a free replacement order and
reserves stock.

**Why we accept it.** Creating an order and reserving stock bypasses RLS on purpose. No staff
member can insert into `orders`, and only managers and admins can change stock, but an agent working
an approved claim needs to do both, once, for that claim. The function checks first:

- It refuses anyone without an **active** staff profile.
- It only acts on claims the caller may work (`private.can_work_claim`), only on **approved**
  claims, and only once per claim.
- `search_path` is fixed to `''`.

| Lines | What |
|---|---|
| 687–688 | `security definer` and `set search_path = ''` |
| 697–699 | Not active staff: refused with `42501` |
| 706–708 | Claim assigned to someone else: refused |
| 710–716 | Only approved claims, only one replacement each |
| 761–764 | `execute` revoked from public, anon and service_role; granted to authenticated |

### Tests that cover both

Run with `npx supabase test db`.

- `supabase/tests/06_definer_function_callers.test.sql` (16 tests):
  - Both functions are security definer with `search_path=""`, and neither is executable by
    `public` or `anon`.
  - A signed-in user with **no staff profile** can't call either function.
  - An **inactive** staff member can't call either function. An agent who is **deactivated**
    can't do what they were allowed to do while active, and once reactivated they can again.
  - After the refused calls, the claims, the audit trail and the orders are unchanged.
- `supabase/tests/01_access.test.sql`: `anon` can't execute any function. `service_role` can't call
  `transition_claim`. An inactive staff member can't change claims.
- `supabase/tests/02_claim_workflow.test.sql`: the role rules inside the functions (agents can't
  approve or reopen, can't work someone else's claim, and so on).

**Proof the tests work.** On the local database, `private.staff_role()` was temporarily changed to
ignore `active`. 9 tests failed, 7 of them in the new file, and they passed again once it was
restored (2026-12-02).

**Revisit if:** either function gains a new code path, `private.staff_role()` or `can_work_claim()`
changes, or a new role is added.

## Access decisions

- **Only admins manage staff** (add, change, deactivate `staff_profiles`), on the principle of least privilege: managers approve claims, IT grants access (RLS policies "admins can add staff" and "admins can edit staff"; decided 2026-12-02).
- **The secret key is used for the public claim form only**, on the server: `list_claimable_items`, `submit_warranty_claim` and uploads to the private `claim-photos` bucket (`app/api/claims/`). Both functions are executable by `service_role` only, and the bucket has no storage policies, so anon and logged-in users can't read or upload photos.

## Public claim form (`/claim`)

Anyone can use this form without logging in. How it could be abused, and what we do about it.

**In place now**

1. **Guessing order numbers.** A result needs both the order number and the email.
   `list_claimable_items` returns zero rows, never an error, when either is wrong, and an unknown
   order and a wrong email get byte-for-byte identical responses from both API routes
   (`supabase/tests/07_list_claimable_items.test.sql`, `app/api/claims/**/route.test.ts`).
2. **Spam claims.** A claim needs a real, delivered, in-warranty order plus its email, and the
   database allows one open claim per item. Every field has a length limit.
3. **Filling up Storage.** Photos are uploaded only after the order check passes. There's a 5 MB
   limit in the app, on the request size and on the bucket. A claim that fails deletes its photo.
4. **Malicious files.** The real type is read from the file's first bytes (JPEG or PNG only). The
   image is then fully decoded and re-encoded, with a 50-megapixel limit, which drops hidden content
   and all metadata. Files are stored under a random name with our own content type, in a private bucket.
5. **Location privacy.** Re-encoding removes GPS and all other EXIF, XMP and IPTC metadata. The
   trade-off is that staff lose the camera's "date taken", which is easy to fake anyway.
6. **Simple bots.** A hidden honeypot field. A filled-in honeypot is refused without saying why.
7. **Leaks.** Responses never echo database messages, and logs contain only error codes, never
   emails, descriptions or photos.

**To do before the form is deployed publicly**

8. **Rate limiting** per IP address and per order number. This needs a shared store (Vercel
   Firewall rules or Upstash); counting in memory doesn't work on serverless hosting.
9. **CAPTCHA** (e.g. Cloudflare Turnstile) if spam gets past the honeypot.
10. **Request size on Vercel.** Vercel functions accept smaller request bodies (about 4.5 MB; confirm
    when deploying) than our 5 MB photos. Switch to uploading straight to Storage with a signed
    upload URL, then check and re-encode the file on the server.
11. A cleanup job for photos that belong to no claim, and alerts on bursts of failed lookups.
12. **Proxy buffering.** `proxy.ts` skips the login refresh for `/api/claims` and
    `/api/claims/lookup`, but it still runs on those paths, so Next.js holds each upload in memory
    once more (up to its 10 MB default). This goes away when uploads move to signed Storage URLs
    (item 10). If that is delayed, leave those paths out of the proxy matcher instead.
13. **Photo retention.** Choose how long claim photos are kept, for example deleting them
    12 months after a claim closes, and add a scheduled job that removes them from `claim-photos`
    and clears `photo_path`. Photos are customer data; keep them only as long as they're needed.

**Accepted risk.** Order numbers are sequential, so someone who knows a customer's email and order
number could file a claim in their name. Staff review every claim, and there can be only one open
claim per item.
