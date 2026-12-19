import { relationalStore, ValuesBucket } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import {
  BackupSnapshot,
  Category,
  Chapter,
  DownloadItem,
  HistoryEntry,
  Manga,
  MangaCategory,
  ReaderSettings,
  SavedSearch,
  SourceRecord,
  SourceRule,
  Track,
  UpdateError,
  jsonToStringArray,
  stringArrayToJson
} from '../model/Models';

const DB_NAME: string = 'komikku.db';

const SCHEMA: string[] = [
  'PRAGMA foreign_keys = ON',
  `CREATE TABLE IF NOT EXISTS mangas (
    _id INTEGER PRIMARY KEY AUTOINCREMENT,
    source TEXT NOT NULL,
    url TEXT NOT NULL,
    title TEXT NOT NULL,
    original_title TEXT NOT NULL,
    author TEXT NOT NULL,
    artist TEXT NOT NULL,
    description TEXT NOT NULL,
    genre_json TEXT NOT NULL,
    status INTEGER NOT NULL,
    thumbnail_url TEXT NOT NULL,
    favorite INTEGER NOT NULL,
    last_update INTEGER NOT NULL,
    next_update INTEGER NOT NULL,
    fetch_interval INTEGER NOT NULL,
    date_added INTEGER NOT NULL,
    viewer_flags INTEGER NOT NULL,
    chapter_flags INTEGER NOT NULL,
    cover_last_modified INTEGER NOT NULL,
    initialized INTEGER NOT NULL,
    update_strategy INTEGER NOT NULL,
    last_modified_at INTEGER NOT NULL,
    favorite_modified_at INTEGER NOT NULL,
    version INTEGER NOT NULL,
    notes TEXT NOT NULL,
    memo TEXT NOT NULL
  )`,
  `CREATE TABLE IF NOT EXISTS chapters (
    _id INTEGER PRIMARY KEY AUTOINCREMENT,
    manga_id INTEGER NOT NULL,
    url TEXT NOT NULL,
    name TEXT NOT NULL,
    scanlator TEXT NOT NULL,
    read INTEGER NOT NULL,
    bookmark INTEGER NOT NULL,
    last_page_read INTEGER NOT NULL,
    date_fetch INTEGER NOT NULL,
    source_order INTEGER NOT NULL,
    date_upload INTEGER NOT NULL,
    chapter_number REAL NOT NULL,
    last_modified_at INTEGER NOT NULL,
    version INTEGER NOT NULL,
    memo TEXT NOT NULL,
    pages_json TEXT NOT NULL,
    downloaded INTEGER NOT NULL,
    download_path TEXT NOT NULL,
    FOREIGN KEY(manga_id) REFERENCES mangas(_id) ON DELETE CASCADE
  )`,
  `CREATE TABLE IF NOT EXISTS categories (
    _id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL,
    sort INTEGER NOT NULL,
    flags INTEGER NOT NULL
  )`,
  `CREATE TABLE IF NOT EXISTS manga_categories (
    manga_id INTEGER NOT NULL,
    category_id INTEGER NOT NULL,
    PRIMARY KEY(manga_id, category_id)
  )`,
  `CREATE TABLE IF NOT EXISTS history (
    _id INTEGER PRIMARY KEY AUTOINCREMENT,
    manga_id INTEGER NOT NULL,
    chapter_id INTEGER NOT NULL,
    read_at INTEGER NOT NULL,
    last_page_read INTEGER NOT NULL,
    session_duration INTEGER NOT NULL
  )`,
  `CREATE TABLE IF NOT EXISTS tracks (
    _id INTEGER PRIMARY KEY AUTOINCREMENT,
    manga_id INTEGER NOT NULL,
    service_id TEXT NOT NULL,
    remote_id TEXT NOT NULL,
    status INTEGER NOT NULL,
    score REAL NOT NULL,
    last_chapter_read REAL NOT NULL,
    total_chapters INTEGER NOT NULL,
    is_private INTEGER NOT NULL,
    title TEXT NOT NULL
  )`,
  `CREATE TABLE IF NOT EXISTS downloads (
    chapter_id INTEGER PRIMARY KEY,
    manga_id INTEGER NOT NULL,
    status INTEGER NOT NULL,
    progress INTEGER NOT NULL,
    file_path TEXT NOT NULL,
    created_at INTEGER NOT NULL
  )`,
  `CREATE TABLE IF NOT EXISTS saved_searches (
    _id INTEGER PRIMARY KEY AUTOINCREMENT,
    source_id TEXT NOT NULL,
    name TEXT NOT NULL,
    query TEXT NOT NULL,
    filters TEXT NOT NULL
  )`,
  `CREATE TABLE IF NOT EXISTS sources (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    lang TEXT NOT NULL,
    version INTEGER NOT NULL,
    enabled INTEGER NOT NULL,
    is_nsfw INTEGER NOT NULL,
    origin TEXT NOT NULL,
    imported_at INTEGER NOT NULL,
    rule_json TEXT NOT NULL
  )`,
  `CREATE TABLE IF NOT EXISTS update_errors (
    source_id TEXT NOT NULL,
    manga_id INTEGER NOT NULL,
    message TEXT NOT NULL,
    timestamp INTEGER NOT NULL,
    PRIMARY KEY(source_id, manga_id)
  )`,
  'CREATE INDEX IF NOT EXISTS idx_mangas_favorite ON mangas(favorite)',
  'CREATE INDEX IF NOT EXISTS idx_mangas_source ON mangas(source)',
  'CREATE INDEX IF NOT EXISTS idx_mangas_url ON mangas(url)',
  'CREATE INDEX IF NOT EXISTS idx_chapters_manga ON chapters(manga_id)',
  'CREATE INDEX IF NOT EXISTS idx_chapters_unread ON chapters(manga_id, read)',
  'CREATE INDEX IF NOT EXISTS idx_history_read_at ON history(read_at)'
];

