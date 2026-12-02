import "server-only";

// Supabase client with the SECRET key. SERVER ONLY.
//
// The secret key acts as service_role: it bypasses row level security. Use it
// only where the database requires it:
//   - submitting a public warranty claim (submit_warranty_claim is granted to
//     service_role only), and
//   - inviting new staff (Supabase Auth admin API).
// Everything a logged-in staff member does goes through lib/supabase/server.ts
// instead, so the database checks their role.
//
// How the key is kept out of the browser:
//   1. Its name has no NEXT_PUBLIC_ prefix, so Next.js never puts it in browser code.
//   2. The `import "server-only"` above makes the build fail if browser code imports this file.
//   3. This is the only file that reads SUPABASE_SECRET_KEY (checked by a test).
//   4. `npm run check:secrets` scans the built browser files for it.

import { createClient } from "@supabase/supabase-js";
import { getPublicEnv, requireEnv } from "@/lib/env";

export function createAdminClient() {
  const { supabaseUrl } = getPublicEnv();
  const { SUPABASE_SECRET_KEY } = requireEnv({
    SUPABASE_SECRET_KEY: process.env.SUPABASE_SECRET_KEY,
  });

  return createClient(supabaseUrl, SUPABASE_SECRET_KEY, {
    auth: {
      // No user session: this client never logs anyone in or stores cookies.
      persistSession: false,
      autoRefreshToken: false,
      detectSessionInUrl: false,
    },
  });
}
