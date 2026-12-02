// Reads the app's settings from environment variables (.env.local when running locally).
//
// Only PUBLIC settings live here: values that are safe for the browser to see.
// Next.js copies a variable into browser code only when its name starts with
// NEXT_PUBLIC_ and it is written out in full (process.env.NEXT_PUBLIC_...).
//
// The secret key is NOT read here. Only lib/supabase/admin.ts reads it, and that
// file is server-only. A test (lib/supabase/secret-boundary.test.ts) enforces this.

export type PublicEnv = {
  supabaseUrl: string;
  supabasePublishableKey: string;
};

/**
 * Returns the given values, or throws one error that names every missing or
 * empty variable, so a half-filled .env.local is easy to fix.
 */
export function requireEnv<K extends string>(
  values: Record<K, string | undefined>,
): Record<K, string> {
  const missing = Object.entries(values)
    .filter(([, value]) => typeof value !== "string" || value.trim() === "")
    .map(([name]) => name);

  if (missing.length > 0) {
    throw new Error(
      `Missing environment variable(s): ${missing.join(", ")}. ` +
        "Copy .env.example to .env.local and fill them in (see README).",
    );
  }
  return values as Record<K, string>;
}

/** The Supabase URL and publishable key. Safe in browser and server code. */
export function getPublicEnv(): PublicEnv {
  const env = requireEnv({
    NEXT_PUBLIC_SUPABASE_URL: process.env.NEXT_PUBLIC_SUPABASE_URL,
    NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY: process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY,
  });
  return {
    supabaseUrl: env.NEXT_PUBLIC_SUPABASE_URL,
    supabasePublishableKey: env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY,
  };
}