function emptyIfNull(text: string): string {
  return text === undefined ? '' : text;
}

export class KomikkuDatabase {
  private store: relationalStore.RdbStore | undefined = undefined;

  async init(context: common.Context): Promise<void> {
    if (this.store !== undefined) {
      return;
    }
    const config: relationalStore.StoreConfig = {
      name: DB_NAME,
      securityLevel: relationalStore.SecurityLevel.S1
    };
    this.store = await relationalStore.getRdbStore(context, config);
    for (let i = 0; i < SCHEMA.length; i++) {
      await this.store.executeSql(SCHEMA[i]);
    }
  }

  private ensure(): relationalStore.RdbStore {
    if (this.store === undefined) {
      throw new Error('Database is not initialized');
    }
    return this.store;
  }

  private static str(rs: relationalStore.ResultSet, column: string): string {
    return rs.getString(rs.getColumnIndex(column));
  }

  private static num(rs: relationalStore.ResultSet, column: string): number {
    return rs.getLong(rs.getColumnIndex(column));
  }

  private static real(rs: relationalStore.ResultSet, column: string): number {
    return rs.getDouble(rs.getColumnIndex(column));
  }

  private static bool(rs: relationalStore.ResultSet, column: string): boolean {
    return rs.getLong(rs.getColumnIndex(column)) !== 0;
  }

  private static mangaFrom(rs: relationalStore.ResultSet): Manga {
    return {
      id: KomikkuDatabase.num(rs, '_id'),
      source: KomikkuDatabase.str(rs, 'source'),
      url: KomikkuDatabase.str(rs, 'url'),
      title: KomikkuDatabase.str(rs, 'title'),
      originalTitle: KomikkuDatabase.str(rs, 'original_title'),
      author: KomikkuDatabase.str(rs, 'author'),
      artist: KomikkuDatabase.str(rs, 'artist'),
      description: KomikkuDatabase.str(rs, 'description'),
      genre: jsonToStringArray(KomikkuDatabase.str(rs, 'genre_json')),
      status: KomikkuDatabase.num(rs, 'status'),
      cover: KomikkuDatabase.str(rs, 'thumbnail_url'),
      favorite: KomikkuDatabase.bool(rs, 'favorite'),
      lastUpdate: KomikkuDatabase.num(rs, 'last_update'),
      nextUpdate: KomikkuDatabase.num(rs, 'next_update'),
      fetchInterval: KomikkuDatabase.num(rs, 'fetch_interval'),
      dateAdded: KomikkuDatabase.num(rs, 'date_added'),
      viewerFlags: KomikkuDatabase.num(rs, 'viewer_flags'),
      chapterFlags: KomikkuDatabase.num(rs, 'chapter_flags'),
      coverLastModified: KomikkuDatabase.num(rs, 'cover_last_modified'),
      initialized: KomikkuDatabase.bool(rs, 'initialized'),
      updateStrategy: KomikkuDatabase.num(rs, 'update_strategy'),
      lastModifiedAt: KomikkuDatabase.num(rs, 'last_modified_at'),
      favoriteModifiedAt: KomikkuDatabase.num(rs, 'favorite_modified_at'),
      version: KomikkuDatabase.num(rs, 'version'),
      notes: KomikkuDatabase.str(rs, 'notes'),
      memo: KomikkuDatabase.str(rs, 'memo')
    };
  }

