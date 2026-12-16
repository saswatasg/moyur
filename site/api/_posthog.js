// Passing reports on to PostHog, from this server only: Moyur never speaks
// to PostHog, so PostHog never sees anyone's internet address.
//
// Vercel settings (set by hand, in no page or repository):
//   POSTHOG_KEY  — the PostHog project's API key (phc_…), which can only send.
//   POSTHOG_HOST — where to send; https://eu.i.posthog.com unless set.
// Without POSTHOG_KEY nothing is sent anywhere and the reports stay here.

// Trimmed: a key pasted with a space or a line break around it still works.
const KEY = (process.env.POSTHOG_KEY || "").trim();
const HOST = (process.env.POSTHOG_HOST || "https://eu.i.posthog.com").replace(/\/$/, "");

function ready() {
  return Boolean(KEY);
}

// Sends events in batches of 500; true when every batch was taken.
async function send(events, { timeoutMs = 8000 } = {}) {
  if (!ready() || !events.length) return ready();
  let ok = true;
  for (let i = 0; i < events.length; i += 500) {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), timeoutMs);
    try {
      const answer = await fetch(`${HOST}/batch/`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ api_key: KEY, historical_migration: false, batch: events.slice(i, i + 500) }),
        signal: controller.signal,
      });
      if (!answer.ok) {
        ok = false;
        console.error(`posthog batch: ${answer.status} ${(await answer.text()).slice(0, 200)}`);
      }
    } catch (error) {
      ok = false;
      console.error(`posthog batch: ${error && error.name}`);
    } finally {
      clearTimeout(timer);
    }
  }
  return ok;
}

// Whether PostHog takes the key: its /batch/ says "Ok" to any key, its
// flags endpoint refuses a wrong one. The key itself is never shown.
async function check() {
  if (!ready()) return { ok: false, said: "POSTHOG_KEY isn't set" };
  try {
    const answer = await fetch(`${HOST}/flags/?v=2`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ api_key: KEY, distinct_id: "moyur-server-check" }),
    });
    if (answer.ok) return { ok: true, said: `PostHog at ${HOST} takes the key (${KEY.length} characters, starts phc_: ${KEY.startsWith("phc_")})` };
    return { ok: false, said: `PostHog at ${HOST} refuses the key: ${answer.status} (${KEY.length} characters, starts phc_: ${KEY.startsWith("phc_")}, spaces around it: ${KEY !== KEY.trim()})` };
  } catch (error) {
    return { ok: false, said: `PostHog at ${HOST} didn't answer: ${error && error.name}` };
  }
}

module.exports = { ready, send, check };
