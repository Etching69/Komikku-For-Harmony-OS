import { workScheduler } from '@kit.BackgroundTasksKit';
import { BusinessError } from '@kit.BasicServicesKit';

const BUNDLE_NAME: string = 'app.komikku.hmos';
const ABILITY_NAME: string = 'LibraryUpdateExtensionAbility';
const WORK_ID: number = 1001;
const MIN_REPEAT_MS: number = 2 * 60 * 60 * 1000;

/**
 * WorkManager / 前台常驻服务的鸿蒙替代：
 * 只向系统注册带网络与电量约束的延迟任务，不保活、不监听开机广播。
 */
export class TaskScheduler {
  static enableLibraryUpdate(intervalHours: number): void {
    const hours: number = intervalHours > 0 ? intervalHours : 12;
    const work: workScheduler.WorkInfo = {
      workId: WORK_ID,
      bundleName: BUNDLE_NAME,
      abilityName: ABILITY_NAME,
      isPersisted: true,
      isRepeat: true,
      repeatCycleTime: Math.max(MIN_REPEAT_MS, hours * 60 * 60 * 1000),
      networkType: workScheduler.NetworkType.NETWORK_TYPE_ANY,
      isCharging: false,
      parameters: {
        task: 'library-update',
        wifiOnly: 'false'
      }
    };
    try {
      workScheduler.stopWork(work, true);
    } catch (_err) {
      // 首次注册时无需停止旧任务。
    }
    try {
      workScheduler.startWork(work);
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      throw new Error(`系统任务注册失败: ${error.message === undefined ? '未知错误' : error.message}`);
    }
  }

  static disableLibraryUpdate(): void {
    const work: workScheduler.WorkInfo = {
      workId: WORK_ID,
      bundleName: BUNDLE_NAME,
      abilityName: ABILITY_NAME
    };
    try {
      workScheduler.stopWork(work, true);
    } catch (_err) {
      // 未注册时忽略。
    }
  }
}
