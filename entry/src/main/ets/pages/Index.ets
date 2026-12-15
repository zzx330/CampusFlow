import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { clock, Course, grid, Line, parse, Plan, plans, rows, Task, FocusState, focusDuration, localWeek, normalizeInput, remainingExits, reminderKey } from '../model/Planner';
import { calendarWrite, calendarReminder, focusSalt, photo, pinHash, replaceReminders } from '../model/Native';

import { checkpoint, FocusBook, FocusReport, FocusRun, focusTotal, formatFocused, makeReport,
  periodStart, recoverRun, resumeRun, secondsLeft, startRun } from '../model/Focus';

@Entry
@Component
struct Index {
  @State private page: number = 0;
  @State private ready: boolean = false;
  @State private busy: boolean = false;
  @State private status: string = '';
  @State private courses: Course[] = [];
  @State private tasks: Task[] = [];
  @State private draft: string = '';
  @State private raw: string = '';
  @State private phrase: string = '';
  @State private candidate: Task | undefined = undefined;
  @State private lead: string = '30';
  @State private bedtime: string = '22:30';
  @State private preview: Plan[] = [];
  @State private reminderText: string = '';
  @State private focus: FocusState = { end: 0, salt: '', hash: '', week: 0, exits: 0 };
  @State private hours: string = '00';
  @State private minutes: string = '25';
  @State private seconds: string = '00';
  @State private pin: string = '';
  @State private showExit: boolean = false;
  @State private confirmPin: boolean = false;
  @State private confirmation: string = '';
  @State private courseDay: string = '1';
  @State private courseTime: string = '';
  @State private courseName: string = '';
  @State private savedReminders: string[] = [];
  @State private remaining: number = 0;
  @State private active: FocusRun | undefined = undefined;
  @State private history: FocusReport[] = [];
  @State private latestReport: FocusReport | undefined = undefined;
  @State private reportPeriod: string = '今天';
  @State private reportNow: number = Date.now();
  private visible: boolean = false;
  private focusQueue: Promise<void> = Promise.resolve();
  private timer: number = -1;
  private db: preferences.Preferences | undefined = undefined;

  private context(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext;
  }
  aboutToAppear(): void {
    this.load();
    this.timer = setInterval(() => this.tick(), 1000);
  }
  aboutToDisappear(): void { clearInterval(this.timer); }

  onPageShow(): void {
    this.visible = true;
    this.reportNow = Date.now();
    const now = this.reportNow;
    if (this.ready) this.queueFocus(async () => {
      const current = this.active;
      if (current && !current.foregroundFrom) await this.saveBook(this.focus, resumeRun(current, now), this.history);
      this.updateCountdown(Date.now());
    });
  }

  onPageHide(): void {
    this.visible = false;
    const now = Date.now();
    this.resetPin();
    if (this.ready) this.queueFocus(async () => {
      await this.advanceFocus(now, true);
    });
  }

  private queueFocus(action: () => Promise<void>): Promise<void> {
    const pending = this.focusQueue.then(action);
    this.focusQueue = pending.catch(() => {
      this.status = '专注记录保存失败，请重试。';
    });
    return pending;
  }

  private async saveBook(auth: FocusState, active: FocusRun | undefined, history: FocusReport[]): Promise<void> {
    const book: FocusBook = { auth: auth, active: active, history: history };
    await this.write('focusBook', JSON.stringify(book));
    this.focus = auth;
    this.active = active;
    this.history = history;
  }

  private updateCountdown(now: number): void {
    this.remaining = this.active ? secondsLeft(this.active, now) : 0;
  }

  private async finishFocus(current: FocusRun, now: number, early: boolean, auth: FocusState): Promise<void> {
    const report = makeReport(current, now, early);
    await this.saveBook(auth, undefined, [report].concat(this.history));
    this.latestReport = report;
    this.reportNow = now;
    this.page = 3;
    this.reportPeriod = '今天';
    this.resetPin();
    this.updateCountdown(now);
  }