  private static chapterFrom(rs: relationalStore.ResultSet): Chapter {
    return {
      id: KomikkuDatabase.num(rs, '_id'),
      mangaId: KomikkuDatabase.num(rs, 'manga_id'),
      url: KomikkuDatabase.str(rs, 'url'),
      name: KomikkuDatabase.str(rs, 'name'),
      scanlator: KomikkuDatabase.str(rs, 'scanlator'),
      read: KomikkuDatabase.bool(rs, 'read'),
      bookmark: KomikkuDatabase.bool(rs, 'bookmark'),
      lastPageRead: KomikkuDatabase.num(rs, 'last_page_read'),
      dateFetch: KomikkuDatabase.num(rs, 'date_fetch'),
      sourceOrder: KomikkuDatabase.num(rs, 'source_order'),
      dateUpload: KomikkuDatabase.num(rs, 'date_upload'),
      chapterNumber: KomikkuDatabase.real(rs, 'chapter_number'),
      lastModifiedAt: KomikkuDatabase.num(rs, 'last_modified_at'),
      version: KomikkuDatabase.num(rs, 'version'),
      memo: KomikkuDatabase.str(rs, 'memo'),
      pages: jsonToStringArray(KomikkuDatabase.str(rs, 'pages_json')),
      downloaded: KomikkuDatabase.bool(rs, 'downloaded'),
      downloadPath: KomikkuDatabase.str(rs, 'download_path')
    };
  }

  private static mangaValues(manga: Manga, includeId: boolean): ValuesBucket {
    const values: ValuesBucket = {
      source: manga.source,
      url: manga.url,
      title: manga.title,
      original_title: manga.originalTitle,
      author: manga.author,
      artist: manga.artist,
      description: manga.description,
      genre_json: stringArrayToJson(manga.genre),
      status: manga.status,
      thumbnail_url: manga.cover,
      favorite: manga.favorite ? 1 : 0,
      last_update: manga.lastUpdate,
      next_update: manga.nextUpdate,
      fetch_interval: manga.fetchInterval,
      date_added: manga.dateAdded,
      viewer_flags: manga.viewerFlags,
      chapter_flags: manga.chapterFlags,
      cover_last_modified: manga.coverLastModified,
      initialized: manga.initialized ? 1 : 0,
      update_strategy: manga.updateStrategy,
      last_modified_at: manga.lastModifiedAt,
      favorite_modified_at: manga.favoriteModifiedAt,
      version: manga.version,
      notes: manga.notes,
      memo: emptyIfNull(manga.memo).length === 0 ? '{}' : manga.memo
    };
    if (includeId) {
      values['_id'] = manga.id;
    }
    return values;
  }

  private static chapterValues(chapter: Chapter, includeId: boolean): ValuesBucket {
    const values: ValuesBucket = {
      manga_id: chapter.mangaId,
      url: chapter.url,
      name: chapter.name,
      scanlator: chapter.scanlator,
      read: chapter.read ? 1 : 0,
      bookmark: chapter.bookmark ? 1 : 0,
      last_page_read: chapter.lastPageRead,
      date_fetch: chapter.dateFetch,
      source_order: chapter.sourceOrder,
      date_upload: chapter.dateUpload,
      chapter_number: chapter.chapterNumber,
      last_modified_at: chapter.lastModifiedAt,
      version: chapter.version,
      memo: emptyIfNull(chapter.memo).length === 0 ? '{}' : chapter.memo,
      pages_json: stringArrayToJson(chapter.pages),
      downloaded: chapter.downloaded ? 1 : 0,
      download_path: chapter.downloadPath
    };
    if (includeId) {
      values['_id'] = chapter.id;
    }
    return values;
  }

  async getAllMangas(): Promise<Manga[]> {
    const store: relationalStore.RdbStore = this.ensure();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('mangas');
    predicates.orderByDesc('date_added');
    const rs: relationalStore.ResultSet = await store.query(predicates);
    const result: Manga[] = [];
    try {
      while (rs.goToNextRow()) {
        result.push(KomikkuDatabase.mangaFrom(rs));
      }
    } finally {
      rs.close();
    }
    return result;
  }

  async getFavorites(): Promise<Manga[]> {
    const store: relationalStore.RdbStore = this.ensure();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('mangas');
    predicates.equalTo('favorite', 1).orderByDesc('date_added');
    const rs: relationalStore.ResultSet = await store.query(predicates);
    const result: Manga[] = [];
    try {
      while (rs.goToNextRow()) {
        result.push(KomikkuDatabase.mangaFrom(rs));
      }
    } finally {
      rs.close();
    }
    return result;
  }

