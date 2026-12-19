import { mediaquery, promptAction } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { fileUri } from '@kit.CoreFileKit';
import { AppServices } from '../services/AppServices';
import { applyColorMode, DARK_MODE_PREF, isDarkColorMode, syncSystemBars } from '../common/Theme';
import {
  Category,
  Chapter,
  DownloadItem,
  HistoryEntry,
  Manga,
  MangaPage,
  ReaderMode,
  ReaderSettings,
  ReadingDirection,
  SavedSearch,
  SourceRecord,
  TabKey,
  UpdateError,
  createReaderSettings,
  statusLabel
} from '../model/Models';

function copyReaderSettings(settings: ReaderSettings): ReaderSettings {
  return {
    mode: settings.mode,
    direction: settings.direction,
    zoom: settings.zoom,
    autoUpdate: settings.autoUpdate,
    updateIntervalHours: settings.updateIntervalHours,
    downloadOnlyWifi: settings.downloadOnlyWifi,
    preloadPages: settings.preloadPages,
    incognito: settings.incognito,
    downloadedOnly: settings.downloadedOnly
  };
}

/** 图源内容页顶部搜索区完全展开时的高度（vp）。 */
const SOURCE_HEADER_FULL_HEIGHT: number = 192;
/** 底部导航栏高度（vp）。 */
const BOTTOM_NAV_HEIGHT: number = 64;
/** 滚动多少距离后完全收起/展开顶部搜索区与底部导航栏。 */
const SOURCE_CHROME_SCROLL_DISTANCE: number = 140;

@Entry
@Component
struct Index {
  @State isWide: boolean = false;
  @State selectedTab: number = TabKey.LIBRARY;
  @State busy: boolean = false;
  @State statusMessage: string = '正在初始化…';
  @State errorDialogVisible: boolean = false;
  @State disclaimerVisible: boolean = false;
  @State deleteSourceDialogVisible: boolean = false;
  @State deleteSourceName: string = '';
  @State errorDialogMessage: string = '';
  @State library: Manga[] = [];
  @State allMangas: Manga[] = [];
  @State history: HistoryEntry[] = [];
  @State browseResults: Manga[] = [];
  @State chapters: Chapter[] = [];
  @State sources: SourceRecord[] = [];
  @State categories: Category[] = [];
  @State savedSearches: SavedSearch[] = [];
  @State downloads: DownloadItem[] = [];
  @State updateErrors: UpdateError[] = [];
  @State reader: ReaderSettings = createReaderSettings();
  @State currentManga: Manga | undefined = undefined;
  @State readerChapter: Chapter | undefined = undefined;
  @State currentPage: number = 0;
  @State readerControlsVisible: boolean = false;
  @State readerViewportWidth: number = 0;
  @State readerScale: number = 1;
  private swiperController: SwiperController = new SwiperController();
  private readerScroller: Scroller = new Scroller();
  private readerScrollY: number = 0;
  private readerViewportHeight: number = 0;
  private readerContentHeight: number = 0;
  @State navIndicatorX: number = 0;
  @State navBarWidth: number = 0;
  private chapterSwitching: boolean = false;
  @State librarySearch: string = '';
  @State chapterFilter: string = 'all';
  @State chapterSortAsc: boolean = false;
  @State selectedSourceId: string = '';
  @State searchQuery: string = '';
  @State importUrl: string = '';
  @State importText: string = '';
  @State newCategoryName: string = '';
  @State newSearchName: string = '';
  @State browsePage: number = 0;
  @State browseHasMore: boolean = false;
  @State browseMode: number = 0;
  @State browsingSourceId: string = '';
  @State sourceManageVisible: boolean = false;
  @State browseError: string = '';
  @State historyViewMode: number = 0;
  /** 图源内容页滚动收起进度：0 完全展开，1 完全收起。 */
  @State sourceChromeCollapse: number = 0;
  @State darkMode: boolean = false;

  private services: AppServices | undefined = undefined;
  private pendingDeleteSourceId: string = '';
  private historyTitlesRepaired: boolean = false;
  private pinchBaseScale: number = 1;
  private breakpointListener: mediaquery.MediaQueryListener | undefined = undefined;
  private breakpointCallback: (result: mediaquery.MediaQueryResult) => void =
    (result: mediaquery.MediaQueryResult): void => {
      this.isWide = result.matches;
    };

  aboutToAppear(): void {
    this.registerBreakpoint();
    void this.checkDisclaimer();
    void this.bootstrap();
  }

  aboutToDisappear(): void {
    if (this.breakpointListener !== undefined) {
      this.breakpointListener.off('change', this.breakpointCallback);
    }
  }

  onBackPress(): boolean {
    if (this.disclaimerVisible) {
      void this.acceptDisclaimer();
      return true;
    }
    if (this.deleteSourceDialogVisible) {
      this.deleteSourceDialogVisible = false;
      this.pendingDeleteSourceId = '';
      return true;
    }
    if (this.errorDialogVisible) {
      this.errorDialogVisible = false;
      return true;
    }
    if (this.readerChapter !== undefined) {
      this.readerChapter = undefined;
      return true;
    }
    if (!this.isWide && this.currentManga !== undefined) {
      this.currentManga = undefined;
      return true;
    }
    if (this.browsingSourceId.length > 0) {
      this.browsingSourceId = '';
      this.sourceChromeCollapse = 0;
      return true;
    }
    if (this.sourceManageVisible) {
      this.sourceManageVisible = false;
      return true;
    }
    return false;
  }

  private registerBreakpoint(): void {
    this.breakpointListener = mediaquery.matchMediaSync('(840vp <= width)');
    this.isWide = this.breakpointListener.matches;
    this.breakpointListener.on('change', this.breakpointCallback);
  }

  // Tab 切换：内容横向淡入 + 选中指示条平移到目标按键下方。
  private switchTab(index: number): void {
    if (this.browsingSourceId.length > 0 || this.sourceManageVisible) {
      this.browsingSourceId = '';
      this.sourceManageVisible = false;
      this.sourceChromeCollapse = 0;
    }
    if (index === this.selectedTab) {
      return;
    }
    const indicator: number = this.navIndicatorXFor(index);
    animateTo({ duration: 220, curve: Curve.EaseOut }, () => {
      this.selectedTab = index;
      this.navIndicatorX = indicator;
    });
    if (index === TabKey.HISTORY && !this.historyTitlesRepaired) {
      this.historyTitlesRepaired = true;
      void this.repairHistoryTitles();
    }
  }

  private navIndicatorXFor(index: number): number {
    const slot: number = this.navBarWidth > 0 ? this.navBarWidth / 4 : 90;
    return index * slot;
  }

  private errorText(err: Object): string {
    const error: BusinessError = err as BusinessError;
    return error.message === undefined ? String(err) : error.message;
  }

  private reportError(title: string, err: Object): void {
    this.errorDialogMessage = `${title}\n${this.errorText(err)}`;
    this.errorDialogVisible = true;
    this.statusMessage = '操作失败，详情已弹窗显示';
  }

  // 首次启动显示免责声明；确认后写入 Preferences，之后不再弹出。
  private async checkDisclaimer(): Promise<void> {
    try {
      const services: AppServices = await AppServices.ready();
      const accepted: boolean = await services.prefs.getBoolean('disclaimer_accepted_v1', false);
      if (!accepted) {
        this.disclaimerVisible = true;
      }
    } catch (_err) {
      // 初始化失败由 bootstrap 的错误弹窗提示，此处不重复弹窗。
    }
  }

  private async acceptDisclaimer(): Promise<void> {
    this.disclaimerVisible = false;
    try {
      const services: AppServices = this.services === undefined ? await AppServices.ready() : this.services;
      await services.prefs.putBoolean('disclaimer_accepted_v1', true);
    } catch (_err) {
      // 写入失败不阻塞使用，下次启动会再次提示。
    }
  }

  private async run(action: () => Promise<void>): Promise<void> {
    this.busy = true;
    try {
      await action();
    } catch (err) {
      this.reportError('操作失败', err as Object);
    } finally {
      this.busy = false;
    }
  }

  private async bootstrap(): Promise<void> {
    await this.run(async (): Promise<void> => {
      const services: AppServices = await AppServices.ready();
      this.services = services;
      this.darkMode = isDarkColorMode();
      void syncSystemBars(this.darkMode);
      await this.refreshAll();
      await this.handlePendingDeepLink();
      this.statusMessage = '就绪';
    });
  }

  private async refreshAll(): Promise<void> {
    const services: AppServices = this.services === undefined ? await AppServices.ready() : this.services;
    this.services = services;
    this.library = await services.db.getFavorites();
    this.allMangas = await services.db.getAllMangas();
    this.history = await services.db.getHistoryByManga(100);
    this.sources = await services.db.getSources();
    this.categories = await services.db.getCategories();
    this.savedSearches = await services.db.getSavedSearches();
    this.downloads = await services.db.getDownloads();
    this.updateErrors = await services.db.getUpdateErrors();
    this.reader = copyReaderSettings(services.reader);
    if (this.selectedSourceId.length === 0 && this.sources.length > 0) {
      this.selectedSourceId = this.sources[0].id;
    }
    if (this.currentManga !== undefined) {
      const refreshed: Manga | undefined = await services.db.getMangaById(this.currentManga.id);
      this.currentManga = refreshed;
      if (refreshed !== undefined) {
        this.chapters = await services.db.getChaptersByMangaId(refreshed.id);
      }
    }
  }

  private async handlePendingDeepLink(): Promise<void> {
    const services: AppServices = this.services === undefined ? await AppServices.ready() : this.services;
    const uri: string = await services.prefs.getString('pending_import', '');
    if (uri.length === 0) {
      return;
    }
    await services.prefs.remove('pending_import');
    this.importUrl = uri;
    this.switchTab(TabKey.MORE);
    this.sourceManageVisible = true;
    this.statusMessage = '已收到导入链接，请在图源管理中确认导入';
  }

  private currentSource(): SourceRecord | undefined {
    for (let i = 0; i < this.sources.length; i++) {
      if (this.sources[i].id === this.selectedSourceId) {
        return this.sources[i];
      }
    }
    return undefined;
  }

  /** 图源 logo 缺省时的首字显示：取名称第一个字符，空名用 '?'。 */
  private sourceInitial(name: string): string {
    const trimmed: string = name.trim();
    return trimmed.length > 0 ? trimmed.charAt(0).toUpperCase() : '?';
  }

