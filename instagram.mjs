const watchFile = /(?:^|\/)(?:videos_watched|posts_viewed)(?:_\d+)?\.json$/i;

export function parseWatchTimestamps(data) {
  const timestamps = new Set();
  const pending = [data];
  while (pending.length) {
    const node = pending.pop();
    if (!node || typeof node !== "object") continue;
    for (const [key, value] of Object.entries(node)) {
      if (value && typeof value === "object") pending.push(value);
      if (key.toLowerCase() !== "timestamp") continue;
      const seconds = typeof value === "number" || (typeof value === "string" && /^\d+(?:\.\d+)?$/.test(value.trim()))
        ? Number(value)
        : NaN;
      const time = Math.round(seconds * 1000);
      if (Number.isSafeInteger(time) && time > 0 && seconds < 10_000_000_000) timestamps.add(time);
    }
  }
  return [...timestamps].sort((a, b) => a - b);
}

export async function readInstagramFiles(files, openZip) {
  const timestamps = new Set();
  let skipped = 0;
  const addJSON = (text) => {
    try {
      const parsed = parseWatchTimestamps(JSON.parse(text));
      if (!parsed.length) skipped++;
      for (const time of parsed) timestamps.add(time);
    } catch {
      skipped++;
    }
  };
  for (const file of files) {
    try {
      if (/\.zip$/i.test(file.name)) {
        const zip = await openZip(await file.arrayBuffer());
        const entries = Object.values(zip.files).filter((entry) => !entry.dir && watchFile.test(entry.name));
        if (!entries.length) skipped++;
        for (const entry of entries) {
          try {
            addJSON(await entry.async("string"));
          } catch {
            skipped++;
          }
        }
      } else if (/\.json$/i.test(file.name)) {
        addJSON(await file.text());
      } else {
        skipped++;
      }
    } catch {
      skipped++;
    }
  }
  return { timestamps: [...timestamps].sort((a, b) => a - b), skipped };
}
