import { common } from '@kit.AbilityKit';

/**
 * 单一应用上下文持有者。EntryAbility、备份扩展与系统调度扩展共享同一入口，
 * 避免每个页面或 Ability 重复创建数据库、偏好和网络实例。
 */
export class AppContextHolder {
  private static ctx: common.Context | undefined = undefined;

  static set(context: common.Context): void {
    if (AppContextHolder.ctx === undefined) {
      AppContextHolder.ctx = context;
    }
  }

  static override(context: common.Context): void {
    AppContextHolder.ctx = context;
  }

  static has(): boolean {
    return AppContextHolder.ctx !== undefined;
  }

  static get(): common.Context {
    if (AppContextHolder.ctx === undefined) {
      throw new Error('Application context has not been initialized');
    }
    return AppContextHolder.ctx;
  }
}
