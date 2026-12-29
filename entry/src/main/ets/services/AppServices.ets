import { common } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { AppContextHolder } from '../common/AppContext';
import { AppPreferences } from '../data/Preferences';
import { KomikkuDatabase } from '../data/Database';
import { httpGetBytes } from '../net/HttpClient';
import { SourceEngine } from '../sources/SourceEngine';
import { PluginImporter } from '../sources/PluginImporter';
import { descrambleBytes, parseAidFromUrl, parseFileNameFromUrl } from '../sources/ImageDecoder';
import {
  Chapter,
  DownloadItem,
  ImageDecodeConfig,
  Manga,
  ReaderSettings,
  SourceRecord,
  SourceRule,
  createReaderSettings
} from '../model/Models';
import { TaskScheduler } from './TaskScheduler';

/** 目录已存在时 mkdirSync 会抛 File exists，这里先检查再创建。 */
function ensureDirectory(dir: string): void {
  try {
    if (fileIo.accessSync(dir)) {
      return;
    }
  } catch (_err) {
    // 不存在或不可访问，继续创建
  }
  try {
    fileIo.mkdirSync(dir, true);
  } catch (err) {
    let exists: boolean = false;
    try {
      exists = fileIo.accessSync(dir);
    } catch (_ignored) {
      exists = false;
    }
    if (!exists) {
      throw new Error(String(err));
    }
  }
}

function fileExtension(url: string): string {
  const clean: string = url.split('?')[0].toLowerCase();
  const candidates: string[] = ['.jpg', '.jpeg', '.png', '.webp', '.gif', '.bmp', '.avif'];
  for (let i = 0; i < candidates.length; i++) {
    if (clean.endsWith(candidates[i])) {
      return candidates[i];
    }
  }
  return '.jpg';
}

function padIndex(index: number): string {
  const text: string = String(index + 1);
  return text.length >= 4 ? text : '0000'.substring(0, 4 - text.length) + text;
}

/**
 * 应用唯一服务容器。
 * EntryAbility、UIAbility、备份扩展与 WorkScheduler 扩展都通过 initialize/ready 复用同一个初始化 Promise，
 * 避免重复打开数据库或重复注册后台任务。
 */
export class AppServices {
  private static instance: AppServices | undefined = undefined;
  private static readyPromise: Promise<void> | undefined = undefined;

  private context: common.Context;
  readonly prefs: AppPreferences;
  readonly db: KomikkuDatabase;
  readonly engine: SourceEngine;
  readonly importer: PluginImporter;
  reader: ReaderSettings = createReaderSettings();

  private constructor(context: common.Context) {
    this.context = context;
    this.prefs = new AppPreferences();
    this.db = new KomikkuDatabase();
    this.engine = new SourceEngine();
    this.importer = new PluginImporter(this.db, this.engine);
  }

  static initialize(context: common.Context): void {
    AppContextHolder.set(context);
    if (AppServices.readyPromise === undefined) {
      const instance: AppServices = new AppServices(context);
      AppServices.instance = instance;
      AppServices.readyPromise = instance.open();
    }
  }

  static async ready(): Promise<AppServices> {
    if (AppServices.readyPromise === undefined || AppServices.instance === undefined) {
      throw new Error('AppServices has not been initialized');
    }
    await AppServices.readyPromise;
    return AppServices.instance;
  }

  private async open(): Promise<void> {
    await this.prefs.init(this.context);
    await this.db.init(this.context);
    await this.purgeLegacyBundledSources();
    this.reader = await this.loadReaderSettings();
    this.scheduleTasks();
  }

  /** 升级安装时清除旧版本自动导入的内置图源，保证应用不附带任何图源。 */
  private async purgeLegacyBundledSources(): Promise<void> {
    const sources: SourceRecord[] = await this.db.getSources();
    for (let i = 0; i < sources.length; i++) {
      if (sources[i].origin === 'bundled') {
        await this.db.deleteSource(sources[i].id);
      }
    }
  }

