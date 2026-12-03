import { afterEach, vi } from "vitest";
import { cleanup } from "@testing-library/react";

// "server-only" throws when loaded outside Next.js's server build, which
// includes Vitest. Tests of server code (routes, photo cleaning) need to load
// it, so it is a no-op here. The real build still enforces it, and
// lib/supabase/secret-boundary.test.ts checks the files that must use it.
vi.mock("server-only", () => ({}));

// Remove rendered components and any env vars a test changed, so tests don't affect each other.
afterEach(() => {
  cleanup();
  vi.unstubAllEnvs();
});
