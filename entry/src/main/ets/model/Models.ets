/**
 * Komikku 原生版数据契约。
 * 字段命名与 Android/SQLDelight 主模型保持语义对齐，ArkTS 侧统一使用 number 表示 Long，
 * 使用 JSON 字符串保存原 JsonObject / List<String> 等结构化字段。
 */

export enum MangaStatus {
  UNKNOWN = 0,
  ONGOING = 1,
  COMPLETED = 2,
  LICENSED = 3,
  PUBLISHING_FINISHED = 4,
  CANCELLED = 5,
  ON_HIATUS = 6
}

export enum ReaderMode {
  PAGED = 0,
  VERTICAL = 1,
  WEBTOON = 2
}

export enum ReadingDirection {
  LTR = 0,
  RTL = 1
}

export enum TabKey {
  LIBRARY = 0,
  UPDATES = 1,
  HISTORY = 2,
  BROWSE = 3,
  MORE = 4
}

export interface Manga {
  id: number;
  source: string;
  url: string;
  title: string;
  originalTitle: string;
  author: string;
  artist: string;
  description: string;
  genre: string[];
  status: number;
  cover: string;
  favorite: boolean;
  lastUpdate: number;
  nextUpdate: number;
  fetchInterval: number;
  dateAdded: number;
  viewerFlags: number;
  chapterFlags: number;
  coverLastModified: number;
  initialized: boolean;
  updateStrategy: number;
  lastModifiedAt: number;
  favoriteModifiedAt: number;
  version: number;
  notes: string;
  memo: string;
}

export interface Chapter {
  id: number;
  mangaId: number;
  url: string;
  name: string;
  scanlator: string;
  read: boolean;
  bookmark: boolean;
  lastPageRead: number;
  dateFetch: number;
  sourceOrder: number;
  dateUpload: number;
  chapterNumber: number;
  lastModifiedAt: number;
  version: number;
  memo: string;
  pages: string[];
  downloaded: boolean;
  downloadPath: string;
}

export interface Category {
  id: number;
  name: string;
  sort: number;
  flags: number;
}

export interface MangaCategory {
  mangaId: number;
  categoryId: number;
}

export interface HistoryEntry {
  id: number;
  mangaId: number;
  chapterId: number;
  readAt: number;
  lastPageRead: number;
  sessionDuration: number;
}

export interface Track {
  id: number;
  mangaId: number;
  serviceId: string;
  remoteId: string;
  status: number;
  score: number;
  lastChapterRead: number;
  totalChapters: number;
  isPrivate: boolean;
  title: string;
}

export interface DownloadItem {
  chapterId: number;
  mangaId: number;
  status: number;
  progress: number;
  filePath: string;
  createdAt: number;
}

export interface SavedSearch {
  id: number;
  sourceId: string;
  name: string;
  query: string;
  filters: string;
}

export interface UpdateError {
  sourceId: string;
  mangaId: number;
  message: string;
  timestamp: number;
}

export interface SourceEndpoints {
  popular: string;
  latest: string;
  search: string;
  details: string;
  chapters: string;
  pages: string;
}

export interface JsonFieldMap {
  title: string;
  url: string;
  cover: string;
  author: string;
  artist: string;
  description: string;
  genre: string;
  status: string;
  chapterName: string;
  chapterUrl: string;
  chapterNumber: string;
  chapterDate: string;
  pageUrl: string;
}

export interface JsonRuleConfig {
  listPath: string;
  detailsPath: string;
  chaptersPath: string;
  pagesPath: string;
  fields: JsonFieldMap;
}

export interface HtmlProfile {
  itemPattern: string;
  patterns: Record<string, string>;
}

export interface HtmlRuleConfig {
  itemPattern: string;
  patterns: Record<string, string>;
  profiles?: Record<string, HtmlProfile>;
}

/** 动态域名解析配置：从发布页/入口页解析当前可用域名，替代固定 baseUrl。 */
export interface DynamicDomainConfig {
  entryUrl: string;
  publishUrl: string;
  fallbackDomains: string[];
  ttlMinutes: number;
}

/** 图片后处理配置：scramble 类取值表示按切块算法还原图片。 */
export interface ImageDecodeConfig {
  kind: string;
  scrambleId: number;
}

/** 搜索快捷入口：query 匹配 pattern 时，直接按 urlTemplate 定位详情，不走站内搜索。 */
export interface SearchByIdConfig {
  pattern: string;
  urlTemplate: string;
}

export interface SourceRule {
  id: string;
  name: string;
  lang: string;
  version: number;
  baseUrl: string;
  kind: string;
  supportsLatest: boolean;
  isNsfw: boolean;
  headers: Record<string, string>;
  endpoints: SourceEndpoints;
  json: JsonRuleConfig | undefined;
  html: HtmlRuleConfig | undefined;
  dynamicDomain?: DynamicDomainConfig;
  imageDecode?: ImageDecodeConfig;
  searchById?: SearchByIdConfig;
  /** 搜索框留空时使用的默认关键词（部分站点空查询会跳错误页）。 */
  searchFallbackQuery?: string;
}

