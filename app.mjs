import { dayStart, GRACE, inferSessions, MINUTE, shiftDay, stopIfIdle, summarize, weekStart } from "./stats.mjs";
import { readInstagramFiles } from "./instagram.mjs";

const KEY = "reel-pace-v1";
const DEFAULTS = { idle: 10, manual: [], imported: [], source: "instagram" };
const $ = (id) => document.getElementById(id);
const rates = new Intl.NumberFormat(undefined, { maximumFractionDigits: 1 });
const dates = new Intl.DateTimeFormat(undefined, { weekday: "short", month: "short", day: "numeric" });
let state = { ...DEFAULTS };
let savedSnapshot = null;
let imported = [];
let wasIdle = false;

function syncStorage() {
  try {
    const snapshot = localStorage.getItem(KEY);
    if (snapshot === savedSnapshot) return false;
    state = { ...DEFAULTS, ...JSON.parse(snapshot) };
    savedSnapshot = snapshot;
    $("idle").value = state.idle;
    $("source").value = state.source;
    wasIdle = Boolean(state.manual.at(-1)?.autoStopped);
    refreshImports();
    $("storage-status").textContent = "";
    return true;
  } catch {
    $("storage-status").textContent = "Saved data could not be loaded.";
    return false;
  }
}

function save() {
  try {
    const snapshot = JSON.stringify(state);
    localStorage.setItem(KEY, snapshot);
    savedSnapshot = snapshot;
    $("storage-status").textContent = "";
  } catch {
    $("storage-status").textContent = "Could not save on this device. Export your data before closing.";
  }
}

function refreshImports() {
  imported = inferSessions(state.imported, state.idle);
}

function labelRate(rate) {
  return rate === null ? "—" : rates.format(rate);
}

function labelDuration(ms) {
  const seconds = Math.floor(ms / 1000);
  const hours = Math.floor(seconds / 3600);
  const minutes = Math.floor(seconds / 60) % 60;
  if (hours) return `${hours}h ${minutes}m`;
  if (minutes) return `${minutes}m ${seconds % 60}s`;
  return `${seconds}s`;
}

function labelDetail({ count, duration }, isImport = false) {
  const unit = isImport ? "view" : "reel";
  return `${count} ${unit}${count === 1 ? "" : "s"} · ${labelDuration(duration)}`;
}

function active() {
  const session = state.manual.at(-1);
  return session?.end === null ? session : null;
}

function expire(now) {
  const session = active();
  if (!session) return;
  const updated = stopIfIdle(session, now, state.idle);
  if (updated !== session) {
    state.manual[state.manual.length - 1] = { ...updated, autoStopped: true };
    wasIdle = true;
    save();
  }
}

function paintStats(now) {
  const today = dayStart(now);
  const isImport = state.source === "instagram";
  const sessions = isImport ? imported : state.manual;
  const end = now + 1;
  for (const [id, from] of [["today", today], ["week", weekStart(now)]]) {
    const stats = summarize(sessions, from, end, now);
    $(`${id}-rate`).textContent = labelRate(stats.rate);
    $(`${id}-detail`).textContent = labelDetail(stats, isImport);
  }
  $("source-note").textContent = isImport
    ? "Estimated from video and post views, including possible ads and non-reels."
    : "Totals from your manual sessions.";
  $("history-source").textContent = isImport ? "Instagram import" : "Manual";
  for (let i = 0; i < 7; i++) {
    const from = shiftDay(today, -i);
    const stats = summarize(sessions, from, i ? shiftDay(from, 1) : end, now);
    const [date, rate, detail] = history[i].children;
    const day = new Date(from);
    date.dateTime = [day.getFullYear(), day.getMonth() + 1, day.getDate()].map((part) => String(part).padStart(2, "0")).join("-");
    date.textContent = i ? dates.format(from) : "Today";
    rate.textContent = stats.rate === null ? "—" : `${labelRate(stats.rate)} RPH`;
    detail.textContent = labelDetail(stats, isImport);
  }
}

function render(now = Date.now(), refresh = true) {
  const before = active();
  if (before && stopIfIdle(before, now, state.idle) !== before && syncStorage()) refresh = true;
  expire(now);
  const session = active();
  const current = session ? summarize([session], session.start, now + 1, now) : { count: 0, duration: 0, rate: null };
  const rolling = summarize(state.manual, now - 10 * MINUTE, now + 1, now);
  $("current-rate").textContent = labelRate(current.rate);
  $("session-detail").textContent = `${labelDetail(current)} watched`;
  $("rolling-rate").textContent = rolling.rate === null ? "—" : `${labelRate(rolling.rate)} RPH`;
  $("session-state").textContent = session ? "Tracking" : "Idle";
  $("session-state").classList.toggle("active", Boolean(session));
  $("toggle").textContent = session ? "Stop session" : "Start session";
  $("add").disabled = !session;
  $("undo").disabled = !state.manual.some((item) => item.reels.length);
  const note = session ? "Tap +1 for each reel you watch." : wasIdle
    ? "Session auto-stopped after inactivity."
    : "Start a session to tally reels as you watch.";
  if ($("session-note").textContent !== note) $("session-note").textContent = note;
  if (refresh || dayStart(now) !== lastPaintDay || state.source === "manual") {
    paintStats(now);
    lastPaintDay = dayStart(now);
  }
}

