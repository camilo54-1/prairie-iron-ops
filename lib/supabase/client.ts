// Supabase client for code that runs in the BROWSER (client components).
//
// Uses the publishable key, which is designed to be public. What a browser can
// do is limited by the database: anon has no access, and staff only get what
// row level security and the database functions allow.
// Never import lib/supabase/admin.ts or lib/supabase/server.ts from browser code.

import { createBrowserClient } from "@supabase/ssr";
import { getPublicEnv } from "@/lib/env";

export function createClient() {
  const { supabaseUrl, supabasePublishableKey } = getPublicEnv();
  return createBrowserClient(supabaseUrl, supabasePublishableKey);
}
