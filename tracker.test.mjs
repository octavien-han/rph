import test from "node:test";
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import JSZip from "./jszip.min.js";
import { dayStart, GRACE, inferSessions, shiftDay, stopIfIdle, summarize, weekStart } from "./stats.mjs";
import { parseWatchTimestamps, readInstagramFiles } from "./instagram.mjs";

test("splits session time and timestamped reels at local midnight", () => {
  const midnight = +new Date(2026, 4, 11);
  const sessions = [{ start: midnight - 60_000, end: midnight + 30_000, reels: [midnight - 1, midnight] }];
  assert.deepEqual(summarize(sessions, shiftDay(midnight, -1), midnight), { count: 1, duration: 60_000, rate: 60 });
  assert.deepEqual(summarize(sessions, midnight, shiftDay(midnight, 1)), { count: 1, duration: 30_000, rate: 120 });
  assert.equal(weekStart(shiftDay(midnight, 6)), midnight);
  assert.equal(weekStart(shiftDay(midnight, 7)), shiftDay(midnight, 7));
  assert.equal(dayStart(midnight + 50_000), midnight);
});

test("a skipped midnight does not shift adjacent days or the week start", () => {
  const result = spawnSync(process.execPath, ["--input-type=module", "-e", `
    import assert from "node:assert/strict";
    import { dayStart, shiftDay, weekStart } from "./stats.mjs";
    const sunday = dayStart(+new Date(2024, 8, 8, 12));
    const monday = +new Date(2024, 8, 9);
    assert.equal(new Date(sunday).getHours(), 1);
    assert.equal(shiftDay(sunday, 1), monday);
    assert.equal(shiftDay(monday, -1), sunday);
    assert.equal(monday - sunday, 23 * 3_600_000);
    assert.equal(weekStart(sunday), +new Date(2024, 8, 2));
  `], { cwd: new URL(".", import.meta.url), env: { ...process.env, TZ: "America/Santiago" }, encoding: "utf8" });
  assert.equal(result.status, 0, result.stderr);
});

test("calculates the rolling rate using only tracked time inside the window", () => {
  const now = 15 * 60_000;
  const session = { start: 3 * 60_000, end: null, reels: [4 * 60_000, 6 * 60_000, 12 * 60_000] };
  assert.deepEqual(summarize([session], now - 10 * 60_000, now + 1, now), { count: 2, duration: 600_000, rate: 12 });
});

test("idle sessions retroactively end at the last input plus grace", () => {
  const session = { start: 1_000, end: null, reels: [5_000], lastTap: 5_000 };
  assert.equal(stopIfIdle(session, 604_999, 10), session);
  assert.deepEqual(stopIfIdle(session, 605_000, 10), { ...session, end: 5_000 + GRACE });
  assert.equal(stopIfIdle({ start: 1_000, end: null, reels: [] }, 601_000, 10).end, 1_000 + GRACE);
});

test("parses nested watch timestamps, discarding duplicates and invalid values", () => {
  const seconds = 1_700_000_000;
  const exportData = { impressions_history_videos_watched: [
    { string_map_data: { Time: { timestamp: String(seconds) }, Author: { value: "creator" } } },
    { timestamp: seconds - 60 },
    { timestamp: seconds },
    { timestamp: seconds * 1000 },
    { timestamp: "nope" },
  ] };
  assert.deepEqual(parseWatchTimestamps(exportData), [(seconds - 60) * 1000, seconds * 1000]);
});

test("reads only watch history from loose JSON and ZIP entries", async () => {
  const zip = new JSZip();
  zip.file("your_instagram_activity/posts_viewed_1.json", '[{"timestamp": 1700000000}, {"timestamp": 1700000001}]');
  zip.file("ads_information/ads_and_topics/videos_watched.json", '[{"timestamp": 1700000002}]');
  zip.file("messages/message_1.json", '[{"timestamp": 1700000003}]');
  const bytes = await zip.generateAsync({ type: "arraybuffer", compression: "DEFLATE" });
  const fixture = await readInstagramFiles([
    { name: "videos_watched.json", text: async () => '[{"timestamp": 1700000000}]' },
    { name: "archive.zip", arrayBuffer: async () => bytes },
    { name: "POSTS_VIEWED_2.JSON", text: async () => '[{"timestamp": 1700000004}]' },
    { name: "liked_posts.json", text: async () => '[{"timestamp": 1700000005}]' },
    { name: "videos_watched_3.json", text: async () => '{' },
  ], (archive) => JSZip.loadAsync(archive));
  assert.deepEqual(fixture, { timestamps: [1700000000000, 1700000001000, 1700000002000, 1700000004000], skipped: 2 });
});

test("infers sessions across short gaps and estimates isolated view time", () => {
  const start = 1_700_000_000_000;
  const next = start + 600_000;
  const last = next + 600_001;
  assert.deepEqual(inferSessions([last, next, start, next], 10), [
    { start, end: next + GRACE, reels: [start, next] },
    { start: last, end: last + GRACE, reels: [last] },
  ]);
});
