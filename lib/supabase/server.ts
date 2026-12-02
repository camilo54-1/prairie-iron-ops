import "server-only";

// Supabase client for SERVER code (server components, route handlers, server
// actions) acting as the LOGGED-IN USER.
//
// It uses the publishable key plus the user's login cookie, so the database
// sees the real staff member: row level security and the role checks in
// transition_claim() and create_replacement_order() all apply.
// Create a new client for every request; never share one between requests.

import { createServerClient } from "@supabase/ssr";
import { cookies } from "next/headers";
import { getPublicEnv } from "@/lib/env";

export async function createClient() {
  const cookieStore = await cookies();
  const { supabaseUrl, supabasePublishableKey } = getPublicEnv();

  return createServerClient(supabaseUrl, supabasePublishableKey, {
    cookies: {
      getAll() {
        return cookieStore.getAll();
      },
      setAll(cookiesToSet) {
        try {
          cookiesToSet.forEach(({ name, value, options }) =>
            cookieStore.set(name, value, options),
          );
        } catch {
          // Server components can't set cookies. That's fine: proxy.ts refreshes
          // the login cookie on every request before the page runs.
        }
      },
    },
  });
}
