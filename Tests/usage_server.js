// A stand-in for moyur.saswatasg.com's usage functions, for
// Tests/usage_reports.py: site/api/usage.js and stats.js run as Vercel would
// run them, over a Redis of their own in memory (the REST pipeline Upstash
// speaks). Started with a port; prints "ready" when it listens.
//
//   node Tests/usage_server.js 8790

const http = require("http");
const path = require("path");

const port = Number(process.argv[2] || 8790);
process.env.KV_REST_API_URL = `http://127.0.0.1:${port}/redis`;
process.env.KV_REST_API_TOKEN = "test-only";
process.env.STATS_PASSWORD = process.env.STATS_PASSWORD || "probe";

const site = path.join(__dirname, "..", "site", "api");
const usage = require(path.join(site, "usage.js"));
const stats = require(path.join(site, "stats.js"));

const lists = new Map();
const seen = []; // every request to /api/usage: headers kept here only, to check nothing else is.

function redis(commands) {
  return commands.map(([verb, key, ...rest]) => {
    if (verb === "RPUSH") {
      const list = lists.get(key) || [];
      list.push(...rest);
      lists.set(key, list);
      return { result: list.length };
    }
    if (verb === "EXPIRE") return { result: 1 };
    if (verb === "LRANGE") return { result: lists.get(key) || [] };
    return { error: `unknown ${verb}` };
  });
}

function vercel(res) {
  res.status = (code) => { res.statusCode = code; return res; };
  res.json = (value) => { res.setHeader("Content-Type", "application/json"); res.end(JSON.stringify(value)); return res; };
  res.send = (value) => { res.end(typeof value === "string" ? value : JSON.stringify(value)); return res; };
  return res;
}

http.createServer((req, res) => {
  let body = "";
  req.on("data", (chunk) => { body += chunk; });
  req.on("end", async () => {
    const url = new URL(req.url, `http://127.0.0.1:${port}`);
    if (url.pathname === "/redis/pipeline") {
      res.setHeader("Content-Type", "application/json");
      return res.end(JSON.stringify(redis(JSON.parse(body))));
    }
    if (url.pathname === "/lists") {
      res.setHeader("Content-Type", "application/json");
      return res.end(JSON.stringify({ lists: Object.fromEntries(lists), requests: seen.length }));
    }
    vercel(res);
    if (url.pathname === "/api/usage") {
      seen.push(req.headers);
      try { req.body = JSON.parse(body); } catch { req.body = body; }
      return usage(req, res);
    }
    if (url.pathname === "/api/stats") return stats(req, res);
    res.statusCode = 404;
    res.end();
  });
}).listen(port, "127.0.0.1", () => console.log("ready"));
