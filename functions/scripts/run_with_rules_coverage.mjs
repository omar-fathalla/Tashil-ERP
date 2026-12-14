#!/usr/bin/env node
/**
 * Runs the Functions + Firestore Security Rules test suite against the running
 * Firestore Emulator and captures the emulator's rules coverage report
 * (HTML, JSON, LCOV, and a Markdown summary).
 *
 * Preloads `firestore.rules` once before Vitest starts and sets
 * `FIRESTORE_RULES_PRELOADED=1` so individual test suites do not reload rules
 * mid-run (reloading rules resets the emulator's coverage counters).
 *
 * Report-only (no coverage threshold gate): exits with Vitest's exact exit code.
 */
import { spawnSync } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const functionsDir = path.resolve(__dirname, "..");
const repoRoot = path.resolve(functionsDir, "..");
const rulesPath = path.join(repoRoot, "firestore.rules");
const outDir = path.join(functionsDir, "coverage", "rules");

const firestoreHost = process.env.FIRESTORE_EMULATOR_HOST;
if (!firestoreHost) {
  console.error(
    "ERROR: FIRESTORE_EMULATOR_HOST is not set. Run this script inside `firebase emulators:exec` (e.g. `npm run test:emulators:rules-coverage`)."
  );
  process.exit(1);
}

const projectId =
  process.env.GCLOUD_PROJECT || process.env.FIREBASE_PROJECT_ID || "tashil-erp-dev";

/**
 * Builds a line-number -> enclosing `match ...` path lookup for `firestore.rules`.
 * @param {string} source
 * @returns {Map<number, string>}
 */
function mapMatchContexts(source) {
  const lines = source.split("\n");
  /** @type {Array<{ pattern: string, depth: number }>} */
  const matchStack = [];
  let braceDepth = 0;
  /** @type {Map<number, string>} */
  const lineToContext = new Map();

  for (let i = 0; i < lines.length; i++) {
    const lineNo = i + 1;
    const raw = lines[i] ?? "";
    const stripped = raw.replace(/\/\/.*$/, "");

    const matchDecl = stripped.match(/\bmatch\s+(\S+)\s*\{/);
    if (matchDecl) {
      matchStack.push({ pattern: matchDecl[1], depth: braceDepth + 1 });
    }

    const activePath = matchStack.map((m) => m.pattern).join(" > ") || "(root)";
    lineToContext.set(lineNo, activePath);

    // Ignore `{wildcard}` segments inside `match /path/{id}` when tracking block braces.
    const forBraces = matchDecl
      ? stripped.replace(/\bmatch\s+\S+/, "match ")
      : stripped;

    for (const ch of forBraces) {
      if (ch === "{") {
        braceDepth += 1;
      } else if (ch === "}") {
        while (matchStack.length > 0 && matchStack[matchStack.length - 1].depth === braceDepth) {
          matchStack.pop();
        }
        braceDepth = Math.max(0, braceDepth - 1);
      }
    }
  }

  return lineToContext;
}

/**
 * Extracts evaluation counts from a Firestore rule coverage expression entry.
 * @param {any} entry
 */
function summarizeValues(entry) {
  const values = Array.isArray(entry.values) ? entry.values : [];
  let total = 0;
  let trueCount = 0;
  let falseCount = 0;
  let otherCount = 0;

  for (const v of values) {
    const count = Number(v?.count ?? 0);
    total += count;
    const val = v?.value;
    if (val && typeof val === "object" && "boolValue" in val) {
      if (val.boolValue === true) {
        trueCount += count;
      } else if (val.boolValue === false) {
        falseCount += count;
      } else {
        otherCount += count;
      }
    } else {
      otherCount += count;
    }
  }

  return { total, trueCount, falseCount, otherCount };
}

/**
 * Generates an LCOV record (`SF:firestore.rules`) from the emulator JSON report.
 * @param {Array<{ line: number, total: number }>} entries
 */
function buildLcov(entries) {
  /** @type {Map<number, number>} */
  const hitsByLine = new Map();
  for (const e of entries) {
    const prev = hitsByLine.get(e.line) ?? 0;
    hitsByLine.set(e.line, prev + e.total);
  }
  const sortedLines = [...hitsByLine.entries()].sort((a, b) => a[0] - b[0]);
  const lines = ["TN:firestore-rules", "SF:firestore.rules"];
  let hitLines = 0;
  for (const [line, hits] of sortedLines) {
    lines.push(`DA:${line},${hits}`);
    if (hits > 0) hitLines += 1;
  }
  lines.push(`LF:${sortedLines.length}`);
  lines.push(`LH:${hitLines}`);
  lines.push("end_of_record");
  return `${lines.join("\n")}\n`;
}

async function preloadRules(rulesContent) {
  const url = `http://${firestoreHost}/emulator/v1/projects/${encodeURIComponent(projectId)}:securityRules`;
  const res = await fetch(url, {
    method: "PUT",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      rules: {
        files: [{ name: "firestore.rules", content: rulesContent }],
      },
    }),
  });
  if (!res.ok) {
    const body = await res.text();
    throw new Error(
      `Failed to preload firestore.rules to ${url} (HTTP ${res.status}): ${body}`
    );
  }
}

