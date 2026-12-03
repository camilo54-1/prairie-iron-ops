// Runs before every page and API request (Next.js 16 "proxy", formerly "middleware").
// Its only job is to refresh the Supabase login cookie. See lib/supabase/proxy.ts.

import { NextResponse, type NextRequest } from "next/server";
import { updateSession } from "@/lib/supabase/proxy";

// The public claim form's API needs no login, so skip the session refresh there.
// Exact paths only: staff routes under /api/claims/... still get it.
const PUBLIC_PATHS = new Set(["/api/claims", "/api/claims/lookup"]);

export async function proxy(request: NextRequest) {
  if (PUBLIC_PATHS.has(request.nextUrl.pathname)) return NextResponse.next();
  return updateSession(request);
}

export const config = {
  // Skip static files and images: they never need the login.
  matcher: [
    "/((?!_next/static|_next/image|favicon.ico|.*\\.(?:svg|png|jpg|jpeg|gif|webp|ico)$).*)",
  ],
};