  async getMangaById(id: number): Promise<Manga | undefined> {
    const store: relationalStore.RdbStore = this.ensure();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('mangas');
    predicates.equalTo('_id', id);
    const rs: relationalStore.ResultSet = await store.query(predicates);
    try {
      if (rs.goToNextRow()) {
        return KomikkuDatabase.mangaFrom(rs);
      }
      return undefined;
    } finally {
      rs.close();
    }
  }

  async upsertManga(manga: Manga): Promise<number> {
    const store: relationalStore.RdbStore = this.ensure();
    const lookup: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('mangas');
    lookup.equalTo('url', manga.url).equalTo('source', manga.source).limitAs(1);
    const rs: relationalStore.ResultSet = await store.query(lookup);
    let existingId: number = 0;
    try {
      if (rs.goToNextRow()) {
        existingId = rs.getLong(rs.getColumnIndex('_id'));
      }
    } finally {
      rs.close();
    }
    const now: number = Date.now();
    const toSave: Manga = {
      id: existingId,
      source: manga.source,
      url: manga.url,
      title: manga.title,
      originalTitle: manga.originalTitle.length > 0 ? manga.originalTitle : manga.title,
      author: manga.author,
      artist: manga.artist,
      description: manga.description,
      genre: manga.genre,
      status: manga.status,
      cover: manga.cover,
      favorite: manga.favorite,
      lastUpdate: manga.lastUpdate,
      nextUpdate: manga.nextUpdate,
      fetchInterval: manga.fetchInterval,
      dateAdded: manga.dateAdded === 0 ? now : manga.dateAdded,
      viewerFlags: manga.viewerFlags,
      chapterFlags: manga.chapterFlags,
      coverLastModified: manga.coverLastModified,
      initialized: manga.initialized,
      updateStrategy: manga.updateStrategy,
      lastModifiedAt: now,
      favoriteModifiedAt: manga.favoriteModifiedAt,
      version: manga.version + 1,
      notes: manga.notes,
      memo: manga.memo
    };
    if (existingId > 0) {
      const updatePredicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('mangas');
      updatePredicates.equalTo('_id', existingId);
      await store.update(KomikkuDatabase.mangaValues(toSave, false), updatePredicates);
      return existingId;
    }
    return await store.insert('mangas', KomikkuDatabase.mangaValues(toSave, false));
  }

  async setFavorite(id: number, favorite: boolean): Promise<void> {
    const values: ValuesBucket = {
      favorite: favorite ? 1 : 0,
      favorite_modified_at: Date.now(),
      last_modified_at: Date.now()
    };
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('mangas');
    predicates.equalTo('_id', id);
    await this.ensure().update(values, predicates);
  }

  async setMangaFlags(id: number, viewerFlags: number, chapterFlags: number): Promise<void> {
    const values: ValuesBucket = {
      viewer_flags: viewerFlags,
      chapter_flags: chapterFlags,
      last_modified_at: Date.now()
    };
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('mangas');
    predicates.equalTo('_id', id);
    await this.ensure().update(values, predicates);
  }

  async deleteManga(id: number): Promise<void> {
    const store: relationalStore.RdbStore = this.ensure();
    const tables: string[] = ['chapters', 'history', 'tracks', 'downloads', 'manga_categories'];
    for (let i = 0; i < tables.length; i++) {
      const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(tables[i]);
      predicates.equalTo(tables[i] === 'downloads' ? 'manga_id' : 'manga_id', id);
      await store.delete(predicates);
    }
    const mangaPredicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('mangas');
    mangaPredicates.equalTo('_id', id);
    await store.delete(mangaPredicates);
  }

  async getChaptersByMangaId(mangaId: number): Promise<Chapter[]> {
    const store: relationalStore.RdbStore = this.ensure();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('chapters');
    predicates.equalTo('manga_id', mangaId).orderByDesc('source_order');
    const rs: relationalStore.ResultSet = await store.query(predicates);
    const result: Chapter[] = [];
    try {
      while (rs.goToNextRow()) {
        result.push(KomikkuDatabase.chapterFrom(rs));
      }
    } finally {
      rs.close();
    }
    return result;
  }

  async getChapterById(id: number): Promise<Chapter | undefined> {
    const store: relationalStore.RdbStore = this.ensure();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('chapters');
    predicates.equalTo('_id', id).limitAs(1);
    const rs: relationalStore.ResultSet = await store.query(predicates);
    try {
      if (rs.goToNextRow()) {
        return KomikkuDatabase.chapterFrom(rs);
      }
      return undefined;
    } finally {
      rs.close();
    }
  }

