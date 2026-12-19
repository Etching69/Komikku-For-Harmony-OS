import { common, ConfigurationConstant } from '@kit.AbilityKit';
import { resourceManager } from '@kit.LocalizationKit';
import { window } from '@kit.ArkUI';
import { AppContextHolder } from './AppContext';

/** 暗色模式偏好键：'dark' 强制暗色，'light' 强制浅色，缺省跟随系统。 */
export const DARK_MODE_PREF: string = 'dark_mode';

/** 当前应用生效的颜色模式是否为暗色。 */
export function isDarkColorMode(): boolean {
  try {
    const config: resourceManager.Configuration = AppContextHolder.get().resourceManager.getConfigurationSync();
    return config.colorMode === resourceManager.ColorMode.DARK;
  } catch (_err) {
    return false;
  }
}

/** 手动切换应用颜色模式；resources/dark 下的颜色资源会随模式自动生效。 */
export function applyColorMode(dark: boolean): void {
  const app: common.ApplicationContext = AppContextHolder.get().getApplicationContext();
  app.setColorMode(dark ? ConfigurationConstant.ColorMode.COLOR_MODE_DARK :
    ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT);
}

/** 状态栏图标颜色跟随应用主题：暗色用白字，浅色用黑字。 */
export async function syncSystemBars(dark: boolean): Promise<void> {
  try {
    const win: window.Window = await window.getLastWindow(AppContextHolder.get());
    await win.setWindowSystemBarProperties({
      statusBarContentColor: dark ? '#FFFFFF' : '#000000'
    });
  } catch (_err) {
    // 系统栏颜色设置失败不影响主题切换。
  }
}
