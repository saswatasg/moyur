// POST /api/usage: Moyur's anonymous usage and crash reports (see
// UsageReports.swift and moyur.saswatasg.com/privacy#usage).
//
// What's kept is the report as Moyur sent it, with the day it came (not the
// time), in a list for its month, for 13 months. Not kept: the internet
// address it came from (used only, in memory, to slow down a flood), its
// headers, anything else about the request. The country Vercel names in its
// x-vercel-ip-country header is kept with it (from 1.7.0).
//
// When the Vercel setting POSTHOG_KEY is there, each report then goes on to
// PostHog as events (_events.js, _posthog.js), from this server, so PostHog
// sees this server's address and never the Mac's.
//
// Checked before it's kept: the report's kind and shape, and every string in
// it — anything that looks like a web address, an email address or a path
// in someone's home folder is taken out, in case a crash report's text ever
// held one.

const store = require("./_store");
const posthog = require("./_posthog");
const { eventsFor } = require("./_events");

const MAX_BYTES = 450_000;

// Enough for Moyur's weekly report and a burst of crash reports from one Mac;
// this lives as long as the function's instance does.
const recent = new Map();
function tooMany(ip) {
  const now = Date.now();
  const times = (recent.get(ip) || []).filter((t) => now - t < 60 * 60 * 1000);
  times.push(now);
  recent.set(ip, times);
  if (recent.size > 10000) recent.clear();
  return times.length > 40;
}

const LOOKS_PRIVATE = [
  /[a-z][a-z0-9+.-]*:\/\//i, // an address with a scheme
  /\bwww\./i,
  /[^\s@]+@[^\s@]+\.[a-z]{2,}/i, // an email address
  /\/Users\/[^/\s]+/, // a home folder
  /~\//,
];

// The report, kept to its shape: keys of Moyur's own kind, strings short and
// plain, nothing deeper than a crash report's call stack needs.
function clean(value, depth = 0) {
  if (depth > 60) return null;
  if (value === null || typeof value === "boolean") return value;
  if (typeof value === "number") return Number.isFinite(value) ? value : null;
  if (typeof value === "string") {
    const text = value.replace(/[\u0000-\u001f\u007f]+/g, " ").slice(0, 300);
    return LOOKS_PRIVATE.some((pattern) => pattern.test(text)) ? "[removed]" : text;
  }
  if (Array.isArray(value)) return value.slice(0, 500).map((one) => clean(one, depth + 1));
  if (typeof value === "object") {
    const kept = {};
    for (const [key, inner] of Object.entries(value).slice(0, 500)) {
      if (!/^[A-Za-z0-9._-]{1,80}$/.test(key)) continue;
      kept[key] = clean(inner, depth + 1);
    }
    return kept;
  }
  return null;
}

function read(req) {
  const body = req.body;
  if (body && typeof body === "object" && !Buffer.isBuffer(body)) return body;
  try {
    return JSON.parse(Buffer.isBuffer(body) ? body.toString("utf8") : String(body || ""));
  } catch {
    return null;
  }
}

module.exports = async function handler(req, res) {
  res.setHeader("Cache-Control", "no-store");
  if (req.method !== "POST") {
    res.setHeader("Allow", "POST");
    return res.status(405).json({ ok: false, error: "post" });
  }
  if (Number(req.headers["content-length"] || 0) > MAX_BYTES) return res.status(413).json({ ok: false, error: "size" });

  const ip = String(req.headers["x-forwarded-for"] || "").split(",")[0].trim() || "?";
  if (tooMany(ip)) return res.status(429).json({ ok: false, error: "slow" });

  const report = read(req);
  if (!report || typeof report !== "object") return res.status(400).json({ ok: false, error: "json" });
  if (report.kind !== "usage" && report.kind !== "diagnostic") return res.status(400).json({ ok: false, error: "kind" });
  if (!Number.isInteger(report.schema) || report.schema < 1 || report.schema > 50) {
    return res.status(400).json({ ok: false, error: "schema" });
  }
  if (typeof report.id !== "string" || !/^[0-9a-f-]{36}$/.test(report.id)) return res.status(400).json({ ok: false, error: "id" });

  const day = new Date().toISOString().slice(0, 10);
  // The country Vercel worked out from the address; the address itself is
  // never kept or passed on.
  const said = String(req.headers["x-vercel-ip-country"] || "").toUpperCase();
  const country = /^[A-Z]{2}$/.test(said) ? said : "unknown";
  const kept = { ...clean(report), day, country };
  const text = JSON.stringify(kept);
  if (text.length > MAX_BYTES) return res.status(413).json({ ok: false, error: "size" });

  if (!store.ready()) return res.status(503).json({ ok: false, error: "store" });
  const key = store.key(report.kind, day.slice(0, 7));
  try {
    await store.run([
      ["RPUSH", key, text],
      ["EXPIRE", key, String(store.KEEP_SECONDS)],
    ]);
  } catch {
    return res.status(502).json({ ok: false, error: "store" });
  }
  // Then on to PostHog, when it's set up. Kept here either way: a report
  // PostHog missed can go again from /stats?send=YYYY-MM.
  if (posthog.ready()) {
    try {
      await posthog.send(eventsFor(kept), { timeoutMs: 4000 });
    } catch {}
  }
  return res.status(200).json({ ok: true });
};

module.exports.clean = clean;
