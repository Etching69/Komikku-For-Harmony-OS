import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';

export const PREFERENCES_STORE_NAME: string = 'komikku_settings';

/**
 * Android SharedPreferences / AndroidPreferenceStore 的等价实现。
 * 只保留一个 Preferences 实例，批量写入后统一 flush。
 */
export class AppPreferences {
  private store: preferences.Preferences | undefined = undefined;

  async init(context: common.Context): Promise<void> {
    if (this.store === undefined) {
      this.store = await preferences.getPreferences(context, PREFERENCES_STORE_NAME);
    }
  }

  private ensure(): preferences.Preferences {
    if (this.store === undefined) {
      throw new Error('Preferences is not initialized');
    }
    return this.store;
  }

  async getString(key: string, defaultValue: string): Promise<string> {
    const value: preferences.ValueType = await this.ensure().get(key, defaultValue);
    return value as string;
  }

  async getNumber(key: string, defaultValue: number): Promise<number> {
    const value: preferences.ValueType = await this.ensure().get(key, defaultValue);
    return value as number;
  }

  async getBoolean(key: string, defaultValue: boolean): Promise<boolean> {
    const value: preferences.ValueType = await this.ensure().get(key, defaultValue);
    return value as boolean;
  }

  async putString(key: string, value: string): Promise<void> {
    await this.ensure().put(key, value);
    await this.ensure().flush();
  }

  async putNumber(key: string, value: number): Promise<void> {
    await this.ensure().put(key, value);
    await this.ensure().flush();
  }

  async putBoolean(key: string, value: boolean): Promise<void> {
    await this.ensure().put(key, value);
    await this.ensure().flush();
  }

  async remove(key: string): Promise<void> {
    await this.ensure().delete(key);
    await this.ensure().flush();
  }
}
