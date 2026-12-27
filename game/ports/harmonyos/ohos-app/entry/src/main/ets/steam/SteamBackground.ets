// [PAL4_OHOS 路线] Steam 资源下载/安装全流程后台保活与通知栏进度条。
// 前台一次性申请 MODE_TASK_KEEPING + SUBMODE_NORMAL_NOTIFICATION 长时任务
// （需签名 ACL ohos.permission.KEEP_BACKGROUND_RUNNING_SYSTEM），覆盖下载与本地安装全程，
// 不消耗短时任务每日配额；进度统一由本应用自己的 downloadTemplate 通知（id=681821）
// 显示并每 30 秒刷新，避免与系统长时任务通知同 id 发布造成通知中心重复渲染。
// 长时任务不可用时降级为短时任务 requestSuspendDelay + 同一条进度通知。
import { common, wantAgent, WantAgent } from '@kit.AbilityKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { notificationManager } from '@kit.NotificationKit';
import notification from '@ohos.notification';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN: number = 0x0000;
const TAG: string = 'PAL4/SteamBG';
const TITLE: string = '仙剑四 Steam 资源下载';
const INSTALL_TITLE: string = '仙剑四 Steam 资源安装';
const UPDATE_INTERVAL_MS: number = 1500;
const HEARTBEAT_INTERVAL_MS: number = 30000;
const PROGRESS_NOTIFICATION_ID: number = 681821;
const MAX_SUSPEND_RENEWALS: number = 12;
const RENEW_LEAD_MS: number = 30000;

export class SteamBackground {
  private ctx: common.UIAbilityContext;
  private agent: WantAgent | null = null;
  private agentReady: boolean = false;
  private taskId: number = -1;
  private stopped: boolean = false;
  private fallback: boolean = false;
  private lastUpdateMs: number = 0;
  private lastPercent: number = -1;
  private lastFileName: string = '正在准备 Steam 资源下载…';
  private heartbeatTimer: number = -1;
  private cancelListenerRegistered: boolean = false;

  private onCancel = (info: backgroundTaskManager.ContinuousTaskCancelInfo): void => {
    if (this.taskId < 0 || (info.id >= 0 && info.id !== this.taskId)) return;
    hilog.warn(DOMAIN, TAG, 'continuousTaskCancel id=%{public}d reason=%{public}d detailed=%{public}d',
      info.id, info.reason, info.detailedReason ?? -1);
    this.taskId = -1;
    this.stopHeartbeat();
    this.fallback = true;
    this.suspendLost = true;
    this.publishTemplate(this.currentTitle(), this.lastFileName, this.lastPercent);
  };

  private suspendId: number = -1;
  private suspendTitle: string = '';
  private suspendRenewals: number = 0;
  private suspendLost: boolean = false;
  private renewTimer: number = -1;
  private phaseActive: boolean = false;
  private phaseTitle: string = TITLE;
  private phaseWarn: boolean = false;
  private phaseLastMs: number = 0;
  private phaseLastPercent: number = -1;

  constructor(ctx: common.UIAbilityContext) {
    this.ctx = ctx;
  }

  isActive(): boolean {
    return this.taskId >= 0 || this.fallback || this.phaseActive;
  }

  isComputeActive(): boolean {
    return this.taskId >= 0;
  }

  isSuspendLost(): boolean {
    return this.suspendLost;
  }

