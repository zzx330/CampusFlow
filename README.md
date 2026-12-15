# CampusFlow 校园智程

HarmonyOS Stage 模型应用，使用 ArkTS、ArkUI 和华为系统 Kit。工程配置采用华为公开稳定版 DevEco Studio 26.0.0.865 / HarmonyOS SDK 26.0.0 Release。最低支持 HarmonyOS 6.0.0（API 20），可在手机和平板上运行。

## 应用运行界面
应用主页
![alt text](image.png)
应用待办页
![alt text](image-1.png)
可以根据需求设置待办并转到日历设置提醒
提醒页面
![alt text](image-2.png)
自动按照主页上传的图片会自动生成课程表
专注页面
![alt text](image-3.png)
按照需求设置专注时间，该时间内退出计时需要输入设置的密码，且有退出次数限制(每周允许3次)

[运行演示视频](演示视频.mp4) · [实验报告](实验报告.md)

## 助教运行步骤

1. 安装 DevEco Studio 26.0.0.865，完成初始化。在 **Help > About HarmonyOS SDK** 检查版本。
2. 使用 **File > Open** 打开本目录（包含 build-profile.json5）。选择 entry 和 default 产品，执行 **Build > Build Hap(s)/APP(s) > Build Hap(s)**，或直接通过 Run 触发构建。
3. 在 Device Manager 创建手机模拟器，或连接开启开发者模式及 USB 调试的 HarmonyOS 手机。真机调试请在 **File > Project Structure > Signing Configs** 配置调试签名，使用自己的账号和设备。
4. 把 samples 目录的 JPG 导入目标设备相册。运行 entry，进入「课表」选择图片，对照原图修改课程候选并确认保存。格式为 `星期数字 HH:mm 课程名`，周一为 1。
5. 在「提醒」预览七天内的首课和睡眠计划，点击「应用课表提醒」并允许通知。在「待办」输入 `明天下午3点 交实验报告 提前30分钟`，解析、确认保存，再选择「打开日历并保存」。打开系统日历核对。
6. 进入「专注」启动计时，退出再启动应用确认进度可恢复。可查看随附的演示视频和实验报告。

课表导入按样图的完整截图比例和节次表解析起始时间，采用每周课表。请人工核对漏课、跨节文本、考试、停课和周次差异。晚间课程归入下午时段，12:00 为分界。早八定义为 08:00 或更早，前一晚默认 22:30。修改配置后须重新应用，代理提醒按星期重复，预览展示下一次触发。

后台代理提醒依赖通知授权和系统配额。更新计划会取消本应用的原代理提醒再逐条发布，界面会报告部分发布失败。系统日历由用户单独授权。专注倒计时保存在本地，提供应用内专注页面。

## 已核对的官方资料

- [HarmonyOS 26.0.0 发布与 SDK 对应关系](https://developer.huawei.com/consumer/cn/doc/harmonyos-releases/overview-2600/)
- [DevEco Studio 26.0.0 构建配置](https://developer.huawei.com/consumer/cn/doc/harmonyos-releases/deveco-studio-new-features-2600/)
- [Core Vision Kit OCR](https://developer.huawei.com/consumer/en/doc/harmonyos-references-V5/core-vision-text-recognition-api-V5/)
- [Calendar Kit 日程管理](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/calendarmanager-event-developer/)
- [后台代理提醒 API 与权限](https://developer.huawei.com/consumer/en/doc/doccenter-references/api/js-apis-reminderagentmanager/)

当前 1.0.7 调试版已通过构建，并在 MatePad 上确认覆盖安装成功。真机 OCR 和后台通知送达仍需逐项验证。


如果目标设备返回代理提醒配额为零（如 1700002），先核对华为当前开发指南中的普通应用限制。需要开放能力审批的场景，请用自己的 AppGallery Connect 应用提交申请，通过后重新生成 Profile 并手动签名。[华为后台代理提醒开发指南](https://developer.huawei.com/consumer/en/doc/doccenter-capabilities/agent-powered-reminder/)

可使用 Node.js 24 在本机运行纯逻辑测试：在工程根目录分别执行 `node tests/planner.mjs` 和 `node tests/focus.mjs`。HarmonyOS 编译和设备联动另行验收。


