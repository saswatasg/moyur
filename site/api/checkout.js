// POST /api/checkout: someone on moyur.saswatasg.com/pay chose to pay for
// Moyur, at a price they picked. This asks Paddle for a checkout at that
// price and answers with what the page needs to open it.
//
// Paddle is the seller: it takes the card, sends the receipt and handles
// tax. Nothing is kept here: no database, no log of who paid, no cookies.
//
// Vercel settings (none of them are in any page or in the repository):
//   PADDLE_API_KEY       a server key with transaction.write
//   PADDLE_PRODUCT_ID    the Moyur product in Paddle's catalog (pro_…)
//   PADDLE_CLIENT_TOKEN  the client-side token Paddle.js starts with
//                        (test_… for the sandbox, live_… when live)
// With a test_ token everything goes to Paddle's sandbox, where no card is
// really charged.

const PRICES = require("./_pay.json");

const ORIGINS = ["https://moyur.saswatasg.com", "https://moyur.vercel.app"];
const SITE = "https://moyur.saswatasg.com";

// A few tries a minute from one address is plenty for a person.
const recent = new Map();
function tooMany(ip) {
  const now = Date.now();
  const times = (recent.get(ip) || []).filter((t) => now - t < 10 * 60 * 1000);
  times.push(now);
  recent.set(ip, times);
  if (recent.size > 5000) recent.clear();
  return times.length > 10;
}

function read(req) {
  const body = req.body;
  if (body && typeof body === "object") return body;
  if (typeof body === "string") { try { return JSON.parse(body); } catch { return {}; } }
  return {};
}

function no(res, status, error) {
  res.status(status).json({ ok: false, error });
}

module.exports = async function handler(req, res) {
  res.setHeader("Cache-Control", "no-store");
  if (req.method !== "POST") {
    res.setHeader("Allow", "POST");
    return no(res, 405, "post");
  }
  const origin = req.headers.origin;
  if (origin && !ORIGINS.includes(origin)) return no(res, 403, "origin");
  const ip = String(req.headers["x-forwarded-for"] || "").split(",")[0].trim() || "here";
  if (tooMany(ip)) return no(res, 429, "busy");

  const key = process.env.PADDLE_API_KEY, product = process.env.PADDLE_PRODUCT_ID, token = process.env.PADDLE_CLIENT_TOKEN;
  if (!key || !product || !token) return no(res, 503, "off");
  const sandbox = token.startsWith("test_");
  if (sandbox !== key.startsWith("pdl_sdbx_")) return no(res, 503, "off");

  // Whole dollars, between the least and the most the page offers.
  const amount = Number(read(req).amount);
  if (!Number.isInteger(amount) || amount < PRICES.least || amount > PRICES.most) return no(res, 400, "amount");

  let answer;
  try {
    const sent = await fetch(`https://${sandbox ? "sandbox-api" : "api"}.paddle.com/transactions`, {
      method: "POST",
      headers: { Authorization: `Bearer ${key}`, "Content-Type": "application/json" },
      body: JSON.stringify({
        items: [{
          quantity: 1,
          price: {
            product_id: product,
            name: "Moyur",
            description: "Pay what you want for Moyur",
            unit_price: { amount: String(amount * 100), currency_code: PRICES.currency },
            quantity: { minimum: 1, maximum: 1 },
          },
        }],
        currency_code: PRICES.currency,
        checkout: { url: `${SITE}/pay` },
      }),
      signal: AbortSignal.timeout(15000),
    });
    answer = await sent.json().catch(() => ({}));
    if (!sent.ok || !answer.data || !answer.data.id) {
      console.error("paddle said", sent.status, answer.error && answer.error.code);
      return no(res, 502, "paddle");
    }
  } catch (err) {
    console.error("paddle unreachable", err && err.name);
    return no(res, 502, "paddle");
  }
  res.status(200).json({ ok: true, transaction: answer.data.id, token, sandbox });
};
