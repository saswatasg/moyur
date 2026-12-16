// Passing reports on to PostHog, from this server only: Moyur never speaks
// to PostHog, so PostHog never sees anyone's internet address.
//
// Vercel settings (set by hand, in no page or repository):
//   POSTHOG_KEY  — the PostHog project's API key (phc_…), which can only send.
//   POSTHOG_HOST — where to send; https://eu.i.posthog.com unless set.
// Without POSTHOG_KEY nothing is sent anywhere and the reports stay here.

const KEY = process.env.POSTHOG_KEY || "";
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
      if (!answer.ok) ok = false;
    } catch {
      ok = false;
    } finally {
      clearTimeout(timer);
    }
  }
  return ok;
}

module.exports = { ready, send };
