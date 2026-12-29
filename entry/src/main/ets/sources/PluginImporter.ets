import { fileIo, picker, Filter, ListFileOptions } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { common } from '@kit.AbilityKit';
import { BusinessError, zlib } from '@kit.BasicServicesKit';
import { httpGet } from '../net/HttpClient';
import { AppContextHolder } from '../common/AppContext';
import { KomikkuDatabase } from '../data/Database';
import {
  Chapter,
  Manga,
  RemoteRuleRef,
  SourceRecord,
  SourceRule,
  createChapter,
  createManga
} from '../model/Models';
import { SourceEngine } from './SourceEngine';

function errorText(err: Object): string {
  const error: BusinessError = err as BusinessError;
  return error.message === undefined ? String(err) : error.message;
}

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

function fileNameFromUri(uri: string): string {
  const raw: string = uri.substring(uri.lastIndexOf('/') + 1);
  const query: number = raw.indexOf('?');
  const name: string = query >= 0 ? raw.substring(0, query) : raw;
  try {
    return decodeURIComponent(name);
  } catch (_err) {
    return name;
  }
}

function safeFileName(name: string): string {
  return name.replace(/[^a-zA-Z0-9._\-\u4e00-\u9fa5]/g, '_');
}

function isImageFile(name: string): boolean {
  const lower: string = name.toLowerCase();
  return lower.endsWith('.jpg') || lower.endsWith('.jpeg') || lower.endsWith('.png') ||
    lower.endsWith('.webp') || lower.endsWith('.gif') || lower.endsWith('.bmp') ||
    lower.endsWith('.avif');
}

function joinPath(dir: string, relative: string): string {
  if (relative.startsWith('/')) {
    return `${dir}${relative}`;
  }
  return `${dir}/${relative}`;
}

export class PluginImporter {
  private db: KomikkuDatabase;
  private engine: SourceEngine;

  constructor(db: KomikkuDatabase, engine: SourceEngine) {
    this.db = db;
    this.engine = engine;
  }

  private static assertDeclarativeOnly(text: string): void {
    const lower: string = text.toLowerCase();
    const forbidden: string[] = [
      '"script"', '"code"', '"dex"', '"apk"', '"js"', '"classloader"',
      'javascript:', 'eval(', 'new function', '<script', '</script'
    ];
    for (let i = 0; i < forbidden.length; i++) {
      if (lower.includes(forbidden[i])) {
        throw new Error('规则包含可执行内容，仅允许导入纯声明式 JSON 数据');
      }
    }
  }

  private static extractRemoteRefs(parsed: Object): RemoteRuleRef[] {
    const result: RemoteRuleRef[] = [];
    const record: Record<string, Object> = parsed as Record<string, Object>;
    const value: Object | undefined = record['entries'];
    if (Array.isArray(value)) {
      const list: Object[] = value as Object[];
      for (let i = 0; i < list.length; i++) {
        const item: Record<string, Object> = list[i] as Record<string, Object>;
        const url: string = item['url'] === undefined ? '' : String(item['url']);
        const name: string = item['name'] === undefined ? `规则 ${i + 1}` : String(item['name']);
        if (url.startsWith('https://')) {
          result.push({ url: url, name: name });
        }
      }
    }
    return result;
  }

  private static extractRules(parsed: Object): SourceRule[] {
    if (Array.isArray(parsed)) {
      return parsed as SourceRule[];
    }
    const record: Record<string, Object> = parsed as Record<string, Object>;
    const keys: string[] = ['sources', 'rules', 'plugins'];
    for (let i = 0; i < keys.length; i++) {
      const value: Object | undefined = record[keys[i]];
      if (Array.isArray(value)) {
        return value as SourceRule[];
      }
    }
    return [parsed as SourceRule];
  }

  private static makeRecord(rule: SourceRule, origin: string): SourceRecord {
    return {
      id: rule.id,
      name: rule.name,
      lang: rule.lang,
      version: rule.version,
      enabled: true,
      isNsfw: rule.isNsfw,
      origin: origin,
      importedAt: Date.now(),
      rule: rule
    };
  }

  async importFromText(text: string, origin: string): Promise<number> {
    PluginImporter.assertDeclarativeOnly(text);
    const parsed: Object = JSON.parse(text) as Object;
    const rules: SourceRule[] = PluginImporter.extractRules(parsed);
    let imported: number = 0;
    for (let i = 0; i < rules.length; i++) {
      const normalized: SourceRule = SourceEngine.normalizeRule(rules[i]);
      SourceEngine.assertRule(normalized);
      await this.db.upsertSource(PluginImporter.makeRecord(normalized, origin));
      imported++;
    }
    return imported;
  }