export interface SourceRecord {
  id: string;
  name: string;
  lang: string;
  version: number;
  enabled: boolean;
  isNsfw: boolean;
  origin: string;
  importedAt: number;
  rule: SourceRule;
}

export interface MangaPage {
  items: Manga[];
  hasNextPage: boolean;
}

export interface RemoteRuleRef {
  name: string;
  url: string;
}

export interface PluginBundle {
  version: number;
  sources: SourceRule[];
  rules: SourceRule[];
  plugins: SourceRule[];
  entries: RemoteRuleRef[];
}

export interface ReaderSettings {
  mode: number;
  direction: number;
  zoom: number;
  autoUpdate: boolean;
  updateIntervalHours: number;
  downloadOnlyWifi: boolean;
  preloadPages: number;
  incognito: boolean;
  downloadedOnly: boolean;
}

export interface BackupSnapshot {
  version: number;
  exportedAt: number;
  mangas: Manga[];
  chapters: Chapter[];
  categories: Category[];
  mangaCategories: MangaCategory[];
  history: HistoryEntry[];
  tracks: Track[];
  downloads: DownloadItem[];
  savedSearches: SavedSearch[];
  sources: SourceRecord[];
  reader: ReaderSettings;
}

export function createManga(): Manga {
  const now: number = Date.now();
  return {
    id: 0,
    source: '',
    url: '',
    title: '',
    originalTitle: '',
    author: '',
    artist: '',
    description: '',
    genre: [],
    status: MangaStatus.UNKNOWN,
    cover: '',
    favorite: false,
    lastUpdate: 0,
    nextUpdate: 0,
    fetchInterval: 0,
    dateAdded: now,
    viewerFlags: 0,
    chapterFlags: 0,
    coverLastModified: 0,
    initialized: false,
    updateStrategy: 0,
    lastModifiedAt: now,
    favoriteModifiedAt: 0,
    version: 0,
    notes: '',
    memo: '{}'
  };
}

export function createChapter(): Chapter {
  const now: number = Date.now();
  return {
    id: 0,
    mangaId: 0,
    url: '',
    name: '',
    scanlator: '',
    read: false,
    bookmark: false,
    lastPageRead: 0,
    dateFetch: now,
    sourceOrder: 0,
    dateUpload: 0,
    chapterNumber: -1,
    lastModifiedAt: now,
    version: 1,
    memo: '{}',
    pages: [],
    downloaded: false,
    downloadPath: ''
  };
}

export function createReaderSettings(): ReaderSettings {
  return {
    mode: ReaderMode.PAGED,
    direction: ReadingDirection.LTR,
    zoom: 1,
    autoUpdate: false,
    updateIntervalHours: 12,
    downloadOnlyWifi: true,
    preloadPages: 3,
    incognito: false,
    downloadedOnly: false
  };
}

export function createSourceRule(): SourceRule {
  const fields: JsonFieldMap = {
    title: 'title',
    url: 'url',
    cover: 'cover',
    author: 'author',
    artist: 'artist',
    description: 'description',
    genre: 'genre',
    status: 'status',
    chapterName: 'name',
    chapterUrl: 'url',
    chapterNumber: 'number',
    chapterDate: 'date',
    pageUrl: 'url'
  };
  const json: JsonRuleConfig = {
    listPath: 'data',
    detailsPath: 'data',
    chaptersPath: 'data.chapters',
    pagesPath: 'data.pages',
    fields: fields
  };
  return {
    id: '',
    name: '',
    lang: 'zh',
    version: 1,
    baseUrl: '',
    kind: 'json',
    supportsLatest: true,
    isNsfw: false,
    headers: {},
    endpoints: {
      popular: '/popular?page={page}',
      latest: '/latest?page={page}',
      search: '/search?q={query}&page={page}',
      details: '/manga?url={mangaUrl}',
      chapters: '/chapters?url={mangaUrl}',
      pages: '/pages?url={chapterUrl}'
    },
    json: json,
    html: undefined
  };
}

export function stringArrayToJson(values: string[]): string {
  return JSON.stringify(values);
}

export function jsonToStringArray(text: string): string[] {
  if (text.length === 0) {
    return [];
  }
  try {
    const parsed: Object = JSON.parse(text) as Object;
    if (Array.isArray(parsed)) {
      const result: string[] = [];
      const items: Object[] = parsed as Object[];
      for (let i = 0; i < items.length; i++) {
        result.push(String(items[i]));
      }
      return result;
    }
    return [];
  } catch (_err) {
    return [];
  }
}

export function statusLabel(status: number): string {
  switch (status) {
    case MangaStatus.ONGOING:
      return '连载中';
    case MangaStatus.COMPLETED:
      return '已完结';
    case MangaStatus.LICENSED:
      return '已授权';
    case MangaStatus.PUBLISHING_FINISHED:
      return '出版结束';
    case MangaStatus.CANCELLED:
      return '已取消';
    case MangaStatus.ON_HIATUS:
      return '暂停';
    default:
      return '未知';
  }
}
