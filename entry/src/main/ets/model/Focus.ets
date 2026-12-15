import { FocusState, localWeek } from './Planner';

export interface FocusSpan { from: number; to: number }

export interface FocusRun {
  started: number;
  remaining: number;
  planned: number;
  foregroundFrom: number;
  awayFrom: number;
  awayMs: number;
  interruptions: number;
  spans: FocusSpan[];
}

export interface FocusReport {
  started: number;
  ended: number;
  planned: number;
  focused: number;
  awayMs: number;
  interruptions: number;
  early: boolean;
  spans: FocusSpan[];
}

export interface FocusBook {
  auth: FocusState;
  active?: FocusRun;
  history: FocusReport[];
}

export function startRun(now: number, durationMs: number): FocusRun {
  return { started: now, planned: durationMs, remaining: durationMs, foregroundFrom: now,
    awayFrom: 0, awayMs: 0, interruptions: 0, spans: [] };
}

export function secondsLeft(run: FocusRun, now: number): number {
  const elapsed = run.foregroundFrom > 0 ? Math.max(0, now - run.foregroundFrom) : 0;
  return Math.max(0, Math.ceil((run.remaining - elapsed) / 1000));
}

export function checkpoint(run: FocusRun, now: number, pause: boolean): FocusRun {
  if (!run.foregroundFrom) return run;
  const elapsed = Math.min(run.remaining, Math.max(0, now - run.foregroundFrom));
  const remaining = run.remaining - elapsed;
  const spans = run.spans.slice();
  const last = spans[spans.length - 1];
  const end = run.foregroundFrom + elapsed;
  if (elapsed > 0) {
    if (last && last.to === run.foregroundFrom) spans[spans.length - 1] = { from: last.from, to: end };
    else spans.push({ from: run.foregroundFrom, to: end });
  }
  const interrupted = pause && remaining > 0;
  return { started: run.started, planned: run.planned, remaining: remaining, spans: spans,
    foregroundFrom: interrupted ? 0 : end, awayFrom: interrupted ? end : 0,
    awayMs: run.awayMs, interruptions: run.interruptions + (interrupted ? 1 : 0) };
}

export function resumeRun(run: FocusRun, now: number): FocusRun {
  if (run.foregroundFrom || !run.remaining) return run;
  return { started: run.started, planned: run.planned, remaining: run.remaining,
    foregroundFrom: now, awayFrom: 0, awayMs: run.awayMs + Math.max(0, now - run.awayFrom),
    interruptions: run.interruptions, spans: run.spans };
}

export function recoverRun(run: FocusRun, now: number, visible: boolean): FocusRun {
  const paused = run.foregroundFrom ? checkpoint(run, run.foregroundFrom, true) : run;
  return visible ? resumeRun(paused, now) : paused;
}

export function makeReport(run: FocusRun, now: number, early: boolean): FocusReport {
  const completed = checkpoint(run, now, false);
  return { started: run.started, ended: early ? now : completed.foregroundFrom,
    planned: run.planned, focused: run.planned - completed.remaining,
    awayMs: run.awayMs + (run.awayFrom ? Math.max(0, now - run.awayFrom) : 0),
    interruptions: run.interruptions, early: early, spans: completed.spans };
}

export function periodStart(now: number, period: string): number {
  if (period === '本周') return localWeek(now);
  const date = new Date(now);
  date.setHours(0, 0, 0, 0);
  if (period === '本月') date.setDate(1);
  return date.getTime();
}

export function focusTotal(history: FocusReport[], from: number, to: number): number {
  let total = 0;
  for (const report of history) {
    for (const span of report.spans) total += Math.max(0, Math.min(span.to, to) - Math.max(span.from, from));
  }
  return total;
}

export function formatFocused(ms: number): string {
  const seconds = Math.floor(ms / 1000);
  return Math.floor(seconds / 3600) + ' 小时 ' + Math.floor(seconds / 60) % 60 + ' 分 ' + seconds % 60 + ' 秒';
}