  async upsertChapter(chapter: Chapter): Promise<number> {
    const store: relationalStore.RdbStore = this.ensure();
    const lookup: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('chapters');
    lookup.equalTo('manga_id', chapter.mangaId).equalTo('url', chapter.url).limitAs(1);
    const rs: relationalStore.ResultSet = await store.query(lookup);
    let existingId: number = 0;
    try {
      if (rs.goToNextRow()) {
        existingId = rs.getLong(rs.getColumnIndex('_id'));
      }
    } finally {
      rs.close();
    }
    const toSave: Chapter = {
      id: existingId,
      mangaId: chapter.mangaId,
      url: chapter.url,
      name: chapter.name,
      scanlator: chapter.scanlator,
      read: chapter.read,
      bookmark: chapter.bookmark,
      lastPageRead: chapter.lastPageRead,
      dateFetch: chapter.dateFetch === 0 ? Date.now() : chapter.dateFetch,
      sourceOrder: chapter.sourceOrder,
      dateUpload: chapter.dateUpload,
      chapterNumber: chapter.chapterNumber,
      lastModifiedAt: Date.now(),
      version: chapter.version + 1,
      memo: chapter.memo.length === 0 ? '{}' : chapter.memo,
      pages: chapter.pages,
      downloaded: chapter.downloaded,
      downloadPath: chapter.downloadPath
    };
    if (existingId > 0) {
      const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('chapters');
      predicates.equalTo('_id', existingId);
      await store.update(KomikkuDatabase.chapterValues(toSave, false), predicates);
      return existingId;
    }
    return await store.insert('chapters', KomikkuDatabase.chapterValues(toSave, false));
  }

  async setChapterProgress(chapterId: number, page: number, read: boolean): Promise<void> {
    const values: ValuesBucket = {
      last_page_read: page,
      read: read ? 1 : 0,
      last_modified_at: Date.now()
    };
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('chapters');
    predicates.equalTo('_id', chapterId);
    await this.ensure().update(values, predicates);
  }

  async setChapterRead(chapterId: number, read: boolean): Promise<void> {
    const values: ValuesBucket = { read: read ? 1 : 0, last_modified_at: Date.now() };
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('chapters');
    predicates.equalTo('_id', chapterId);
    await this.ensure().update(values, predicates);
  }

  async setChapterBookmark(chapterId: number, bookmark: boolean): Promise<void> {
    const values: ValuesBucket = { bookmark: bookmark ? 1 : 0, last_modified_at: Date.now() };
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('chapters');
    predicates.equalTo('_id', chapterId);
    await this.ensure().update(values, predicates);
  }

  async getRecentChapters(limit: number): Promise<Chapter[]> {
    const store: relationalStore.RdbStore = this.ensure();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('chapters');
    predicates.orderByDesc('date_fetch').limitAs(limit);
    const rs: relationalStore.ResultSet = await store.query(predicates);
    const result: Chapter[] = [];
    try {
      while (rs.goToNextRow()) {
        result.push(KomikkuDatabase.chapterFrom(rs));
      }
    } finally {
      rs.close();
    }
    return result;
  }

  async getHistory(limit: number): Promise<HistoryEntry[]> {
    const store: relationalStore.RdbStore = this.ensure();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('history');
    predicates.orderByDesc('read_at').limitAs(limit);
    const rs: relationalStore.ResultSet = await store.query(predicates);
    const result: HistoryEntry[] = [];
    try {
      while (rs.goToNextRow()) {
        result.push({
          id: KomikkuDatabase.num(rs, '_id'),
          mangaId: KomikkuDatabase.num(rs, 'manga_id'),
          chapterId: KomikkuDatabase.num(rs, 'chapter_id'),
          readAt: KomikkuDatabase.num(rs, 'read_at'),
          lastPageRead: KomikkuDatabase.num(rs, 'last_page_read'),
          sessionDuration: KomikkuDatabase.num(rs, 'session_duration')
        });
      }
    } finally {
      rs.close();
    }
    return result;
  }

  /** 历史页按漫画去重：同一漫画只保留最近一条记录，页码取最后阅读页。 */
  async getHistoryByManga(limit: number): Promise<HistoryEntry[]> {
    const raw: HistoryEntry[] = await this.getHistory(100000);
    const seen: string[] = [];
    const result: HistoryEntry[] = [];
    for (let i = 0; i < raw.length && result.length < limit; i++) {
      const key: string = `${raw[i].mangaId}`;
      if (seen.indexOf(key) >= 0) {
        continue;
      }
      seen.push(key);
      result.push(raw[i]);
    }
    return result;
  }