  private async advanceFocus(now: number, pause: boolean): Promise<void> {
    const current = this.active;
    if (!current || !current.foregroundFrom) return;
    if (!secondsLeft(current, now)) {
      await this.finishFocus(current, now, false, this.focus);
      return;
    }
    await this.saveBook(this.focus, checkpoint(current, now, pause), this.history);
    this.updateCountdown(now);
  }

  private tick(): void {
    if (!this.active || !this.visible) return;
    const now = Date.now();
    this.updateCountdown(now);
    if (this.active.foregroundFrom && (!this.remaining || now - this.active.foregroundFrom >= 5000)) {
      this.queueFocus(async () => {
        if (this.visible && this.active && this.active.foregroundFrom &&
          (secondsLeft(this.active, now) === 0 || now - this.active.foregroundFrom >= 5000)) {
          await this.advanceFocus(now, false);
        }
      });
    }
  }

  private async load(): Promise<void> {
    try {
      const db = await preferences.getPreferences(this.context(), { name: 'campusflow' });
      this.courses = JSON.parse(await db.get('courses', '[]') as string) as Course[];
      this.tasks = JSON.parse(await db.get('tasks', '[]') as string) as Task[];
      this.lead = await db.get('lead', '30') as string;
      this.bedtime = await db.get('bedtime', '22:30') as string;
      const saved = await db.get('focusState', '') as string;
      this.focus = saved ? JSON.parse(saved) as FocusState :
        { end: await db.get('focus', 0) as number, salt: '', hash: '', week: 0, exits: 0 };
      this.savedReminders = JSON.parse(await db.get('savedReminders', '[]') as string) as string[];
      this.db = db;
      const bookJson = await db.get('focusBook', '') as string;
      const now = Date.now();
      if (bookJson) {
        const book = JSON.parse(bookJson) as FocusBook;
        this.focus = book.auth;
        this.history = book.history;
        if (book.active) await this.saveBook(book.auth, recoverRun(book.active, now, this.visible), book.history);
      } else if (this.focus.end > now) {
        const run = startRun(now, this.focus.end - now);
        await this.saveBook(this.focus, this.visible ? run : checkpoint(run, now, true), []);
      }
      this.draft = this.courses.map((c: Course) => c.day + ' ' + clock(c.minute) + ' ' + c.title).join('\n');
      this.refresh();
      this.updateCountdown(Date.now());
      this.ready = true;
      if (this.visible) this.onPageShow();
      else this.onPageHide();
    } catch (e) { this.status = '读取本地数据失败。' + JSON.stringify(e); }
  }
  private async run(action: () => Promise<void>): Promise<void> {
    if (this.busy || !this.db) return;
    this.busy = true;
    try { await action(); } catch (e) { this.status = '操作失败。' + (e instanceof Error ? e.message : JSON.stringify(e)); }
    finally { this.busy = false; }
  }
  private async write(key: string, value: string | number): Promise<void> {
    const db = this.db;
    if (!db) throw new Error('存储尚未就绪');
    await db.put(key, value);
    await db.flush();
  }
  private refresh(): void {
    const m = /^([01]\d|2[0-3]):([0-5]\d)$/.exec(normalizeInput(this.bedtime));
    if (!m || !/^\d{1,3}$/.test(normalizeInput(this.lead)) || Number(normalizeInput(this.lead)) > 180) {
      throw new Error('提前量须为 0–180 分钟，睡眠时间格式为 HH:mm');
    }
    this.preview = plans(this.courses, Date.now(), Number(normalizeInput(this.lead)), Number(m[1]) * 60 + Number(m[2]));
  }
  private date(at: number): string {
    const d = new Date(at);
    const weekdays = ['日', '一', '二', '三', '四', '五', '六'];
    return (d.getMonth() + 1) + '/' + d.getDate() + ' 周' + weekdays[d.getDay()] + ' ' +
      clock(d.getHours() * 60 + d.getMinutes());
  }