  async importFromUrl(url: string): Promise<number> {
    if (!url.startsWith('https://') && !url.startsWith('http://')) {
      throw new Error('规则仓库 URL 必须是 http/https');
    }
    const text: string = await httpGet(url);
    PluginImporter.assertDeclarativeOnly(text);
    const parsed: Object = JSON.parse(text) as Object;
    const refs: RemoteRuleRef[] = PluginImporter.extractRemoteRefs(parsed);
    if (refs.length > 0) {
      let count: number = 0;
      for (let i = 0; i < refs.length; i++) {
        const body: string = await httpGet(refs[i].url);
        count += await this.importFromText(body, refs[i].url);
      }
      return count;
    }
    return await this.importFromText(text, url);
  }

  private async readTextFromUri(uri: string): Promise<string> {
    try {
      return await fileIo.readText(uri);
    } catch (_err) {
      // 某些文件选择器返回的是 content URI，回退到 fd + UTF-8 解码。
    }
    let file: fileIo.File | undefined = undefined;
    try {
      file = await fileIo.open(uri, fileIo.OpenMode.READ_ONLY);
      const stat: fileIo.Stat = await fileIo.stat(file.fd);
      const buffer: ArrayBuffer = new ArrayBuffer(stat.size);
      await fileIo.read(file.fd, buffer);
      const decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
      return decoder.decodeToString(new Uint8Array(buffer));
    } catch (err) {
      throw new Error(`读取文件失败: ${errorText(err as Object)}`);
    } finally {
      if (file !== undefined) {
        await fileIo.close(file);
      }
    }
  }

  static async writeTextToUri(uri: string, text: string): Promise<void> {
    let file: fileIo.File | undefined = undefined;
    try {
      const mode: number = fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC;
      file = fileIo.openSync(uri, mode);
      fileIo.writeSync(file.fd, text);
    } catch (err) {
      throw new Error(`写入文件失败: ${errorText(err as Object)}`);
    } finally {
      if (file !== undefined) {
        fileIo.closeSync(file);
      }
    }
  }

  async importFromFile(): Promise<number> {
    const context: common.Context = AppContextHolder.get();
    const documentPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(context);
    const options: picker.DocumentSelectOptions = {
      fileSuffixFilters: ['.json', '.komikku.json'],
      maxSelectNumber: 1,
      selectMode: picker.DocumentSelectMode.FILE
    };
    const uris: string[] = await documentPicker.select(options);
    if (uris.length === 0) {
      return 0;
    }
    const text: string = await this.readTextFromUri(uris[0]);
    return await this.importFromText(text, uris[0]);
  }

  async saveBackup(text: string): Promise<string> {
    const context: common.Context = AppContextHolder.get();
    const documentPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(context);
    const options: picker.DocumentSaveOptions = {
      newFileNames: [`komikku-backup-${Date.now()}.json`],
      fileSuffixChoices: ['Komikku 备份|.json']
    };
    const uris: string[] = await documentPicker.save(options);
    if (uris.length === 0) {
      throw new Error('未选择备份保存位置');
    }
    await PluginImporter.writeTextToUri(uris[0], text);
    return uris[0];
  }

  async restoreBackup(): Promise<number> {
    const context: common.Context = AppContextHolder.get();
    const documentPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(context);
    const options: picker.DocumentSelectOptions = {
      fileSuffixFilters: ['.json', '.tachibk'],
      maxSelectNumber: 1,
      selectMode: picker.DocumentSelectMode.FILE
    };
    const uris: string[] = await documentPicker.select(options);
    if (uris.length === 0) {
      return 0;
    }
    const text: string = await this.readTextFromUri(uris[0]);
    return await this.db.importBackup(text);
  }

  private async createLocalManga(title: string, source: string, pages: string[], path: string): Promise<Manga> {
    const manga: Manga = createManga();
    manga.source = source;
    manga.url = path;
    manga.title = title;
    manga.originalTitle = title;
    manga.favorite = true;
    manga.initialized = true;
    manga.description = `本地导入，共 ${pages.length} 页`;
    manga.cover = pages.length > 0 ? pages[0] : '';
    const mangaId: number = await this.db.upsertManga(manga);
    manga.id = mangaId;
    const chapter: Chapter = createChapter();
    chapter.mangaId = mangaId;
    chapter.url = path;
    chapter.name = '本地章节';
    chapter.chapterNumber = 1;
    chapter.sourceOrder = 1;
    chapter.pages = pages;
    chapter.downloaded = true;
    chapter.downloadPath = path;
    await this.db.upsertChapter(chapter);
    return manga;
  }

