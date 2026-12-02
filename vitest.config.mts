import { defineConfig } from "vitest/config";
import react from "@vitejs/plugin-react";

// Unit and component tests. Database tests are separate: `npx supabase test db`.
export default defineConfig({
  plugins: [react()],
  resolve: {
    // Understand the "@/..." import shortcut from tsconfig.json.
    tsconfigPaths: true,
  },
  test: {
    environment: "jsdom",
    include: ["**/*.test.{ts,tsx}"],
    exclude: ["node_modules/**", ".next/**", "supabase/**"],
    setupFiles: ["./vitest.setup.ts"],
  },
});
