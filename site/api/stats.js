// GET /stats (and /api/stats): Moyur's usage dashboard, for the person who makes Moyur.
//
// Asks for a password (the browser's own sign-in box): the Vercel project's
// STATS_PASSWORD setting, which is in no page and no repository. Any name
// will do with it. Without that setting the dashboard stays shut.
//
// /api/stats?months=3 — how many months back to read (1–13).
// /api/stats?format=json — the reports themselves, as kept, to take away.
// /api/stats?format=csv&table=NAME — one kind of event as a table (the same
//   events PostHog gets; _events.js): reports, features, commands, problems,
//   settings, agents, extensions, devices, metrics, crashes.
// /api/stats?check=posthog — whether PostHog takes the key (never shown).
// /api/stats?send=2026-12 — that month's reports to PostHog again (once
//   POSTHOG_KEY is set), for the ones kept before it was, or missed. Sending
//   twice is harmless: each event's ID comes from its report.
//
// Drawn on the server as one page: no scripts, nothing from anywhere else.

const crypto = require("crypto");
const store = require("./_store");
const posthog = require("./_posthog");
const { eventsFor, signature } = require("./_events");

// The CSV tables: a name in the address, the events it holds.
const TABLES = {
  reports: ["weekly report"],
  features: ["feature used"],
  commands: ["command run"],
  problems: ["problem"],
  settings: ["setting changed"],
  agents: ["agent connected", "agent step", "agent asked", "agent answered"],
  extensions: ["extension installed"],
  devices: ["device shown"],
  metrics: ["daily metrics"],
  crashes: ["crash", "hang", "cpu exception", "disk writes exception", "slow launch"],
};

