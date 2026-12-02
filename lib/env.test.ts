import { describe, expect, it, vi } from "vitest";
import { getPublicEnv, requireEnv } from "@/lib/env";

describe("requireEnv", () => {
  it("returns the values when all are set", () => {
    expect(requireEnv({ A: "1", B: "2" })).toEqual({ A: "1", B: "2" });
  });

  it("names every missing or empty variable in one error", () => {
    expect(() => requireEnv({ A: undefined, B: "  ", C: "ok" })).toThrow(
      "Missing environment variable(s): A, B.",
    );
  });
});

describe("getPublicEnv", () => {
  it("reads the Supabase URL and publishable key", () => {
    vi.stubEnv("NEXT_PUBLIC_SUPABASE_URL", "http://127.0.0.1:54321");
    vi.stubEnv("NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY", "test-publishable-key");

    expect(getPublicEnv()).toEqual({
      supabaseUrl: "http://127.0.0.1:54321",
      supabasePublishableKey: "test-publishable-key",
    });
  });

  it("fails clearly when the settings are missing", () => {
    vi.stubEnv("NEXT_PUBLIC_SUPABASE_URL", "");
    vi.stubEnv("NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY", "");

    expect(() => getPublicEnv()).toThrow(
      /NEXT_PUBLIC_SUPABASE_URL, NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY/,
    );
  });

  it("never includes the secret key, even when it is set", () => {
    vi.stubEnv("NEXT_PUBLIC_SUPABASE_URL", "http://127.0.0.1:54321");
    vi.stubEnv("NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY", "test-publishable-key");
    vi.stubEnv("SUPABASE_SECRET_KEY", "test-secret-value");

    expect(JSON.stringify(getPublicEnv())).not.toContain("test-secret-value");
  });
});
