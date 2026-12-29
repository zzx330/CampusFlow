import { common } from '@kit.AbilityKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { fileIo } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { textRecognition } from '@kit.CoreVisionKit';
import { calendarManager } from '@kit.CalendarKit';
import { notificationManager } from '@kit.NotificationKit';
import { reminderAgentManager } from '@kit.BackgroundTasksKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { Line, Plan, Task, timetableColumn } from './Planner';

function textPosition(points: textRecognition.PixelPoint[], value: string, width: number, height: number): Line | undefined {
  if (!points.length || !value.trim()) return undefined;
  let x = 0;
  let y = 0;
  for (const point of points) {
    x += point.x;
    y += point.y;
  }
  return { x: x / points.length / width, y: y / points.length / height, value: value };
}

export async function photo(): Promise<Line[] | undefined> {
  const picker = new photoAccessHelper.PhotoViewPicker();
  const files = await picker.select({MIMEType:photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE,maxSelectNumber:1});
  if (!files.photoUris.length) return undefined;
  const file: fileIo.File = await fileIo.open(files.photoUris[0],fileIo.OpenMode.READ_ONLY);
  try {
    const source = image.createImageSource(file.fd);
    try {
      const pixels = await source.createPixelMap();
      try {
        const info = await pixels.getImageInfo();
        const result = await textRecognition.recognizeText({pixelMap:pixels});
        const lines: Line[] = [];
        for (const block of result.blocks) {
          for (const line of block.lines) {
            const width = info.size.width;
            const height = info.size.height;
            const positioned = textPosition(line.cornerPoints, line.value, width, height);
            if (!positioned) continue;
            const words: Line[] = [];
            for (const word of line.words) {
              const part = textPosition(word.cornerPoints, word.value, width, height);
              if (part) words.push(part);
            }
            if (words.length > 1 && words.some((word: Line) => timetableColumn(word.x) !== timetableColumn(words[0].x))) {
              lines.push(...words);
            } else {
              lines.push(positioned);
            }
          }
        }
        return lines;
      } finally { await pixels.release(); }
    } finally { await source.release(); }
  } finally { await fileIo.close(file); }
}

export async function calendarWrite(context: common.UIAbilityContext, task: Task): Promise<number> {
  if (task.at <= Date.now()) throw new Error('待办时间已过，请重新选择日期和时间');
  const event: calendarManager.Event = {
    type: calendarManager.EventType.NORMAL, title: task.title, startTime: task.at,
    endTime: task.at + 30 * 60000, reminderTime: [task.lead]
  };
  return calendarManager.getCalendarManager(context).editEvent(event);
}

export async function calendarReminder(context: common.UIAbilityContext, plan: Plan): Promise<number> {
  if (plan.at <= Date.now()) throw new Error('提醒时间已过，请刷新预览');
  const event: calendarManager.Event = {
    type: calendarManager.EventType.NORMAL, title: 'CampusFlow · ' + plan.title,
    description: plan.content, startTime: plan.at, endTime: plan.at + 15 * 60000,
    reminderTime: [0], recurrenceRule: { recurrenceFrequency: calendarManager.RecurrenceFrequency.WEEKLY }
  };
  return calendarManager.getCalendarManager(context).editEvent(event);
}

export function focusSalt(): string {
  return Array.from(cryptoFramework.createRandom().generateRandomSync(16).data)
    .map((byte: number) => byte.toString(16).padStart(2, '0')).join('');
}

export function pinHash(salt: string, pin: string): string {
  const value = salt + ':' + pin;
  const bytes = new Uint8Array(value.length);
  for (let i = 0; i < value.length; i++) bytes[i] = value.charCodeAt(i);
  const digest = cryptoFramework.createMd('SHA256');
  digest.updateSync({ data: bytes });
  return Array.from(digest.digestSync().data).map((byte: number) => byte.toString(16).padStart(2, '0')).join('');
}

export async function replaceReminders(context: common.UIAbilityContext, items: Plan[]): Promise<number> {
  if (items.length && !await notificationManager.isNotificationEnabled()) {
    await notificationManager.requestEnableNotification(context);
  }
  let count = 0;
  try {
    await reminderAgentManager.cancelAllReminders();
    for (const item of items) {
      const d = new Date(item.at);
      const request: reminderAgentManager.ReminderRequestCalendar = {
        reminderType:reminderAgentManager.ReminderType.REMINDER_TYPE_CALENDAR,
        dateTime:{year:d.getFullYear(),month:d.getMonth()+1,day:d.getDate(),hour:d.getHours(),minute:d.getMinutes()},
        daysOfWeek:[d.getDay() || 7],
        title:item.title,content:item.content,slotType:notificationManager.SlotType.CONTENT_INFORMATION,
        wantAgent:{pkgName:'com.campusflow.student',abilityName:'EntryAbility'}
      };
      if (item.title === '上午首课' || item.title === '下午首课') {
        const alarm: reminderAgentManager.ReminderRequestAlarm = {
          reminderType: reminderAgentManager.ReminderType.REMINDER_TYPE_ALARM,
          hour: d.getHours(), minute: d.getMinutes(), daysOfWeek: [d.getDay() || 7],
          title: item.title, content: item.content, ringDuration: 20,
          slotType: notificationManager.SlotType.CONTENT_INFORMATION,
          wantAgent: { pkgName: 'com.campusflow.student', abilityName: 'EntryAbility' }
        };
        await reminderAgentManager.publishReminder(alarm);
      } else {
        await reminderAgentManager.publishReminder(request);
      }
      count++;
    }
  } catch (error) { throw new Error('已安排 '+count+'/'+items.length+' 项。可改用系统日历。'+JSON.stringify(error)); }
  return count;
}