  /** 无 logo 时按图源 id 稳定映射到纯色背景。 */
  private sourceLogoColor(seed: string): string {
    const palette: string[] = ['#2F6BFF', '#E5484D', '#12A594', '#F76808', '#8E4EC6', '#0E7C7B', '#D6409F', '#3E63DD'];
    let hash: number = 0;
    for (let i = 0; i < seed.length; i++) {
      hash = (hash * 31 + seed.charCodeAt(i)) >>> 0;
    }
    return palette[hash % palette.length];
  }

  /** 当前图源内容页的图源名称；未打开时返回空串。 */
  private browsingSourceName(): string {
    for (let i = 0; i < this.sources.length; i++) {
      if (this.sources[i].id === this.browsingSourceId) {
        return this.sources[i].name;
      }
    }
    return '';
  }

  /** 点击图源列表项：进入图源内容页并自动加载热门。 */
  private openSourceContent(source: SourceRecord): void {
    this.selectedSourceId = source.id;
    this.browsingSourceId = source.id;
    this.sourceChromeCollapse = 0;
    this.browseResults = [];
    this.browsePage = 0;
    this.browseHasMore = false;
    this.browseMode = 0;
    this.searchQuery = '';
    this.newSearchName = '';
    this.browseError = '';
    void this.browse(0, true);
  }

  /** 示例模板图源只在“更多 > 图源管理”展示，不进入浏览页的图源列表。 */
  private isTemplateSource(source: SourceRecord): boolean {
    if (source.id === 'html-rule-template' || source.id === 'json-rule-template') {
      return true;
    }
    return source.name.indexOf('规则模板') >= 0;
  }

  private browseSources(): SourceRecord[] {
    const result: SourceRecord[] = [];
    for (let i = 0; i < this.sources.length; i++) {
      if (!this.isTemplateSource(this.sources[i])) {
        result.push(this.sources[i]);
      }
    }
    return result;
  }

  /** 暗色模式开关：持久化选择并立即切换应用配色。 */
  private async setDarkMode(enabled: boolean): Promise<void> {
    this.darkMode = enabled;
    try {
      const services: AppServices = this.services === undefined ? await AppServices.ready() : this.services;
      this.services = services;
      await services.prefs.putString(DARK_MODE_PREF, enabled ? 'dark' : 'light');
      applyColorMode(enabled);
      void syncSystemBars(enabled);
      this.statusMessage = enabled ? '已开启暗色模式' : '已关闭暗色模式';
    } catch (err) {
      this.darkMode = !enabled;
      this.reportError('切换暗色模式失败', err as Object);
    }
  }

  /** 图源内容页漫画流滚动：向下浏览收起上下栏，向上浏览逐步展开。 */
  private handleSourceContentScroll(scrollOffset: number): void {
    if (scrollOffset === 0 || (scrollOffset > 0 && this.sourceChromeCollapse >= 1) ||
      (scrollOffset < 0 && this.sourceChromeCollapse <= 0)) {
      return;
    }
    let next: number = this.sourceChromeCollapse + scrollOffset / SOURCE_CHROME_SCROLL_DISTANCE;
    if (next < 0) {
      next = 0;
    } else if (next > 1) {
      next = 1;
    }
    const rounded: number = Math.round(next * 1000) / 1000;
    if (rounded !== this.sourceChromeCollapse) {
      this.sourceChromeCollapse = rounded;
    }
  }

  private filteredLibrary(): Manga[] {
    const query: string = this.librarySearch.trim().toLowerCase();
    if (query.length === 0) {
      return this.library;
    }
    const result: Manga[] = [];
    for (let i = 0; i < this.library.length; i++) {
      const manga: Manga = this.library[i];
      if (manga.title.toLowerCase().includes(query) || manga.author.toLowerCase().includes(query)) {
        result.push(manga);
      }
    }
    return result;
  }

  private filteredChapters(): Chapter[] {
    const result: Chapter[] = [];
    for (let i = 0; i < this.chapters.length; i++) {
      const chapter: Chapter = this.chapters[i];
      if (this.chapterFilter === 'unread' && chapter.read) {
        continue;
      }
      if (this.chapterFilter === 'bookmarked' && !chapter.bookmark) {
        continue;
      }
      if (this.chapterFilter === 'downloaded' && !chapter.downloaded) {
        continue;
      }
      result.push(chapter);
    }
    result.sort((a: Chapter, b: Chapter): number => {
      return this.chapterSortAsc ? a.sourceOrder - b.sourceOrder : b.sourceOrder - a.sourceOrder;
    });
    return result;
  }

  private findMangaById(mangaId: number): Manga | undefined {
    for (let i = 0; i < this.allMangas.length; i++) {
      if (this.allMangas[i].id === mangaId) {
        return this.allMangas[i];
      }
    }
    for (let i = 0; i < this.library.length; i++) {
      if (this.library[i].id === mangaId) {
        return this.library[i];
      }
    }
    for (let i = 0; i < this.browseResults.length; i++) {
      if (this.browseResults[i].id === mangaId) {
        return this.browseResults[i];
      }
    }
    return undefined;
  }

  private isBadMangaTitle(manga: Manga): boolean {
    const title: string = manga.title.trim();
    return title.length === 0 || title === manga.url ||
      title.startsWith('http://') || title.startsWith('https://');
  }

  private titleFromMangaUrl(url: string): string {
    const clean: string = url.split('?')[0].split('#')[0].replace(/\/+$/, '');
    const parts: string[] = clean.split('/');
    for (let i = parts.length - 1; i >= 0; i--) {
      const raw: string = parts[i].trim();
      if (raw.length === 0 || raw === 'album' || raw === 'manga' || raw === 'comic' || raw === 'chapter') {
        continue;
      }
      let decoded: string = raw;
      try {
        decoded = decodeURIComponent(raw);
      } catch (_err) {
        decoded = raw;
      }
      decoded = decoded.replace(/[-_]+/g, ' ').trim();
      if (decoded.length === 0 || decoded.startsWith('http')) {
        continue;
      }
      if (/^\d+$/.test(decoded)) {
        return `漫画 ${decoded}`;
      }
      return decoded;
    }
    return '未知漫画';
  }

  private mangaTitle(mangaId: number): string {
    const manga: Manga | undefined = this.findMangaById(mangaId);
    if (manga === undefined) {
      return '未知漫画';
    }
    if (!this.isBadMangaTitle(manga)) {
      return manga.title.trim();
    }
    const original: string = manga.originalTitle.trim();
    if (original.length > 0 && original !== manga.url &&
      !original.startsWith('http://') && !original.startsWith('https://')) {
      return original;
    }
    return this.titleFromMangaUrl(manga.url);
  }

  private historyCover(mangaId: number): string {
    const manga: Manga | undefined = this.findMangaById(mangaId);
    return manga === undefined ? '' : manga.cover;
  }

  /** 标题为空或退化成 URL 时，用用户导入的当前图源重新解析详情。 */
  private async repairMangaMetadata(manga: Manga): Promise<Manga> {
    if (!this.isBadMangaTitle(manga) || manga.url.length === 0 || manga.source.length === 0) {
      return manga;
    }
    const services: AppServices = this.services === undefined ? await AppServices.ready() : this.services;
    let source: SourceRecord | undefined = undefined;
    for (let i = 0; i < this.sources.length; i++) {
      if (this.sources[i].id === manga.source && this.sources[i].enabled) {
        source = this.sources[i];
        break;
      }
    }
    if (source === undefined) {
      const sources: SourceRecord[] = await services.db.getSources();
      for (let i = 0; i < sources.length; i++) {
        if (sources[i].id === manga.source && sources[i].enabled) {
          source = sources[i];
          break;
        }
      }
    }
    if (source === undefined) {
      return manga;
    }
    try {
      const detail: Manga = await services.engine.getMangaDetails(source.rule, manga.url);
      if (this.isBadMangaTitle(detail)) {
        return manga;
      }
      detail.id = manga.id;
      detail.source = manga.source;
      detail.url = manga.url;
      detail.favorite = manga.favorite;
      detail.lastUpdate = manga.lastUpdate;
      detail.nextUpdate = manga.nextUpdate;
      detail.fetchInterval = manga.fetchInterval;
      detail.dateAdded = manga.dateAdded;
      detail.viewerFlags = manga.viewerFlags;
      detail.chapterFlags = manga.chapterFlags;
      detail.coverLastModified = manga.coverLastModified;
      detail.initialized = true;
      detail.updateStrategy = manga.updateStrategy;
      detail.lastModifiedAt = manga.lastModifiedAt;
      detail.favoriteModifiedAt = manga.favoriteModifiedAt;
      detail.version = manga.version;
      detail.notes = manga.notes;
      detail.memo = manga.memo;
      return detail;
    } catch (_err) {
      return manga;
    }
  }

  /** 首次进入历史页时补修少量缺失标题，避免整列表显示“未知漫画”。 */
  private async repairHistoryTitles(): Promise<void> {
    const services: AppServices = this.services === undefined ? await AppServices.ready() : this.services;
    let repaired: number = 0;
    for (let i = 0; i < this.history.length && repaired < 10; i++) {
      const stored: Manga | undefined = await services.db.getMangaById(this.history[i].mangaId);
      if (stored === undefined || !this.isBadMangaTitle(stored)) {
        continue;
      }
      const fixed: Manga = await this.repairMangaMetadata(stored);
      if (!this.isBadMangaTitle(fixed)) {
        await services.db.upsertManga(fixed);
        repaired++;
      }
    }
    if (repaired > 0) {
      await this.refreshAll();
      this.statusMessage = `已修复 ${repaired} 个历史漫画标题`;
    }
  }

  private gridColumns(): string {
    return this.isWide ? '1fr 1fr 1fr' : '1fr 1fr';
  }

  /** Image 组件不能直接加载沙箱绝对路径，需转成 file:// 沙箱 URI。 */
  private displayPath(path: string): string {
    if (path.length === 0 || path.startsWith('http://') || path.startsWith('https://') ||
      path.startsWith('file://') || path.startsWith('data:')) {
      return path;
    }
    if (!path.startsWith('/')) {
      return path;
    }
    try {
      return fileUri.getUriFromPath(path);
    } catch (_err) {
      return `file://${path}`;
    }
  }

  private readerPages(): string[] {
    const result: string[] = [];
    if (this.readerChapter === undefined) {
      return result;
    }
    const pages: string[] = this.readerChapter.pages;
    if (this.reader.direction === ReadingDirection.RTL) {
      for (let i = pages.length - 1; i >= 0; i--) {
        result.push(this.displayPath(pages[i]));
      }
    } else {
      for (let i = 0; i < pages.length; i++) {
        result.push(this.displayPath(pages[i]));
      }
    }
    return result;
  }

