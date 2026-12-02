// Runs before every page and API request (Next.js 16 "proxy", formerly "middleware").
// Its only job is to refresh the Supabase login cookie. See lib/supabase/proxy.ts.

import type { NextRequest } from "next/server";
import { updateSession } from "@/lib/supabase/proxy";

export async function proxy(request: NextRequest) {
  return updateSession(request);
}

export const config = {
  // Skip static files and images: they never need the login.
  matcher: [
    "/((?!_next/static|_next/image|favicon.ico|.*\\.(?:svg|png|jpg|jpeg|gif|webp|ico)$).*)",
  ],
};