async function fetchCoverageReport(rulesContent) {
  const baseUrl = `http://${firestoreHost}/emulator/v1/projects/${encodeURIComponent(projectId)}`;
  const [jsonRes, htmlRes] = await Promise.all([
    fetch(`${baseUrl}:ruleCoverage`),
    fetch(`${baseUrl}:ruleCoverage.html`),
  ]);

  if (!jsonRes.ok) {
    throw new Error(
      `Failed to fetch JSON rules coverage from ${baseUrl}:ruleCoverage (HTTP ${jsonRes.status})`
    );
  }
  if (!htmlRes.ok) {
    throw new Error(
      `Failed to fetch HTML rules coverage from ${baseUrl}:ruleCoverage.html (HTTP ${htmlRes.status})`
    );
  }

  const jsonText = await jsonRes.text();
  const htmlText = await htmlRes.text();
  const parsed = JSON.parse(jsonText);

  fs.mkdirSync(outDir, { recursive: true });
  const htmlFile = path.join(outDir, "firestore-rules-coverage.html");
  const lcovFile = path.join(outDir, "firestore-rules-coverage.lcov");
  const summaryJsonFile = path.join(outDir, "firestore-rules-summary.json");
  const summaryFile = path.join(outDir, "summary.md");

  fs.writeFileSync(htmlFile, htmlText, "utf8");

  const sourceLines = rulesContent.split("\n");
  const lineToContext = mapMatchContexts(rulesContent);
  const report = Array.isArray(parsed.report) ? parsed.report : [];

  const allEntries = report.map((entry) => {
    const line = Number(entry?.sourcePosition?.line ?? 0);
    const trimmedLine = (sourceLines[line - 1] ?? "").trim();
    const allowMatch = trimmedLine.match(/^allow\s+([^:]+):/);
    const counts = summarizeValues(entry);
    return {
      line,
      isAllow: Boolean(allowMatch),
      allowOp: allowMatch ? `allow ${allowMatch[1].trim()}` : "helper",
      snippet: trimmedLine,
      matchPath: lineToContext.get(line) ?? "(unknown)",
      ...counts,
    };
  });

  fs.writeFileSync(lcovFile, buildLcov(allEntries), "utf8");
  fs.writeFileSync(
    summaryJsonFile,
    JSON.stringify({ projectId, expressions: allEntries }, null, 2) + "\n",
    "utf8"
  );

  const allowEntries = allEntries.filter((e) => e.isAllow);
  const helperEntries = allEntries.filter((e) => !e.isAllow);
  const allowHit = allowEntries.filter((e) => e.total > 0);
  const allowUnhit = allowEntries.filter((e) => e.total === 0);
  const helperHit = helperEntries.filter((e) => e.total > 0);
  const helperUnhit = helperEntries.filter((e) => e.total === 0);
  const allowReadOneSided = allowEntries.filter(
    (e) =>
      e.total > 0 &&
      e.allowOp === "allow read" &&
      (e.trueCount === 0 || e.falseCount === 0)
  );

  const pct = (hit, total) =>
    total === 0 ? "100.0%" : `${((hit / total) * 100).toFixed(1)}%`;

  const md = [
    "## Firestore Security Rules Coverage Report",
    "",
    `- **Project:** \`${projectId}\``,
    `- **Tracked expressions:** ${allEntries.filter((e) => e.total > 0).length}/${allEntries.length} (${pct(allEntries.filter((e) => e.total > 0).length, allEntries.length)})`,
    `- **Tracked \`allow\` statements (non-constant):** ${allowHit.length}/${allowEntries.length} hit (${pct(allowHit.length, allowEntries.length)}), **${allowUnhit.length} never hit**`,
    `- **Helper function expressions:** ${helperHit.length}/${helperEntries.length} hit (${pct(helperHit.length, helperEntries.length)}), **${helperUnhit.length} never hit**`,
    "",
    "> **Note:** The Firestore Emulator `:ruleCoverage` endpoint reports dynamic `allow` expressions and helper function bodies; constant-literal `allow ...: if false;` statements are optimized out of the emulator's coverage AST and are verified directly by `tenancy_matrix.test.ts` and `security_rules.test.ts`.",
    "",
  ];

  if (allowUnhit.length === 0) {
    md.push("### Never-hit `allow` statements", "", "None — every `allow` statement in `firestore.rules` was evaluated at least once.", "");
  } else {
    md.push(
      "### Never-hit `allow` statements (0 evaluations)",
      "",
      "| Line | Match block | Clause | Statement |",
      "|---:|---|---|---|",
      ...allowUnhit.map(
        (e) =>
          `| L${e.line} | \`${e.matchPath}\` | \`${e.allowOp}\` | \`${e.snippet.replace(/\|/g, "\\|")}\` |`
      ),
      ""
    );
  }

  if (allowReadOneSided.length > 0) {
    md.push(
      "### `allow read` statements evaluated with only one outcome (`true` or `false`)",
      "",
      "| Line | Match block | `true` hits | `false` hits |",
      "|---:|---|---:|---:|",
      ...allowReadOneSided.map(
        (e) => `| L${e.line} | \`${e.matchPath}\` | ${e.trueCount} | ${e.falseCount} |`
      ),
      ""
    );
  }

  if (helperUnhit.length > 0) {
    md.push(
      "### Never-hit helper expressions (0 evaluations)",
      "",
      "| Line | Statement |",
      "|---:|---|",
      ...helperUnhit.map(
        (e) => `| L${e.line} | \`${e.snippet.replace(/\|/g, "\\|")}\` |`
      ),
      ""
    );
  }

  const summaryText = `${md.join("\n")}\n`;
  fs.writeFileSync(summaryFile, summaryText, "utf8");

  console.log("\n" + summaryText);
  console.log(`Firestore rules coverage reports written to ${path.relative(repoRoot, outDir)}/:`);
  console.log(`  - ${path.relative(repoRoot, htmlFile)}`);
  console.log(`  - ${path.relative(repoRoot, lcovFile)}`);
  console.log(`  - ${path.relative(repoRoot, summaryJsonFile)}`);
  console.log(`  - ${path.relative(repoRoot, summaryFile)}`);

  if (process.env.GITHUB_STEP_SUMMARY) {
    fs.appendFileSync(process.env.GITHUB_STEP_SUMMARY, `\n${summaryText}`, "utf8");
  }
}

async function main() {
  const rulesContent = fs.readFileSync(rulesPath, "utf8");
  await preloadRules(rulesContent);

  const npmCmd = process.platform === "win32" ? "npm.cmd" : "npm";
  const extraArgs = process.argv.slice(2);
  const npmArgs = extraArgs.length > 0 ? ["test", "--", ...extraArgs] : ["test"];

  const testResult = spawnSync(npmCmd, npmArgs, {
    cwd: functionsDir,
    stdio: "inherit",
    env: {
      ...process.env,
      FIRESTORE_RULES_PRELOADED: "1",
    },
  });

  const testExitCode = testResult.status ?? 1;

  try {
    await fetchCoverageReport(rulesContent);
  } catch (err) {
    console.error("ERROR collecting Firestore rules coverage report:", err);
    process.exit(testExitCode !== 0 ? testExitCode : 1);
  }

  process.exit(testExitCode);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