  private async setReaderBool(field: string, value: boolean): Promise<void> {
    const services: AppServices = this.services === undefined ? await AppServices.ready() : this.services;
    const settings: ReaderSettings = copyReaderSettings(this.reader);
    switch (field) {
      case 'autoUpdate':
        settings.autoUpdate = value;
        break;
      case 'downloadOnlyWifi':
        settings.downloadOnlyWifi = value;
        break;
      case 'incognito':
        settings.incognito = value;
        break;
      case 'downloadedOnly':
        settings.downloadedOnly = value;
        break;
      default:
        break;
    }
    await services.saveReaderSettings(settings);
    this.reader = copyReaderSettings(settings);
  }

  private async setReaderNumber(field: string, value: number): Promise<void> {
    const services: AppServices = this.services === undefined ? await AppServices.ready() : this.services;
    const settings: ReaderSettings = copyReaderSettings(this.reader);
    switch (field) {
      case 'mode':
        settings.mode = value;
        break;
      case 'direction':
        settings.direction = value;
        break;
      case 'zoom':
        settings.zoom = Math.max(0.5, Math.min(4, value));
        break;
      case 'updateIntervalHours':
        settings.updateIntervalHours = Math.max(1, Math.min(168, value));
        break;
      case 'preloadPages':
        settings.preloadPages = Math.max(1, Math.min(20, value));
        break;
      default:
        break;
    }
    await services.saveReaderSettings(settings);
    this.reader = copyReaderSettings(settings);
  }

  private async browse(mode: number, reset: boolean): Promise<void> {
    this.busy = true;
    try {
      const services: AppServices = this.services === undefined ? await AppServices.ready() : this.services;
      const source: SourceRecord | undefined = this.currentSource();
      if (source === undefined) {
        this.browseError = '';
        this.statusMessage = '请先选择或导入一个图源';
        return;
      }
      const page: number = reset ? 1 : this.browsePage + 1;
      let result: MangaPage;
      if (mode === 1) {
        result = await services.engine.getLatestUpdates(source.rule, page);
      } else if (mode === 2) {
        result = await services.engine.getSearchManga(source.rule, page, this.searchQuery);
      } else {
        result = await services.engine.getPopularManga(source.rule, page);
      }
      this.browseError = '';
      this.browseMode = mode;
      this.browsePage = page;
      this.browseHasMore = result.hasNextPage;
      this.browseResults = reset ? result.items : this.browseResults.concat(result.items);
      if (reset) {
        this.sourceChromeCollapse = 0;
      }
      this.statusMessage = `图源 ${source.name} 返回 ${result.items.length} 条结果`;
    } catch (err) {
      // 图源请求失败改为页内提示，不弹阻塞式错误弹窗（示例模板图源等 404 场景）。
      this.browseError = this.errorText(err as Object);
      this.statusMessage = '图源请求失败';
    } finally {
      this.busy = false;
    }
  }

  private async openManga(manga: Manga): Promise<void> {
    await this.run(async (): Promise<void> => {
      const services: AppServices = this.services === undefined ? await AppServices.ready() : this.services;
      const fresh: Manga = await this.repairMangaMetadata(manga);
      const id: number = fresh.id > 0 ? fresh.id : await services.db.upsertManga(fresh);
      const saved: Manga | undefined = await services.db.getMangaById(id);
      if (saved === undefined) {
        throw new Error('漫画保存失败');
      }
      this.currentManga = saved;
      this.chapters = await services.db.getChaptersByMangaId(id);
      if (this.chapters.length === 0) {
        await this.fetchChapters(false);
      }
      await this.refreshAll();
    });
  }

  /** 从历史记录一键跳回对应漫画详情。 */
  private async openHistoryEntry(entry: HistoryEntry): Promise<void> {
    await this.run(async (): Promise<void> => {
      const services: AppServices = this.services === undefined ? await AppServices.ready() : this.services;
      const stored: Manga | undefined = await services.db.getMangaById(entry.mangaId);
      if (stored === undefined) {
        this.statusMessage = '该漫画已不存在，无法跳转';
        return;
      }
      const manga: Manga = await this.repairMangaMetadata(stored);
      if (manga !== stored) {
        await services.db.upsertManga(manga);
      }
      this.currentManga = manga;
      this.chapters = await services.db.getChaptersByMangaId(manga.id);
      if (this.chapters.length === 0) {
        await this.fetchChapters(false);
      }
      await this.refreshAll();
    });
  }

  private async fetchChapters(recordErrors: boolean): Promise<void> {
    const manga: Manga | undefined = this.currentManga;
    if (manga === undefined) {
      return;
    }
    const services: AppServices = this.services === undefined ? await AppServices.ready() : this.services;
    let source: SourceRecord | undefined = undefined;
    for (let i = 0; i < this.sources.length; i++) {
      if (this.sources[i].id === manga.source && this.sources[i].enabled) {
        source = this.sources[i];
        break;
      }
    }
    if (source === undefined) {
      if (recordErrors) {
        this.statusMessage = '没有匹配的书源，可先导入规则或使用本地 ZIP/CBZ';
      }
      return;
    }
    try {
      const chapters: Chapter[] = await services.engine.getChapterList(source.rule, manga.url, manga.id);
      for (let i = 0; i < chapters.length; i++) {
        await services.db.upsertChapter(chapters[i]);
      }
      this.chapters = await services.db.getChaptersByMangaId(manga.id);
      this.statusMessage = `已同步 ${chapters.length} 个章节`;
    } catch (err) {
      this.reportError('章节同步失败', err as Object);
    }
  }

  private async toggleFavorite(manga: Manga): Promise<void> {
    await this.run(async (): Promise<void> => {
      const services: AppServices = this.services === undefined ? await AppServices.ready() : this.services;
      const id: number = manga.id > 0 ? manga.id : await services.db.upsertManga(manga);
      await services.db.setFavorite(id, !manga.favorite);
      await this.refreshAll();
    });
  }

  private async toggleChapterRead(chapter: Chapter): Promise<void> {
    await this.run(async (): Promise<void> => {
      const services: AppServices = this.services === undefined ? await AppServices.ready() : this.services;
      await services.db.setChapterRead(chapter.id, !chapter.read);
      await this.refreshAll();
    });
  }

  private async toggleChapterBookmark(chapter: Chapter): Promise<void> {
    await this.run(async (): Promise<void> => {
      const services: AppServices = this.services === undefined ? await AppServices.ready() : this.services;
      await services.db.setChapterBookmark(chapter.id, !chapter.bookmark);
      await this.refreshAll();
    });
  }

  private async downloadChapter(chapter: Chapter): Promise<void> {
    await this.run(async (): Promise<void> => {
      const services: AppServices = this.services === undefined ? await AppServices.ready() : this.services;
      await services.downloadChapter(chapter);
      await this.refreshAll();
      this.statusMessage = '章节已下载到应用私有目录';
    });
  }

  private async clearHistory(): Promise<void> {
    await this.run(async (): Promise<void> => {
      const services: AppServices = this.services === undefined ? await AppServices.ready() : this.services;
      await services.db.clearHistory();
      await this.refreshAll();
    });
  }

  private async refreshLibrary(): Promise<void> {
    await this.run(async (): Promise<void> => {
      const services: AppServices = this.services === undefined ? await AppServices.ready() : this.services;
      const count: number = await services.refreshLibrary(true);
      await this.refreshAll();
      this.statusMessage = `已刷新 ${count} 部收藏漫画`;
    });
  }

  private async openReader(chapter: Chapter): Promise<void> {
    await this.run(async (): Promise<void> => {
      const services: AppServices = this.services === undefined ? await AppServices.ready() : this.services;
      let fresh: Chapter | undefined = await services.db.getChapterById(chapter.id);
      if (fresh === undefined) {
        throw new Error('章节不存在');
      }
      if (fresh.pages.length === 0) {
        const manga: Manga | undefined = await services.db.getMangaById(fresh.mangaId);
        let source: SourceRecord | undefined = undefined;
        if (manga !== undefined) {
          for (let i = 0; i < this.sources.length; i++) {
            if (this.sources[i].id === manga.source && this.sources[i].enabled) {
              source = this.sources[i];
              break;
            }
          }
        }
        if (source === undefined) {
          throw new Error('章节没有图片页，也没有可用书源');
        }
        let pageUrls: string[] = await services.engine.getPageList(source.rule, fresh.url);
        pageUrls = await services.prepareOnlinePages(source.rule, pageUrls);
        fresh.pages = pageUrls;
        await services.db.upsertChapter(fresh);
        fresh = await services.db.getChapterById(chapter.id);
        if (fresh === undefined || fresh.pages.length === 0) {
          throw new Error('未能解析图片页');
        }
      }
      this.readerChapter = fresh;
      this.currentPage = fresh.lastPageRead;
      this.readerControlsVisible = false;
      this.readerScale = 1;
      this.readerScrollY = 0;
      this.readerContentHeight = 0;
      if (!services.reader.incognito) {
        await services.db.addHistory({
          id: 0,
          mangaId: fresh.mangaId,
          chapterId: fresh.id,
          readAt: Date.now(),
          lastPageRead: this.currentPage,
          sessionDuration: 0
        });
      }
    });
  }

  private async onReaderPageChange(index: number): Promise<void> {
    this.currentPage = index;
    const chapter: Chapter | undefined = this.readerChapter;
    if (chapter === undefined) {
      return;
    }
    const services: AppServices = this.services === undefined ? await AppServices.ready() : this.services;
    await services.db.setChapterProgress(chapter.id, index, index >= chapter.pages.length - 1);
    if (!services.reader.incognito) {
      await services.db.updateHistoryProgress(chapter.mangaId, chapter.id, index);
    }
  }

  private readerPageCount(): number {
    return this.readerChapter === undefined ? 0 : this.readerChapter.pages.length;
  }

  private toggleReaderControls(): void {
    this.readerControlsVisible = !this.readerControlsVisible;
  }