  @Builder
  heading(title: string) { Text(title).fontSize(25).fontWeight(FontWeight.Bold).fontColor('#222344') }

  @Builder
  timetable() {
    this.heading('导入并校对课表')
    Button('从相册选择课表').backgroundColor('#ECE8FF').fontColor('#4434A2').onClick(() => this.run(async () => {
      const lines = await photo();
      if (!lines) return;
      const found = grid(lines);
      this.raw = lines.map((line: Line) => line.value).join(' · ');
      if (found.length) this.draft = found.map((c: Course) => c.day + ' ' + clock(c.minute) + ' ' + c.title).join('\n');
      this.status = found.length ? '识别到 ' + found.length + ' 门课程候选，请核对星期、时间和课名。' :
        '没有定位到课程格。请使用包含左侧节次与时间的完整课表截图。';
    }))
    Text('每行填写：星期数字 开始时间 课程名。周一为 1，周日为 7。').fontSize(13).fontColor('#5D6078')
    TextArea({ text: $$this.draft, placeholder: '1 08:00 高等数学' }).height(235).backgroundColor('#F2EFFA').borderRadius(16)
      .width('100%')
    Row({ space: 8 }) {
      TextInput({ text: $$this.courseDay, placeholder: '星期 1–7' }).type(InputType.Number).layoutWeight(1)
      TextInput({ text: $$this.courseTime, placeholder: '开始时间 08:00' }).layoutWeight(1)
    }.width('100%')
    TextInput({ text: $$this.courseName, placeholder: '课程名称' }).width('100%')
    Button('添加并保存单节课程').backgroundColor('#ECE8FF').fontColor('#4434A2').onClick(() => this.run(async () => {
      if (!this.courseName.trim()) throw new Error('请填写课程名称');
      const line = this.courseDay + ' ' + this.courseTime + ' ' + this.courseName.trim();
      const draft = this.draft.trim() ? this.draft.trim() + '\n' + line : line;
      const updated = rows(draft);
      await this.write('courses', JSON.stringify(updated));
      this.draft = draft;
      this.courses = updated;
      this.courseName = '';
      this.status = '课程已保存。可到提醒页刷新预览。';
    }))
    Button('确认并保存课表').backgroundColor('#5144BD').onClick(() => this.run(async () => {
      const updated = rows(this.draft);
      await this.write('courses', JSON.stringify(updated));
      this.courses = updated;
      this.status = '已保存 ' + updated.length + ' 门课程。请到提醒页应用计划。';
    }))
    if (this.raw) {
      Text('OCR 原文').fontWeight(FontWeight.Medium)
      Text(this.raw).fontSize(13).fontColor('#5D6078').copyOption(CopyOptions.LocalDevice)
    }
  }

