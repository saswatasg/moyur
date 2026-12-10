// POST /api/feedback: a message from moyur.saswatasg.com/feedback, passed on
// to the inbox of the person who makes Moyur, through FormSubmit.
//
// The address is the Vercel project's FEEDBACK_TO setting, so it's in no
// page and in no repository. Nothing is kept here: no database, no log of
// what was written, no cookies. What goes on is only what the form showed:
// the kind, the message, a reply address if one was given, and the Moyur
// details the app filled in (which the writer could see and untick).
//
// Answers JSON to the page's own script, and a redirect to a plain page for
// a browser without JavaScript.
//
// FormSubmit can take a minute or more to answer, and still delivers what it
// was given when nobody waits for the answer: so after WAIT a message it
// hasn't refused counts as on its way. Only a refusal, or no connection at
// all, is told to the writer as not sent.

const WAIT = Number(process.env.FEEDBACK_WAIT_MS) || 20000;

const KINDS = {
  bug: "Something's wrong",
  idea: "An idea",
  site: "A site that doesn't work",
  other: "Something else",
};

const ORIGINS = ["https://moyur.saswatasg.com", "https://moyur.vercel.app"];
const SITE = "https://moyur.saswatasg.com";

// A few tries a minute from one address is plenty for a person; this lives
// as long as the function's instance does, which is enough to blunt a loop.
const recent = new Map();
function tooMany(ip) {
  const now = Date.now();
  const times = (recent.get(ip) || []).filter((t) => now - t < 10 * 60 * 1000);
  times.push(now);
  recent.set(ip, times);
  if (recent.size > 5000) recent.clear();
  return times.length > 5;
}

// One line of plain text: no control characters, at most `max` long.
function line(value, max) {
  if (typeof value !== "string") return "";
  return value.replace(/[\u0000-\u001f\u007f]+/g, " ").trim().slice(0, max);
}

function text(value, max) {
  if (typeof value !== "string") return "";
  return value.replace(/\r\n?/g, "\n").replace(/[\u0000-\u0008\u000b-\u001f\u007f]/g, "").trim().slice(0, max);
}

function read(req) {
  const body = req.body;
  if (body && typeof body === "object") return body;
  if (typeof body === "string") {
    try { return JSON.parse(body); } catch { return Object.fromEntries(new URLSearchParams(body)); }
  }
  return {};
}

function answer(req, res, status, word) {
  const wantsJSON = (req.headers.accept || "").includes("application/json");
  res.setHeader("Cache-Control", "no-store");
  if (wantsJSON) {
    res.status(status).json(status === 200 ? (word ? { ok: true, [word]: true } : { ok: true }) : { ok: false, error: word });
    return;
  }
  res.setHeader("Location", status === 200 ? "/feedback/sent" : `/feedback/not-sent?why=${word}`);
  res.status(303).end();
}

module.exports = async function handler(req, res) {
  if (req.method !== "POST") {
    res.setHeader("Allow", "POST");
    res.status(405).json({ ok: false, error: "post" });
    return;
  }
  const origin = req.headers.origin;
  if (origin && !ORIGINS.includes(origin)) return answer(req, res, 403, "origin");

  const form = read(req);
  // The field people never see: filled in, it's a robot. It's told all went
  // well, and nothing is sent.
  if (line(form.website, 200)) return answer(req, res, 200);

  const message = text(form.message, 5000);
  if (message.length < 3) return answer(req, res, 400, "empty");
  const email = line(form.email, 200);
  if (email && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) return answer(req, res, 400, "email");
  const kind = Object.hasOwn(KINDS, form.kind) ? form.kind : "other";
  const site = line(form.site, 200);
  const details = form.details === false || form.details === "off" ? {} : {
    Moyur: [line(form.version, 40), line(form.build, 40) && `build ${line(form.build, 40)}`].filter(Boolean).join(", "),
    macOS: line(form.os, 80),
    Shield: line(form.state, 80),
  };

  const ip = line((req.headers["x-forwarded-for"] || "").split(",")[0], 64) || "?";
  if (tooMany(ip)) return answer(req, res, 429, "many");

  const to = process.env.FEEDBACK_TO;
  if (!to) return answer(req, res, 503, "down");

  const fields = {
    _subject: `Moyur feedback: ${KINDS[kind]}${site ? ` (${site})` : ""}`,
    _template: "table",
    _captcha: "false",
    Kind: KINDS[kind],
    Message: message,
  };
  if (site) fields.Site = site;
  for (const [name, value] of Object.entries(details)) if (value) fields[name] = value;
  // FormSubmit makes a field called email the message's Reply-To.
  if (email) fields.email = email;

  try {
    const sent = await fetch(`https://formsubmit.co/ajax/${encodeURIComponent(to)}`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Accept: "application/json",
        "User-Agent": "Moyur feedback form (+https://moyur.saswatasg.com/feedback)",
        Origin: SITE,
        Referer: `${SITE}/feedback`,
      },
      body: JSON.stringify(fields),
      signal: AbortSignal.timeout(WAIT),
    });
    const raw = await sent.text().catch(() => "");
    let reply = {};
    try { reply = JSON.parse(raw); } catch {}
    if (sent.ok && String(reply.success) === "true") return answer(req, res, 200);
    // What FormSubmit answered, never what was written: its own words, or
    // the start of a page it put up instead.
    console.error(`feedback: FormSubmit said ${sent.status} (${sent.headers.get("content-type") || "?"}`
                  + `${sent.headers.get("cf-mitigated") ? ", " + sent.headers.get("cf-mitigated") : ""}): `
                  + line(String(reply.message || raw.replace(/<[^>]*>/g, " ")), 300));
    return answer(req, res, 502, "relay");
  } catch (error) {
    // Sent, and no word back yet: on its way.
    if (error && error.name === "TimeoutError") {
      console.log(`feedback: no answer from FormSubmit in ${WAIT / 1000} s; counted as on its way`);
      return answer(req, res, 200, "queued");
    }
    console.error("feedback: FormSubmit unreachable", line(String(error && error.message), 200));
    return answer(req, res, 502, "relay");
  }
};
