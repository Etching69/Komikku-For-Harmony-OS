import { BackupExtensionAbility, BundleVersion, fileIo } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppContextHolder } from '../common/AppContext';
import { AppServices } from '../services/AppServices';

const DOMAIN: number = 0x0000;
const TAG: string = 'KomikkuBackupAbility';
const BACKUP_FILE: string = 'komikku-backup.json';

export default class EntryBackupAbility extends BackupExtensionAbility {
  onBackup(): void {
    void this.runBackup();
  }

  async onBackupEx(backupInfo: string): Promise<string> {
    await this.runBackup();
    return JSON.stringify({ type: 'backup', errorCode: 0, errorInfo: 'ok' });
  }

  onRestore(bundleVersion: BundleVersion): void {
    void this.runRestore();
  }

  async onRestoreEx(bundleVersion: BundleVersion, restoreInfo: string): Promise<string> {
    const count: number = await this.runRestore();
    return JSON.stringify({ type: 'restore', errorCode: 0, errorInfo: `restored ${count} manga` });
  }

  onProcess(): string {
    return JSON.stringify({ progress: 100 });
  }

  private async services(): Promise<AppServices> {
    const context: common.Context = this.context;
    AppContextHolder.override(context);
    AppServices.initialize(context);
    return await AppServices.ready();
  }

  private backupPath(): string {
    return `${this.context.backupDir}/${BACKUP_FILE}`;
  }

  private async runBackup(): Promise<void> {
    try {
      const services: AppServices = await this.services();
      const text: string = await services.exportBackupText();
      fileIo.mkdirSync(this.context.backupDir, true);
      const path: string = this.backupPath();
      let file: fileIo.File | undefined = undefined;
      try {
        const mode: number = fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC;
        file = fileIo.openSync(path, mode);
        fileIo.writeSync(file.fd, text);
      } finally {
        if (file !== undefined) {
          fileIo.closeSync(file);
        }
      }
      hilog.info(DOMAIN, TAG, 'backup written to %{public}s', path);
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'backup failed: %{public}s', String(err));
      throw new Error(String(err));
    }
  }

  private async runRestore(): Promise<number> {
    try {
      const services: AppServices = await this.services();
      const path: string = this.backupPath();
      const text: string = fileIo.readTextSync(path);
      const count: number = await services.db.importBackup(text);
      hilog.info(DOMAIN, TAG, 'restored %{public}d manga', count);
      return count;
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'restore failed: %{public}s', String(err));
      throw new Error(String(err));
    }
  }
}