  @Builder
  todo() {
    this.heading('待办')
    TextInput({ text: $$this.phrase, placeholder: '明天下午3点 交实验报告 提前30分钟' }).backgroundColor('#F2EFFA')
      .width('100%').onChange(() => { this.candidate = undefined; })
    Button('解析待办').backgroundColor('#5144BD').onClick(() => this.run(async () => {
      this.candidate = parse(this.phrase, Date.now());
      this.status = '请核对解析结果。';
    }))
    if (this.candidate) {
      Text(this.candidate.title + ' · ' + this.date(this.candidate.at) + ' · 提前 ' + this.candidate.lead + ' 分钟')
      Button('确认保存待办').backgroundColor('#5144BD').onClick(() => this.run(async () => {
        const task = this.candidate;
        if (!task) return;
        const updated = this.tasks.concat([task]);
        await this.write('tasks', JSON.stringify(updated));
        this.tasks = updated;
        this.candidate = undefined;
        this.phrase = '';
        this.status = '待办已保存。可选择写入系统日历。';
      }))
    }
    ForEach(this.tasks, (task: Task, index: number) => {
      Column({ space: 8 }) {
        Text((task.done ? '已完成 · ' : '') + task.title).fontSize(18).fontWeight(FontWeight.Medium)
        Text(this.date(task.at) + ' · 提前 ' + task.lead + ' 分钟').fontSize(13)
        Row({ space: 8 }) {
          Button(task.done ? '恢复待办' : '标记完成').fontSize(13).onClick(() => this.run(async () => {
            const updated = this.tasks.slice();
            updated[index] = { title: task.title, at: task.at, lead: task.lead, event: task.event, done: !task.done };
            await this.write('tasks', JSON.stringify(updated));
            this.tasks = updated;
          }))
          if (task.event < 0 && !task.done) {
            Button('打开日历并保存').fontSize(13).onClick(() => this.run(async () => {
              const event = await calendarWrite(this.context(), task);
              if (event <= 0) { this.status = '已取消保存到系统日历。'; return; }
              const updated = this.tasks.slice();
              updated[index] = { title: task.title, at: task.at, lead: task.lead, event: event, done: task.done };
              this.tasks = updated;
              await this.write('tasks', JSON.stringify(updated));
              this.status = '系统日历已创建日程。';
            }))
          } else if (task.event >= 0) { Text('已写入日历').fontSize(13) }
        }
      }.alignItems(HorizontalAlign.Start).padding(14).borderRadius(16).backgroundColor('#F5F2FF').width('100%')
    }, (task: Task, i: number) => i + ':' + task.event + ':' + task.done)
  }

  @Builder
  reminders() {
    this.heading('首课与睡眠计划')
    Text('预览下一次触发时间。若设备限制后台代理提醒，可在下方逐条保存到系统日历。').fontSize(13)
    TextInput({ text: $$this.lead, placeholder: '首课提前分钟' }).type(InputType.Number).backgroundColor('#F2EFFA')
      .width('100%')
    Text('早八前夜就寝时间（00:00–07:59 计入上课当天凌晨）').fontSize(13)
    TextInput({ text: $$this.bedtime, placeholder: '22:30' }).backgroundColor('#F2EFFA').width('100%')
    Row({ space: 8 }) {
      Button('刷新预览').backgroundColor('#ECE8FF').fontColor('#4434A2').onClick(() => this.run(async () => { this.refresh(); this.status = '已刷新提醒预览。'; }))
      Button('应用课表提醒').backgroundColor('#5144BD').onClick(() => this.run(async () => {
        this.refresh();
        await this.write('lead', this.lead);
        await this.write('bedtime', this.bedtime);
        if (!this.preview.length) {
          this.status = this.courses.length ?
            '当前没有可发布的课表提醒，可填写下方的单次提醒。' :
            '请先到课表页添加并保存课程，或填写下方的单次提醒。';
          return;
        }
        const count = await replaceReminders(this.context(), this.preview);
        this.status = '系统接受 ' + count + ' 条代理提醒。';
      }))
    }
    if (!this.courses.length) {
      Text('课表为空。保存课程后，这里会按星期生成首课提醒。').fontSize(13).fontColor('#5D6078')
    } else if (!this.preview.length) {
      Text('未来七天暂无课表提醒。').fontSize(13).fontColor('#5D6078')
    }
    Column({ space: 8 }) {
      Text('新建单次提醒').fontSize(18).fontWeight(FontWeight.Medium).fontColor('#222344')
      TextInput({ text: $$this.reminderText, placeholder: '明天 08:00 带实验报告' })
        .backgroundColor(Color.White).width('100%')
      Text('填写日期、时间和事项。默认在设定时间提醒，也可在日历中调整。')
        .fontSize(13).fontColor('#5D6078')
      Button('打开系统日历并保存').backgroundColor('#5144BD').enabled(!this.busy)
        .onClick(() => this.run(async () => {
          const input = normalizeInput(this.reminderText);
          const task = parse(/提前\d{1,4}分钟$/.test(input) ? input : input + ' 提前0分钟', Date.now());
          const id = await calendarWrite(this.context(), task);
          if (id <= 0) {
            this.status = '已取消，单次提醒未保存。';
            return;
          }
          this.reminderText = '';
          this.status = '单次提醒已保存到系统日历。';
        }))
    }.alignItems(HorizontalAlign.Start).padding(14).width('100%')
      .backgroundColor('#F5F2FF').borderRadius(16)
    ForEach(this.preview, (p: Plan) => {
      Column({ space: 8 }) {
        Text(this.date(p.at) + ' · ' + p.title + '\n' + p.content).fontColor('#574125')
        Button(this.savedReminders.includes(reminderKey(p)) ? '已保存到日历' : '用系统日历提醒')
          .fontSize(13).enabled(!this.busy && !this.savedReminders.includes(reminderKey(p)))
          .onClick(() => this.run(async () => {
            const id = await calendarReminder(this.context(), p);
            if (id <= 0) { this.status = '已取消保存到系统日历。'; return; }
            this.savedReminders = this.savedReminders.concat([reminderKey(p)]);
            await this.write('savedReminders', JSON.stringify(this.savedReminders));
            this.status = '已保存到系统日历，请确认日历通知已开启。';
          }))
      }.alignItems(HorizontalAlign.Start).padding(12).width('100%').backgroundColor('#FFF1D9').borderRadius(14)
    }, (p: Plan) => p.at + ':' + p.title + ':' + p.content)
  }

