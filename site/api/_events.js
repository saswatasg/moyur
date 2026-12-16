// One stored report as flat events: what goes to PostHog, and what the
// dashboard's CSV downloads are made of, so both read the same.
//
// A weekly report becomes one "weekly report" event with the Mac, its setup
// and the week's activity as properties, plus one event per feature used,
// command run, problem, agent step, setting changed, extension and device.
// A crash report becomes one event per crash, hang or exception in it.
//
// Every event carries the report's day (midnight UTC at its start, never the
// time it came, and never ahead of now, which PostHog's views leave out),
// the month's random identifier, and a UUID made from the report itself, so
// sending the same report twice is the same event twice, which PostHog keeps
// once.

const crypto = require("crypto");

// A crash's likely place: the first frame of Moyur's own in the stack the
// crash is told against, else the first frame at all.
function signature(kind, item) {
  const meta = item.diagnosticMetaData || {};
  const head = [kind.replace(/Diagnostics$/, ""), meta.exceptionType !== undefined ? `exc ${meta.exceptionType}` : "",
    meta.signal !== undefined ? `sig ${meta.signal}` : ""].filter(Boolean).join(" · ");
  const stacks = (item.callStackTree && item.callStackTree.callStacks) || [];
  const stack = stacks.find((s) => s.threadAttributed) || stacks[0];
  let first = null;
  let own = null;
  const walk = (frames) => {
    for (const frame of frames || []) {
      if (!first) first = frame;
      if (!own && /moyur/i.test(frame.binaryName || "")) own = frame;
      if (own) return;
      walk(frame.subFrames);
      if (own) return;
    }
  };
  walk(stack && stack.callStackRootFrames);
  const frame = own || first;
  const where = frame ? `${frame.binaryName || "?"}+0x${Number(frame.offsetIntoBinaryTextSegment || 0).toString(16)}` : "no stack";
  return `${head} — ${where}`;
}

const DIAGNOSTIC_KINDS = {
  crashDiagnostics: "crash",
  hangDiagnostics: "hang",
  cpuExceptionDiagnostics: "cpu exception",
  diskWriteExceptionDiagnostics: "disk writes exception",
  appLaunchDiagnostics: "slow launch",
};

function uuidFrom(text) {
  const hex = crypto.createHash("sha256").update(text).digest("hex");
  // Shaped as a version 4 UUID, as PostHog expects one.
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-4${hex.slice(13, 16)}-${((parseInt(hex[16], 16) & 3) | 8).toString(16)}${hex.slice(17, 20)}-${hex.slice(20, 32)}`;
}

function get(object, path) {
  return path.split(".").reduce((at, part) => (at && typeof at === "object" ? at[part] : undefined), object);
}

// "1,234.5 ms" → 1234.5; a number stays one.
function number(value) {
  if (typeof value === "number") return Number.isFinite(value) ? value : null;
  if (typeof value !== "string") return null;
  const match = value.replace(/,/g, "").match(/^\s*(-?\d+(?:\.\d+)?)/);
  return match ? Number(match[1]) : null;
}

// MetricKit's daily figures: every number in it, by its path, histograms
// left out (they are lists of buckets).
function metricProperties(payload) {
  const out = {};
  const walk = (value, path) => {
    if (Object.keys(out).length >= 120) return;
    if (Array.isArray(value)) return;
    if (value && typeof value === "object") {
      for (const [key, inner] of Object.entries(value)) {
        if (/histogram/i.test(key) || key === "metaData" || key === "signpostMetrics") continue;
        walk(inner, path ? `${path}.${key}` : key);
      }
      return;
    }
    const n = number(value);
    if (n !== null && path) out[`metric.${path}`] = n;
  };
  walk(payload, "");
  return out;
}

// What every event of a report carries, to break anything down by.
function common(report) {
  return {
    $process_person_profile: false,
    $geoip_disable: true,
    $lib: "moyur-reports",
    schema: report.schema,
    report_day: report.day,
    moyur_version: get(report, "moyur.version"),
    moyur_build: get(report, "moyur.build"),
    arch: get(report, "moyur.arch"),
    macos: report.macos,
    country: report.country || "unknown",
    install_month: get(report, "install.month"),
  };
}

function eventsFor(report) {
  if (!report || typeof report !== "object" || !report.id || !report.day) return [];
  const base = common(report);
  const seed = JSON.stringify(report);
  let n = 0;
  const timestamp = `${report.day}T00:00:00Z`;
  const events = [];
  const add = (event, properties) => {
    events.push({ event, distinct_id: report.id, timestamp, uuid: uuidFrom(`${seed}#${n++}`), properties: { ...base, ...properties } });
  };

  if (report.kind === "diagnostic") {
    const body = report.report || {};
    for (const [key, name] of Object.entries(DIAGNOSTIC_KINDS)) {
      for (const item of body[key] || []) {
        const meta = item.diagnosticMetaData || {};
        add(name, {
          signature: signature(key, item),
          exception_type: meta.exceptionType ?? null,
          exception_code: meta.exceptionCode ?? null,
          signal: meta.signal ?? null,
          termination_reason: typeof meta.terminationReason === "string" ? meta.terminationReason.slice(0, 120) : null,
          hang_duration: number(meta.hangDuration),
        });
      }
    }
    return events;
  }

  // The weekly report itself.
  const flat = {};
  const put = (prefix, object) => {
    for (const [key, value] of Object.entries(object || {})) {
      if (value === null || ["string", "number", "boolean"].includes(typeof value)) flat[`${prefix}${key}`] = value;
      else if (Array.isArray(value) && value.every((v) => typeof v === "string")) flat[`${prefix}${key}`] = value;
    }
  };
  put("moyur.", { language: get(report, "moyur.language") });
  put("mac.", report.mac);
  put("tabs.", report.tabs);
  put("layout.", report.layout);
  put("feature.", report.features);
  put("device.", { mode: get(report, "devices.mode") });
  put("install.", report.install);
  put("activity.", report.activity);
  put("accessibility.", report.accessibility);
  flat.days_open = report.days;
  flat.extensions_from_store = Array.isArray(report.extensions) ? report.extensions.length : null;
  add("weekly report", flat);

  // What was used, and how often.
  for (const [name, raw] of Object.entries(report.use || {})) {
    const count = Number(raw) || 0;
    if (name.startsWith("command.")) add("command run", { command: name.slice(8), count });
    else if (name.startsWith("error.webContent.")) add("problem", { area: "page", code: name.slice(17), count });
    else if (name.startsWith("problem.")) {
      const [, area, ...code] = name.split(".");
      add("problem", { area, code: code.join("."), count });
    } else if (name.startsWith("agent.tool.")) add("agent step", { tool: name.slice(11), count });
    else if (name.startsWith("agent.ask.")) add("agent asked", { kind: name.slice(10), count });
    else if (name.startsWith("agent.answer.")) add("agent answered", { answer: name.slice(13), count });
    else add("feature used", { feature: name, count });
  }
  for (const [kind, raw] of Object.entries(report.agents || {})) add("agent connected", { kind, count: Number(raw) || 0 });
  for (const [setting, value] of Object.entries(report.settings || {})) add("setting changed", { setting, value: String(value) });
  for (const id of Array.isArray(report.extensions) ? report.extensions : []) add("extension installed", { store_id: id });
  for (const device of Array.isArray(get(report, "devices.last")) ? get(report, "devices.last") : []) add("device shown", { device });
  for (const payload of Array.isArray(report.metrics) ? report.metrics : []) add("daily metrics", metricProperties(payload));
  return events;
}

module.exports = { eventsFor, signature, DIAGNOSTIC_KINDS };
