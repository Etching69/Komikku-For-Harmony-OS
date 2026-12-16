import { httpGet } from '../net/HttpClient';
import { DynamicDomainConfig } from '../model/Models';

/**
 * 动态域名解析与备用域名切换。
 *
 * 访问规则声明的永久入口与发布页，从响应 HTML 中提取当前可用的网页域名。
 * 解析结果按规则 id 缓存在内存中，TTL 由规则配置。
 */
export class DomainResolver {
  private static cache: Map<string, string> = new Map<string, string>();
  private static stamps: Map<string, number> = new Map<string, number>();

  /** 从入口页 / 发布页 HTML 中提取候选域名。 */
  static extractDomains(html: string): string[] {
    const result: string[] = [];
    const seen: Set<string> = new Set<string>();
    const regex: RegExp = /([a-zA-Z0-9-]+\.[a-zA-Z0-9.-]+)/g;
    let match: RegExpExecArray | null = regex.exec(html);
    while (match !== null) {
      const candidate: string = match[1].toLowerCase().replace(/\.$/, '');
      if ((candidate.includes('jm') || candidate.includes('comic')) &&
        !candidate.includes('cdn') && !candidate.includes('google') &&
        candidate.length <= 60 && !seen.has(candidate)) {
        seen.add(candidate);
        result.push(candidate);
      }
      match = regex.exec(html);
    }
    return result;
  }

  private static countOccurrences(text: string, token: string): number {
    let count: number = 0;
    let from: number = 0;
    while (from < text.length) {
      const at: number = text.indexOf(token, from);
      if (at < 0) {
        break;
      }
      count++;
      from = at + token.length;
    }
    return count;
  }

  /**
   * 判断页面是否为真实漫画列表，而不是错误页 / 挑战页。
   * 站点错误页也会出现少量 /album/ 链接，所以要求至少 6 个详情链接且带列表标记。
   */
  private static isRealListPage(html: string): boolean {
    if (html.length <= 500) {
      return false;
    }
    if (!html.includes('title-truncate') && !html.includes('book-name')) {
      return false;
    }
    return DomainResolver.countOccurrences(html, 'href="/album/') >= 6;
  }

  /** 返回可用的 https baseUrl；无配置或解析失败时退回 rule.baseUrl。 */
  static async resolve(config: DynamicDomainConfig | undefined, fallback: string, exclude?: string): Promise<string> {
    if (config === undefined) {
      return fallback;
    }
    const now: number = Date.now();
    const cached: string | undefined = DomainResolver.cache.get(fallback);
    const stamp: number = DomainResolver.stamps.get(fallback) ?? 0;
    const ttl: number = config.ttlMinutes > 0 ? config.ttlMinutes * 60 * 1000 : 30 * 60 * 1000;
    if (exclude === undefined && cached !== undefined && now - stamp < ttl) {
      return cached;
    }

    const candidates: string[] = [];
    const seen: Set<string> = new Set<string>();
    const addCandidate = (domain: string): void => {
      const normalized: string = domain.toLowerCase().replace(/^https?:\/\//, '').replace(/\/$/, '');
      if (normalized.length > 0 && !seen.has(normalized)) {
        seen.add(normalized);
        candidates.push(normalized);
      }
    };
    // 配置里的备用域名优先，避免入口页里大量无关域名拖慢探测。
    for (let i = 0; i < config.fallbackDomains.length; i++) {
      addCandidate(config.fallbackDomains[i]);
    }
    const pages: string[] = [config.entryUrl, config.publishUrl];
    for (let i = 0; i < pages.length; i++) {
      try {
        const html: string = await httpGet(pages[i]);
        const domains: string[] = DomainResolver.extractDomains(html);
        for (let j = 0; j < domains.length; j++) {
          addCandidate(domains[j]);
        }
      } catch (_err) {
        // 入口不可达时继续尝试发布页与备用域名。
      }
    }

    const limit: number = Math.min(candidates.length, 6);
    for (let i = 0; i < limit; i++) {
      const domain: string = candidates[i];
      const baseUrl: string = `https://${domain}`;
      if (exclude !== undefined && baseUrl === exclude) {
        continue;
      }
      try {
        const html: string = await httpGet(`${baseUrl}/`);
        if (DomainResolver.isRealListPage(html)) {
          DomainResolver.cache.set(fallback, baseUrl);
          DomainResolver.stamps.set(fallback, Date.now());
          return baseUrl;
        }
      } catch (_err) {
        // 该域名不可用，继续下一个候选。
      }
    }
    return fallback;
  }

  /** 请求失败时丢弃缓存，让下一次 resolve 重新探测可用域名。 */
  static invalidate(fallback: string): void {
    DomainResolver.cache.delete(fallback);
    DomainResolver.stamps.delete(fallback);
  }

  static clear(): void {
    DomainResolver.cache.clear();
    DomainResolver.stamps.clear();
  }
}