  /** 阅读翻页时同步更新该漫画最近一条历史记录的页码与时间。 */
  async updateHistoryProgress(mangaId: number, chapterId: number, page: number): Promise<void> {
    const store: relationalStore.RdbStore = this.ensure();
    const values: ValuesBucket = {
      last_page_read: page,
      read_at: Date.now()
    };
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('history');
    predicates.equalTo('manga_id', mangaId);
    const updated: number = await store.update(values, predicates);
    if (updated === 0) {
      await this.addHistory({
        id: 0,
        mangaId: mangaId,
        chapterId: chapterId,
        readAt: Date.now(),
        lastPageRead: page,
        sessionDuration: 0
      });
    }
  }

  async addHistory(entry: HistoryEntry): Promise<void> {
    const values: ValuesBucket = {
      manga_id: entry.mangaId,
      chapter_id: entry.chapterId,
      read_at: entry.readAt === 0 ? Date.now() : entry.readAt,
      last_page_read: entry.lastPageRead,
      session_duration: entry.sessionDuration
    };
    await this.ensure().insert('history', values);
  }

  async clearHistory(): Promise<void> {
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('history');
    await this.ensure().delete(predicates);
  }

  async getCategories(): Promise<Category[]> {
    const store: relationalStore.RdbStore = this.ensure();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('categories');
    predicates.orderByAsc('sort');
    const rs: relationalStore.ResultSet = await store.query(predicates);
    const result: Category[] = [];
    try {
      while (rs.goToNextRow()) {
        result.push({
          id: KomikkuDatabase.num(rs, '_id'),
          name: KomikkuDatabase.str(rs, 'name'),
          sort: KomikkuDatabase.num(rs, 'sort'),
          flags: KomikkuDatabase.num(rs, 'flags')
        });
      }
    } finally {
      rs.close();
    }
    return result;
  }

  async upsertCategory(category: Category): Promise<number> {
    const values: ValuesBucket = { name: category.name, sort: category.sort, flags: category.flags };
    if (category.id > 0) {
      const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('categories');
      predicates.equalTo('_id', category.id);
      await this.ensure().update(values, predicates);
      return category.id;
    }
    return await this.ensure().insert('categories', values);
  }

  async deleteCategory(id: number): Promise<void> {
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('categories');
    predicates.equalTo('_id', id);
    await this.ensure().delete(predicates);
    const linkPredicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('manga_categories');
    linkPredicates.equalTo('category_id', id);
    await this.ensure().delete(linkPredicates);
  }

  async getMangaCategories(): Promise<MangaCategory[]> {
    const store: relationalStore.RdbStore = this.ensure();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('manga_categories');
    const rs: relationalStore.ResultSet = await store.query(predicates);
    const result: MangaCategory[] = [];
    try {
      while (rs.goToNextRow()) {
        result.push({
          mangaId: KomikkuDatabase.num(rs, 'manga_id'),
          categoryId: KomikkuDatabase.num(rs, 'category_id')
        });
      }
    } finally {
      rs.close();
    }
    return result;
  }

