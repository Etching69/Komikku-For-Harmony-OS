import { WorkSchedulerExtensionAbility, workScheduler } from '@kit.BackgroundTasksKit';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppContextHolder } from '../common/AppContext';
import { AppServices } from '../services/AppServices';

const DOMAIN: number = 0x0000;
const TAG: string = 'KomikkuWorkScheduler';

/**
 * 替代 Android WorkManager / 常驻前台服务。
 * 仅在系统允许的条件任务窗口执行增量刷新，不申请常驻后台、不注册开机广播。
 */
export default class LibraryUpdateExtensionAbility extends WorkSchedulerExtensionAbility {
  onWorkStart(work: workScheduler.WorkInfo): void {
    void this.runRefresh(work);
  }

  onWorkStop(work: workScheduler.WorkInfo): void {
    hilog.info(DOMAIN, TAG, 'work stopped: %{public}d', work.workId);
  }

  private async runRefresh(work: workScheduler.WorkInfo): Promise<void> {
    try {
      const context: common.Context = this.context;
      AppContextHolder.override(context);
      AppServices.initialize(context);
      const services: AppServices = await AppServices.ready();
      const count: number = await services.refreshLibrary(true);
      hilog.info(DOMAIN, TAG, 'work %{public}d refreshed %{public}d manga', work.workId, count);
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'work %{public}d failed: %{public}s', work.workId, String(err));
    }
  }
}