  private async ensureCancelListener(): Promise<void> {
    if (this.cancelListenerRegistered) return;
    try {
      backgroundTaskManager.on('continuousTaskCancel', this.onCancel);
      this.cancelListenerRegistered = true;
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'on continuousTaskCancel failed: %{public}s', JSON.stringify(e));
    }
  }

  private async ensureAgent(): Promise<void> {
    if (this.agentReady) return;
    this.agentReady = true;
    try {
      const info: wantAgent.WantAgentInfo = {
        wants: [{
          bundleName: 'com.pal4.zhaowen',
          abilityName: 'EntryAbility',
          parameters: { steamEntry: 'setup' }
        }],
        actionType: wantAgent.OperationType.START_ABILITY,
        actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG],
        requestCode: 0
      };
      this.agent = await wantAgent.getWantAgent(info);
      hilog.info(DOMAIN, TAG, 'getWantAgent ok');
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'getWantAgent failed: %{public}s', JSON.stringify(e));
      this.agent = null;
    }
  }

  private stopRenewTimer(): void {
    if (this.renewTimer >= 0) {
      clearTimeout(this.renewTimer);
      this.renewTimer = -1;
    }
  }

  private scheduleRenew(delayMs: number): void {
    this.stopRenewTimer();
    const wait: number = Math.max(10000, delayMs - RENEW_LEAD_MS);
    this.renewTimer = setTimeout(() => {
      this.renewTimer = -1;
      if (!this.phaseActive || this.suspendId < 0) return;
      if (this.suspendRenewals >= MAX_SUSPEND_RENEWALS) {
        hilog.warn(DOMAIN, TAG, 'suspend renew limit reached=%{public}d', this.suspendRenewals);
        this.suspendLost = true;
        return;
      }
      // 主动续期：在到期前先释放旧短时任务再立即申请新任务。
      // 实测在超时回调内调用 requestSuspendDelay 会返回 9900002（Transient task verification failed）。
      this.cancelSuspend();
      this.suspendRenewals++;
      this.requestSuspend(this.suspendTitle);
    }, wait);
  }

  private requestSuspend(reason: string): void {
    if (this.suspendId >= 0) return;
    try {
      const info: backgroundTaskManager.DelaySuspendInfo =
        backgroundTaskManager.requestSuspendDelay(reason, () => {
          hilog.warn(DOMAIN, TAG, 'suspend delay expiring, renewals=%{public}d', this.suspendRenewals);
          this.suspendId = -1;
          this.stopRenewTimer();
          this.suspendLost = true;
        });
      this.suspendId = info.requestId;
      this.suspendLost = false;
      hilog.info(DOMAIN, TAG, 'requestSuspendDelay ok requestId=%{public}d delayMs=%{public}d renewals=%{public}d',
        info.requestId, info.actualDelayTime, this.suspendRenewals);
      if (this.phaseActive) this.scheduleRenew(info.actualDelayTime);
      backgroundTaskManager.getTransientTaskInfo().then((taskInfo) => {
        hilog.info(DOMAIN, TAG, 'transient quota remainingMs=%{public}d tasks=%{public}d',
          taskInfo.remainingQuota, taskInfo.transientTasks.length);
      }).catch(() => {});
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'requestSuspendDelay failed: %{public}s', JSON.stringify(e));
      this.stopRenewTimer();
      this.suspendLost = true;
    }
  }

  private cancelSuspend(): void {
    this.stopRenewTimer();
    if (this.suspendId < 0) return;
    const id: number = this.suspendId;
    this.suspendId = -1;
    try {
      backgroundTaskManager.cancelSuspendDelay(id);
      hilog.info(DOMAIN, TAG, 'cancelSuspendDelay ok requestId=%{public}d', id);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'cancelSuspendDelay failed: %{public}s', JSON.stringify(e));
    }
  }

  private currentTitle(): string {
    return this.phaseActive ? this.phaseTitle : TITLE;
  }

  private progressText(detail: string): string {
    return this.phaseActive ? '安装 · ' + detail : detail;
  }

  // 登录阶段的短时任务与通知：覆盖连接验证等没有真实网络传输的耗时步骤。
  async beginPhase(title: string, detail: string, percent: number = 0,
    warnBackground: boolean = false): Promise<void> {
    await this.endPhase();
    this.phaseActive = true;
    this.phaseTitle = title;
    this.phaseWarn = warnBackground;
    this.suspendTitle = title;
    this.suspendRenewals = 0;
    this.suspendLost = false;
    this.requestSuspend(title);
    await this.publishTemplate(title, detail, percent);
  }

  // 下载→安装切换：复用前台已申请的长时任务，只切换进度通知标题与文案。
  // 后台禁止新申请长时任务（9800005 on background），因此全程不释放、不重申请。
  async beginInstallPhase(title: string, detail: string, percent: number = 0): Promise<void> {
    await this.endPhase();
    this.phaseActive = true;
    this.phaseTitle = title;
    this.phaseWarn = false;
    this.suspendTitle = title;
    this.suspendRenewals = 0;
    this.suspendLost = false;
    this.lastFileName = detail;
    this.lastPercent = percent;
    if (this.taskId >= 0) {
      hilog.info(DOMAIN, TAG, 'install phase reused taskId=%{public}d', this.taskId);
      await this.ensureCancelListener();
      this.startHeartbeat();
    } else {
      // 前台未拿到长时任务时降级为短时任务 + 前台提示。
      this.phaseWarn = true;
      this.requestSuspend(title);
    }
    const text: string = this.phaseWarn ? this.progressText(detail) + '（请保持前台）' : this.progressText(detail);
    await this.publishTemplate(title, text, percent);
  }

  updatePhase(detail: string, percent: number, force: boolean = false): void {
    if (!this.phaseActive) return;
    const value: number = Math.max(0, Math.min(100, Math.round(percent)));
    const now: number = Date.now();
    if (!force && now - this.phaseLastMs < UPDATE_INTERVAL_MS && value === this.phaseLastPercent) return;
    this.phaseLastMs = now;
    this.phaseLastPercent = value;
    this.lastFileName = detail;
    this.lastPercent = value;
    this.publishTemplate(this.phaseTitle, this.progressText(detail), value);
  }

  async endPhase(): Promise<void> {
    this.cancelSuspend();
    if (!this.phaseActive) return;
    this.phaseActive = false;
    this.phaseWarn = false;
    try {
      await notificationManager.cancel(PROGRESS_NOTIFICATION_ID);
      hilog.info(DOMAIN, TAG, 'phase notification cancelled');
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'cancel phase notification failed: %{public}s', JSON.stringify(e));
    }
  }

  async start(): Promise<void> {
    if (this.taskId >= 0) return;
    this.stopped = false;
    await this.ensureAgent();
    try {
      // 前台一次性申请 MODE_TASK_KEEPING 长时任务，覆盖下载 + 本地安装全程。
      // 不再混入 MODE_DATA_TRANSFER：其 10 分钟通知计时器只认 notificationManager.publish，
      // 而用长时任务通知 id 发布又会触发通知中心重复渲染两条进度条。
      const request: backgroundTaskManager.ContinuousTaskRequest =
        new backgroundTaskManager.ContinuousTaskRequest();
      request.backgroundTaskModes = [backgroundTaskManager.BackgroundTaskMode.MODE_TASK_KEEPING];
      request.backgroundTaskSubmodes = [
        backgroundTaskManager.BackgroundTaskSubmode.SUBMODE_NORMAL_NOTIFICATION
      ];
      if (this.agent !== null) request.wantAgent = this.agent;
      const supported: boolean = request.isModeSupported();
      hilog.info(DOMAIN, TAG, 'MODE_TASK_KEEPING isModeSupported=%{public}d', supported ? 1 : 0);
      if (!supported) throw new Error('MODE_TASK_KEEPING unsupported');
      const notice: backgroundTaskManager.ContinuousTaskNotification =
        await backgroundTaskManager.startBackgroundRunning(this.ctx, request);
      this.taskId = notice.continuousTaskId ?? -1;
      this.fallback = false;
      hilog.info(DOMAIN, TAG, 'keeping startBackgroundRunning ok taskId=%{public}d notificationId=%{public}d',
        this.taskId, notice.notificationId);
      await this.ensureCancelListener();
      this.startHeartbeat();
      await this.publishTemplate(TITLE, this.lastFileName, this.lastPercent < 0 ? 0 : this.lastPercent);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'MODE_TASK_KEEPING start failed: %{public}s', JSON.stringify(e));
      this.taskId = -1;
      this.fallback = true;
      this.requestSuspend(TITLE);
      await this.publishTemplate(TITLE, this.lastFileName, this.lastPercent < 0 ? 0 : this.lastPercent);
    }
  }

  private async publishTemplate(title: string, fileName: string, percent: number): Promise<void> {
    if (this.stopped) return;
    const value: number = Math.max(0, Math.min(100, Math.round(percent)));
    const text: string = (this.phaseActive && this.phaseWarn && !this.phaseTitle.startsWith(INSTALL_TITLE))
      ? fileName + '（请保持前台）' : fileName;
    try {
      const enabled: boolean = await notificationManager.isNotificationEnabled();
      if (!enabled) {
        await notificationManager.requestEnableNotification(this.ctx);
      }
      const template: notificationManager.NotificationTemplate = {
        name: 'downloadTemplate',
        data: { title, fileName: text, progressValue: value }
      };
      const content: notificationManager.NotificationContent = {
        contentType: notification.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
        normal: { title, text }
      };
      const req: notificationManager.NotificationRequest = {
        id: PROGRESS_NOTIFICATION_ID,
        content,
        template
      };
      if (this.agent !== null) req.wantAgent = this.agent;
      await notificationManager.publish(req);
      hilog.info(DOMAIN, TAG, 'downloadTemplate published title=%{public}s percent=%{public}d', title, value);
    } catch (e) {
      const msg: string = JSON.stringify(e);
      // 1600009：通知已被取消/停止，任务收尾时的并发发布属预期，不刷屏。
      if (!msg.includes('1600009')) {
        hilog.warn(DOMAIN, TAG, 'publishTemplate failed: %{public}s', msg);
      }
    }
  }

  private startHeartbeat(): void {
    this.stopHeartbeat();
    this.heartbeatTimer = setInterval(() => {
      if (this.stopped || this.taskId < 0) {
        this.stopHeartbeat();
        return;
      }
      // 每 30 秒刷新唯一进度通知，保持通知栏进度可见与系统活跃度。
      this.publishTemplate(this.currentTitle(), this.progressText(this.lastFileName),
        this.lastPercent < 0 ? 0 : this.lastPercent);
    }, HEARTBEAT_INTERVAL_MS);
  }

  private stopHeartbeat(): void {
    if (this.heartbeatTimer >= 0) {
      clearInterval(this.heartbeatTimer);
      this.heartbeatTimer = -1;
    }
  }

  update(fileName: string, percent: number, force: boolean = false): void {
    const value: number = Math.max(0, Math.min(100, Math.round(percent)));
    const now: number = Date.now();
    if (!force && now - this.lastUpdateMs < UPDATE_INTERVAL_MS && value === this.lastPercent) return;
    this.lastUpdateMs = now;
    this.lastPercent = value;
    this.lastFileName = fileName;
    this.publishTemplate(this.currentTitle(), this.progressText(fileName), value);
  }

  async stop(): Promise<void> {
    this.stopped = true;
    this.stopHeartbeat();
    await this.endPhase();
    if (this.cancelListenerRegistered) {
      this.cancelListenerRegistered = false;
      try {
        backgroundTaskManager.off('continuousTaskCancel', this.onCancel);
      } catch (e) {
        hilog.warn(DOMAIN, TAG, 'off continuousTaskCancel failed: %{public}s', JSON.stringify(e));
      }
    }
    if (this.taskId >= 0) {
      const id: number = this.taskId;
      this.taskId = -1;
      try {
        await backgroundTaskManager.stopBackgroundRunning(this.ctx, id);
        hilog.info(DOMAIN, TAG, 'stopBackgroundRunning ok taskId=%{public}d', id);
      } catch (e) {
        hilog.warn(DOMAIN, TAG, 'stopBackgroundRunning failed: %{public}s', JSON.stringify(e));
      }
    }
    if (this.fallback) {
      this.fallback = false;
      try {
        await notificationManager.cancel(PROGRESS_NOTIFICATION_ID);
        hilog.info(DOMAIN, TAG, 'fallback notification cancelled');
      } catch (e) {
        hilog.warn(DOMAIN, TAG, 'cancel fallback notification failed: %{public}s', JSON.stringify(e));
      }
    }
  }
}