  async upsertMangaCategory(item: MangaCategory): Promise<void> {
    const values: ValuesBucket = { manga_id: item.mangaId, category_id: item.categoryId };
    await this.ensure().insert('manga_categories', values, relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
  }

  async getTracks(): Promise<Track[]> {
    const store: relationalStore.RdbStore = this.ensure();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('tracks');
    const rs: relationalStore.ResultSet = await store.query(predicates);
    const result: Track[] = [];
    try {
      while (rs.goToNextRow()) {
        result.push({
          id: KomikkuDatabase.num(rs, '_id'),
          mangaId: KomikkuDatabase.num(rs, 'manga_id'),
          serviceId: KomikkuDatabase.str(rs, 'service_id'),
          remoteId: KomikkuDatabase.str(rs, 'remote_id'),
          status: KomikkuDatabase.num(rs, 'status'),
          score: KomikkuDatabase.real(rs, 'score'),
          lastChapterRead: KomikkuDatabase.real(rs, 'last_chapter_read'),
          totalChapters: KomikkuDatabase.num(rs, 'total_chapters'),
          isPrivate: KomikkuDatabase.bool(rs, 'is_private'),
          title: KomikkuDatabase.str(rs, 'title')
        });
      }
    } finally {
      rs.close();
    }
    return result;
  }

  async upsertTrack(track: Track): Promise<void> {
    const values: ValuesBucket = {
      manga_id: track.mangaId,
      service_id: track.serviceId,
      remote_id: track.remoteId,
      status: track.status,
      score: track.score,
      last_chapter_read: track.lastChapterRead,
      total_chapters: track.totalChapters,
      is_private: track.isPrivate ? 1 : 0,
      title: track.title
    };
    if (track.id > 0) {
      const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('tracks');
      predicates.equalTo('_id', track.id);
      await this.ensure().update(values, predicates);
    } else {
      await this.ensure().insert('tracks', values);
    }
  }

  async getDownloads(): Promise<DownloadItem[]> {
    const store: relationalStore.RdbStore = this.ensure();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('downloads');
    const rs: relationalStore.ResultSet = await store.query(predicates);
    const result: DownloadItem[] = [];
    try {
      while (rs.goToNextRow()) {
        result.push({
          chapterId: KomikkuDatabase.num(rs, 'chapter_id'),
          mangaId: KomikkuDatabase.num(rs, 'manga_id'),
          status: KomikkuDatabase.num(rs, 'status'),
          progress: KomikkuDatabase.num(rs, 'progress'),
          filePath: KomikkuDatabase.str(rs, 'file_path'),
          createdAt: KomikkuDatabase.num(rs, 'created_at')
        });
      }
    } finally {
      rs.close();
    }
    return result;
  }

  async upsertDownload(item: DownloadItem): Promise<void> {
    const values: ValuesBucket = {
      chapter_id: item.chapterId,
      manga_id: item.mangaId,
      status: item.status,
      progress: item.progress,
      file_path: item.filePath,
      created_at: item.createdAt === 0 ? Date.now() : item.createdAt
    };
    await this.ensure().insert('downloads', values, relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
  }

  async deleteDownload(chapterId: number): Promise<void> {
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('downloads');
    predicates.equalTo('chapter_id', chapterId);
    await this.ensure().delete(predicates);
  }

  async getSavedSearches(): Promise<SavedSearch[]> {
    const store: relationalStore.RdbStore = this.ensure();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('saved_searches');
    const rs: relationalStore.ResultSet = await store.query(predicates);
    const result: SavedSearch[] = [];
    try {
      while (rs.goToNextRow()) {
        result.push({
          id: KomikkuDatabase.num(rs, '_id'),
          sourceId: KomikkuDatabase.str(rs, 'source_id'),
          name: KomikkuDatabase.str(rs, 'name'),
          query: KomikkuDatabase.str(rs, 'query'),
          filters: KomikkuDatabase.str(rs, 'filters')
        });
      }
    } finally {
      rs.close();
    }
    return result;
  }

  async upsertSavedSearch(item: SavedSearch): Promise<void> {
    const values: ValuesBucket = {
      source_id: item.sourceId,
      name: item.name,
      query: item.query,
      filters: item.filters
    };
    if (item.id > 0) {
      const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('saved_searches');
      predicates.equalTo('_id', item.id);
      await this.ensure().update(values, predicates);
    } else {
      await this.ensure().insert('saved_searches', values);
    }
  }

  async getSources(): Promise<SourceRecord[]> {
    const store: relationalStore.RdbStore = this.ensure();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('sources');
    predicates.orderByAsc('name');
    const rs: relationalStore.ResultSet = await store.query(predicates);
    const result: SourceRecord[] = [];
    try {
      while (rs.goToNextRow()) {
        try {
          const rule: SourceRule = JSON.parse(KomikkuDatabase.str(rs, 'rule_json')) as SourceRule;
          result.push({
            id: KomikkuDatabase.str(rs, 'id'),
            name: KomikkuDatabase.str(rs, 'name'),
            lang: KomikkuDatabase.str(rs, 'lang'),
            version: KomikkuDatabase.num(rs, 'version'),
            enabled: KomikkuDatabase.bool(rs, 'enabled'),
            isNsfw: KomikkuDatabase.bool(rs, 'is_nsfw'),
            origin: KomikkuDatabase.str(rs, 'origin'),
            importedAt: KomikkuDatabase.num(rs, 'imported_at'),
            rule: rule
          });
        } catch (_err) {
          // 跳过损坏的纯数据规则，不中断整个书源列表。
        }
      }
    } finally {
      rs.close();
    }
    return result;
  }

  async upsertSource(record: SourceRecord): Promise<void> {
    const values: ValuesBucket = {
      id: record.id,
      name: record.name,
      lang: record.lang,
      version: record.version,
      enabled: record.enabled ? 1 : 0,
      is_nsfw: record.isNsfw ? 1 : 0,
      origin: record.origin,
      imported_at: record.importedAt === 0 ? Date.now() : record.importedAt,
      rule_json: JSON.stringify(record.rule)
    };
    await this.ensure().insert('sources', values, relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
  }

  async setSourceEnabled(id: string, enabled: boolean): Promise<void> {
    const values: ValuesBucket = { enabled: enabled ? 1 : 0 };
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('sources');
    predicates.equalTo('id', id);
    await this.ensure().update(values, predicates);
  }

  async deleteSource(id: string): Promise<void> {
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('sources');
    predicates.equalTo('id', id);
    await this.ensure().delete(predicates);
  }

  async getUpdateErrors(): Promise<UpdateError[]> {
    const store: relationalStore.RdbStore = this.ensure();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('update_errors');
    predicates.orderByDesc('timestamp');
    const rs: relationalStore.ResultSet = await store.query(predicates);
    const result: UpdateError[] = [];
    try {
      while (rs.goToNextRow()) {
        result.push({
          sourceId: KomikkuDatabase.str(rs, 'source_id'),
          mangaId: KomikkuDatabase.num(rs, 'manga_id'),
          message: KomikkuDatabase.str(rs, 'message'),
          timestamp: KomikkuDatabase.num(rs, 'timestamp')
        });
      }
    } finally {
      rs.close();
    }
    return result;
  }

  async upsertUpdateError(item: UpdateError): Promise<void> {
    const values: ValuesBucket = {
      source_id: item.sourceId,
      manga_id: item.mangaId,
      message: item.message,
      timestamp: item.timestamp === 0 ? Date.now() : item.timestamp
    };
    await this.ensure().insert('update_errors', values, relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
  }

  async exportBackup(reader: ReaderSettings): Promise<string> {
    const snapshot: BackupSnapshot = {
      version: 2,
      exportedAt: Date.now(),
      mangas: await this.getAllMangas(),
      chapters: await this.getRecentChapters(100000),
      categories: await this.getCategories(),
      mangaCategories: await this.getMangaCategories(),
      history: await this.getHistory(100000),
      tracks: await this.getTracks(),
      downloads: await this.getDownloads(),
      savedSearches: await this.getSavedSearches(),
      sources: await this.getSources(),
      reader: reader
    };
    return JSON.stringify(snapshot);
  }

  async importBackup(text: string): Promise<number> {
    const snapshot: BackupSnapshot = JSON.parse(text) as BackupSnapshot;
    if (snapshot.version === undefined || snapshot.mangas === undefined) {
      throw new Error('Invalid backup file');
    }
    const sources: SourceRecord[] = snapshot.sources === undefined ? [] : snapshot.sources;
    for (let i = 0; i < sources.length; i++) {
      await this.upsertSource(sources[i]);
    }
    const mangas: Manga[] = snapshot.mangas;
    const idMap: Record<string, number> = {};
    for (let i = 0; i < mangas.length; i++) {
      const oldId: number = mangas[i].id;
      mangas[i].id = 0;
      const newId: number = await this.upsertManga(mangas[i]);
      idMap[String(oldId)] = newId;
    }
    const chapters: Chapter[] = snapshot.chapters === undefined ? [] : snapshot.chapters;
    for (let i = 0; i < chapters.length; i++) {
      const mapped: number | undefined = idMap[String(chapters[i].mangaId)];
      chapters[i].id = 0;
      chapters[i].mangaId = mapped === undefined ? 0 : mapped;
      if (chapters[i].mangaId > 0) {
        await this.upsertChapter(chapters[i]);
      }
    }
    const categories: Category[] = snapshot.categories === undefined ? [] : snapshot.categories;
    for (let i = 0; i < categories.length; i++) {
      categories[i].id = 0;
      await this.upsertCategory(categories[i]);
    }
    const history: HistoryEntry[] = snapshot.history === undefined ? [] : snapshot.history;
    for (let i = 0; i < history.length; i++) {
      const mapped: number | undefined = idMap[String(history[i].mangaId)];
      history[i].id = 0;
      history[i].mangaId = mapped === undefined ? 0 : mapped;
      if (history[i].mangaId > 0) {
        await this.addHistory(history[i]);
      }
    }
    const downloads: DownloadItem[] = snapshot.downloads === undefined ? [] : snapshot.downloads;
    for (let i = 0; i < downloads.length; i++) {
      const mapped: number | undefined = idMap[String(downloads[i].mangaId)];
      downloads[i].mangaId = mapped === undefined ? 0 : mapped;
      if (downloads[i].mangaId > 0) {
        await this.upsertDownload(downloads[i]);
      }
    }
    return mangas.length;
  }
}
