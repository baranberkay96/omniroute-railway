// Railway start-up steps for OmniRoute, run as the unprivileged `node` user by
// railway-start.sh. Lives in /app/railway so `better-sqlite3` and `bcryptjs`
// resolve from the image's own /app/node_modules.
//
//   node railway-setup.mjs pre       before OmniRoute starts: sync the dashboard
//                                    password with OMNIROUTE_PASSWORD, keep login on
//   node railway-setup.mjs post      after /healthz is ready: block keyless providers
//   node railway-setup.mjs selftest  build-time check that the imports resolve
//
// Every step logs and returns; none of them may stop OmniRoute from starting.
import { existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import {
  ANONYMOUS_FALLBACK_PROVIDERS,
  KEYLESS_PROVIDERS,
  mergeProviderList,
  parseBoolean,
  passwordPlan,
} from "./railway-config.mjs";

const BCRYPT_ROUNDS = 12; // same cost as OmniRoute's own hashManagementPassword
const HEALTH_TIMEOUT_MS = 20 * 60 * 1000;

const log = (message) => console.log(`[railway] ${message}`);
const dataDir = process.env.DATA_DIR || "/app/data";
const dbPath = join(dataDir, "storage.sqlite");
const markerDir = join(dataDir, ".railway");
const markerPath = join(markerDir, "password.bcrypt");

async function loadDeps() {
  const [{ default: Database }, { default: bcrypt }] = await Promise.all([
    import("better-sqlite3"),
    import("bcryptjs"),
  ]);
  return { Database, bcrypt };
}

function openDb(Database) {
  const db = new Database(dbPath, { fileMustExist: true });
  db.pragma("busy_timeout = 10000");
  return db;
}

function hasSettingsTable(db) {
  return Boolean(
    db.prepare("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'key_value'").get()
  );
}

function readSetting(db, key) {
  const row = db
    .prepare("SELECT value FROM key_value WHERE namespace = 'settings' AND key = ?")
    .get(key);
  if (!row) return undefined;
  try {
    return JSON.parse(row.value);
  } catch {
    return row.value;
  }
}

function writeSettings(db, updates) {
  const insert = db.prepare(
    "INSERT OR REPLACE INTO key_value (namespace, key, value) VALUES ('settings', ?, ?)"
  );
  db.transaction(() => {
    for (const [key, value] of Object.entries(updates)) insert.run(key, JSON.stringify(value));
  })();
}

function readMarker() {
  try {
    return readFileSync(markerPath, "utf8").trim();
  } catch {
    return "";
  }
}

function writeMarker(hash) {
  mkdirSync(markerDir, { recursive: true, mode: 0o700 });
  writeFileSync(markerPath, `${hash}\n`, { mode: 0o600 });
}

async function pre() {
  const { Database, bcrypt } = await loadDeps();
  const state = process.env.RAILWAY_PASSWORD_STATE === "set" ? "set" : "locked";
  const password = process.env.INITIAL_PASSWORD || "";
  const marker = readMarker();
  const markerMatches =
    state === "set" && marker.startsWith("$2") && bcrypt.compareSync(password, marker);

  if (!existsSync(dbPath)) {
    const plan = passwordPlan({ state, hasStored: false, markerMatches });
    if (plan.writeMarker) writeMarker(bcrypt.hashSync(password, BCRYPT_ROUNDS));
    if (plan.removeMarker) rmSync(markerPath, { force: true });
    log(`first start: ${plan.message}`);
    return;
  }

  const db = openDb(Database);
  try {
    if (!hasSettingsTable(db)) {
      log("database has no settings table yet; OmniRoute will create it");
      return;
    }
    const stored = readSetting(db, "password");
    const plan = passwordPlan({
      state,
      hasStored: typeof stored === "string" && stored.length > 0,
      markerMatches,
    });
    const updates = {};
    const hash = plan.reset || plan.writeMarker ? bcrypt.hashSync(password, BCRYPT_ROUNDS) : "";
    if (plan.reset) {
      updates.password = hash;
      updates.setupComplete = true;
    }
    // A public dashboard must ask for the password; turning login off is not kept.
    if (readSetting(db, "requireLogin") === false) {
      updates.requireLogin = true;
      log("dashboard login had been switched off; switched back on (the domain is public)");
    }
    if (Object.keys(updates).length) writeSettings(db, updates);
    if (plan.writeMarker) writeMarker(hash);
    if (plan.removeMarker) rmSync(markerPath, { force: true });
    log(plan.message);
  } finally {
    db.close();
  }
}

async function waitForHealthz() {
  const port = process.env.PORT || "20128";
  const deadline = Date.now() + HEALTH_TIMEOUT_MS;
  while (Date.now() < deadline) {
    try {
      const res = await fetch(`http://127.0.0.1:${port}/healthz`, {
        signal: AbortSignal.timeout(5000),
      });
      if (res.ok) return true;
    } catch {
      // not listening yet
    }
    await new Promise((resolve) => setTimeout(resolve, 3000));
  }
  return false;
}

async function post() {
  const block = parseBoolean(process.env.OMNIROUTE_BLOCK_KEYLESS_PROVIDERS, true);
  if (!block.valid) {
    log("WARNING: OMNIROUTE_BLOCK_KEYLESS_PROVIDERS must be true or false; using true");
  }
  if (!block.value) {
    log("keyless providers are not blocked (OMNIROUTE_BLOCK_KEYLESS_PROVIDERS=false)");
    return;
  }
  if (!(await waitForHealthz())) {
    log("WARNING: OmniRoute did not report ready; keyless providers were not checked");
    return;
  }
  const { Database } = await loadDeps();
  const db = openDb(Database);
  try {
    if (!hasSettingsTable(db)) {
      log("WARNING: settings table missing; keyless providers were not checked");
      return;
    }
    const blocked = mergeProviderList(readSetting(db, "blockedProviders"), KEYLESS_PROVIDERS);
    const noAnon = mergeProviderList(
      readSetting(db, "noAuthFallbackDisabledProviders"),
      ANONYMOUS_FALLBACK_PROVIDERS
    );
    const updates = {};
    if (blocked.added.length) updates.blockedProviders = blocked.list;
    if (noAnon.added.length) updates.noAuthFallbackDisabledProviders = noAnon.list;
    if (readSetting(db, "excludeTosAvoid") === false) updates.excludeTosAvoid = true;
    if (Object.keys(updates).length) writeSettings(db, updates);
    log(
      `keyless providers blocked (${blocked.added.length} added), anonymous fallback off ` +
        `(${noAnon.added.length} added); requests use only accounts and keys you connect`
    );
  } finally {
    db.close();
  }
}

async function selftest() {
  const { Database, bcrypt } = await loadDeps();
  const db = new Database(":memory:");
  db.prepare("CREATE TABLE key_value (namespace TEXT, key TEXT, value TEXT, PRIMARY KEY (namespace, key))").run();
  writeSettings(db, { blockedProviders: ["x"] });
  if (readSetting(db, "blockedProviders")[0] !== "x") throw new Error("sqlite round trip failed");
  db.close();
  const hash = bcrypt.hashSync("selftest-password", 4);
  if (!bcrypt.compareSync("selftest-password", hash)) throw new Error("bcrypt round trip failed");
  console.log("railway-setup self-test ok");
}

const steps = { pre, post, selftest };
const step = steps[process.argv[2]];
if (!step) {
  console.error("usage: railway-setup.mjs pre|post|selftest");
  process.exit(2);
}
try {
  await step();
} catch (error) {
  if (process.argv[2] === "selftest") throw error;
  log(`WARNING: ${process.argv[2]} step failed (${error?.message ?? error}); OmniRoute starts anyway`);
}