  onBackPress(): boolean {
    if (!this.active) return false;
    this.status = '专注期间请从当前页面验证密码后退出。';
    return true;
  }

  private async changeFocus(ending: boolean): Promise<void> {
    const now = Date.now();
    const state = this.focus;
    const available = remainingExits(state, now);
    const current = this.active;
    if (ending && !current) return;
    if (current && !secondsLeft(current, now)) {
      await this.finishFocus(current, now, false, state);
      return;
    }
    if (!ending && current) return;
    if (ending && available <= 0) throw new Error('本周提前退出次数已用完');
    let salt = state.salt;
    let hash = state.hash;
    if (!hash || ending) {
      if (!/^\d{6,12}$/.test(this.pin) || (!hash && this.pin !== this.confirmation)) {
        throw new Error('请填写 6–12 位数字密码，首次设置请确认两遍');
      }
      salt = salt || focusSalt();
      const entered = pinHash(salt, this.pin);
      if (hash && hash !== entered) throw new Error('密码不正确');
      hash = entered;
    }
    const next: FocusState = {
      end: 0, salt: salt, hash: hash, week: localWeek(now), exits: 3 - available + (ending ? 1 : 0)
    };
    if (ending && current) {
      await this.finishFocus(current, now, true, next);
      this.status = '已提前退出，本周还可退出 ' + (available - 1) + ' 次。';
      return;
    }
    const run = startRun(now, focusDuration(this.hours, this.minutes, this.seconds) * 1000);
    await this.saveBook(next, this.visible ? run : checkpoint(run, now, true), this.history);
    this.latestReport = undefined;
    this.resetPin();
    this.updateCountdown(now);
    this.status = '';
  }

  private periodReports(): FocusReport[] {
    const from = periodStart(this.reportNow, this.reportPeriod);
    return this.history.filter((report: FocusReport) => report.ended >= from && report.started <= this.reportNow);
  }

  @Builder
  reportCard(report: FocusReport) {
    Column({ space: 6 }) {
      Text(report.early ? '提前结束' : '专注完成').fontSize(18).fontWeight(FontWeight.Medium).fontColor('#222344')
      Text(this.date(report.ended)).fontSize(13).fontColor('#5D6078')
      Text('实际专注 ' + formatFocused(report.focused)).fontColor('#343353')
      Text('计划 ' + formatFocused(report.planned) + ' · 切出 ' + report.interruptions + ' 次')
        .fontSize(13).fontColor('#5D6078')
      Text('离开 ' + formatFocused(report.awayMs)).fontSize(13).fontColor('#5D6078')
    }.alignItems(HorizontalAlign.Start).padding(14).width('100%').backgroundColor('#FFF1D9').borderRadius(14)
  }