const history = Array.from({ length: 7 }, () => {
  const row = document.createElement("li");
  const detail = document.createElement("span");
  detail.className = "muted";
  row.append(document.createElement("time"), document.createElement("strong"), detail);
  return row;
});
$("history-list").append(...history);
let lastPaintDay;

$("toggle").addEventListener("click", () => {
  syncStorage();
  const now = Date.now();
  expire(now);
  const session = active();
  if (session) session.end = now;
  else state.manual = [...state.manual, { start: now, end: null, reels: [] }];
  wasIdle = false;
  save();
  render(now);
});

$("add").addEventListener("click", () => {
  syncStorage();
  const now = Date.now();
  expire(now);
  const session = active();
  if (session) {
    session.reels.push(now);
    session.lastTap = now;
    save();
    navigator.vibrate?.(18);
  }
  render(now);
});

$("undo").addEventListener("click", () => {
  syncStorage();
  const now = Date.now();
  expire(now);
  const session = state.manual.findLast((item) => item.reels.length);
  if (session) {
    session.reels.pop();
    session.lastTap = session.reels.at(-1) ?? null;
    if (session.autoStopped) session.end = (session.lastTap ?? session.start) + GRACE;
    save();
  }
  render(now);
});

$("source").addEventListener("change", (event) => {
  const source = event.target.value;
  syncStorage();
  state.source = event.target.value = source;
  save();
  render();
});

$("idle").addEventListener("change", (event) => {
  const input = event.target;
  const idle = input.validity.valid ? input.valueAsNumber : NaN;
  const changed = syncStorage();
  if (!Number.isFinite(idle)) {
    input.value = state.idle;
    if (changed) render();
    return;
  }
  state.idle = input.value = idle;
  refreshImports();
  save();
  render();
});

$("instagram-files").addEventListener("change", async (event) => {
  const input = event.target;
  if (!input.files.length) return;
  input.disabled = true;
  $("reset").disabled = true;
  $("import-status").textContent = "Reading watch history…";
  try {
    const { timestamps, skipped } = await readInstagramFiles(input.files, (bytes) => window.JSZip.loadAsync(bytes));
    if (!timestamps.length) {
      $("import-status").textContent = "No watch history found. Choose an Instagram JSON export containing videos_watched or posts_viewed.";
      return;
    }
    syncStorage();
    const before = state.imported.length;
    state.imported = [...new Set([...state.imported, ...timestamps])].sort((a, b) => a - b);
    state.source = $("source").value = "instagram";
    refreshImports();
    save();
    const added = state.imported.length - before;
    $("import-status").textContent = `${added ? `Imported ${added} new view${added === 1 ? "" : "s"}.` : "No new views; duplicates ignored."} ${skipped ? `Skipped ${skipped} file(s) without readable watch history.` : ""}`.trim();
    render();
  } finally {
    input.value = "";
    input.disabled = false;
    $("reset").disabled = false;
  }
});

$("export").addEventListener("click", () => {
  syncStorage();
  expire(Date.now());
  const url = URL.createObjectURL(new Blob([JSON.stringify({ version: 1, ...state }, null, 2)], { type: "application/json" }));
  const link = document.createElement("a");
  link.href = url;
  link.download = "reel-pace-data.json";
  link.click();
  setTimeout(() => URL.revokeObjectURL(url), MINUTE);
  render();
});

$("reset").addEventListener("click", () => {
  if (!window.confirm("Delete all watch history and manual sessions saved on this device?")) return;
  state = { ...DEFAULTS };
  $("idle").value = state.idle;
  $("source").value = state.source;
  $("import-status").textContent = "";
  wasIdle = false;
  refreshImports();
  save();
  render();
});

syncStorage();
render();
setInterval(() => render(Date.now(), false), 1000);
window.addEventListener("storage", (event) => {
  if ((event.key === KEY || event.key === null) && event.storageArea === localStorage && syncStorage()) render();
});
document.addEventListener("visibilitychange", () => {
  if (!document.hidden) {
    syncStorage();
    render();
  }
});
if ("serviceWorker" in navigator) navigator.serviceWorker.register("./sw.js").catch(console.error);