  private readerTurnPage(delta: number): void {
    const count: number = this.readerPageCount();
    if (count === 0) {
      return;
    }
    if (this.reader.mode === ReaderMode.PAGED) {
      // 左右模式用 Swiper 控制器翻页，带滑动动画；进度由 Swiper.onChange 保存。
      if (delta > 0 && this.currentPage >= count - 1) {
        void this.autoNextChapter();
        return;
      }
      if (delta < 0 && this.currentPage <= 0) {
        this.lightToast('已经是第一章了');
        return;
      }
      if (delta > 0) {
        this.swiperController.showNext();
      } else {
        this.swiperController.showPrevious();
      }
      return;
    }
    // 上下无级模式按视口高度滚动一屏，带平滑动画。
    const step: number = this.readerViewportHeight > 0 ? this.readerViewportHeight * 0.85 : 600;
    const target: number = Math.max(0, this.readerScrollY + delta * step);
    this.readerScroller.scrollTo({
      xOffset: 0,
      yOffset: target,
      animation: { duration: 260, curve: Curve.Ease }
    });
  }

  // 左右滑动模式：左 1/3 向前（上一页），右 1/3 向后（下一页），中间 1/3 呼出/收起控件。
  private handlePagedTap(event: ClickEvent, width: number): void {
    if (width <= 0) {
      this.toggleReaderControls();
      return;
    }
    const ratio: number = event.x / width;
    if (ratio < 0.3333) {
      this.readerTurnPage(-1);
    } else if (ratio > 0.6667) {
      this.readerTurnPage(1);
    } else {
      this.toggleReaderControls();
    }
  }

  // 上下滑动模式：整屏单击呼出/收起控件，不分屏。
  private handleVerticalTap(): void {
    this.toggleReaderControls();
  }

  // 无级滚动时按滚动位置估算当前页，仅更新显示，不写库（避免高频 IO）。
  private trackScrollPage(yOffset: number): void {
    const count: number = this.readerPageCount();
    this.readerScrollY = yOffset;
    if (count === 0 || this.readerContentHeight <= 0) {
      return;
    }
    const ratio: number = yOffset / this.readerContentHeight;
    const index: number = Math.max(0, Math.min(count - 1, Math.floor(ratio * count)));
    if (index !== this.currentPage) {
      this.currentPage = index;
    }
  }

  private updateReaderScale(scale: number): void {
    this.readerScale = Math.max(0.5, Math.min(4, scale));
  }

  // 无级滚动触底：自动进入下一章（带轻提醒）。
  private onVerticalReachEnd(): void {
    if (this.reader.mode === ReaderMode.VERTICAL) {
      void this.autoNextChapter();
    }
  }

  private lightToast(message: string): void {
    try {
      promptAction.showToast({ message: message, duration: 1200 });
    } catch (_err) {
      this.statusMessage = message;
    }
  }

  // 阅读器末页自动换章：有下一章则切换并轻提示，无则仅提示。
  private async autoNextChapter(): Promise<void> {
    if (this.chapterSwitching) {
      return;
    }
    const chapter: Chapter | undefined = this.readerChapter;
    if (chapter === undefined) {
      return;
    }
    for (let i = 0; i < this.chapters.length; i++) {
      if (this.chapters[i].id === chapter.id) {
        if (i + 1 < this.chapters.length) {
          this.chapterSwitching = true;
          this.lightToast('已自动进入下一章');
          try {
            await this.openReader(this.chapters[i + 1]);
          } finally {
            this.chapterSwitching = false;
          }
        } else {
          this.lightToast('已经是最后一章了');
        }
        return;
      }
    }
  }

  private async moveChapter(delta: number): Promise<void> {
    const chapter: Chapter | undefined = this.readerChapter;
    if (chapter === undefined) {
      return;
    }
    for (let i = 0; i < this.chapters.length; i++) {
      if (this.chapters[i].id === chapter.id) {
        const nextIndex: number = i + delta;
        if (nextIndex >= 0 && nextIndex < this.chapters.length) {
          await this.openReader(this.chapters[nextIndex]);
        } else {
          const text: string = delta > 0 ? '已经是最后一章了' : '已经是第一章了';
          this.lightToast(text);
          this.statusMessage = text;
        }
        return;
      }
    }
  }

  private async addCategory(): Promise<void> {
    await this.run(async (): Promise<void> => {
      const name: string = this.newCategoryName.trim();
      if (name.length === 0) {
        return;
      }
      const services: AppServices = this.services === undefined ? await AppServices.ready() : this.services;
      await services.db.upsertCategory({ id: 0, name: name, sort: this.categories.length, flags: 0 });
      this.newCategoryName = '';
      await this.refreshAll();
    });
  }

  private async deleteCategory(id: number): Promise<void> {
    await this.run(async (): Promise<void> => {
      const services: AppServices = this.services === undefined ? await AppServices.ready() : this.services;
      await services.db.deleteCategory(id);
      await this.refreshAll();
    });
  }

  private async saveCurrentSearch(): Promise<void> {
    await this.run(async (): Promise<void> => {
      const services: AppServices = this.services === undefined ? await AppServices.ready() : this.services;
      await services.db.upsertSavedSearch({
        id: 0,
        sourceId: this.selectedSourceId,
        name: this.newSearchName.trim().length > 0 ? this.newSearchName : this.searchQuery,
        query: this.searchQuery,
        filters: ''
      });
      this.newSearchName = '';
      await this.refreshAll();
      this.statusMessage = '搜索条件已保存';
    });
  }

  private async importFromUrl(): Promise<void> {
    await this.run(async (): Promise<void> => {
      const services: AppServices = this.services === undefined ? await AppServices.ready() : this.services;
      const count: number = await services.importer.importFromUrl(this.importUrl);
      await this.refreshAll();
      this.statusMessage = `已从远程规则导入 ${count} 个图源`;
    });
  }

  private async importFromFile(): Promise<void> {
    await this.run(async (): Promise<void> => {
      const services: AppServices = this.services === undefined ? await AppServices.ready() : this.services;
      const count: number = await services.importer.importFromFile();
      await this.refreshAll();
      this.statusMessage = `已从本地文件导入 ${count} 个图源`;
    });
  }

  private async importPastedJson(): Promise<void> {
    await this.run(async (): Promise<void> => {
      const services: AppServices = this.services === undefined ? await AppServices.ready() : this.services;
      const count: number = await services.importer.importFromText(this.importText, 'pasted');
      await this.refreshAll();
      this.statusMessage = `已从粘贴内容导入 ${count} 个图源`;
    });
  }

  private async importGalleryUrls(): Promise<void> {
    await this.run(async (): Promise<void> => {
      const services: AppServices = this.services === undefined ? await AppServices.ready() : this.services;
      const count: number = await services.importer.importGalleryUrls(this.importText);
      await this.refreshAll();
      this.statusMessage = `已导入 ${count} 个外部图库条目`;
    });
  }

  private async importLocalArchive(): Promise<void> {
    await this.run(async (): Promise<void> => {
      const services: AppServices = this.services === undefined ? await AppServices.ready() : this.services;
      const manga: Manga = await services.importer.importLocalArchive();
      await this.refreshAll();
      this.statusMessage = `已导入本地漫画：${manga.title}`;
    });
  }

  private async importLocalFolder(): Promise<void> {
    await this.run(async (): Promise<void> => {
      const services: AppServices = this.services === undefined ? await AppServices.ready() : this.services;
      const manga: Manga = await services.importer.importLocalFolder();
      await this.refreshAll();
      this.statusMessage = `已导入本地目录：${manga.title}`;
    });
  }

  private async saveBackup(): Promise<void> {
    await this.run(async (): Promise<void> => {
      const services: AppServices = this.services === undefined ? await AppServices.ready() : this.services;
      const text: string = await services.exportBackupText();
      const uri: string = await services.importer.saveBackup(text);
      this.statusMessage = `备份已保存：${uri}`;
    });
  }

  private async restoreBackup(): Promise<void> {
    await this.run(async (): Promise<void> => {
      const services: AppServices = this.services === undefined ? await AppServices.ready() : this.services;
      const count: number = await services.importer.restoreBackup();
      await this.refreshAll();
      this.statusMessage = `已恢复 ${count} 部漫画`;
    });
  }

  private async deleteCurrentManga(): Promise<void> {
    await this.run(async (): Promise<void> => {
      const manga: Manga | undefined = this.currentManga;
      if (manga === undefined) {
        return;
      }
      const services: AppServices = this.services === undefined ? await AppServices.ready() : this.services;
      await services.db.deleteManga(manga.id);
      this.currentManga = undefined;
      await this.refreshAll();
    });
  }

  private async toggleSourceEnabled(record: SourceRecord): Promise<void> {
    await this.run(async (): Promise<void> => {
      const services: AppServices = this.services === undefined ? await AppServices.ready() : this.services;
      await services.db.setSourceEnabled(record.id, !record.enabled);
      await this.refreshAll();
    });
  }

  private requestDeleteSource(record: SourceRecord): void {
    this.pendingDeleteSourceId = record.id;
    this.deleteSourceName = record.name;
    this.deleteSourceDialogVisible = true;
  }

  private async confirmDeleteSource(): Promise<void> {
    const id: string = this.pendingDeleteSourceId;
    this.deleteSourceDialogVisible = false;
    this.pendingDeleteSourceId = '';
    if (id.length === 0) {
      return;
    }
    await this.run(async (): Promise<void> => {
      const services: AppServices = this.services === undefined ? await AppServices.ready() : this.services;
      await services.db.deleteSource(id);
      if (this.selectedSourceId === id) {
        this.selectedSourceId = '';
      }
      if (this.browsingSourceId === id) {
        this.browsingSourceId = '';
      }
      await this.refreshAll();
      this.statusMessage = '已删除图源';
    });
  }

  @Builder
  EmptyState() {
    Column() {
      Text('此处空空如也')
        .fontSize(18)
        .fontColor($r('app.color.text_secondary'))
    }
    .width('100%')
    .height(160)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  TopBar() {
    Row() {
      Text('Komikku')
        .fontSize(22)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text'))
      Text(this.busy ? '处理中…' : this.statusMessage)
        .fontSize(12)
        .fontColor($r('app.color.text_secondary'))
        .maxLines(1)
        .layoutWeight(1)
        .margin({ left: 12, right: 12 })
      Button('刷新')
        .fontSize(12)
        .height(34)
        .backgroundColor($r('app.color.primary'))
        .fontColor(Color.White)
        .onClick(() => {
          void this.refreshLibrary();
        })
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 12, bottom: 12 })
    .alignItems(VerticalAlign.Center)
    .backgroundColor($r('app.color.surface'))
  }

