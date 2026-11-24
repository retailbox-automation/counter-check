import { defineConfig } from "vitest/config";

export default defineConfig({
  test: {
    include: ["test/**/*.test.ts"],
    exclude: process.env.CC_LIVE ? [] : ["test/live/**"],
  },
});
