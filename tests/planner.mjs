import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';

const source = readFileSync(new URL('../entry/src/main/ets/model/Planner.ets', import.meta.url), 'utf8');
const { grid, rows, plans, parse } = await import('data:text/javascript;base64,' +
  Buffer.from(stripTypeScriptTypes(source, { mode: 'strip' })).toString('base64'));
let count = 0;
function check(name, fn) {
  fn();
  console.log('PASS ' + name);
  count++;
}
function line(x, y, value) { return { x: x / 926, y: y / 2048, value }; }
check('Original-image manual OCR coordinates', () => {
  const courses = grid([
    line(630, 555, '计算机'), line(630, 586, '网络实'), line(608, 618, '验'),
    line(631, 662, '公共实'), line(169, 831, '数值计'), line(169, 863, '算方法'),
    line(398, 1108, '操作系'), line(401, 1138, '统原理'),
    line(862, 1248, '国家安'), line(865, 1277, '全教育')
  ]);
  assert.deepEqual(courses.map(c => [c.day,c.minute,c.title]), [
    [1,610,'数值计算方法'], [3,860,'操作系统原理'], [5,480,'计算机网络实验'], [7,915,'国家安全教育']
  ]);
});
const now = new Date(2026,10,23,0,0).getTime();
check('First course per half and bedtime', () => {
  const items = plans(rows('1 08:00 甲\n1 09:00 乙\n1 14:20 丙\n1 16:30 丁\n5 08:00 戊'), now, 30, 1350);
  assert.equal(items.filter(p => new Date(p.at).getDate() === 23).length, 2);
  assert.equal(items[0].content,'08:00 甲');
  assert.equal(new Date(items[0].at).getHours(),7);
  assert.equal(items[1].content,'14:20 丙');
  assert.equal(new Date(items.find(p => p.title.includes('准备休息') && p.content.includes('08:00 戊')).at).getDate(),26);
});
check('Past morning does not promote later course', () => {
  const later = new Date(2026,10,23,8,15).getTime();
  const result = plans(rows('1 08:00 甲\n1 10:00 乙'),later,0,1350);
  assert.equal(result.some(p => p.content.includes('乙')), false);
});
check('Natural language and reminder lead', () => {
  const task = parse('明天下午3点 交实验报告 提前30分钟',now);
  assert.equal(task.title,'交实验报告');
  assert.equal(task.at,new Date(2026,10,24,15,0).getTime());
  assert.equal(task.lead,30);
});
check('Invalid dates, times and course rows rejected', () => {
  assert.throws(() => parse('2026-02-30 15:00 交作业',now));
  assert.throws(() => parse('明天 24:00 交作业',now));
  assert.throws(() => rows('8 08:00 课程'));
});
check('Monday early bedtime uses Monday date, late bedtime uses Sunday', () => {
  const friday = new Date(2026, 11, 4, 12).getTime();
  const monday = rows('1 08:00 数值计算');
  assert.deepEqual(plans(monday, friday, 30, 30).map(p => p.at),
    [new Date(2026, 11, 7, 0, 30).getTime(), new Date(2026, 11, 7, 7, 30).getTime()]);
  assert.deepEqual(plans(monday, friday, 30, 1350).map(p => p.at),
    [new Date(2026, 11, 6, 22, 30).getTime(), new Date(2026, 11, 7, 7, 30).getTime()]);
});
check('Cropped timetable anchors, wrapped titles, separate weekdays and OCR metadata', () => {
  const top = 0.16;
  const rowHeight = 0.075;
  const courses = grid([
    { x: .06, y: top + .56 * rowHeight, value: '08：00' },
    { x: .06, y: top + 2.56 * rowHeight, value: '10:10' },
    { x: .06, y: top + 4.56 * rowHeight, value: '14:20' },
    { x: .18, y: top + .25 * rowHeight, value: '高 等' },
    { x: .205, y: top + .24 * rowHeight, value: '数 学' },
    { x: .30, y: top + .23 * rowHeight, value: '数据' },
    { x: .31, y: top + .47 * rowHeight, value: '结构' },
    { x: .18, y: top + .52 * rowHeight, value: 'F205' },
    { x: .30, y: top + .74 * rowHeight, value: '教学大' }
  ]);
  assert.deepEqual(courses, [
    { day: 1, minute: 480, title: '高等数学' },
    { day: 2, minute: 480, title: '数据结构' }
  ]);
});
console.log(count + ' passed');