  @Builder
  NavigationButton(index: number, label: string, compact: boolean = false) {
    if (compact) {
      Button(label)
        .fontSize(11)
        .height(48)
        .layoutWeight(1)
        .backgroundColor(Color.Transparent)
        .fontColor(this.selectedTab === index ? $r('app.color.primary') : $r('app.color.text'))
        .onClick(() => {
          this.switchTab(index);
        })
    } else {
      Button(label)
        .fontSize(12)
        .height(42)
        .width(68)
        .backgroundColor(this.selectedTab === index ? $r('app.color.primary') : $r('app.color.surface'))
        .fontColor(this.selectedTab === index ? Color.White : $r('app.color.text'))
        .onClick(() => {
          this.switchTab(index);
        })
    }
  }

  @Builder
  NavigationRail() {
    Column() {
      this.NavigationButton(TabKey.LIBRARY, '书架')
      this.NavigationButton(TabKey.HISTORY, '历史')
      this.NavigationButton(TabKey.BROWSE, '浏览')
      this.NavigationButton(TabKey.MORE, '更多')
    }
    .width(84)
    .height('100%')
    .padding({ top: 12, bottom: 12 })
    .backgroundColor($r('app.color.surface'))
    .justifyContent(FlexAlign.Start)
  }

  @Builder
  BottomNav() {
    Stack({ alignContent: Alignment.BottomStart }) {
      // 选中指示条：随 navIndicatorX 平移到底部对应按键下方。
      Column()
        .width(this.navBarWidth > 0 ? this.navBarWidth / 4 - 8 : 67)
        .height(3)
        .margin({ left: this.navIndicatorX + 4, bottom: 2 })
        .borderRadius(2)
        .backgroundColor($r('app.color.primary'))
      Row() {
        this.NavigationButton(TabKey.LIBRARY, '书架', true)
        this.NavigationButton(TabKey.HISTORY, '历史', true)
        this.NavigationButton(TabKey.BROWSE, '浏览', true)
        this.NavigationButton(TabKey.MORE, '更多', true)
      }
      .width('100%')
      .height(64)
      .padding({ left: 6, right: 6 })
    }
    .width('100%')
    .height(64)
    .backgroundColor($r('app.color.surface'))
    .onAreaChange((_oldValue: Area, newValue: Area) => {
      const width: number = Number(newValue.width);
      if (width > 0 && width !== this.navBarWidth) {
        this.navBarWidth = width;
        this.navIndicatorX = this.navIndicatorXFor(this.selectedTab);
      }
    })
  }

