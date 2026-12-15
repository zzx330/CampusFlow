import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';

function moduleUrl(source) {
  return 'data:text/javascript;base64,' + Buffer.from(stripTypeScriptTypes(source)).toString('base64');
}
const model = new URL('../entry/src/main/ets/model/', import.meta.url);
const planner = moduleUrl(readFileSync(new URL('Planner.ets', model), 'utf8'));
const focus = readFileSync(new URL('Focus.ets', model), 'utf8')
  .replace('import { FocusState, localWeek }', 'import { localWeek }')
  .replace("'./Planner'", JSON.stringify(planner));
const { startRun, checkpoint, resumeRun, recoverRun, makeReport, focusTotal, periodStart, secondsLeft } =
  await import(moduleUrl(focus));

const t = new Date(2026, 10, 30, 23, 59, 50).getTime();
const midnight = new Date(2026, 11, 1).getTime();
const paused = checkpoint(startRun(t, 20_000), t + 6_000, true);
assert.equal(secondsLeft(paused, t + 16_000), 14);
const resumed = resumeRun(paused, t + 16_000);
const complete = makeReport(resumed, t + 34_000, false);
assert.equal(complete.focused, 20_000);
assert.equal(complete.ended, t + 30_000);
assert.equal(complete.awayMs, 10_000);
assert.equal(complete.interruptions, 1);
assert.equal(focusTotal([complete], periodStart(midnight + 1, '今天'), t + 34_000), 14_000);
assert.equal(focusTotal([complete], periodStart(midnight + 1, '本周'), t + 34_000), 20_000);
assert.equal(focusTotal([complete], periodStart(midnight + 1, '本月'), t + 34_000), 14_000);
const early = makeReport(resumed, t + 18_000, true);
assert.equal(early.focused, 8_000);
assert.equal(early.early, true);
const saved = checkpoint(startRun(t, 60_000), t + 5_000, false);
const reopened = recoverRun(JSON.parse(JSON.stringify(saved)), t + 40_000, true);
assert.equal(secondsLeft(reopened, t + 40_000), 55);
assert.equal(reopened.awayMs, 35_000);
assert.equal(reopened.interruptions, 1);
console.log('13 focus assertions passed');