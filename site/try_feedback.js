// Runs api/feedback.js once on this Mac, with nothing sent anywhere: fetch
// is a stand-in that answers as FormSubmit does and records what it was given.
//
//   node site/try_feedback.js '<request as JSON>'
//     request: { method, headers, body, relay: "ok" | "activate" | "down" | "slow" | "refused" }
//   prints { status, headers, body, relayed } as JSON.
const request = JSON.parse(process.argv[2] || "{}");
process.env.FEEDBACK_TO = request.to === undefined ? "inbox@example.invalid" : request.to;
process.env.FEEDBACK_WAIT_MS = "300";
let relayed = null;
global.fetch = async (url, options) => {
  relayed = { url, headers: options.headers, fields: JSON.parse(options.body) };
  if (request.relay === "down") throw new TypeError("fetch failed");
  // Never answers: only the function's own wait ends it.
  if (request.relay === "slow") return new Promise((_, reject) => options.signal.addEventListener("abort", () => reject(options.signal.reason)));
  if (request.relay === "refused") return { ok: false, status: 500, headers: { get: () => "application/json" }, text: async () => '{"success":"false","message":"Server Error"}' };
  const reply = request.relay === "activate"
    ? { success: "false", message: "This form needs Activation." }
    : { success: "true", message: "The form was submitted successfully." };
  return { ok: true, status: 200, headers: { get: () => null }, text: async () => JSON.stringify(reply), json: async () => reply };
};
console.error = () => {};
console.log = ((log) => (...args) => { if (String(args[0]).startsWith("{")) log(...args); })(console.log);
const handler = require("./api/feedback.js");
const out = { status: 0, headers: {}, body: null };
const res = {
  setHeader(name, value) { out.headers[name.toLowerCase()] = value; },
  status(code) { out.status = code; return res; },
  json(body) { out.body = body; return res; },
  end() { return res; },
};
const req = { method: request.method || "POST", headers: request.headers || {}, body: request.body };
// AbortSignal.timeout's timer doesn't hold a script open; Vercel's server does.
const alive = setInterval(() => {}, 1000);
Promise.resolve(handler(req, res)).then(() => { clearInterval(alive); console.log(JSON.stringify({ ...out, relayed })); });
