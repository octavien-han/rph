export const MINUTE = 60_000;
export const GRACE = 30_000;

export function stopIfIdle(session, now, idleMinutes) {
  if (session.end !== null) return session;
  const last = session.lastTap ?? session.start;
  return now - last >= idleMinutes * MINUTE
    ? { ...session, end: last + GRACE }
    : session;
}

export function dayStart(time) {
  const day = new Date(time);
  day.setHours(0, 0, 0, 0);
  return +day;
}

export function shiftDay(time, days) {
  const date = new Date(time);
  date.setDate(date.getDate() + days);
  return +date;
}

export function weekStart(time) {
  const today = dayStart(time);
  return shiftDay(today, -((new Date(today).getDay() + 6) % 7));
}

export function summarize(sessions, from, to, now = to) {
  let duration = 0;
  let count = 0;
  for (const session of sessions) {
    duration += Math.max(0, Math.min(to, session.end ?? now) - Math.max(from, session.start));
    for (const time of session.reels) {
      if (time >= from && time < to) count++;
    }
  }
  return { count, duration, rate: duration ? count * 3_600_000 / duration : null };
}

export function inferSessions(timestamps, idleMinutes) {
  const sessions = [];
  for (const time of [...new Set(timestamps)].sort((a, b) => a - b)) {
    const last = sessions.at(-1);
    if (!last || time - last.reels.at(-1) > idleMinutes * MINUTE) {
      sessions.push({ start: time, end: time + GRACE, reels: [time] });
    } else {
      last.reels.push(time);
      last.end = time + GRACE;
    }
  }
  return sessions;
}
