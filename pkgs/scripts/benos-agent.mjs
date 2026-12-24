#!/usr/bin/env node
// BenOS agent: runs on a server in your tailnet, probes its utilities, reports host health.
// Zero dependencies, Node 20+. Outbound HTTPS to BenOS only; it never accepts connections.
//
//   BENOS_URL=https://your-benos BENOS_AGENT_TOKEN=benos_agent_... node benos-agent.mjs [--once]
//
// Env: BENOS_URL, BENOS_AGENT_TOKEN (required); BENOS_DISK_PATH (default "/"); BENOS_TIMEOUT_MS (default 8000);
// BENOS_SERVICES_FILE (optional): JSON list of this host's services, registered on the Lab page by themselves:
//   [{ "key": "gitea", "name": "Gitea", "url": "http://nix2:3002", "check": "http://127.0.0.1:3002/api/healthz", "group": "Homelab" }]
// The Lab then shows exactly that list for this host (removed keys disappear). Services added by hand are left alone.
import { createHash } from "node:crypto";
import { readFileSync, statfsSync } from "node:fs";
import net from "node:net";
import os from "node:os";

const VERSION = "1.1.0";
const BASE = process.env.BENOS_URL?.replace(/\/+$/, "");
const TOKEN = process.env.BENOS_AGENT_TOKEN;
const DISK = process.env.BENOS_DISK_PATH || "/";
const TIMEOUT = Number(process.env.BENOS_TIMEOUT_MS || 8000);
const ONCE = process.argv.includes("--once");
const SERVICES_FILE = process.env.BENOS_SERVICES_FILE;

if (!BASE || !TOKEN) {
  console.error("Set BENOS_URL and BENOS_AGENT_TOKEN.");
  process.exit(2);
}
const auth = { authorization: `Bearer ${TOKEN}` };
const log = (...a) => console.log(new Date().toISOString(), ...a);

function memUsedPct() {
  try {
    // MemAvailable is what's actually free for apps on Linux (freemem counts cache as used).
    const info = readFileSync("/proc/meminfo", "utf8");
    const kb = (k) => Number(new RegExp(`^${k}:\\s+(\\d+)`, "m").exec(info)?.[1]);
    const total = kb("MemTotal");
    const avail = kb("MemAvailable");
    if (total && avail >= 0) return ((total - avail) / total) * 100;
  } catch {}
  return ((os.totalmem() - os.freemem()) / os.totalmem()) * 100;
}

function diskUsedPct() {
  try {
    const s = statfsSync(DISK);
    return ((s.blocks - s.bavail) / s.blocks) * 100;
  } catch {
    return undefined;
  }
}

async function checkHttp(target) {
  const t0 = performance.now();
  try {
    const res = await fetch(target, { redirect: "manual", signal: AbortSignal.timeout(TIMEOUT), headers: { "user-agent": `benos-agent/${VERSION}` } });
    await res.body?.cancel();
    const latencyMs = Math.round(performance.now() - t0);
    return { ok: res.status < 400, code: res.status, latencyMs, error: res.status >= 400 ? `HTTP ${res.status}` : null };
  } catch (e) {
    return { ok: false, code: null, latencyMs: null, error: String(e?.cause?.code || e?.name || e).slice(0, 200) };
  }
}

function checkTcp(target) {
  const u = new URL(target);
  const t0 = performance.now();
  return new Promise((resolve) => {
    const sock = net.connect({ host: u.hostname, port: Number(u.port) });
    const done = (r) => {
      sock.destroy();
      resolve(r);
    };
    sock.setTimeout(TIMEOUT, () => done({ ok: false, latencyMs: null, error: "timeout" }));
    sock.once("connect", () => done({ ok: true, latencyMs: Math.round(performance.now() - t0), error: null }));
    sock.once("error", (e) => done({ ok: false, latencyMs: null, error: e.code || e.message }));
  });
}

// Re-sent whenever the file's content changes (and once at start), not every cycle.
let syncedHash = null;
async function syncServices() {
  if (!SERVICES_FILE) return;
  const text = readFileSync(SERVICES_FILE, "utf8");
  const hash = createHash("sha256").update(text).digest("hex");
  if (hash === syncedHash) return;
  const res = await fetch(`${BASE}/api/agent/services`, {
    method: "POST",
    headers: { ...auth, "content-type": "application/json" },
    body: JSON.stringify({ services: JSON.parse(text) }),
    signal: AbortSignal.timeout(15000),
  });
  if (!res.ok) throw new Error(`services: HTTP ${res.status} ${await res.text()}`);
  const r = await res.json();
  syncedHash = hash;
  log(`services synced from ${SERVICES_FILE}: ${r.added} added, ${r.updated} updated, ${r.removed} removed`);
}

async function cycle() {
  await syncServices();
  const cfgRes = await fetch(`${BASE}/api/agent/config`, { headers: auth, signal: AbortSignal.timeout(15000) });
  if (!cfgRes.ok) throw new Error(`config: HTTP ${cfgRes.status}`);
  const cfg = await cfgRes.json();
  const checks = await Promise.all(
    cfg.checks.map(async (c) => ({ id: c.id, ...(c.target.startsWith("tcp://") ? await checkTcp(c.target) : await checkHttp(c.target)) })),
  );
  const report = {
    agentVersion: VERSION,
    os: `${os.type()} ${os.release()} ${os.arch()}`,
    uptimeSec: Math.round(os.uptime()),
    load1: os.loadavg()[0],
    memUsedPct: memUsedPct(),
    diskUsedPct: diskUsedPct(),
    checks,
  };
  const res = await fetch(`${BASE}/api/agent/report`, {
    method: "POST",
    headers: { ...auth, "content-type": "application/json" },
    body: JSON.stringify(report),
    signal: AbortSignal.timeout(15000),
  });
  if (!res.ok) throw new Error(`report: HTTP ${res.status} ${await res.text()}`);
  const down = checks.filter((c) => !c.ok).length;
  log(`reported ${checks.length} checks (${down} down) as ${cfg.host}`);
  return cfg.intervalSec || 60;
}

let stopping = false;
for (const sig of ["SIGINT", "SIGTERM"]) process.on(sig, () => { stopping = true; process.exit(0); });

let backoff = 0;
for (;;) {
  let wait = 60;
  try {
    wait = await cycle();
    backoff = 0;
  } catch (e) {
    backoff = Math.min(backoff ? backoff * 2 : 15, 300);
    wait = backoff;
    log("error:", e.message, `(retry in ${wait}s)`);
    if (ONCE) process.exit(1);
  }
  if (ONCE || stopping) break;
  await new Promise((r) => setTimeout(r, wait * 1000));
}
