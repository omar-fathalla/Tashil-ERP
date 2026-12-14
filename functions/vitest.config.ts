import { defineConfig } from "vitest/config";

export default defineConfig({
  test: {
    environment: "node",
    include: ["test/**/*.test.ts"],
    testTimeout: 30000,
    hookTimeout: 30000,
    fileParallelism: false,
    coverage: {
      provider: "v8",
      reporter: ["text", "lcovonly", "html", "json-summary"],
      reportsDirectory: "coverage/functions",
      include: ["src/**/*.ts"],
    },
  },
});