  private async loadReaderSettings(): Promise<ReaderSettings> {
    const settings: ReaderSettings = createReaderSettings();
    settings.mode = await this.prefs.getNumber('reader.mode', settings.mode);
    settings.direction = await this.prefs.getNumber('reader.direction', settings.direction);
    settings.zoom = await this.prefs.getNumber('reader.zoom', settings.zoom);
    settings.autoUpdate = await this.prefs.getBoolean('reader.autoUpdate', settings.autoUpdate);
    settings.updateIntervalHours = await this.prefs.getNumber('reader.updateIntervalHours', settings.updateIntervalHours);
    settings.downloadOnlyWifi = await this.prefs.getBoolean('reader.downloadOnlyWifi', settings.downloadOnlyWifi);
    settings.preloadPages = await this.prefs.getNumber('reader.preloadPages', settings.preloadPages);
    settings.incognito = await this.prefs.getBoolean('reader.incognito', settings.incognito);
    settings.downloadedOnly = await this.prefs.getBoolean('reader.downloadedOnly', settings.downloadedOnly);
    return settings;
  }

  async saveReaderSettings(settings: ReaderSettings): Promise<void> {
    this.reader = settings;
    await this.prefs.putNumber('reader.mode', settings.mode);
    await this.prefs.putNumber('reader.direction', settings.direction);
    await this.prefs.putNumber('reader.zoom', settings.zoom);
    await this.prefs.putBoolean('reader.autoUpdate', settings.autoUpdate);
    await this.prefs.putNumber('reader.updateIntervalHours', settings.updateIntervalHours);
    await this.prefs.putBoolean('reader.downloadOnlyWifi', settings.downloadOnlyWifi);
    await this.prefs.putNumber('reader.preloadPages', settings.preloadPages);
    await this.prefs.putBoolean('reader.incognito', settings.incognito);
    await this.prefs.putBoolean('reader.downloadedOnly', settings.downloadedOnly);
    this.scheduleTasks();
  }

  private scheduleTasks(): void {
    if (this.reader.autoUpdate) {
      try {
        TaskScheduler.enableLibraryUpdate(this.reader.updateIntervalHours);
      } catch (_err) {
        // 启动阶段不因系统任务不可用阻塞 UI。
      }
    } else {
      TaskScheduler.disableLibraryUpdate();
    }
  }

  async refreshLibrary(recordErrors: boolean): Promise<number> {
    const mangas: Manga[] = await this.db.getFavorites();
    const sources: SourceRecord[] = await this.db.getSources();
    let updated: number = 0;
    for (let i = 0; i < mangas.length; i++) {
      const manga: Manga = mangas[i];
      let source: SourceRecord | undefined = undefined;
      for (let j = 0; j < sources.length; j++) {
        if (sources[j].id === manga.source && sources[j].enabled) {
          source = sources[j];
          break;
        }
      }
      if (source === undefined) {
        continue;
      }
      try {
        const chapters: Chapter[] = await this.engine.getChapterList(source.rule, manga.url, manga.id);
        for (let k = 0; k < chapters.length; k++) {
          await this.db.upsertChapter(chapters[k]);
        }
        manga.lastUpdate = Date.now();
        manga.nextUpdate = Date.now() + this.reader.updateIntervalHours * 60 * 60 * 1000;
        await this.db.upsertManga(manga);
        updated++;
      } catch (err) {
        if (recordErrors) {
          const error: BusinessError = err as BusinessError;
          await this.db.upsertUpdateError({
            sourceId: manga.source,
            mangaId: manga.id,
            message: error.message === undefined ? String(err) : error.message,
            timestamp: Date.now()
          });
        }
      }
    }
    return updated;
  }

  /** 下载单张图片字节，并按书源配置执行切块还原。 */
  private async imageBytesForRule(rule: SourceRule, url: string): Promise<ArrayBuffer> {
    const bytes: ArrayBuffer = await httpGetBytes(url, rule.headers);
    const decode: ImageDecodeConfig | undefined = rule.imageDecode;
    if (decode === undefined || decode.kind !== 'jm-scramble') {
      return bytes;
    }
    const aid: number = parseAidFromUrl(url);
    const fileName: string = parseFileNameFromUrl(url);
    const descrambled: ArrayBuffer | null = await descrambleBytes(bytes, aid, fileName, decode.scrambleId);
    return descrambled === null ? bytes : descrambled;
  }

