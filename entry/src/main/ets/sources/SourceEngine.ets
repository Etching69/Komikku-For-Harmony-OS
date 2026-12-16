import { httpGet } from '../net/HttpClient';
import { DomainResolver } from './DomainResolver';
import {
  Chapter,
  DynamicDomainConfig,
  HtmlProfile,
  JsonFieldMap,
  JsonRuleConfig,
  Manga,
  MangaPage,
  SearchByIdConfig,
  SourceEndpoints,
  SourceRule,
  createChapter,
  createManga,
  createSourceRule
} from '../model/Models';

const FORBIDDEN_TOKENS: string[] = [
  'javascript:',
  'classloader',
  'dex',
  'apk',
  'eval(',
  'new function',
  '<script',
  '</script',
  'reflection',
  'jni'
];

function asText(value: Object | undefined): string {
  if (value === undefined || value === null) {
    return '';
  }
  if (typeof value === 'string') {
    return value as string;
  }
  if (typeof value === 'number' || typeof value === 'boolean' || typeof value === 'bigint') {
    return String(value);
  }
  if (Array.isArray(value)) {
    const parts: string[] = [];
    const items: Object[] = value as Object[];
    for (let i = 0; i < items.length; i++) {
      parts.push(asText(items[i]));
    }
    return parts.join(', ');
  }
  try {
    return JSON.stringify(value);
  } catch (_err) {
    return String(value);
  }
}

function asNumber(value: Object | undefined): number {
  const text: string = asText(value).trim();
  if (text.length === 0) {
    return 0;
  }
  const parsed: number = Number.parseFloat(text);
  return Number.isNaN(parsed) ? 0 : parsed;
}

function asTextArray(value: Object | undefined): string[] {
  const result: string[] = [];
  if (value === undefined || value === null) {
    return result;
  }
  if (Array.isArray(value)) {
    const items: Object[] = value as Object[];
    for (let i = 0; i < items.length; i++) {
      result.push(asText(items[i]));
    }
    return result;
  }
  const text: string = asText(value);
  if (text.startsWith('[')) {
    try {
      const parsed: Object = JSON.parse(text) as Object;
      return asTextArray(parsed);
    } catch (_err) {
      // fall through
    }
  }
  const parts: string[] = text.split(/[,，|]/);
  for (let i = 0; i < parts.length; i++) {
    const trimmed: string = parts[i].trim();
    if (trimmed.length > 0) {
      result.push(trimmed);
    }
  }
  return result;
}

function replaceToken(template: string, token: string, value: string): string {
  return template.split(token).join(value);
}