  @Builder
  ContentPane() {
    Stack() {
      if (this.browsingSourceId.length > 0) {
        Column() { this.SourceContentPane() }
          .id('pane_source_content')
          .transition(TransitionEffect.translate({ x: 24 }).combine(TransitionEffect.OPACITY))
      } else if (this.sourceManageVisible) {
        Column() { this.SourceManagePane() }
          .id('pane_source_manage')
          .transition(TransitionEffect.translate({ x: 24 }).combine(TransitionEffect.OPACITY))
      } else if (this.selectedTab === TabKey.LIBRARY) {
        Column() { this.LibraryPane() }
          .id('pane_library')
          .transition(TransitionEffect.translate({ x: 24 }).combine(TransitionEffect.OPACITY))
      } else if (this.selectedTab === TabKey.HISTORY) {
        Column() { this.HistoryPane() }
          .id('pane_history')
          .transition(TransitionEffect.translate({ x: 24 }).combine(TransitionEffect.OPACITY))
      } else if (this.selectedTab === TabKey.BROWSE) {
        Column() { this.BrowsePane() }
          .id('pane_browse')
          .transition(TransitionEffect.translate({ x: 24 }).combine(TransitionEffect.OPACITY))
      } else {
        Column() { this.MorePane() }
          .id('pane_more')
          .transition(TransitionEffect.translate({ x: 24 }).combine(TransitionEffect.OPACITY))
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.background'))
  }

  @Builder
  MangaCard(manga: Manga) {
    Column() {
      if (manga.cover.length > 0) {
        Image(this.displayPath(manga.cover))
          .width('100%')
          .height(140)
          .objectFit(ImageFit.Cover)
          .borderRadius(10)
      } else {
        Column() {
          Text('漫画封面')
            .fontSize(12)
            .fontColor($r('app.color.text_secondary'))
        }
        .width('100%')
        .height(140)
        .borderRadius(10)
        .backgroundColor($r('app.color.card'))
        .justifyContent(FlexAlign.Center)
      }
      Text(manga.title)
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text'))
        .maxLines(2)
        .margin({ top: 8 })
      Text(`${statusLabel(manga.status)} · ${manga.author.length > 0 ? manga.author : manga.source}`)
        .fontSize(11)
        .fontColor($r('app.color.text_secondary'))
        .maxLines(1)
        .margin({ top: 4 })
      Row() {
        Button(manga.favorite ? '移出书架' : '加入书架')
          .fontSize(11)
          .height(30)
          .layoutWeight(1)
          .backgroundColor($r('app.color.card'))
          .fontColor($r('app.color.primary'))
          .onClick(() => {
            void this.toggleFavorite(manga);
          })
        Button('详情')
          .fontSize(11)
          .height(30)
          .layoutWeight(1)
          .backgroundColor($r('app.color.primary'))
          .fontColor(Color.White)
          .onClick(() => {
            void this.openManga(manga);
          })
      }
      .width('100%')
      .margin({ top: 8 })
    }
    .width('100%')
    .padding(10)
    .borderRadius(12)
    .backgroundColor($r('app.color.card'))
  }

  @Builder
  LibraryPane() {
    Column() {
      Row() {
        TextInput({ text: this.librarySearch, placeholder: '搜索书架' })
          .layoutWeight(1)
          .height(40)
          .onChange((value: string) => {
            this.librarySearch = value;
          })
        Button('分类')
          .fontSize(12)
          .height(40)
          .margin({ left: 8 })
          .backgroundColor($r('app.color.primary'))
          .fontColor(Color.White)
          .onClick(() => {
            this.switchTab(TabKey.MORE);
          })
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 12 })
      if (this.filteredLibrary().length === 0) {
        this.EmptyState()
      } else {
        Grid() {
          ForEach(this.filteredLibrary(), (manga: Manga) => {
            GridItem() {
              this.MangaCard(manga)
            }
          }, (manga: Manga) => `${manga.id}-${manga.url}`)
        }
        .columnsTemplate(this.gridColumns())
        .columnsGap(10)
        .rowsGap(10)
        .padding(12)
        .layoutWeight(1)
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  ChapterRow(chapter: Chapter) {
    Column() {
      Text(this.mangaTitle(chapter.mangaId))
        .fontSize(12)
        .fontColor($r('app.color.text_secondary'))
        .maxLines(1)
      Text(chapter.name)
        .fontSize(15)
        .fontColor($r('app.color.text'))
        .maxLines(2)
        .margin({ top: 3 })
      Row() {
        Text(chapter.read ? '已读' : '未读')
          .fontSize(11)
          .fontColor(chapter.read ? $r('app.color.success') : $r('app.color.warning'))
        Text(chapter.downloaded ? '已下载' : '在线')
          .fontSize(11)
          .fontColor($r('app.color.text_secondary'))
          .margin({ left: 12 })
      }
      .margin({ top: 5 })
      Row() {
        Button('阅读')
          .fontSize(11)
          .height(30)
          .layoutWeight(1)
          .backgroundColor($r('app.color.primary'))
          .fontColor(Color.White)
          .onClick(() => {
            void this.openReader(chapter);
          })
        Button(chapter.read ? '标未读' : '标已读')
          .fontSize(11)
          .height(30)
          .layoutWeight(1)
          .backgroundColor($r('app.color.card'))
          .fontColor($r('app.color.text'))
          .onClick(() => {
            void this.toggleChapterRead(chapter);
          })
        Button(chapter.bookmark ? '取消书签' : '书签')
          .fontSize(11)
          .height(30)
          .layoutWeight(1)
          .backgroundColor($r('app.color.card'))
          .fontColor($r('app.color.text'))
          .onClick(() => {
            void this.toggleChapterBookmark(chapter);
          })
      }
      .width('100%')
      .margin({ top: 8 })
    }
    .width('100%')
    .padding(12)
    .margin({ bottom: 8 })
    .borderRadius(10)
    .backgroundColor($r('app.color.card'))
  }

  @Builder
  HistoryIconCard(entry: HistoryEntry) {
    Column() {
      if (this.historyCover(entry.mangaId).length > 0) {
        Image(this.displayPath(this.historyCover(entry.mangaId)))
          .width('100%')
          .height(140)
          .objectFit(ImageFit.Cover)
          .borderRadius(10)
      } else {
        Column() {
          Text('漫画封面')
            .fontSize(12)
            .fontColor($r('app.color.text_secondary'))
        }
        .width('100%')
        .height(140)
        .borderRadius(10)
        .backgroundColor($r('app.color.card'))
        .justifyContent(FlexAlign.Center)
      }
      Text(this.mangaTitle(entry.mangaId))
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text'))
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .margin({ top: 8 })
      Text(`第 ${entry.lastPageRead + 1} 页`)
        .fontSize(12)
        .fontColor($r('app.color.text_secondary'))
        .maxLines(1)
        .margin({ top: 4 })
    }
    .width('100%')
    .padding(10)
    .borderRadius(12)
    .backgroundColor($r('app.color.card'))
    .onClick(() => {
      void this.openHistoryEntry(entry);
    })
  }

  @Builder
  HistoryPane() {
    Column() {
      Row() {
        Text('阅读历史')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text'))
          .layoutWeight(1)
        Button('列表')
          .fontSize(12)
          .height(32)
          .backgroundColor(this.historyViewMode === 0 ? $r('app.color.primary') : $r('app.color.card'))
          .fontColor(this.historyViewMode === 0 ? Color.White : $r('app.color.text'))
          .onClick(() => {
            this.historyViewMode = 0;
          })
        Button('图标')
          .fontSize(12)
          .height(32)
          .margin({ left: 6 })
          .backgroundColor(this.historyViewMode === 1 ? $r('app.color.primary') : $r('app.color.card'))
          .fontColor(this.historyViewMode === 1 ? Color.White : $r('app.color.text'))
          .onClick(() => {
            this.historyViewMode = 1;
          })
        Button('清空')
          .fontSize(12)
          .height(32)
          .margin({ left: 6 })
          .backgroundColor($r('app.color.card'))
          .fontColor($r('app.color.text'))
          .onClick(() => {
            void this.clearHistory();
          })
      }
      .width('100%')
      .padding(12)
      if (this.history.length === 0) {
        this.EmptyState()
      } else if (this.historyViewMode === 1) {
        Grid() {
          ForEach(this.history, (entry: HistoryEntry) => {
            GridItem() {
              this.HistoryIconCard(entry)
            }
          }, (entry: HistoryEntry) => `${entry.mangaId}`)
        }
        .columnsTemplate('1fr 1fr')
        .columnsGap(10)
        .rowsGap(10)
        .padding(12)
        .layoutWeight(1)
      } else {
        List({ space: 8 }) {
          ForEach(this.history, (entry: HistoryEntry) => {
            ListItem() {
              Column() {
                Row() {
                  Column() {
                    Text(this.mangaTitle(entry.mangaId))
                      .fontSize(15)
                      .fontColor($r('app.color.text'))
                      .maxLines(2)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(`第 ${entry.lastPageRead + 1} 页 · ${new Date(entry.readAt).toLocaleString()}`)
                      .fontSize(12)
                      .fontColor($r('app.color.text_secondary'))
                      .margin({ top: 4 })
                  }
                  .layoutWeight(1)
                  Text('›')
                    .fontSize(22)
                    .fontColor($r('app.color.primary'))
                    .margin({ left: 8 })
                }
                .width('100%')
              }
              .width('100%')
              .padding(12)
              .borderRadius(10)
              .backgroundColor($r('app.color.card'))
              .onClick(() => {
                void this.openHistoryEntry(entry);
              })
            }
          }, (entry: HistoryEntry) => `${entry.mangaId}`)
        }
        .layoutWeight(1)
        .padding({ left: 12, right: 12 })
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  BrowsePane() {
    Column() {
      Text('图源')
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text'))
        .width('100%')
        .padding({ left: 12, right: 12, top: 12, bottom: 8 })
      if (this.browseSources().length === 0) {
        this.EmptyState()
      } else {
        List({ space: 8 }) {
          ForEach(this.browseSources(), (source: SourceRecord) => {
            ListItem() {
              Row() {
                Stack() {
                  Text(this.sourceInitial(source.name))
                    .fontSize(19)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(Color.White)
                }
                .width(46)
                .height(46)
                .borderRadius(10)
                .backgroundColor(this.sourceLogoColor(source.id))
                Text(source.name)
                  .fontSize(15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.text'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                  .margin({ left: 12 })
                if (!source.enabled) {
                  Text('已停用')
                    .fontSize(11)
                    .fontColor($r('app.color.text_secondary'))
                    .margin({ right: 6 })
                }
                Text('›')
                  .fontSize(18)
                  .fontColor($r('app.color.text_secondary'))
              }
              .width('100%')
              .padding({ left: 12, right: 12, top: 10, bottom: 10 })
              .alignItems(VerticalAlign.Center)
              .backgroundColor($r('app.color.card'))
              .borderRadius(12)
              .onClick(() => {
                this.openSourceContent(source);
              })
            }
          }, (source: SourceRecord) => source.id)
        }
        .layoutWeight(1)
        .width('100%')
        .padding({ left: 12, right: 12, bottom: 12 })
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  SourceManagePane() {
    Scroll() {
      Column() {
        Row() {
          Button('‹ 返回')
            .fontSize(12)
            .height(34)
            .backgroundColor($r('app.color.card'))
            .fontColor($r('app.color.text'))
            .onClick(() => {
              this.sourceManageVisible = false;
            })
          Text('图源管理')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text'))
            .margin({ left: 10 })
            .layoutWeight(1)
        }
        .width('100%')
        .margin({ bottom: 8 })
        .alignItems(VerticalAlign.Center)
        Text('已导入图源')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text'))
          .margin({ bottom: 8 })
        if (this.sources.length === 0) {
          this.EmptyState()
        } else {
          ForEach(this.sources, (source: SourceRecord) => {
            Row() {
              Stack() {
                Text(this.sourceInitial(source.name))
                  .fontSize(15)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(Color.White)
              }
              .width(36)
              .height(36)
              .borderRadius(8)
              .backgroundColor(this.sourceLogoColor(source.id))
              Column() {
                Text(source.name)
                  .fontSize(13)
                  .fontColor($r('app.color.text'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(`${source.enabled ? '启用中' : '已停用'} · ${source.origin}`)
                  .fontSize(11)
                  .fontColor($r('app.color.text_secondary'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .margin({ top: 2 })
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
              .margin({ left: 8 })
              Button(source.enabled ? '停用' : '启用')
                .fontSize(11)
                .height(30)
                .backgroundColor($r('app.color.card'))
                .fontColor($r('app.color.text'))
                .onClick(() => {
                  void this.toggleSourceEnabled(source);
                })
              Button('删除')
                .fontSize(11)
                .height(30)
                .margin({ left: 6 })
                .backgroundColor($r('app.color.card'))
                .fontColor($r('app.color.warning'))
                .onClick(() => {
                  this.requestDeleteSource(source);
                })
            }
            .width('100%')
            .padding(10)
            .backgroundColor($r('app.color.card'))
            .borderRadius(10)
            .margin({ bottom: 6 })
            .alignItems(VerticalAlign.Center)
          }, (source: SourceRecord) => source.id)
        }
        Text('导入外部画廊 / 图源 / 插件')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text'))
          .margin({ top: 16, bottom: 8 })
        TextInput({ text: this.importUrl, placeholder: '远程规则仓库或 JSON 规则 URL' })
          .width('100%')
          .height(40)
          .onChange((value: string) => {
            this.importUrl = value;
          })
        Row() {
          Button('导入 URL')
            .fontSize(12)
            .height(36)
            .layoutWeight(1)
            .backgroundColor($r('app.color.primary'))
            .fontColor(Color.White)
            .onClick(() => {
              void this.importFromUrl();
            })
          Button('本地规则文件')
            .fontSize(12)
            .height(36)
            .layoutWeight(1)
            .backgroundColor($r('app.color.card'))
            .fontColor($r('app.color.text'))
            .onClick(() => {
              void this.importFromFile();
            })
        }
        .width('100%')
        .margin({ top: 8 })
        TextArea({ text: this.importText, placeholder: '粘贴声明式 JSON 规则，或每行一个外部图库 / 图片 URL' })
          .width('100%')
          .height(90)
          .margin({ top: 8 })
          .onChange((value: string) => {
            this.importText = value;
          })
        Row() {
          Button('导入粘贴规则')
            .fontSize(12)
            .height(36)
            .layoutWeight(1)
            .backgroundColor($r('app.color.card'))
            .fontColor($r('app.color.text'))
            .onClick(() => {
              void this.importPastedJson();
            })
          Button('批量图库 URL')
            .fontSize(12)
            .height(36)
            .layoutWeight(1)
            .backgroundColor($r('app.color.card'))
            .fontColor($r('app.color.text'))
            .onClick(() => {
              void this.importGalleryUrls();
            })
        }
        .width('100%')
        .margin({ top: 8 })
        Row() {
          Button('CBZ/ZIP 导入')
            .fontSize(12)
            .height(36)
            .layoutWeight(1)
            .backgroundColor($r('app.color.card'))
            .fontColor($r('app.color.text'))
            .onClick(() => {
              void this.importLocalArchive();
            })
          Button('本地目录导入')
            .fontSize(12)
            .height(36)
            .layoutWeight(1)
            .backgroundColor($r('app.color.card'))
            .fontColor($r('app.color.text'))
            .onClick(() => {
              void this.importLocalFolder();
            })
        }
        .width('100%')
        .margin({ top: 8, bottom: 20 })
      }
      .width('100%')
      .padding(12)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  SourceContentPane() {
    Column() {
      // 顶部搜索区：随漫画流向下滚动收起，向上滚动随滑动展开。
      Column() {
        Row() {
          Button('‹ 返回')
            .fontSize(12)
            .height(34)
            .backgroundColor($r('app.color.card'))
            .fontColor($r('app.color.text'))
            .onClick(() => {
              this.browsingSourceId = '';
              this.sourceChromeCollapse = 0;
            })
          Text(this.browsingSourceName())
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text'))
            .margin({ left: 10 })
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .width('100%')
        .margin({ bottom: 8 })
        .alignItems(VerticalAlign.Center)
        Row() {
          TextInput({ text: this.searchQuery, placeholder: '搜索漫画' })
            .layoutWeight(1)
            .height(40)
            .onChange((value: string) => {
              this.searchQuery = value;
            })
          Button('搜索')
            .fontSize(12)
            .height(40)
            .margin({ left: 6 })
            .backgroundColor($r('app.color.primary'))
            .fontColor(Color.White)
            .onClick(() => {
              void this.browse(2, true);
            })
        }
        .width('100%')
        .margin({ top: 8 })
        Row() {
          Button('热门')
            .fontSize(12)
            .height(36)
            .layoutWeight(1)
            .backgroundColor($r('app.color.card'))
            .fontColor($r('app.color.text'))
            .onClick(() => {
              void this.browse(0, true);
            })
          Button('最新')
            .fontSize(12)
            .height(36)
            .layoutWeight(1)
            .backgroundColor($r('app.color.card'))
            .fontColor($r('app.color.text'))
            .onClick(() => {
              void this.browse(1, true);
            })
          Button('加载更多')
            .fontSize(12)
            .height(36)
            .layoutWeight(1)
            .backgroundColor($r('app.color.card'))
            .fontColor($r('app.color.text'))
            .onClick(() => {
              void this.browse(this.browseMode, false);
            })
          Button('保存搜索')
            .fontSize(12)
            .height(36)
            .layoutWeight(1)
            .backgroundColor($r('app.color.card'))
            .fontColor($r('app.color.text'))
            .onClick(() => {
              void this.saveCurrentSearch();
            })
        }
        .width('100%')
        .margin({ top: 8 })
        TextInput({ text: this.newSearchName, placeholder: '保存搜索名称（可选）' })
          .width('100%')
          .height(38)
          .margin({ top: 8 })
          .onChange((value: string) => {
            this.newSearchName = value;
          })
      }
      .width('100%')
      .height(SOURCE_HEADER_FULL_HEIGHT * (1 - this.sourceChromeCollapse))
      .padding({ left: 12, right: 12, top: 12 })
      .clip(true)
      .alignItems(HorizontalAlign.Start)
      if (this.browseError.length > 0) {
        Text(this.browseError)
          .fontSize(12)
          .fontColor($r('app.color.warning'))
          .width('100%')
          .padding({ left: 12, right: 12 })
          .margin({ top: 8 })
          .maxLines(4)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      if (this.browseResults.length === 0) {
        Column() {
          this.EmptyState()
        }
        .width('100%')
        .layoutWeight(1)
      } else {
        Grid() {
          ForEach(this.browseResults, (manga: Manga) => {
            GridItem() {
              this.MangaCard(manga)
            }
          }, (manga: Manga) => `${manga.url}-${manga.title}`)
        }
        .columnsTemplate(this.gridColumns())
        .columnsGap(10)
        .rowsGap(10)
        .padding({ left: 12, right: 12, top: 8, bottom: 12 })
        .layoutWeight(1)
        .onDidScroll((scrollOffset: number) => {
          this.handleSourceContentScroll(scrollOffset);
        })
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  MorePane() {
    Scroll() {
      Column() {
        Text('设置')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text'))
          .margin({ bottom: 8 })
        Row() {
          Text('暗色模式')
            .fontSize(13)
            .fontColor($r('app.color.text'))
            .layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.darkMode })
            .selectedColor($r('app.color.primary'))
            .onChange((isOn: boolean) => {
              if (isOn !== this.darkMode) {
                void this.setDarkMode(isOn);
              }
            })
        }
        .width('100%')
        .height(46)
        .padding({ left: 12, right: 12 })
        .backgroundColor($r('app.color.card'))
        .borderRadius(10)
        .margin({ bottom: 10 })
        Row() {
          Button(`阅读模式：${this.reader.mode === ReaderMode.PAGED ? '分页' : (this.reader.mode === ReaderMode.VERTICAL ? '垂直' : '条漫')}`)
            .fontSize(12)
            .height(38)
            .layoutWeight(1)
            .backgroundColor($r('app.color.card'))
            .fontColor($r('app.color.text'))
            .onClick(() => {
              void this.setReaderNumber('mode', (this.reader.mode + 1) % 3);
            })
          Button(`方向：${this.reader.direction === ReadingDirection.LTR ? 'LTR' : 'RTL'}`)
            .fontSize(12)
            .height(38)
            .layoutWeight(1)
            .backgroundColor($r('app.color.card'))
            .fontColor($r('app.color.text'))
            .onClick(() => {
              void this.setReaderNumber('direction', this.reader.direction === ReadingDirection.LTR ? 1 : 0);
            })
        }
        .width('100%')
        Row() {
          Button(`自动更新：${this.reader.autoUpdate ? '开' : '关'}`)
            .fontSize(12)
            .height(38)
            .layoutWeight(1)
            .backgroundColor($r('app.color.card'))
            .fontColor($r('app.color.text'))
            .onClick(() => {
              void this.setReaderBool('autoUpdate', !this.reader.autoUpdate);
            })
          Button(`仅下载内容：${this.reader.downloadedOnly ? '开' : '关'}`)
            .fontSize(12)
            .height(38)
            .layoutWeight(1)
            .backgroundColor($r('app.color.card'))
            .fontColor($r('app.color.text'))
            .onClick(() => {
              void this.setReaderBool('downloadedOnly', !this.reader.downloadedOnly);
            })
          Button(`无痕：${this.reader.incognito ? '开' : '关'}`)
            .fontSize(12)
            .height(38)
            .layoutWeight(1)
            .backgroundColor($r('app.color.card'))
            .fontColor($r('app.color.text'))
            .onClick(() => {
              void this.setReaderBool('incognito', !this.reader.incognito);
            })
        }
        .width('100%')
        .margin({ top: 8 })
        Row() {
          Button('备份')
            .fontSize(12)
            .height(38)
            .layoutWeight(1)
            .backgroundColor($r('app.color.primary'))
            .fontColor(Color.White)
            .onClick(() => {
              void this.saveBackup();
            })
          Button('恢复')
            .fontSize(12)
            .height(38)
            .layoutWeight(1)
            .backgroundColor($r('app.color.card'))
            .fontColor($r('app.color.text'))
            .onClick(() => {
              void this.restoreBackup();
            })
        }
        .width('100%')
        .margin({ top: 8 })
        Text('分类')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text'))
          .margin({ top: 16 })
        Row() {
          TextInput({ text: this.newCategoryName, placeholder: '新分类名称' })
            .layoutWeight(1)
            .height(38)
            .onChange((value: string) => {
              this.newCategoryName = value;
            })
          Button('添加')
            .fontSize(12)
            .height(38)
            .margin({ left: 6 })
            .backgroundColor($r('app.color.primary'))
            .fontColor(Color.White)
            .onClick(() => {
              void this.addCategory();
            })
        }
        .width('100%')
        .margin({ top: 8 })
        ForEach(this.categories, (category: Category) => {
          Row() {
            Text(category.name)
              .fontSize(13)
              .fontColor($r('app.color.text'))
              .layoutWeight(1)
            Button('删除')
              .fontSize(11)
              .height(30)
              .backgroundColor($r('app.color.card'))
              .fontColor($r('app.color.text'))
              .onClick(() => {
                void this.deleteCategory(category.id);
              })
          }
          .width('100%')
          .padding(8)
          .backgroundColor($r('app.color.card'))
          .borderRadius(8)
          .margin({ top: 6 })
        }, (category: Category) => `${category.id}`)
        Text('已保存搜索')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text'))
          .margin({ top: 16 })
        ForEach(this.savedSearches, (search: SavedSearch) => {
          Text(`${search.name} · ${search.query}`)
            .fontSize(12)
            .fontColor($r('app.color.text_secondary'))
            .margin({ top: 4 })
        }, (search: SavedSearch) => `${search.id}`)
        Text('下载队列')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text'))
          .margin({ top: 16 })
        ForEach(this.downloads, (item: DownloadItem) => {
          Text(`章节 ${item.chapterId} · ${item.progress}% · 状态 ${item.status}`)
            .fontSize(12)
            .fontColor($r('app.color.text_secondary'))
            .margin({ top: 4 })
        }, (item: DownloadItem) => `${item.chapterId}`)
        Text('更新错误')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text'))
          .margin({ top: 16 })
        ForEach(this.updateErrors, (error: UpdateError) => {
          Text(`${error.sourceId} · ${error.message}`)
            .fontSize(12)
            .fontColor($r('app.color.warning'))
            .margin({ top: 4 })
        }, (error: UpdateError) => `${error.sourceId}-${error.mangaId}`)
        Row() {
          Text('图源管理')
            .fontSize(14)
            .fontColor($r('app.color.text'))
            .layoutWeight(1)
          Text('›')
            .fontSize(18)
            .fontColor($r('app.color.text_secondary'))
        }
        .width('100%')
        .padding(12)
        .backgroundColor($r('app.color.card'))
        .borderRadius(10)
        .margin({ top: 16 })
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          this.sourceManageVisible = true;
        })
        Text('原生迁移说明')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text'))
          .margin({ top: 16 })
        Text('本版本使用 Stage 模型、ArkUI、RDB、Preferences、系统文件选择器与 WorkScheduler。动态 dex/APK 插件、常驻服务、开机广播和 APK 自更新已移除。')
          .fontSize(12)
          .fontColor($r('app.color.text_secondary'))
          .margin({ top: 6, bottom: 24 })
      }
      .width('100%')
      .padding(12)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  DetailPane() {
    Column() {
      if (this.currentManga === undefined) {
        this.EmptyState()
      } else {
        Scroll() {
          Column() {
            Row() {
              if (!this.isWide) {
                Button('返回')
                  .fontSize(12)
                  .height(34)
                  .backgroundColor($r('app.color.card'))
                  .fontColor($r('app.color.text'))
                  .onClick(() => {
                    this.currentManga = undefined;
                  })
              }
              Text('漫画详情')
                .fontSize(18)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.text'))
                .layoutWeight(1)
            }
            .width('100%')
            if (this.currentManga.cover.length > 0) {
              Image(this.displayPath(this.currentManga.cover))
                .width('100%')
                .height(220)
                .objectFit(ImageFit.Cover)
                .borderRadius(12)
                .margin({ top: 12 })
            }
            Text(this.currentManga.title)
              .fontSize(22)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.text'))
              .margin({ top: 12 })
            Text(`${statusLabel(this.currentManga.status)} · ${this.currentManga.author.length > 0 ? this.currentManga.author : '未知作者'} · ${this.currentManga.source}`)
              .fontSize(12)
              .fontColor($r('app.color.text_secondary'))
              .margin({ top: 6 })
            Text(this.currentManga.description.length > 0 ? this.currentManga.description : '暂无简介')
              .fontSize(13)
              .fontColor($r('app.color.text'))
              .margin({ top: 10 })
            Text(this.currentManga.genre.length > 0 ? this.currentManga.genre.join(' · ') : '暂无标签')
              .fontSize(12)
              .fontColor($r('app.color.text_secondary'))
              .margin({ top: 8 })
            Row() {
              Button(this.currentManga.favorite ? '移出书架' : '加入书架')
                .fontSize(12)
                .height(36)
                .layoutWeight(1)
                .backgroundColor($r('app.color.primary'))
                .fontColor(Color.White)
                .onClick(() => {
                  void this.toggleFavorite(this.currentManga!);
                })
              Button('拉取章节')
                .fontSize(12)
                .height(36)
                .layoutWeight(1)
                .backgroundColor($r('app.color.card'))
                .fontColor($r('app.color.text'))
                .onClick(() => {
                  void this.fetchChapters(true);
                })
              Button('删除')
                .fontSize(12)
                .height(36)
                .layoutWeight(1)
                .backgroundColor($r('app.color.card'))
                .fontColor($r('app.color.text'))
                .onClick(() => {
                  void this.deleteCurrentManga();
                })
            }
            .width('100%')
            .margin({ top: 12 })
            Row() {
              Button('全部')
                .fontSize(11)
                .height(32)
                .layoutWeight(1)
                .backgroundColor(this.chapterFilter === 'all' ? $r('app.color.primary') : $r('app.color.card'))
                .fontColor(this.chapterFilter === 'all' ? Color.White : $r('app.color.text'))
                .onClick(() => {
                  this.chapterFilter = 'all';
                })
              Button('未读')
                .fontSize(11)
                .height(32)
                .layoutWeight(1)
                .backgroundColor(this.chapterFilter === 'unread' ? $r('app.color.primary') : $r('app.color.card'))
                .fontColor(this.chapterFilter === 'unread' ? Color.White : $r('app.color.text'))
                .onClick(() => {
                  this.chapterFilter = 'unread';
                })
              Button('书签')
                .fontSize(11)
                .height(32)
                .layoutWeight(1)
                .backgroundColor(this.chapterFilter === 'bookmarked' ? $r('app.color.primary') : $r('app.color.card'))
                .fontColor(this.chapterFilter === 'bookmarked' ? Color.White : $r('app.color.text'))
                .onClick(() => {
                  this.chapterFilter = 'bookmarked';
                })
              Button('已下载')
                .fontSize(11)
                .height(32)
                .layoutWeight(1)
                .backgroundColor(this.chapterFilter === 'downloaded' ? $r('app.color.primary') : $r('app.color.card'))
                .fontColor(this.chapterFilter === 'downloaded' ? Color.White : $r('app.color.text'))
                .onClick(() => {
                  this.chapterFilter = 'downloaded';
                })
            }
            .width('100%')
            .margin({ top: 12 })
            if (this.filteredChapters().length === 0) {
              this.EmptyState()
            } else {
              ForEach(this.filteredChapters(), (chapter: Chapter) => {
                Column() {
                  this.ChapterRow(chapter)
                  Button('下载本章')
                    .fontSize(11)
                    .height(30)
                    .width('100%')
                    .backgroundColor($r('app.color.card'))
                    .fontColor($r('app.color.text'))
                    .onClick(() => {
                      void this.downloadChapter(chapter);
                    })
                }
                .width('100%')
                .margin({ bottom: 8 })
              }, (chapter: Chapter) => `${chapter.id}`)
            }
          }
          .width('100%')
          .padding(12)
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .layoutWeight(1)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.background'))
  }

  @Builder
  ReaderControlsBar() {
    Column() {
      Row() {
        Button('退出')
          .fontSize(12)
          .height(36)
          .backgroundColor($r('app.color.card'))
          .fontColor($r('app.color.text'))
          .onClick(() => {
            this.readerChapter = undefined;
          })
        Text(`${this.currentPage + 1} / ${this.readerPageCount()} · ${(this.readerScale * 100).toFixed(0)}%`)
          .fontSize(13)
          .fontColor(Color.White)
          .layoutWeight(1)
          .textAlign(TextAlign.Center)
        Button('上一章')
          .fontSize(12)
          .height(36)
          .backgroundColor($r('app.color.card'))
          .fontColor($r('app.color.text'))
          .onClick(() => {
            void this.moveChapter(-1);
          })
        Button('下一章')
          .fontSize(12)
          .height(36)
          .backgroundColor($r('app.color.card'))
          .fontColor($r('app.color.text'))
          .onClick(() => {
            void this.moveChapter(1);
          })
      }
      .width('100%')
      .padding(8)
      .backgroundColor('#99000000')
      Row() {
        Button('上一页')
          .fontSize(12)
          .height(36)
          .layoutWeight(1)
          .backgroundColor($r('app.color.card'))
          .fontColor($r('app.color.text'))
          .onClick(() => {
            void this.readerTurnPage(-1);
          })
        Button(this.reader.mode === ReaderMode.PAGED ? '上下滑动' : '左右滑动')
          .fontSize(12)
          .height(36)
          .layoutWeight(1)
          .backgroundColor($r('app.color.card'))
          .fontColor($r('app.color.text'))
          .onClick(() => {
            const next: number = this.reader.mode === ReaderMode.PAGED ? ReaderMode.VERTICAL : ReaderMode.PAGED;
            void this.setReaderNumber('mode', next);
          })
        Button('下一页')
          .fontSize(12)
          .height(36)
          .layoutWeight(1)
          .backgroundColor($r('app.color.card'))
          .fontColor($r('app.color.text'))
          .onClick(() => {
            void this.readerTurnPage(1);
          })
      }
      .width('100%')
      .padding(8)
      .backgroundColor('#99000000')
    }
    .width('100%')
  }

  @Builder
  ReaderOverlay() {
    Stack({ alignContent: Alignment.TopStart }) {
      if (this.reader.mode === ReaderMode.PAGED) {
        // 左右模式：Swiper 控制器翻页，带滑动动画。
        Swiper(this.swiperController) {
          ForEach(this.readerPages(), (page: string, index: number) => {
            Image(page)
              .width('100%')
              .height('100%')
              .objectFit(ImageFit.Contain)
              .scale({ x: this.readerScale, y: this.readerScale })
          }, (page: string, index: number) => `${index}-${page}`)
        }
        .index(this.currentPage)
        .indicator(false)
        .loop(false)
        .duration(260)
        .width('100%')
        .height('100%')
        .onChange((index: number) => {
          void this.onReaderPageChange(index);
        })
        .onContentWillScroll((result: SwiperContentWillScrollResult): boolean => {
          // 末页继续向前滑 → 换下一章并阻止越界回弹；首页向后滑 → 轻提示。
          if (result.currentIndex >= this.readerPageCount() - 1 && result.comingIndex > result.currentIndex) {
            void this.autoNextChapter();
            return false;
          }
          if (result.currentIndex <= 0 && result.comingIndex < result.currentIndex) {
            this.lightToast('已经是第一章了');
            return false;
          }
          return true;
        })
      } else {
        // 上下模式：无级连续滚动，图片按原始比例自适应高度，无缝拼接、无黑边。
        Scroll(this.readerScroller) {
          Column() {
            ForEach(this.readerPages(), (page: string, index: number) => {
              Image(page)
                .width('100%')
                .scale({ x: this.readerScale, y: this.readerScale })
            }, (page: string, index: number) => `${index}-${page}`)
          }
          .width('100%')
          .onAreaChange((_oldValue: Area, newValue: Area) => {
            this.readerContentHeight = Number(newValue.height);
          })
        }
        .width('100%')
        .height('100%')
        .scrollBar(BarState.Off)
        .onScroll((xOffset: number, yOffset: number) => {
          this.trackScrollPage(yOffset);
        })
        .onScrollEdge((side: Edge) => {
          if (side === Edge.Bottom) {
            this.onVerticalReachEnd();
          }
        })
      }
      Column()
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.Transparent)
        .onClick((event: ClickEvent) => {
          if (this.reader.mode === ReaderMode.PAGED) {
            this.handlePagedTap(event, this.readerViewportWidth);
          } else {
            this.handleVerticalTap();
          }
        })
        .onAreaChange((_oldValue: Area, newValue: Area) => {
          this.readerViewportWidth = Number(newValue.width);
          this.readerViewportHeight = Number(newValue.height);
        })
        .gesture(
          PinchGesture({ fingers: 2 })
            .onActionStart(() => {
              this.pinchBaseScale = this.readerScale;
            })
            .onActionUpdate((event: PinchGestureEvent) => {
              this.updateReaderScale(this.pinchBaseScale * event.scale);
            })
        )
      if (this.readerControlsVisible) {
        this.ReaderControlsBar()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.reader_bg'))
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column() {
        this.TopBar()
        if (this.isWide) {
          Row() {
            this.NavigationRail()
            Column() {
              this.ContentPane()
            }
            .layoutWeight(1)
            if (this.currentManga !== undefined) {
              Column() {
                this.DetailPane()
              }
              .width('38%')
              .height('100%')
            }
          }
          .layoutWeight(1)
        } else {
          Column() {
            this.ContentPane()
          }
          .layoutWeight(1)
          Stack({ alignContent: Alignment.Bottom }) {
            this.BottomNav()
          }
          .width('100%')
          .height(BOTTOM_NAV_HEIGHT * (1 - this.sourceChromeCollapse))
          .clip(true)
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor($r('app.color.background'))
      if (!this.isWide && this.currentManga !== undefined) {
        Column() {
          this.DetailPane()
        }
        .width('100%')
        .height('100%')
      }
      if (this.readerChapter !== undefined) {
        Column() {
          this.ReaderOverlay()
        }
        .width('100%')
        .height('100%')
      }
      if (this.errorDialogVisible) {
        this.ErrorDialog()
      }
      if (this.deleteSourceDialogVisible) {
        this.DeleteSourceDialog()
      }
      if (this.disclaimerVisible) {
        this.DisclaimerDialog()
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  DisclaimerDialog() {
    Column() {
      Column() {
        Text('免责声明')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text'))
        Text('本软件仅提供漫画阅读与本地书库管理功能，不提供、不内置、不推荐任何漫画图源或内容，也不对第三方内容的合法性、准确性或可用性负责。\n\n你自行添加的图源、规则与下载内容，请确保已获得合法授权，并遵守所在地区的法律法规。使用第三方图源产生的风险与责任由使用者自行承担。')
          .fontSize(14)
          .fontColor($r('app.color.text_secondary'))
          .margin({ top: 12 })
          .lineHeight(21)
        Button('我已了解')
          .margin({ top: 20 })
          .width('100%')
          .onClick(() => {
            void this.acceptDisclaimer();
          })
      }
      .width(this.isWide ? 420 : '86%')
      .padding(20)
      .backgroundColor($r('app.color.surface'))
      .borderRadius(16)
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#99000000')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  ErrorDialog() {
    Column() {
      Column() {
        Text('操作失败')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text'))
        Text(this.errorDialogMessage)
          .fontSize(14)
          .fontColor($r('app.color.text_secondary'))
          .margin({ top: 12 })
          .maxLines(12)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Button('知道了')
          .margin({ top: 20 })
          .width('100%')
          .onClick(() => {
            this.errorDialogVisible = false;
          })
      }
      .width(this.isWide ? 400 : '86%')
      .padding(20)
      .backgroundColor($r('app.color.surface'))
      .borderRadius(16)
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#99000000')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  DeleteSourceDialog() {
    Column() {
      Column() {
        Text('删除图源')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text'))
        Text(`确定要删除「${this.deleteSourceName}」吗？此操作不可恢复。`)
          .fontSize(14)
          .fontColor($r('app.color.text_secondary'))
          .margin({ top: 12 })
          .maxLines(4)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Row() {
          Button('取消')
            .fontSize(13)
            .layoutWeight(1)
            .backgroundColor($r('app.color.card'))
            .fontColor($r('app.color.text'))
            .onClick(() => {
              this.deleteSourceDialogVisible = false;
              this.pendingDeleteSourceId = '';
            })
          Button('删除')
            .fontSize(13)
            .layoutWeight(1)
            .margin({ left: 8 })
            .backgroundColor($r('app.color.warning'))
            .fontColor(Color.White)
            .onClick(() => {
              void this.confirmDeleteSource();
            })
        }
        .width('100%')
        .margin({ top: 20 })
      }
      .width(this.isWide ? 400 : '86%')
      .padding(20)
      .backgroundColor($r('app.color.surface'))
      .borderRadius(16)
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#99000000')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }
}