function csvCell(value) {
  if (value === null || value === undefined) return "";
  const text = Array.isArray(value) ? value.join("|") : String(value);
  return /[",\n\r]/.test(text) ? `"${text.replace(/"/g, '""')}"` : text;
}

function csv(events) {
  const skip = new Set(["$process_person_profile", "$geoip_disable", "$lib"]);
  const columns = ["event", "mac_month_id", "day"];
  const seen = new Set(columns);
  for (const e of events) {
    for (const key of Object.keys(e.properties)) {
      if (!skip.has(key) && !seen.has(key)) {
        seen.add(key);
        columns.push(key);
      }
    }
  }
  const lines = [columns.join(",")];
  for (const e of events) {
    const row = { event: e.event, mac_month_id: e.distinct_id, day: e.timestamp.slice(0, 10), ...e.properties };
    lines.push(columns.map((c) => csvCell(row[c])).join(","));
  }
  return lines.join("\r\n") + "\r\n";
}

function allowed(req) {
  const password = process.env.STATS_PASSWORD || "";
  if (!password) return false;
  const header = String(req.headers.authorization || "");
  if (!header.startsWith("Basic ")) return false;
  const given = Buffer.from(header.slice(6), "base64").toString("utf8");
  const typed = given.slice(given.indexOf(":") + 1);
  const a = crypto.createHash("sha256").update(typed).digest();
  const b = crypto.createHash("sha256").update(password).digest();
  return crypto.timingSafeEqual(a, b);
}

function months(back) {
  const list = [];
  const now = new Date();
  for (let i = 0; i < back; i++) {
    const d = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth() - i, 1));
    list.push(d.toISOString().slice(0, 7));
  }
  return list.reverse();
}

function parse(lines) {
  const out = [];
  for (const line of lines || []) {
    try {
      out.push(JSON.parse(line));
    } catch {}
  }
  return out;
}

// MARK: - counting

function get(object, path) {
  return path.split(".").reduce((at, part) => (at && typeof at === "object" ? at[part] : undefined), object);
}

function tally(items, pick) {
  const counts = new Map();
  for (const item of items) {
    let values = pick(item);
    if (values === undefined || values === null) continue;
    if (!Array.isArray(values)) values = [values];
    for (const value of values) {
      const label = String(value);
      counts.set(label, (counts.get(label) || 0) + 1);
    }
  }
  return [...counts.entries()].sort((a, b) => b[1] - a[1]);
}

const RANGES = ["0", "1", "2-4", "5-9", "10-19", "20-49", "50-99", "100-249", "250+"];
function inRangeOrder(rows) {
  return rows.sort((a, b) => RANGES.indexOf(a[0]) - RANGES.indexOf(b[0]));
}

// ISO week, "2026-W51", of a day "2026-12-16".
function week(day) {
  const d = new Date(`${day}T00:00:00Z`);
  const thursday = new Date(d);
  thursday.setUTCDate(d.getUTCDate() + 3 - ((d.getUTCDay() + 6) % 7));
  const firstThursday = new Date(Date.UTC(thursday.getUTCFullYear(), 0, 4));
  const n = 1 + Math.round(((thursday - firstThursday) / 86400000 - 3 + ((firstThursday.getUTCDay() + 6) % 7)) / 7);
  return `${thursday.getUTCFullYear()}-W${String(n).padStart(2, "0")}`;
}

// The newest report of each Mac (a month's identifier) in what was read.
function latest(reports) {
  const byID = new Map();
  for (const report of reports) byID.set(report.id, report);
  return [...byID.values()];
}

// MARK: - drawing

function esc(value) {
  return String(value).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]);
}

function bars(title, rows, total, { limit = 12, note = "" } = {}) {
  const shown = rows.slice(0, limit);
  const top = Math.max(1, ...shown.map((r) => r[1]));
  const body = shown.length
    ? shown.map(([label, n]) => `<tr><th>${esc(label)}</th><td class="bar"><i style="width:${(100 * n) / top}%"></i></td>
        <td class="n">${n.toLocaleString("en")}</td><td class="p">${total ? Math.round((100 * n) / total) + "%" : ""}</td></tr>`).join("")
    : `<tr><td class="none" colspan="4">Nothing yet</td></tr>`;
  const more = rows.length > limit ? `<p class="note">and ${rows.length - limit} more</p>` : "";
  return `<section><h2>${esc(title)}</h2>${note ? `<p class="note">${esc(note)}</p>` : ""}<table>${body}</table>${more}</section>`;
}

function figure(label, value) {
  return `<div class="fig"><b>${esc(value)}</b><span>${esc(label)}</span></div>`;
}

const STYLE = `
:root{color-scheme:dark;--ink:#e9f3ef;--muted:#93a8a0;--faint:#5d716a;--ground:#0b1512;--card:#111f1a;--line:#1d302a;--teal:#3fb8a0}
*{box-sizing:border-box}body{margin:0;background:var(--ground);color:var(--ink);font:14px/1.45 -apple-system,BlinkMacSystemFont,"SF Pro Text",system-ui,sans-serif}
main{max-width:1180px;margin:0 auto;padding:40px 24px 80px}h1{font:500 30px/1.2 "New York",ui-serif,Georgia,serif;margin:0 0 4px}
.lede{color:var(--muted);margin:0 0 28px}.figs{display:grid;grid-template-columns:repeat(auto-fit,minmax(170px,1fr));gap:12px;margin-bottom:28px}
.fig{background:var(--card);border:1px solid var(--line);border-radius:14px;padding:16px 18px}.fig b{display:block;font-size:26px;font-weight:500}
.fig span{color:var(--muted);font-size:12.5px}h3{font-size:12px;letter-spacing:.08em;text-transform:uppercase;color:var(--muted);margin:34px 0 12px;font-weight:600}
.grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(360px,1fr));gap:14px}section{background:var(--card);border:1px solid var(--line);border-radius:14px;padding:16px 18px}
h2{font-size:14px;font-weight:600;margin:0 0 10px}table{width:100%;border-collapse:collapse}th{font-weight:400;text-align:left;max-width:170px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;padding:3px 10px 3px 0;color:var(--ink);font-size:13px}
td{padding:3px 0}.bar{width:45%}.bar i{display:block;height:8px;border-radius:4px;background:var(--teal);min-width:2px;opacity:.85}
.n{text-align:right;padding-left:10px;font-variant-numeric:tabular-nums;font-size:12.5px}.p{text-align:right;width:44px;color:var(--muted);font-size:12px;font-variant-numeric:tabular-nums}
.none,.note{color:var(--faint);font-size:12.5px}.note{margin:6px 0 0}nav a{color:var(--muted);margin-right:14px;font-size:13px}`;

module.exports = async function handler(req, res) {
  res.setHeader("Cache-Control", "no-store");
  res.setHeader("X-Robots-Tag", "noindex");
  if (!process.env.STATS_PASSWORD) {
    return res.status(503).send("The dashboard is shut: set STATS_PASSWORD in the Vercel project's settings.");
  }
  if (!allowed(req)) {
    res.setHeader("WWW-Authenticate", 'Basic realm="Moyur usage", charset="UTF-8"');
    return res.status(401).send("Sign in to see Moyur's usage.");
  }
  if (!store.ready()) return res.status(503).send("No store is connected: add one in the Vercel project's Storage tab.");

  const url = new URL(req.url, "https://moyur.saswatasg.com");
  const back = Math.min(13, Math.max(1, Number(url.searchParams.get("months")) || 3));
  const list = months(back);
  let lists;
  try {
    lists = await store.run(list.flatMap((m) => [["LRANGE", store.key("usage", m), "0", "-1"], ["LRANGE", store.key("diagnostic", m), "0", "-1"]]));
  } catch {
    return res.status(502).send("The store didn't answer.");
  }
  const usage = [];
  const diagnostics = [];
  list.forEach((_, i) => {
    usage.push(...parse(lists[2 * i]));
    diagnostics.push(...parse(lists[2 * i + 1]));
  });

  if (url.searchParams.get("check") === "posthog") {
    const { ok, said } = await posthog.check();
    res.setHeader("Content-Type", "text/plain; charset=utf-8");
    return res.status(ok ? 200 : 502).send(said);
  }

  // Again to PostHog: one month, both kinds.
  const again = url.searchParams.get("send");
  if (again) {
    if (!/^\d{4}-\d{2}$/.test(again)) return res.status(400).send("send=YYYY-MM");
    if (!posthog.ready()) return res.status(503).send("PostHog isn't set up: add POSTHOG_KEY in the Vercel project's settings.");
    let both;
    try {
      both = await store.run([["LRANGE", store.key("usage", again), "0", "-1"], ["LRANGE", store.key("diagnostic", again), "0", "-1"]]);
    } catch {
      return res.status(502).send("The store didn't answer.");
    }
    const reports = [...parse(both[0]), ...parse(both[1])];
    const events = reports.flatMap(eventsFor);
    const ok = await posthog.send(events, { timeoutMs: 8000 });
    res.setHeader("Content-Type", "text/plain; charset=utf-8");
    return res.status(ok ? 200 : 502).send(ok
      ? `Sent ${again}: ${reports.length} reports as ${events.length} events.`
      : `PostHog didn't take all of ${again}'s ${events.length} events; try again.`);
  }

  const format = url.searchParams.get("format");
  if (format === "csv") {
    const table = url.searchParams.get("table") || "reports";
    const names = TABLES[table];
    if (!names) return res.status(400).send(`table= one of ${Object.keys(TABLES).join(", ")}`);
    const events = [...usage, ...diagnostics].flatMap(eventsFor).filter((e) => names.includes(e.event));
    res.setHeader("Content-Type", "text/csv; charset=utf-8");
    res.setHeader("Content-Disposition", `attachment; filename="moyur-${table}-${list[0]}-to-${list[list.length - 1]}.csv"`);
    return res.status(200).send(csv(events));
  }

  if (format === "json") {
    res.setHeader("Content-Type", "application/json; charset=utf-8");
    res.setHeader("Content-Disposition", `attachment; filename="moyur-usage-${list[0]}-to-${list[list.length - 1]}.json"`);
    return res.status(200).send(JSON.stringify({ months: list, usage, diagnostics }));
  }

  const now = list[list.length - 1];
  const macs = latest(usage);
  const n = macs.length;
  const thisMonth = new Set(usage.filter((r) => (r.day || "").startsWith(now)).map((r) => r.id)).size;
  const weeks = tally(usage, (r) => r.day && week(r.day)).sort((a, b) => a[0].localeCompare(b[0])).slice(-16);

  // Feature switches: on in what share of Macs.
  const flags = new Map();
  for (const mac of macs) {
    for (const [key, value] of Object.entries(mac.features || {})) {
      if (typeof value === "boolean") flags.set(key, (flags.get(key) || 0) + (value ? 1 : 0));
    }
  }
  const featureRows = [...flags.entries()].sort((a, b) => b[1] - a[1]);

  // Uses: how many times, and by how many reports.
  const uses = new Map();
  const users = new Map();
  for (const report of usage) {
    for (const [name, count] of Object.entries(report.use || {})) {
      uses.set(name, (uses.get(name) || 0) + (Number(count) || 0));
      users.set(name, (users.get(name) || 0) + 1);
    }
  }
  const sorted = (filter) => [...uses.entries()].filter(([k]) => filter(k)).sort((a, b) => b[1] - a[1]);
  const plain = (k) => !/^(command|error|problem|agent)\./.test(k);
  const featureUses = sorted(plain);
  const reach = [...users.entries()].filter(([k]) => plain(k)).sort((a, b) => b[1] - a[1]);
  const problems = sorted((k) => k.startsWith("problem.")).map(([k, v]) => [k.slice(8), v]);
  const agentSteps = sorted((k) => k.startsWith("agent.")).map(([k, v]) => [k.slice(6), v]);
  const commandUses = sorted((k) => k.startsWith("command.")).map(([k, v]) => [k.slice(8), v]);
  const errors = sorted((k) => k.startsWith("error.")).map(([k, v]) => [k.slice(6), v]);

  const agents = new Map();
  for (const report of usage) {
    for (const [kind, count] of Object.entries(report.agents || {})) agents.set(kind, (agents.get(kind) || 0) + (Number(count) || 0));
  }

  // Settings people changed, and to what.
  const settings = tally(macs, (m) => Object.entries(m.settings || {}).map(([k, v]) => `${k} → ${v}`));

  // Crash, hang and other reports.
  const kinds = [];
  const places = [];
  for (const d of diagnostics) {
    const report = d.report || {};
    for (const kind of ["crashDiagnostics", "hangDiagnostics", "cpuExceptionDiagnostics", "diskWriteExceptionDiagnostics", "appLaunchDiagnostics"]) {
      for (const item of report[kind] || []) {
        kinds.push({ kind, version: get(d, "moyur.version") || "?" });
        places.push(signature(kind, item));
      }
    }
  }
  const diagKinds = tally(kinds, (k) => `${k.kind.replace(/Diagnostics$/, "")} · ${k.version}`);
  const diagPlaces = tally(places, (p) => p);

  const section = (title, cards) => `<h3>${esc(title)}</h3><div class="grid">${cards.join("")}</div>`;
  const by = (path) => tally(macs, (m) => get(m, path));

  const html = `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="robots" content="noindex"><title>Moyur usage</title><style>${STYLE}</style></head><body><main>
<h1>Moyur usage</h1>
<p class="lede">${esc(list[0])} to ${esc(now)} · Macs are counted by their newest report in that time; an identifier lasts a month, so a Mac reporting in three months counts three times.</p>
<nav><a href="?months=1">This month</a><a href="?months=3">3 months</a><a href="?months=13">13 months</a><a href="?months=${back}&amp;format=json">Everything as kept (JSON)</a></nav>
<p class="note">Tables (CSV), for this time: ${Object.keys(TABLES).map((t) => `<a href="?months=${back}&amp;format=csv&amp;table=${t}">${t}</a>`).join(" · ")}</p>
<p class="note">${posthog.ready()
    ? `Each report also goes to PostHog as it comes (<a href="?check=posthog">check the key</a>). To send a month again: ${list.map((m) => `<a href="?send=${m}">${m}</a>`).join(" · ")}`
    : "PostHog isn't set up: add POSTHOG_KEY in the Vercel project's settings, then send the months kept so far from here."}</p>
<div class="figs" style="margin-top:18px">
${figure("Macs reporting this month", thisMonth.toLocaleString("en"))}
${figure("Macs in this time", n.toLocaleString("en"))}
${figure("Weekly reports", usage.length.toLocaleString("en"))}
${figure("Crash and hang reports", places.length.toLocaleString("en"))}
${figure("Macs with an agent connected", macs.filter((m) => Object.keys(m.agents || {}).length).length.toLocaleString("en"))}
</div>
${section("Over time", [bars("Weekly reports, by week", weeks, 0, { limit: 16 })])}
${section("Moyur and macOS", [bars("Moyur version", by("moyur.version"), n), bars("macOS", by("macos"), n),
  bars("Built for", by("moyur.arch"), n), bars("Language", by("moyur.language"), n)])}
${section("Macs", [bars("Kind", by("mac.family"), n), bars("Model", by("mac.model"), n), bars("Chip", by("mac.chip"), n),
  bars("Memory (GB)", by("mac.memoryGB").sort((a, b) => Number(a[0]) - Number(b[0])), n, { limit: 14 }), bars("Storage", by("mac.storage"), n),
  bars("Screens", by("mac.displays"), n), bars("Main screen", by("mac.screen"), n)])}
${section("Tabs and windows", [bars("Open tabs", inRangeOrder(by("tabs.open")), n), bars("Pinned tabs", inRangeOrder(by("tabs.pinned")), n),
  bars("Tab groups", inRangeOrder(by("tabs.groups")), n), bars("Windows", inRangeOrder(by("tabs.windows")), n), bars("Spaces", inRangeOrder(by("tabs.spaces")), n),
  bars("Days Moyur was open in the week", tally(usage, (r) => r.days).sort((a, b) => Number(a[0]) - Number(b[0])), usage.length)])}
${section("How Moyur is set up", [bars("Address in a row of its own", by("layout.address"), n), bars("Tabs", by("layout.tabs"), n), bars("Light or dark", by("layout.look"), n),
  bars("Theme", by("layout.theme"), n), bars("Search engine", by("layout.engine"), n), bars("Spaces in use", by("layout.spaces"), n)])}
${section("Features", [bars("Switched on, share of Macs", featureRows, n, { limit: 30 }), bars("AI provider", by("features.aiProvider"), n),
  bars("Extensions", inRangeOrder(by("features.extensions")), n), bars("Profiles", inRangeOrder(by("features.profiles")), n)])}
${section("What people do", [bars("Features used, times", featureUses, 0, { limit: 30 }),
  bars("Features used, by share of weekly reports", reach, usage.length, { limit: 30 }),
  bars("Commands run (keys, command bar, launcher)", commandUses, 0, { limit: 30 })])}
${section("Agents and Device Preview", [bars("Agents connecting, by kind (times)", [...agents.entries()].sort((a, b) => b[1] - a[1]), 0),
  bars("Agent steps and approvals (times)", agentSteps, 0, { limit: 30 }),
  bars("Device Preview mode", by("devices.mode"), n), bars("Devices last shown", tally(macs, (m) => get(m, "devices.last")), n, { limit: 20 })])}
${section("Where Macs come from (from 1.7.0)", [bars("Country", by("country"), n, { limit: 20 }), bars("First set up", by("install.month").sort((a, b) => a[0].localeCompare(b[0])), n, { limit: 14 }),
  bars("Updated from", by("install.updatedFrom"), n), bars("Brought things over from", tally(macs, (m) => get(m, "install.movedFrom")), n),
  bars("The welcome", by("install.welcome"), n)])}
${section("The week's use (from 1.7.0)", [bars("Hours in front", by("activity.hoursOpen"), n), bars("Launches", inRangeOrder(by("activity.launches")), n),
  bars("Pages loaded", by("activity.pages"), n), bars("Searches", by("activity.searches"), n), bars("Downloads", inRangeOrder(by("activity.downloads")), n),
  bars("Items blocked", by("activity.blocked"), n), bars("Most tabs at once", inRangeOrder(by("activity.mostTabs")), n)])}
${section("Accessibility (from 1.7.0)", [bars("Switched on, share of Macs", tally(macs, (m) => Object.entries(m.accessibility || {}).filter(([, v]) => v === true).map(([k]) => k)), n)])}
${section("Extensions from the Chrome Web Store (from 1.7.0)", [bars("Store ID, Macs", tally(macs, (m) => m.extensions), n, { limit: 30 })])}
${section("Settings changed from how Moyur came", [bars("Setting → value, Macs", settings, n, { limit: 50 })])}
${section("Crashes, hangs and errors", [bars("Reports by kind and version", diagKinds, 0, { limit: 20 }),
  bars("Where they happened", diagPlaces, 0, { limit: 25, note: "The first frame in Moyur's own code, else the first frame." }),
  bars("Page errors (web content ended, by reason)", errors, 0),
  bars("Failures by kind and code (updates, iCloud, imports, extensions)", problems, 0, { limit: 30 })])}
</main></body></html>`;
  res.setHeader("Content-Type", "text/html; charset=utf-8");
  return res.status(200).send(html);
};