function decodeHtml(text: string): string {
  return text
    .replace(/&amp;/g, '&')
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"')
    .replace(/&#39;/g, "'")
    .replace(/&nbsp;/g, ' ');
}

function stripTags(text: string): string {
  return decodeHtml(text.replace(/<[^>]*>/g, ' ').replace(/\s+/g, ' ').trim());
}

function absoluteUrl(baseUrl: string, url: string): string {
  const value: string = decodeHtml(url.trim());
  if (value.length === 0 || value.startsWith('javascript:')) {
    return '';
  }
  if (value.startsWith('http://') || value.startsWith('https://')) {
    return value;
  }
  if (value.startsWith('//')) {
    return `https:${value}`;
  }
  const protocolEnd: number = baseUrl.indexOf('://');
  if (protocolEnd < 0) {
    return value;
  }
  const hostStart: number = protocolEnd + 3;
  const firstSlash: number = baseUrl.indexOf('/', hostStart);
  const origin: string = firstSlash < 0 ? baseUrl : baseUrl.substring(0, firstSlash);
  if (value.startsWith('/')) {
    return `${origin}${value}`;
  }
  return `${baseUrl.endsWith('/') ? baseUrl : `${baseUrl}/`}${value}`;
}

/**
 * 纯声明式书源引擎。
 * 只消费 JSON 字段路径或只读正则捕获组，绝不加载 dex/APK、JS 或任何可执行插件。
 */
export class SourceEngine {
  static validateRule(rule: SourceRule): string {
    if (rule.id.length === 0 || rule.name.length === 0 || rule.baseUrl.length === 0) {
      return '书源缺少 id、name 或 baseUrl';
    }
    if (!rule.baseUrl.startsWith('https://') && !rule.baseUrl.startsWith('http://')) {
      return '书源 baseUrl 必须是 http/https';
    }
    if (rule.kind !== 'json' && rule.kind !== 'html') {
      return '书源 kind 仅支持 json 或 html';
    }
    const serialized: string = JSON.stringify(rule).toLowerCase();
    for (let i = 0; i < FORBIDDEN_TOKENS.length; i++) {
      if (serialized.includes(FORBIDDEN_TOKENS[i])) {
        return `书源包含不允许的可执行内容: ${FORBIDDEN_TOKENS[i]}`;
      }
    }
    if (rule.endpoints === undefined) {
      return '书源缺少 endpoints';
    }
    const endpoints: SourceEndpoints = rule.endpoints;
    if (endpoints.popular.length === 0 || endpoints.search.length === 0 ||
      endpoints.details.length === 0 || endpoints.chapters.length === 0 || endpoints.pages.length === 0) {
      return '书源缺少必要的 endpoint 模板';
    }
    if (rule.kind === 'json' && rule.json === undefined) {
      return 'JSON 书源缺少解析配置';
    }
    if (rule.kind === 'html' && rule.html === undefined) {
      return 'HTML 书源缺少解析配置';
    }
    if (rule.html !== undefined) {
      const patterns: string[] = Object.values(rule.html.patterns);
      patterns.push(rule.html.itemPattern);
      const profiles: Record<string, HtmlProfile> | undefined = rule.html.profiles;
      if (profiles !== undefined) {
        const keys: string[] = Object.keys(profiles);
        for (let k = 0; k < keys.length; k++) {
          const profile: HtmlProfile = profiles[keys[k]];
          patterns.push(profile.itemPattern);
          const nested: string[] = Object.values(profile.patterns);
          for (let n = 0; n < nested.length; n++) {
            patterns.push(nested[n]);
          }
        }
      }
      for (let i = 0; i < patterns.length; i++) {
        if (patterns[i].length > 4096) {
          return 'HTML 解析正则过长';
        }
        try {
          const ignored: RegExp = new RegExp(patterns[i]);
          void ignored;
        } catch (_err) {
          return 'HTML 解析正则无效';
        }
      }
    }
    return '';
  }

  static assertRule(rule: SourceRule): void {
    const message: string = SourceEngine.validateRule(rule);
    if (message.length > 0) {
      throw new Error(message);
    }
  }

  private static normalizeEndpoints(raw: SourceEndpoints | undefined): SourceEndpoints {
    const defaults: SourceRule = createSourceRule();
    const fallback: SourceEndpoints = defaults.endpoints;
    if (raw === undefined) {
      return fallback;
    }
    return {
      popular: asText(raw.popular as Object) || fallback.popular,
      latest: asText(raw.latest as Object) || fallback.latest,
      search: asText(raw.search as Object) || fallback.search,
      details: asText(raw.details as Object) || fallback.details,
      chapters: asText(raw.chapters as Object) || fallback.chapters,
      pages: asText(raw.pages as Object) || fallback.pages
    };
  }

  private static normalizeFields(raw: JsonFieldMap | undefined): JsonFieldMap {
    const defaults: SourceRule = createSourceRule();
    const fallback: JsonFieldMap = defaults.json!.fields;
    if (raw === undefined) {
      return fallback;
    }
    return {
      title: asText(raw.title as Object) || fallback.title,
      url: asText(raw.url as Object) || fallback.url,
      cover: asText(raw.cover as Object) || fallback.cover,
      author: asText(raw.author as Object) || fallback.author,
      artist: asText(raw.artist as Object) || fallback.artist,
      description: asText(raw.description as Object) || fallback.description,
      genre: asText(raw.genre as Object) || fallback.genre,
      status: asText(raw.status as Object) || fallback.status,
      chapterName: asText(raw.chapterName as Object) || fallback.chapterName,
      chapterUrl: asText(raw.chapterUrl as Object) || fallback.chapterUrl,
      chapterNumber: asText(raw.chapterNumber as Object) || fallback.chapterNumber,
      chapterDate: asText(raw.chapterDate as Object) || fallback.chapterDate,
      pageUrl: asText(raw.pageUrl as Object) || fallback.pageUrl
    };
  }

  /** 是否启用动态域名解析（用于域名经常轮换的源）。 */
  static usesDynamicDomain(rule: SourceRule): boolean {
    const config: DynamicDomainConfig | undefined = (rule as SourceRule).dynamicDomain;
    return config !== undefined;
  }

  static normalizeRule(rule: SourceRule): SourceRule {
    return SourceEngine.normalizeRuleWithBase(rule, rule.baseUrl);
  }

  private static normalizeRuleWithBase(rule: SourceRule, baseUrl: string): SourceRule {
    const jsonRaw: JsonRuleConfig | undefined = rule.json;
    const json: JsonRuleConfig | undefined = rule.kind === 'json'
      ? {
        listPath: jsonRaw === undefined ? 'data' : (asText(jsonRaw.listPath as Object) || 'data'),
        detailsPath: jsonRaw === undefined ? 'data' : (asText(jsonRaw.detailsPath as Object) || 'data'),
        chaptersPath: jsonRaw === undefined ? 'data.chapters' : (asText(jsonRaw.chaptersPath as Object) || 'data.chapters'),
        pagesPath: jsonRaw === undefined ? 'data.pages' : (asText(jsonRaw.pagesPath as Object) || 'data.pages'),
        fields: SourceEngine.normalizeFields(jsonRaw === undefined ? undefined : jsonRaw.fields)
      }
      : undefined;
    const result: SourceRule = {
      id: rule.id,
      name: rule.name,
      lang: rule.lang.length > 0 ? rule.lang : 'zh',
      version: rule.version > 0 ? rule.version : 1,
      baseUrl: baseUrl,
      kind: rule.kind,
      supportsLatest: rule.supportsLatest === undefined ? true : rule.supportsLatest,
      isNsfw: rule.isNsfw === undefined ? false : rule.isNsfw,
      headers: rule.headers === undefined ? {} : rule.headers,
      endpoints: SourceEngine.normalizeEndpoints(rule.endpoints),
      json: json,
      html: rule.kind === 'html' ? rule.html : undefined
    };
    // 规则可声明默认搜索词：早期规则把 search_query 写死为空，这里按规则配置补齐。
    const fallbackQuery: string = rule.searchFallbackQuery === undefined ? '' : rule.searchFallbackQuery;
    if (fallbackQuery.length > 0) {
      if (result.endpoints.popular.includes('search_query=&')) {
        result.endpoints.popular = result.endpoints.popular.replace('search_query=&', `search_query=${fallbackQuery}&`);
      }
      if (result.endpoints.latest.includes('search_query=&')) {
        result.endpoints.latest = result.endpoints.latest.replace('search_query=&', `search_query=${fallbackQuery}&`);
      }
    }
    result.dynamicDomain = rule.dynamicDomain;
    result.imageDecode = rule.imageDecode;
    result.searchById = rule.searchById;
    result.searchFallbackQuery = rule.searchFallbackQuery;
    return result;
  }

  /** 解析规则（含动态域名），供所有公开异步入口复用。 */
  private static async prepareRule(rule: SourceRule): Promise<SourceRule> {
    let baseUrl: string = rule.baseUrl;
    if (SourceEngine.usesDynamicDomain(rule)) {
      baseUrl = await DomainResolver.resolve(rule.dynamicDomain, rule.baseUrl);
    }
    return SourceEngine.normalizeRuleWithBase(rule, baseUrl);
  }

  private static buildUrl(
    rule: SourceRule,
    template: string,
    page: number,
    query: string,
    mangaUrl: string,
    chapterUrl: string
  ): string {
    let value: string = replaceToken(template, '{baseUrl}', rule.baseUrl);
    value = replaceToken(value, '{page}', String(page));
    value = replaceToken(value, '{query}', encodeURIComponent(query));
    value = replaceToken(value, '{mangaUrlRaw}', mangaUrl);
    value = replaceToken(value, '{chapterUrlRaw}', chapterUrl);
    value = replaceToken(value, '{mangaUrl}', encodeURIComponent(mangaUrl));
    value = replaceToken(value, '{chapterUrl}', encodeURIComponent(chapterUrl));
    if (value.startsWith('http://') || value.startsWith('https://')) {
      return value;
    }
    return absoluteUrl(rule.baseUrl, value);
  }

  private static readPath(root: Object, path: string): Object | undefined {
    if (path.length === 0) {
      return root;
    }
    const parts: string[] = path.split('.');
    let current: Object | undefined = root;
    for (let i = 0; i < parts.length; i++) {
      if (current === undefined || current === null) {
        return undefined;
      }
      const part: string = parts[i];
      if (Array.isArray(current) && /^\d+$/.test(part)) {
        const list: Object[] = current as Object[];
        current = list[Number.parseInt(part)];
      } else {
        const record: Record<string, Object> = current as Record<string, Object>;
        current = record[part];
      }
    }
    return current;
  }

  private static findArray(body: string, path: string): Object[] {
    const trimmed: string = body.trim();
    if (trimmed.length === 0) {
      return [];
    }
    try {
      const root: Object = JSON.parse(body) as Object;
      if (trimmed.startsWith('[')) {
        return root as Object[];
      }
      let target: Object | undefined = path.length > 0 ? SourceEngine.readPath(root, path) : root;
      if (Array.isArray(target)) {
        return target as Object[];
      }
      const record: Record<string, Object> = root as Record<string, Object>;
      const candidates: string[] = ['data', 'items', 'mangas', 'results', 'chapters', 'pages', 'list'];
      for (let i = 0; i < candidates.length; i++) {
        target = record[candidates[i]];
        if (Array.isArray(target)) {
          return target as Object[];
        }
      }
      return [];
    } catch (_err) {
      return [];
    }
  }

  private static field(obj: Object, path: string): Object | undefined {
    return SourceEngine.readPath(obj, path);
  }

  private static resolveHtml(rule: SourceRule, scope: string): HtmlProfile {
    if (rule.html === undefined) {
      return { itemPattern: '', patterns: {} };
    }
    const profiles: Record<string, HtmlProfile> | undefined = rule.html.profiles;
    if (profiles !== undefined) {
      const selected: HtmlProfile | undefined = profiles[scope] === undefined ? profiles['list'] : profiles[scope];
      if (selected !== undefined) {
        return selected;
      }
    }
    return { itemPattern: rule.html.itemPattern, patterns: rule.html.patterns };
  }

  private static patternFor(rule: SourceRule, key: string, scope: string): string {
    const profile: HtmlProfile = SourceEngine.resolveHtml(rule, scope);
    const value: string | undefined = profile.patterns[key];
    return value === undefined ? '' : value;
  }

  private static capture(block: string, pattern: string): string {
    if (pattern.length === 0) {
      return '';
    }
    try {
      const regex: RegExp = new RegExp(pattern, 'im');
      const match: RegExpExecArray | null = regex.exec(block);
      if (match === null) {
        return '';
      }
      return stripTags(match.length > 1 ? match[1] : match[0]);
    } catch (_err) {
      return '';
    }
  }

  private static htmlBlocks(body: string, itemPattern: string): string[] {
    const result: string[] = [];
    if (itemPattern.length === 0) {
      result.push(body);
      return result;
    }
    try {
      const regex: RegExp = new RegExp(itemPattern, 'gim');
      let match: RegExpExecArray | null = regex.exec(body);
      while (match !== null) {
        result.push(match.length > 1 ? match[1] : match[0]);
        if (match[0].length === 0) {
          break;
        }
        match = regex.exec(body);
      }
    } catch (_err) {
      result.push(body);
    }
    return result;
  }

  private static mangaFromObject(obj: Object, rule: SourceRule, fields: JsonFieldMap): Manga {
    const manga: Manga = createManga();
    manga.source = rule.id;
    manga.url = absoluteUrl(rule.baseUrl, asText(SourceEngine.field(obj, fields.url)));
    manga.title = stripTags(asText(SourceEngine.field(obj, fields.title))) || manga.url;
    manga.originalTitle = manga.title;
    manga.author = stripTags(asText(SourceEngine.field(obj, fields.author)));
    manga.artist = stripTags(asText(SourceEngine.field(obj, fields.artist)));
    manga.description = stripTags(asText(SourceEngine.field(obj, fields.description)));
    manga.genre = asTextArray(SourceEngine.field(obj, fields.genre));
    manga.status = Math.round(asNumber(SourceEngine.field(obj, fields.status)));
    manga.cover = absoluteUrl(rule.baseUrl, asText(SourceEngine.field(obj, fields.cover)));
    manga.initialized = true;
    return manga;
  }

  private static mangaFromHtml(block: string, rule: SourceRule, scope: string): Manga {
    const manga: Manga = createManga();
    manga.source = rule.id;
    manga.url = absoluteUrl(rule.baseUrl, SourceEngine.capture(block, SourceEngine.patternFor(rule, 'url', scope)));
    manga.title = SourceEngine.capture(block, SourceEngine.patternFor(rule, 'title', scope)) || manga.url;
    manga.originalTitle = manga.title;
    manga.author = SourceEngine.capture(block, SourceEngine.patternFor(rule, 'author', scope));
    manga.artist = SourceEngine.capture(block, SourceEngine.patternFor(rule, 'artist', scope));
    manga.description = SourceEngine.capture(block, SourceEngine.patternFor(rule, 'description', scope));
    manga.genre = asTextArray(SourceEngine.capture(block, SourceEngine.patternFor(rule, 'genre', scope)) as Object);
    manga.status = Math.round(asNumber(SourceEngine.capture(block, SourceEngine.patternFor(rule, 'status', scope)) as Object));
    manga.cover = absoluteUrl(rule.baseUrl, SourceEngine.capture(block, SourceEngine.patternFor(rule, 'cover', scope)));
    manga.initialized = true;
    return manga;
  }

  private static chapterFromObject(
    obj: Object,
    rule: SourceRule,
    fields: JsonFieldMap,
    mangaId: number,
    order: number
  ): Chapter {
    const chapter: Chapter = createChapter();
    chapter.mangaId = mangaId;
    chapter.url = absoluteUrl(rule.baseUrl, asText(SourceEngine.field(obj, fields.chapterUrl)));
    chapter.name = stripTags(asText(SourceEngine.field(obj, fields.chapterName))) || chapter.url;
    chapter.chapterNumber = asNumber(SourceEngine.field(obj, fields.chapterNumber));
    chapter.dateUpload = Math.round(asNumber(SourceEngine.field(obj, fields.chapterDate)));
    chapter.sourceOrder = order;
    return chapter;
  }

  private static chapterFromHtml(block: string, rule: SourceRule, mangaId: number, order: number, scope: string): Chapter {
    const chapter: Chapter = createChapter();
    chapter.mangaId = mangaId;
    chapter.url = absoluteUrl(rule.baseUrl, SourceEngine.capture(block, SourceEngine.patternFor(rule, 'chapterUrl', scope)));
    chapter.name = SourceEngine.capture(block, SourceEngine.patternFor(rule, 'chapterName', scope)) || chapter.url;
    chapter.chapterNumber = asNumber(SourceEngine.capture(block, SourceEngine.patternFor(rule, 'chapterNumber', scope)) as Object);
    chapter.dateUpload = Math.round(asNumber(SourceEngine.capture(block, SourceEngine.patternFor(rule, 'chapterDate', scope)) as Object));
    chapter.sourceOrder = order;
    return chapter;
  }

  private static async fetchText(rule: SourceRule, url: string): Promise<string> {
    return await httpGet(url, rule.headers);
  }

  /** 把绝对 URL 的站点根换成新域名，供失败后换域名重试使用。 */
  private static rebaseUrl(url: string, oldBase: string, newBase: string): string {
    if (oldBase.length > 0 && newBase.length > 0 && url.startsWith(oldBase)) {
      return `${newBase}${url.substring(oldBase.length)}`;
    }
    return url;
  }

  /**
   * 带动态域名回退的请求。普通书源只请求一次；动态域名书源失败后
   * 排除失败域名重新解析，最多重试两次。
   */
  private static async fetchWithFallback(
    rawRule: SourceRule,
    normalized: SourceRule,
    template: string,
    page: number,
    query: string,
    mangaUrl: string,
    chapterUrl: string
  ): Promise<string> {
    let current: SourceRule = normalized;
    let currentMangaUrl: string = mangaUrl;
    let currentChapterUrl: string = chapterUrl;
    let lastError: Error | undefined = undefined;
    const maxAttempts: number = SourceEngine.usesDynamicDomain(rawRule) ? 3 : 1;
    for (let attempt = 0; attempt < maxAttempts; attempt++) {
      const url: string = SourceEngine.buildUrl(
        current, template, page, query, currentMangaUrl, currentChapterUrl);
      try {
        return await SourceEngine.fetchText(current, url);
      } catch (err) {
        lastError = err as Error;
        if (attempt + 1 >= maxAttempts) {
          break;
        }
        DomainResolver.invalidate(rawRule.baseUrl);
        const nextBase: string = await DomainResolver.resolve(
          rawRule.dynamicDomain, rawRule.baseUrl, current.baseUrl);
        if (nextBase === current.baseUrl) {
          break;
        }
        currentMangaUrl = SourceEngine.rebaseUrl(currentMangaUrl, current.baseUrl, nextBase);
        currentChapterUrl = SourceEngine.rebaseUrl(currentChapterUrl, current.baseUrl, nextBase);
        current = SourceEngine.normalizeRuleWithBase(rawRule, nextBase);
      }
    }
    throw lastError === undefined ? new Error('Network request failed') : lastError;
  }

  /**
   * 列表请求：网络失败或解析出 0 条都视为该域名不可用，自动换域名重试。
   */
  private static async fetchMangaListWithFallback(
    rawRule: SourceRule,
    normalized: SourceRule,
    template: string,
    page: number,
    query: string,
    scope: string
  ): Promise<Manga[]> {
    let current: SourceRule = normalized;
    let lastError: Error | undefined = undefined;
    const dynamic: boolean = SourceEngine.usesDynamicDomain(rawRule);
    const maxAttempts: number = dynamic ? 3 : 1;
    for (let attempt = 0; attempt < maxAttempts; attempt++) {
      try {
        const url: string = SourceEngine.buildUrl(current, template, page, query, '', '');
        const body: string = await SourceEngine.fetchText(current, url);
        const path: string = current.json === undefined ? '' : current.json.listPath;
        const items: Manga[] = SourceEngine.parseMangaList(current, body, path, scope, '');
        if (items.length > 0 || !dynamic || attempt + 1 >= maxAttempts) {
          return items;
        }
        lastError = new Error('图源返回 0 条结果，已尝试切换域名');
      } catch (err) {
        lastError = err as Error;
        if (!dynamic || attempt + 1 >= maxAttempts) {
          throw lastError;
        }
      }
      DomainResolver.invalidate(rawRule.baseUrl);
      const nextBase: string = await DomainResolver.resolve(
        rawRule.dynamicDomain, rawRule.baseUrl, current.baseUrl);
      if (nextBase === current.baseUrl) {
        break;
      }
      current = SourceEngine.normalizeRuleWithBase(rawRule, nextBase);
    }
    throw lastError === undefined ? new Error('图源返回 0 条结果') : lastError;
  }

  private static parseMangaList(rule: SourceRule, body: string, listPath: string, scope: string, fallbackUrl: string): Manga[] {
    const result: Manga[] = [];
    if (rule.kind === 'html') {
      const profile: HtmlProfile = SourceEngine.resolveHtml(rule, scope);
      const blocks: string[] = SourceEngine.htmlBlocks(body, profile.itemPattern);
      for (let i = 0; i < blocks.length; i++) {
        const manga: Manga = SourceEngine.mangaFromHtml(blocks[i], rule, scope);
        if (manga.url.length === 0 && fallbackUrl.length > 0) {
          manga.url = fallbackUrl;
          if (manga.title.length === 0) {
            manga.title = fallbackUrl;
          }
        }
        if (manga.url.length > 0 && manga.title.length > 0) {
          result.push(manga);
        }
      }
      return result;
    }
    const fields: JsonFieldMap = rule.json === undefined ? createSourceRule().json!.fields : rule.json.fields;
    const items: Object[] = SourceEngine.findArray(body, listPath);
    for (let i = 0; i < items.length; i++) {
      const manga: Manga = SourceEngine.mangaFromObject(items[i], rule, fields);
      if (manga.url.length > 0 && manga.title.length > 0) {
        result.push(manga);
      }
    }
    return result;
  }

  private static parseChapterList(rule: SourceRule, body: string, mangaId: number, scope: string): Chapter[] {
    const result: Chapter[] = [];
    if (rule.kind === 'html') {
      const profile: HtmlProfile = SourceEngine.resolveHtml(rule, scope);
      const blocks: string[] = SourceEngine.htmlBlocks(body, profile.itemPattern);
      for (let i = 0; i < blocks.length; i++) {
        const chapter: Chapter = SourceEngine.chapterFromHtml(blocks[i], rule, mangaId, blocks.length - i, scope);
        if (chapter.url.length > 0) {
          result.push(chapter);
        }
      }
      return result;
    }
    const json: JsonRuleConfig | undefined = rule.json;
    const fields: JsonFieldMap = json === undefined ? createSourceRule().json!.fields : json.fields;
    const path: string = json === undefined ? 'data.chapters' : json.chaptersPath;
    const items: Object[] = SourceEngine.findArray(body, path);
    for (let i = 0; i < items.length; i++) {
      const chapter: Chapter = SourceEngine.chapterFromObject(items[i], rule, fields, mangaId, items.length - i);
      if (chapter.url.length > 0) {
        result.push(chapter);
      }
    }
    return result;
  }

  private static parsePages(rule: SourceRule, body: string, scope: string): string[] {
    const result: string[] = [];
    if (rule.kind === 'html') {
      const profile: HtmlProfile = SourceEngine.resolveHtml(rule, scope);
      const blocks: string[] = SourceEngine.htmlBlocks(body, profile.itemPattern);
      for (let i = 0; i < blocks.length; i++) {
        const page: string = absoluteUrl(rule.baseUrl, SourceEngine.capture(blocks[i], SourceEngine.patternFor(rule, 'pageUrl', scope)));
        if (page.length > 0) {
          result.push(page);
        }
      }
      return result;
    }
    const json: JsonRuleConfig | undefined = rule.json;
    const path: string = json === undefined ? 'data.pages' : json.pagesPath;
    const field: string = json === undefined ? 'url' : json.fields.pageUrl;
    const items: Object[] = SourceEngine.findArray(body, path);
    for (let i = 0; i < items.length; i++) {
      const raw: Object | undefined = typeof items[i] === 'string' || typeof items[i] === 'number'
        ? items[i]
        : SourceEngine.field(items[i], field);
      const page: string = absoluteUrl(rule.baseUrl, asText(raw));
      if (page.length > 0) {
        result.push(page);
      }
    }
    return result;
  }

  async getPopularManga(rule: SourceRule, page: number): Promise<MangaPage> {
    const normalized: SourceRule = await SourceEngine.prepareRule(rule);
    SourceEngine.assertRule(normalized);
    const items: Manga[] = await SourceEngine.fetchMangaListWithFallback(
      rule, normalized, normalized.endpoints.popular, page, '', 'popular');
    return { items: items, hasNextPage: items.length >= 20 };
  }

  async getLatestUpdates(rule: SourceRule, page: number): Promise<MangaPage> {
    const normalized: SourceRule = await SourceEngine.prepareRule(rule);
    SourceEngine.assertRule(normalized);
    const items: Manga[] = await SourceEngine.fetchMangaListWithFallback(
      rule, normalized, normalized.endpoints.latest, page, '', 'latest');
    return { items: items, hasNextPage: items.length >= 20 };
  }

  async getSearchManga(rule: SourceRule, page: number, query: string): Promise<MangaPage> {
    const normalized: SourceRule = await SourceEngine.prepareRule(rule);
    SourceEngine.assertRule(normalized);
    // 规则可声明 searchById：query 命中 pattern 时按模板直达详情，不走站内搜索。
    const shortcut: SearchByIdConfig | undefined = normalized.searchById;
    const trimmed: string = query.trim();
    if (shortcut !== undefined && page === 1 && shortcut.pattern.length > 0) {
      let matched: boolean = false;
      try {
        matched = new RegExp(shortcut.pattern).test(trimmed);
      } catch (_err) {
        matched = false;
      }
      if (matched) {
        const base: string = normalized.baseUrl.endsWith('/')
          ? normalized.baseUrl.substring(0, normalized.baseUrl.length - 1)
          : normalized.baseUrl;
        const mangaUrl: string = shortcut.urlTemplate
          .split('{baseUrl}').join(base)
          .split('{query}').join(trimmed);
        let manga: Manga | undefined = undefined;
        try {
          manga = await this.getMangaDetails(rule, mangaUrl);
        } catch (_err) {
          // 详情页解析失败时仍返回编号卡，用户点进去可重试。
        }
        if (manga === undefined) {
          const placeholder: Manga = createManga();
          placeholder.source = normalized.id;
          placeholder.url = mangaUrl;
          placeholder.title = `编号 ${trimmed}`;
          placeholder.originalTitle = placeholder.title;
          placeholder.initialized = true;
          manga = placeholder;
        }
        return { items: [manga], hasNextPage: false };
      }
    }
    const fallback: string = normalized.searchFallbackQuery === undefined ? '' : normalized.searchFallbackQuery;
    const effectiveQuery: string = query.length === 0 ? fallback : query;
    const items: Manga[] = await SourceEngine.fetchMangaListWithFallback(
      rule, normalized, normalized.endpoints.search, page, effectiveQuery, 'search');
    return { items: items, hasNextPage: items.length >= 20 };
  }

  async getMangaDetails(rule: SourceRule, mangaUrl: string): Promise<Manga> {
    const normalized: SourceRule = await SourceEngine.prepareRule(rule);
    SourceEngine.assertRule(normalized);
    const body: string = await SourceEngine.fetchWithFallback(
      rule, normalized, normalized.endpoints.details, 1, '', mangaUrl, '');
    const path: string = normalized.json === undefined ? '' : normalized.json.detailsPath;
    const items: Manga[] = SourceEngine.parseMangaList(normalized, body, path, 'details', mangaUrl);
    if (items.length === 0) {
      throw new Error('No manga details found');
    }
    return items[0];
  }

  async getChapterList(rule: SourceRule, mangaUrl: string, mangaId: number): Promise<Chapter[]> {
    const normalized: SourceRule = await SourceEngine.prepareRule(rule);
    SourceEngine.assertRule(normalized);
    const body: string = await SourceEngine.fetchWithFallback(
      rule, normalized, normalized.endpoints.chapters, 1, '', mangaUrl, '');
    return SourceEngine.parseChapterList(normalized, body, mangaId, 'chapters');
  }

  async getPageList(rule: SourceRule, chapterUrl: string): Promise<string[]> {
    const normalized: SourceRule = await SourceEngine.prepareRule(rule);
    SourceEngine.assertRule(normalized);
    const body: string = await SourceEngine.fetchWithFallback(
      rule, normalized, normalized.endpoints.pages, 1, '', '', chapterUrl);
    return SourceEngine.parsePages(normalized, body, 'pages');
  }
}