  async importLocalArchive(): Promise<Manga> {
    const context: common.Context = AppContextHolder.get();
    const documentPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(context);
    const options: picker.DocumentSelectOptions = {
      fileSuffixFilters: ['.cbz', '.zip'],
      maxSelectNumber: 1,
      selectMode: picker.DocumentSelectMode.FILE
    };
    const uris: string[] = await documentPicker.select(options);
    if (uris.length === 0) {
      throw new Error('未选择 CBZ/ZIP 文件');
    }
    const uri: string = uris[0];
    const displayName: string = fileNameFromUri(uri);
    const baseName: string = displayName.replace(/\.(cbz|zip)$/i, '');
    const importDir: string = `${context.filesDir}/imports`;
    const libraryDir: string = `${context.filesDir}/local`;
    ensureDirectory(importDir);
    ensureDirectory(libraryDir);
    const archivePath: string = `${importDir}/${Date.now()}_${safeFileName(displayName)}`;
    const outputDir: string = `${libraryDir}/${Date.now()}_${safeFileName(baseName)}`;
    fileIo.copyFileSync(uri, archivePath);
    ensureDirectory(outputDir);
    try {
      const decompressOptions: zlib.Options = {};
      await zlib.decompressFile(archivePath, outputDir, decompressOptions);
    } catch (err) {
      throw new Error(`解压 CBZ/ZIP 失败: ${errorText(err as Object)}`);
    }
    const filter: Filter = { suffix: ['.jpg', '.jpeg', '.png', '.webp', '.gif', '.bmp', '.avif'] };
    const listOptions: ListFileOptions = { recursion: true, filter: filter };
    const files: string[] = fileIo.listFileSync(outputDir, listOptions);
    files.sort((a: string, b: string): number => a.localeCompare(b));
    const pages: string[] = [];
    for (let i = 0; i < files.length; i++) {
      if (isImageFile(files[i])) {
        pages.push(joinPath(outputDir, files[i]));
      }
    }
    if (pages.length === 0) {
      throw new Error('归档中没有可识别的图片页');
    }
    return await this.createLocalManga(baseName, 'local', pages, archivePath);
  }

  async importLocalFolder(): Promise<Manga> {
    const context: common.Context = AppContextHolder.get();
    const documentPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(context);
    const options: picker.DocumentSelectOptions = {
      maxSelectNumber: 1,
      selectMode: picker.DocumentSelectMode.FOLDER
    };
    const uris: string[] = await documentPicker.select(options);
    if (uris.length === 0) {
      throw new Error('未选择本地漫画目录');
    }
    const uri: string = uris[0];
    const filter: Filter = { suffix: ['.jpg', '.jpeg', '.png', '.webp', '.gif', '.bmp', '.avif'] };
    const listOptions: ListFileOptions = { recursion: true, filter: filter };
    const files: string[] = fileIo.listFileSync(uri, listOptions);
    files.sort((a: string, b: string): number => a.localeCompare(b));
    const pages: string[] = [];
    for (let i = 0; i < files.length; i++) {
      if (isImageFile(files[i])) {
        pages.push(joinPath(uri, files[i]));
      }
    }
    if (pages.length === 0) {
      throw new Error('目录中没有可识别的图片页');
    }
    return await this.createLocalManga(fileNameFromUri(uri), 'local-folder', pages, uri);
  }

  async importGalleryUrls(text: string): Promise<number> {
    const lines: string[] = text.split(/\r?\n/);
    const sources: SourceRecord[] = await this.db.getSources();
    let imported: number = 0;
    for (let i = 0; i < lines.length; i++) {
      const url: string = lines[i].trim();
      if (!url.startsWith('https://') && !url.startsWith('http://')) {
        continue;
      }
      let matched: SourceRecord | undefined = undefined;
      for (let j = 0; j < sources.length; j++) {
        if (sources[j].enabled && url.startsWith(sources[j].rule.baseUrl)) {
          matched = sources[j];
          break;
        }
      }
      let manga: Manga = createManga();
      let chapter: Chapter = createChapter();
      if (matched !== undefined) {
        try {
          manga = await this.engine.getMangaDetails(matched.rule, url);
          manga.favorite = true;
          const mangaId: number = await this.db.upsertManga(manga);
          manga.id = mangaId;
          const chapters: Chapter[] = await this.engine.getChapterList(matched.rule, url, mangaId);
          for (let k = 0; k < chapters.length; k++) {
            await this.db.upsertChapter(chapters[k]);
          }
          imported++;
          continue;
        } catch (_err) {
          // 回退为纯 URL 图库条目，不中断后续批量导入。
        }
      }
      manga.source = 'external-gallery';
      manga.url = url;
      manga.title = fileNameFromUri(url) || url;
      manga.originalTitle = manga.title;
      manga.favorite = true;
      manga.initialized = true;
      manga.cover = url;
      const mangaId: number = await this.db.upsertManga(manga);
      chapter.mangaId = mangaId;
      chapter.url = url;
      chapter.name = '外部图库';
      chapter.chapterNumber = 1;
      chapter.sourceOrder = 1;
      chapter.pages = [url];
      await this.db.upsertChapter(chapter);
      imported++;
    }
    return imported;
  }
}