  /** 在线阅读时把需要还原的图片预下载到本地缓存，返回可供 Image 组件显示的路径。 */
  async prepareOnlinePages(rule: SourceRule, pages: string[]): Promise<string[]> {
    const decode: ImageDecodeConfig | undefined = rule.imageDecode;
    if (decode === undefined || decode.kind !== 'jm-scramble' || pages.length === 0) {
      return pages;
    }
    const result: string[] = [];
    for (let i = 0; i < pages.length; i++) {
      const url: string = pages[i];
      if (url.startsWith('/') || url.startsWith('file://')) {
        result.push(url);
        continue;
      }
      const aid: number = parseAidFromUrl(url);
      const fileName: string = parseFileNameFromUrl(url);
      const raw: ArrayBuffer = await httpGetBytes(url, rule.headers);
      const descrambled: ArrayBuffer | null = await descrambleBytes(raw, aid, fileName, decode.scrambleId);
      if (descrambled === null) {
        result.push(url);
        continue;
      }
      const dir: string = `${this.context.filesDir}/decoded/${aid}`;
      ensureDirectory(dir);
      const path: string = `${dir}/${fileName}.png`;
      let file: fileIo.File | undefined = undefined;
      try {
        const mode: number = fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC;
        file = await fileIo.open(path, mode);
        await fileIo.write(file.fd, descrambled);
      } finally {
        if (file !== undefined) {
          await fileIo.close(file);
        }
      }
      result.push(path);
    }
    return result;
  }

  async downloadChapter(chapter: Chapter): Promise<Chapter> {
    const manga: Manga | undefined = await this.db.getMangaById(chapter.mangaId);
    if (manga === undefined) {
      throw new Error('漫画不存在');
    }
    let pages: string[] = chapter.pages;
    let activeRule: SourceRule | undefined = undefined;
    if (pages.length === 0) {
      const sources: SourceRecord[] = await this.db.getSources();
      let source: SourceRecord | undefined = undefined;
      for (let i = 0; i < sources.length; i++) {
        if (sources[i].id === manga.source && sources[i].enabled) {
          source = sources[i];
          break;
        }
      }
      if (source === undefined) {
        throw new Error('没有可用的在线书源来解析图片页');
      }
      activeRule = source.rule;
      pages = await this.engine.getPageList(source.rule, chapter.url);
      await this.db.upsertDownload({
        chapterId: chapter.id,
        mangaId: chapter.mangaId,
        status: 1,
        progress: 0,
        filePath: '',
        createdAt: Date.now()
      });
    }
    if (pages.length === 0) {
      throw new Error('章节没有图片页');
    }
    const dir: string = `${this.context.filesDir}/downloads/${manga.id}/${chapter.id}`;
    ensureDirectory(dir);
    const localPages: string[] = [];
    for (let i = 0; i < pages.length; i++) {
      if (pages[i].startsWith('/') || pages[i].startsWith('file://')) {
        localPages.push(pages[i]);
        continue;
      }
      const bytes: ArrayBuffer = activeRule === undefined
        ? await httpGetBytes(pages[i])
        : await this.imageBytesForRule(activeRule, pages[i]);
      const path: string = `${dir}/${padIndex(i)}${fileExtension(pages[i])}`;
      let file: fileIo.File | undefined = undefined;
      try {
        const mode: number = fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC;
        file = fileIo.openSync(path, mode);
        fileIo.writeSync(file.fd, bytes);
      } finally {
        if (file !== undefined) {
          fileIo.closeSync(file);
        }
      }
      localPages.push(path);
      await this.db.upsertDownload({
        chapterId: chapter.id,
        mangaId: chapter.mangaId,
        status: 1,
        progress: Math.round((i + 1) * 100 / pages.length),
        filePath: dir,
        createdAt: Date.now()
      });
    }
    chapter.pages = localPages;
    chapter.downloaded = true;
    chapter.downloadPath = dir;
    await this.db.upsertChapter(chapter);
    await this.db.upsertDownload({
      chapterId: chapter.id,
      mangaId: chapter.mangaId,
      status: 2,
      progress: 100,
      filePath: dir,
      createdAt: Date.now()
    });
    return chapter;
  }

  async exportBackupText(): Promise<string> {
    return await this.db.exportBackup(this.reader);
  }
}
