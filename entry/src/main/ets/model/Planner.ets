export interface Course { day: number; minute: number; title: string }
export interface Line { x: number; y: number; value: string }
export interface Plan { at: number; title: string; content: string }
export interface Task { at: number; title: string; lead: number; event: number; done: boolean }
const slots = [480,535,610,665,860,915,990,1045,1140,1195,1250];
export function clock(m: number): string {
  return Math.floor(m / 60).toString().padStart(2,'0') + ':' + (m % 60).toString().padStart(2,'0');
}
interface TimetableGeometry { top: number; rowHeight: number }

export function timetableColumn(x: number): number {
  return Math.floor(x * 8);
}

// The left edge of the school's template contains one start time per row.
function timetableGeometry(lines: Line[]): TimetableGeometry {
  const fallback: TimetableGeometry = { top: 519 / 2048, rowHeight: 139 / 2048 };
  let first = slots.length;
  let last = -1;
  let firstY = 0;
  let lastY = 0;
  for (const line of lines) {
    if (timetableColumn(line.x) !== 0) continue;
    const text = normalizeInput(line.value).replace(/\s/g, '');
    const time = /^(\d{1,2}):([0-5]\d)$/.exec(text);
    if (!time) continue;
    const row = slots.indexOf(Number(time[1]) * 60 + Number(time[2]));
    if (row < 0) continue;
    if (row < first) { first = row; firstY = line.y; }
    if (row > last) { last = row; lastY = line.y; }
  }
  if (last - first < 2) return fallback;
  const rowHeight = (lastY - firstY) / (last - first);
  if (rowHeight < 0.035 || rowHeight > 0.135) return fallback;
  return { top: firstY - (first + 0.56) * rowHeight, rowHeight: rowHeight };
}

function courseTitle(fragments: Line[], rowHeight: number): string {
  let title = '';
  let baseline = -1;
  const valuesOnBaseline: string[] = [];
  for (const fragment of fragments) {
    const value = fragment.value.replace(/\s+/g, ' ').replace(/([\u3400-\u9fff]) (?=[\u3400-\u9fff])/g, '$1').trim();
    if (!value) continue;
    if (/^[A-Z]\s*\d{2,4}$/i.test(value)) break;
    if (baseline < 0 || fragment.y - baseline > rowHeight * 0.09) {
      if (baseline >= 0 && fragment.y - baseline > rowHeight * 0.31) break;
      baseline = fragment.y;
      valuesOnBaseline.length = 0;
    }
    if (valuesOnBaseline.includes(value)) continue;
    valuesOnBaseline.push(value);
    title += value;
    // Building, classroom and week metadata often wrap onto additional lines.
    const metadata = /教学[大楼]|实验大楼|公共实|校区|珠海校|楼珠海|区公共|验大楼|教室|授课教师|教师[：:]|第?\d{1,2}[-–至]\d{1,2}周|^[A-Z]\s*\d{2,4}$|[;；|｜]/i.exec(title);
    if (metadata) return title.slice(0, metadata.index).trim();
  }
  return title.trim();
}

export function grid(lines: Line[]): Course[] {
  const geometry = timetableGeometry(lines);
  const courses: Course[] = [];
  for (let day = 1; day <= 7; day++) {
    const column = lines.filter((line: Line) => timetableColumn(line.x) === day);
    for (let row = 0; row < slots.length; row++) {
      const top = geometry.top + row * geometry.rowHeight;
      const group = column.filter((line: Line) =>
        line.y >= top + geometry.rowHeight * 0.06 && line.y < top + geometry.rowHeight * 0.88);
      if (!group.length) continue;
      const first = Math.min(...group.map((line: Line) => line.y));
      if (first > top + geometry.rowHeight * 0.43) continue;
      // Quantize small OCR baseline differences before sorting left to right.
      group.sort((a: Line, b: Line) => {
        const band = geometry.rowHeight * 0.10;
        return Math.round((a.y - first) / band) - Math.round((b.y - first) / band) || a.x - b.x;
      });
      const title = courseTitle(group, geometry.rowHeight);
      if (title) courses.push({ day: day, minute: slots[row], title: title });
    }
  }
  return courses;
}

