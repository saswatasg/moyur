// The usage reports' store: Redis, from Vercel's Storage tab (Upstash),
// spoken to over its REST API with fetch, so the functions need no packages.
//
// Vercel sets KV_REST_API_URL and KV_REST_API_TOKEN when the store is
// connected to the project; Upstash's own names work too. Neither is in any
// page or repository.
//
// A file whose name starts with _ is not a function of its own: usage.js and
// stats.js share it.

const URL_ = process.env.KV_REST_API_URL || process.env.UPSTASH_REDIS_REST_URL || "";
const TOKEN = process.env.KV_REST_API_TOKEN || process.env.UPSTASH_REDIS_REST_TOKEN || "";

// Reports are kept 13 months, then go on their own.
const KEEP_SECONDS = 400 * 24 * 3600;

function ready() {
  return Boolean(URL_ && TOKEN);
}

// Several commands in one request: [["RPUSH", key, value], …] → their results.
async function run(commands) {
  if (!ready()) throw new Error("no store");
  const answer = await fetch(URL_.replace(/\/$/, "") + "/pipeline", {
    method: "POST",
    headers: { Authorization: `Bearer ${TOKEN}`, "Content-Type": "application/json" },
    body: JSON.stringify(commands),
  });
  if (!answer.ok) throw new Error(`store ${answer.status}`);
  const results = await answer.json();
  return results.map((one) => {
    if (one && one.error) throw new Error(one.error);
    return one ? one.result : null;
  });
}

// "usage:2026-12": one list per month and kind.
function key(kind, month) {
  return `${kind === "diagnostic" ? "diag" : "usage"}:${month}`;
}

module.exports = { ready, run, key, KEEP_SECONDS };
