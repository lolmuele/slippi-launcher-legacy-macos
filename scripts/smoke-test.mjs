#!/usr/bin/env node
// Launch the built app, watch it for a while, and fail on JavaScript errors.
//
// Usage: node scripts/smoke-test.mjs "Slippi Launcher.app" OUT_DIR [SECONDS]
//
// Needs Node 22+ (global WebSocket). Talks to the renderer over the Chrome
// DevTools protocol directly, because Electron 26 ships Chromium 116, which
// is older than current Playwright supports.
//
// Writes OUT_DIR/screenshot.png, OUT_DIR/renderer-console.txt and
// OUT_DIR/report.md. Exits 1 if the app dies, the window never loads, the
// renderer throws, or a log shows a missing built-in / broken native module.
import { spawn } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";

const [appPath, outDir, secondsArg] = process.argv.slice(2);
if (!appPath || !outDir) {
  console.error('usage: smoke-test.mjs "Slippi Launcher.app" OUT_DIR [SECONDS]');
  process.exit(2);
}
const WATCH_SECONDS = Number(secondsArg || 30);
const PORT = 9222;
const exe = path.join(appPath, "Contents", "MacOS", "Slippi Launcher");
const logDir = path.join(os.homedir(), "Library", "Logs", "Slippi Launcher");
fs.mkdirSync(outDir, { recursive: true });

// Errors that mean "this Electron/Chromium/Node is too old for the code":
// missing built-ins, missing APIs, a native module that won't load, a module
// the old loader can't resolve, or the replay database failing to start.
const FATAL =
  /TypeError|ReferenceError|SyntaxError|is not a function|is not a constructor|ERR_DLOPEN_FAILED|NODE_MODULE_VERSION|was compiled against|Symbol not found|image not found|ERR_MODULE_NOT_FOUND|Cannot find module|ENOTDIR|Error migrating database|Failed to initialize replay database/;

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const failures = [];
const warnings = [];
const consoleLines = [];

// --- launch -----------------------------------------------------------------
const child = spawn(exe, [`--remote-debugging-port=${PORT}`], { stdio: ["ignore", "pipe", "pipe"] });
let exited = null;
child.on("exit", (code, signal) => (exited = { code, signal }));
const stdout = [];
child.stdout.on("data", (d) => stdout.push(d));
child.stderr.on("data", (d) => stdout.push(d));

async function findPage() {
  for (let i = 0; i < 90; i++) {
    if (exited) return null;
    try {
      const targets = await (await fetch(`http://127.0.0.1:${PORT}/json/list`, { signal: AbortSignal.timeout(5000) })).json();
      const page = targets.find((t) => t.type === "page" && /index\.html/.test(t.url));
      if (page) return page;
    } catch {
      // not up yet
    }
    await sleep(1000);
  }
  return null;
}

// Every answer has a limit: a frozen page or a dead app would never answer, and
// the test would end without a report.
const withTimeout = (promise, ms, what) =>
  Promise.race([promise, sleep(ms).then(() => Promise.reject(new Error(`${what}: no answer in ${ms / 1000}s`)))]);

function cdp(wsUrl) {
  const ws = new WebSocket(wsUrl);
  let id = 0;
  const pending = new Map();
  const listeners = [];
  ws.addEventListener("message", (ev) => {
    const msg = JSON.parse(ev.data);
    if (msg.id && pending.has(msg.id)) {
      const { resolve, reject } = pending.get(msg.id);
      pending.delete(msg.id);
      msg.error ? reject(new Error(msg.error.message)) : resolve(msg.result);
    } else if (msg.method) {
      listeners.forEach((fn) => fn(msg));
    }
  });
  const ready = withTimeout(
    new Promise((resolve, reject) => {
      ws.addEventListener("open", resolve);
      ws.addEventListener("error", reject);
    }),
    10_000,
    "DevTools connection"
  );
  return {
    ready,
    send: (method, params = {}) =>
      withTimeout(
        new Promise((resolve, reject) => {
          const msgId = ++id;
          pending.set(msgId, { resolve, reject });
          ws.send(JSON.stringify({ id: msgId, method, params }));
        }),
        30_000,
        method
      ),
    on: (fn) => listeners.push(fn),
    close: () => ws.close(),
  };
}

const describeArg = (a) => (a.value !== undefined ? String(a.value) : a.description || a.type);