export function rows(source: string): Course[] {
  const out: Course[] = [];
  for (const row of source.split('\n')) {
    if (!row.trim()) continue;
    const m = /^([1-7])\s+(\d{1,2}):(\d{2})\s+(\S.*)$/.exec(normalizeInput(row));
    if (!m || Number(m[2]) > 23 || Number(m[3]) > 59) throw new Error('请检查：' + row);
    out.push({day:Number(m[1]), minute:Number(m[2])*60+Number(m[3]), title:m[4]});
  }
  return out;
}
export function plans(courses: Course[], now: number, lead: number, bed: number): Plan[] {
  const out: Plan[] = [];
  for (let offset = 0; offset <= 8; offset++) {
    const date = new Date(now);
    date.setDate(date.getDate()+offset);
    date.setHours(0,0,0,0);
    const day = courses.filter((c: Course) => c.day === (date.getDay() || 7))
      .sort((a: Course,b: Course) => a.minute-b.minute);
    for (let half = 0; half < 2; half++) {
      const first = day.find((c: Course) => (c.minute < 720 ? 0 : 1) === half);
      if (!first) continue;
      const at = new Date(date.getTime());
      at.setMinutes(first.minute-lead);
      if (at.getTime() > now && at.getTime() <= now+7*86400000) out.push({
        at:at.getTime(), title:half === 0 ? '上午首课' : '下午首课', content:clock(first.minute)+' '+first.title
      });
    }
    if (day.length && day[0].minute <= 480) {
      const night = new Date(date.getTime());
      // Early-morning bedtimes belong to the date of the morning class.
      if (bed >= 480) night.setDate(night.getDate() - 1);
      night.setMinutes(bed);
      if (night.getTime() > now && night.getTime() <= now+7*86400000) out.push({at:night.getTime(),title:'早八前夜 · 准备休息',content:'早课 '+clock(day[0].minute)+' '+day[0].title});
    }
  }
  return out.sort((a: Plan,b: Plan) => a.at-b.at);
}
export function parse(input: string, now: number): Task {
  const m = /^(今天|明天|后天|\d{4}-\d{2}-\d{2})\s*(上午|下午|晚上)?\s*(\d{1,2})(?::(\d{2})|点(?:(\d{1,2})分)?)\s*(\S.*?)(?:\s+提前(\d{1,4})分钟)?$/.exec(normalizeInput(input));
  if (!m) throw new Error('示例：明天下午3点 交实验报告 提前30分钟');
  const d = new Date(now);
  if (m[1].includes('-')) {
    const p = m[1].split('-').map((s: string) => Number(s));
    d.setFullYear(p[0],p[1]-1,p[2]);
    if (d.getMonth()+1 !== p[1] || d.getDate() !== p[2]) throw new Error('日期无效');
  } else d.setDate(d.getDate()+(m[1]==='明天' ? 1 : m[1]==='后天' ? 2 : 0));
  let h = Number(m[3]);
  const min = Number(m[4] || m[5] || 0);
  if (h>23 || min>59 || (m[2] && (h<1 || h>12))) throw new Error('时间无效');
  if (m[2]) h = h%12+(m[2]==='上午' ? 0 : 12);
  d.setHours(h,min,0,0);
  if (d.getTime()<=now) throw new Error('请选择未来的时间');
  return {at:d.getTime(),title:m[6].trim(),lead:Number(m[7] || 15),event:-1,done:false};
}



export function normalizeInput(value: string): string {
  return value.replace(/[０-９]/g, (ch: string) => String(ch.charCodeAt(0) - 65296))
    .replace(/：/g, ':').replace(/　/g, ' ').trim();
}

export function focusDuration(h: string, m: string, s: string): number {
  const parts = [h, m, s].map((value: string) => normalizeInput(value));
  if (parts.some((value: string) => !/^\d{1,2}$/.test(value))) throw new Error('请填写小时、分钟和秒');
  const total = Number(parts[0]) * 3600 + Number(parts[1]) * 60 + Number(parts[2]);
  if (!total || Number(parts[0]) > 23 || Number(parts[1]) > 59 || Number(parts[2]) > 59) {
    throw new Error('时长须在 00:00:01 至 23:59:59 之间');
  }
  return total;
}

export function localWeek(now: number): number {
  const date = new Date(now);
  date.setHours(0, 0, 0, 0);
  date.setDate(date.getDate() - (date.getDay() + 6) % 7);
  return date.getTime();
}

export interface FocusState {
  end: number;
  salt: string;
  hash: string;
  week: number;
  exits: number;
}

export function remainingExits(state: FocusState, now: number): number {
  return localWeek(now) === state.week ? Math.max(0, 3 - state.exits) : 3;
}

export function reminderKey(plan: Plan): string {
  const time = new Date(plan.at);
  return JSON.stringify([time.getDay(), time.getHours(), time.getMinutes(), plan.title, plan.content]);
}