  @Builder
  focusReports() {
    this.heading('专注记录')
    Row({ space: 6 }) {
      ForEach(['今天', '本周', '本月'], (period: string) => {
        Button(period).layoutWeight(1).fontSize(14)
          .backgroundColor(this.reportPeriod === period ? '#5144BD' : '#FFFFFF')
          .fontColor(this.reportPeriod === period ? '#FFFFFF' : '#343353')
          .onClick(() => { this.reportNow = Date.now(); this.reportPeriod = period; })
      }, (period: string) => period)
    }.width('100%')
    Text('累计 ' + formatFocused(focusTotal(this.history, periodStart(this.reportNow, this.reportPeriod), this.reportNow)))
      .fontSize(18).fontWeight(FontWeight.Medium).fontColor('#222344')
    if (!this.periodReports().length) {
      Text('该时段暂无专注记录。').fontSize(13).fontColor('#5D6078')
    }
    ForEach(this.periodReports(), (report: FocusReport) => {
      this.reportCard(report)
    }, (report: FocusReport) => report.started.toString())
  }

  private resetPin(): void {
    this.pin = '';
    this.confirmation = '';
    this.confirmPin = false;
    this.showExit = false;
  }

  private enterPin(key: string): void {
    const current = this.confirmPin ? this.confirmation : this.pin;
    if (key !== '删除' && current.length >= 12) return;
    const next = key === '删除' ? current.slice(0, -1) : current + key;
    if (this.confirmPin) this.confirmation = next;
    else this.pin = next;
  }

  @Builder
  focusKeypad() {
    Column({ space: 8 }) {
      Text(this.confirmPin ? '再次输入退出密码' : (this.focus.hash ? '输入退出密码' : '设置退出密码（6–12 位数字）'))
        .fontSize(14).fontColor('#343353')
      Text('●'.repeat(this.confirmPin ? this.confirmation.length : this.pin.length) || '○ ○ ○ ○ ○ ○')
        .fontSize(18).fontColor('#5144BD').height(28)
      ForEach([['1', '2', '3'], ['4', '5', '6'], ['7', '8', '9'], ['0', '删除']], (keys: string[]) => {
        Row({ space: 8 }) {
          ForEach(keys, (key: string) => {
            Button(key).height(38).layoutWeight(1).backgroundColor(Color.White).fontColor('#343353')
              .onClick(() => this.enterPin(key))
          }, (key: string) => key)
        }.width('100%')
      }, (keys: string[]) => keys.join(','))
    }.width('100%').constraintSize({ maxWidth: 360 })
  }

