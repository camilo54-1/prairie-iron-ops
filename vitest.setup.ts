import { afterEach, vi } from "vitest";
import { cleanup } from "@testing-library/react";

// Remove rendered components and any env vars a test changed, so tests don't affect each other.
afterEach(() => {
  cleanup();
  vi.unstubAllEnvs();
});
