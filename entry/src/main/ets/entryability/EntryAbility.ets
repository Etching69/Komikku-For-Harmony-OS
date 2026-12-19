import { preferences } from '@kit.ArkData';
import { AbilityConstant, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { AppContextHolder } from '../common/AppContext';
import { AppServices } from '../services/AppServices';
import { PREFERENCES_STORE_NAME } from '../data/Preferences';

const DOMAIN: number = 0x0000;
const TAG: string = 'KomikkuEntryAbility';

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    this.applySavedTheme();
    AppContextHolder.set(this.context);
    AppServices.initialize(this.context);
    this.storePendingUri(want);
    hilog.info(DOMAIN, TAG, 'Ability onCreate');
  }

  /** 启动时同步读取已保存的主题偏好，避免进入页面前闪一下浅色。 */
  private applySavedTheme(): void {
    let target: ConfigurationConstant.ColorMode = ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET;
    try {
      const store: preferences.Preferences = preferences.getPreferencesSync(this.context, {
        name: PREFERENCES_STORE_NAME
      });
      const saved: preferences.ValueType = store.getSync('dark_mode', '');
      if (saved === 'dark') {
        target = ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
      } else if (saved === 'light') {
        target = ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT;
      }
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'Failed to read saved theme: %{public}s', JSON.stringify(err));
    }
    try {
      this.context.getApplicationContext().setColorMode(target);
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'Failed to set color mode: %{public}s', JSON.stringify(err));
    }
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    this.storePendingUri(want);
  }

  private storePendingUri(want: Want): void {
    const uri: string | undefined = want.uri;
    if (uri === undefined || uri.length === 0) {
      return;
    }
    void this.writePendingUri(uri);
  }

  private async writePendingUri(uri: string): Promise<void> {
    try {
      const services: AppServices = await AppServices.ready();
      await services.prefs.putString('pending_import', uri);
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'Failed to store deep link: %{public}s', String(err));
    }
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, TAG, 'Failed to load content: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, TAG, 'Content loaded');
    });
  }

  onWindowStageDestroy(): void {
    hilog.info(DOMAIN, TAG, 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    hilog.info(DOMAIN, TAG, 'Ability onForeground');
  }

  onBackground(): void {
    hilog.info(DOMAIN, TAG, 'Ability onBackground');
  }

  onDestroy(): void {
    hilog.info(DOMAIN, TAG, 'Ability onDestroy');
  }
}