  @Builder
  focusView() {
    if (!this.active && this.latestReport) {
      this.heading('本次专注报告')
      this.reportCard(this.latestReport)
    }
    Column({ space: 14 }) {
      this.heading(this.active ? '严格专注中' : '严格专注')
      Image($r('app.media.focus_landscape')).width('100%').height(this.active !== undefined ? 220 : 126)
        .objectFit(ImageFit.Cover).borderRadius(16)
      if (this.active !== undefined) {
        Text(clock(Math.floor(this.remaining / 60)) + ':' + (this.remaining % 60).toString().padStart(2, '0'))
          .fontSize(48).fontWeight(FontWeight.Bold).fontColor('#5144BD')
      } else {
        Text('设置时长（小时：分钟：秒）').fontSize(14).fontColor('#343353')
        Row({ space: 8 }) {
          TextInput({ text: $$this.hours, placeholder: '小时' }).type(InputType.Number).maxLength(2).layoutWeight(1)
          Text(':').fontColor('#343353')
          TextInput({ text: $$this.minutes, placeholder: '分钟' }).type(InputType.Number).maxLength(2).layoutWeight(1)
          Text(':').fontColor('#343353')
          TextInput({ text: $$this.seconds, placeholder: '秒' }).type(InputType.Number).maxLength(2).layoutWeight(1)
        }.width('100%')
      }
      Text('切到后台会暂停，回到专注页后继续。').fontSize(13).fontColor('#5D6078')
      Text('本周剩余提前退出 ' + remainingExits(this.focus, Date.now()) + ' 次').fontColor('#343353')
      if (this.active !== undefined && remainingExits(this.focus, Date.now()) <= 0) {
        Text('本周提前退出次数已用完，倒计时结束后自动解锁。').fontColor('#343353')
      } else if (this.active !== undefined && !this.showExit) {
        Button('提前退出').backgroundColor('#ECE8FF').fontColor('#4434A2')
          .onClick(() => { this.resetPin(); this.showExit = true; })
      } else {
        if (!this.focus.hash || this.showExit) { this.focusKeypad() }
        Row({ space: 8 }) {
          if (this.showExit) {
            Button('继续专注').backgroundColor('#ECE8FF').fontColor('#4434A2')
              .onClick(() => this.resetPin())
          }
          if (!this.focus.hash && !this.confirmPin) {
            Button('下一步').backgroundColor('#5144BD').enabled(this.pin.length >= 6)
              .onClick(() => { this.confirmPin = true; })
          } else {
            Button(this.showExit ? '验证并退出' : '开始专注').backgroundColor('#5144BD')
              .enabled(!this.busy).onClick(() => this.run(() => this.queueFocus(() => this.changeFocus(this.showExit))))
          }
          if (this.confirmPin) {
            Button('重输密码').backgroundColor('#ECE8FF').fontColor('#4434A2')
              .onClick(() => { this.pin = ''; this.confirmation = ''; this.confirmPin = false; })
          }
        }
      }
    }.width('100%').padding(20).borderRadius(20).backgroundColor('#F2EEFF')
    if (!this.active) { this.focusReports() }
  }

  build() {
    Column() {
      Column({ space: 3 }) {
        Text('CampusFlow').fontSize(30).fontWeight(FontWeight.Bold).fontColor('#FFFFFF')
        Text('校园智程').fontSize(14).fontColor('#E0DBFF')
      }.width('100%').alignItems(HorizontalAlign.Start).padding({ top: 23, bottom: 24, left: 24, right: 24 }).linearGradient({ angle: 115, colors: [['#28264E', 0], ['#473A93', 1]] })
      if (this.ready && !this.active) {
        Row({ space: 5 }) {
          ForEach(['课表', '待办', '提醒', '专注'], (label: string, i: number) => {
            Button(label).fontSize(14).layoutWeight(1)
              .backgroundColor(this.page === i ? '#5144BD' : '#FFFFFF')
              .fontColor(this.page === i ? Color.White : '#3B3B5F')
              .enabled(!this.busy).onClick(() => {
                this.page = i;
                this.status = '';
                if (i === 2) this.run(async () => { this.refresh(); });
                if (i === 3) this.reportNow = Date.now();
              })
          }, (label: string) => label)
        }.padding(12).width('100%').constraintSize({ maxWidth: 720 })
      }
      if (this.status || this.busy) {
        Text(this.busy ? '处理中…' : this.status).fontSize(13).padding(10)
          .width('100%').backgroundColor('#ECE8FF').fontColor('#222344')
      }
      Scroll() {
        Column({ space: 12 }) {
          if (!this.ready) { Text('正在打开本地数据…') }
          else if (this.active || this.page === 3) { this.focusView() }
          else if (this.page === 0) { this.timetable() }
          else if (this.page === 1) { this.todo() }
          else { this.reminders() }
        }.alignItems(HorizontalAlign.Start).padding(20).width('100%').constraintSize({ maxWidth: 720 }).borderRadius(22).backgroundColor(Color.White)
      }.layoutWeight(1).width('100%').padding({ left: 14, right: 14, top: 6, bottom: 14 }).align(Alignment.Top)
    }.width('100%').height('100%').backgroundColor('#F8F6F2')
  }
}