let screenshotOk = false;
let probe = null;
try {
  const page = await findPage();
  if (!page) {
    failures.push(exited ? `App exited before its window loaded (${JSON.stringify(exited)})` : "Window never loaded");
  } else {
    const client = cdp(page.webSocketDebuggerUrl);
    await client.ready;
    client.on(({ method, params }) => {
      if (method === "Runtime.exceptionThrown") {
        const d = params.exceptionDetails;
        const text = `${d.exception?.description || d.text} (${d.url || ""}:${d.lineNumber})`;
        consoleLines.push(`[exception] ${text}`);
        failures.push(`Renderer exception: ${text.split("\n")[0]}`);
      } else if (method === "Runtime.consoleAPICalled") {
        const text = params.args.map(describeArg).join(" ");
        consoleLines.push(`[${params.type}] ${text}`);
        if (params.type === "error") (FATAL.test(text) ? failures : warnings).push(`Renderer console.error: ${text.split("\n")[0]}`);
      } else if (method === "Log.entryAdded") {
        const e = params.entry;
        consoleLines.push(`[log:${e.level}] ${e.text} ${e.url || ""}`);
        if (e.level === "error") (FATAL.test(e.text) ? failures : warnings).push(`Renderer log error: ${e.text}`);
      }
    });
    await client.send("Runtime.enable");
    await client.send("Log.enable");
    await client.send("Page.enable");
    // Reload so errors thrown during startup (before we attached) are seen.
    await client.send("Page.reload", { ignoreCache: true });

    await sleep(WATCH_SECONDS * 1000);

    const evalResult = await client.send("Runtime.evaluate", {
      returnByValue: true,
      expression: `({
        chrome: navigator.userAgent.match(/Chrome\\/([\\d.]+)/)?.[1],
        textLength: document.body ? document.body.innerText.length : 0,
        polyfilled: typeof Object.groupBy === "function" && typeof Promise.withResolvers === "function",
      })`,
    });
    probe = evalResult.result.value;
    if (!probe || probe.textLength < 20) failures.push(`Window looks empty: ${JSON.stringify(probe)}`);
    if (probe && !probe.polyfilled) failures.push("core-js polyfills are not loaded in the renderer");

    const shot = await client.send("Page.captureScreenshot", { format: "png" });
    fs.writeFileSync(path.join(outDir, "screenshot.png"), Buffer.from(shot.data, "base64"));
    screenshotOk = true;
    client.close();
  }
} catch (err) {
  failures.push(`Smoke test error: ${err.stack || err}`);
}

if (exited) failures.push(`App exited during the test (${JSON.stringify(exited)})`);

// --- logs -------------------------------------------------------------------
child.kill("SIGTERM");
await sleep(3000);
if (!exited) child.kill("SIGKILL");

const stdoutText = Buffer.concat(stdout).toString("utf8");
fs.writeFileSync(path.join(outDir, "stdout.txt"), stdoutText);
fs.writeFileSync(path.join(outDir, "renderer-console.txt"), consoleLines.join("\n") + "\n");

const logFiles = fs.existsSync(logDir) ? fs.readdirSync(logDir).filter((f) => f.endsWith(".log")) : [];
for (const f of logFiles) {
  const text = fs.readFileSync(path.join(logDir, f), "utf8");
  fs.copyFileSync(path.join(logDir, f), path.join(outDir, f));
  for (const line of text.split("\n")) {
    if (/\[error\]/i.test(line)) (FATAL.test(line) ? failures : warnings).push(`${f}: ${line.trim()}`);
  }
}
if (!logFiles.includes("main.log")) warnings.push(`No main.log in ${logDir}`);
for (const line of stdoutText.split("\n")) {
  if (FATAL.test(line)) failures.push(`stdout: ${line.trim()}`);
}

// --- report -----------------------------------------------------------------
const uniq = (xs) => [...new Set(xs)];
const report = [
  `## Smoke test: ${failures.length ? "FAILED" : "passed"}`,
  "",
  `* Watched for ${WATCH_SECONDS}s after a reload of the window`,
  `* Renderer: ${probe ? `Chrome ${probe.chrome}, ${probe.textLength} chars of text, ES polyfills ${probe.polyfilled ? "loaded" : "MISSING"}` : "not reached"}`,
  `* Screenshot: ${screenshotOk ? "yes" : "no"}`,
  "",
  ...(failures.length ? ["### Failures", "", ...uniq(failures).map((f) => `* ${f}`), ""] : []),
  ...(warnings.length ? ["### Warnings (not fatal)", "", ...uniq(warnings).slice(0, 40).map((w) => `* ${w}`), ""] : []),
].join("\n");
fs.writeFileSync(path.join(outDir, "report.md"), report);
console.log(report);
process.exit(failures.length ? 1 : 0);
