import { http } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';

const CONNECT_TIMEOUT: number = 10000;
const READ_TIMEOUT: number = 20000;

function defaultHeaders(): Record<string, string> {
  return {
    'User-Agent': 'Komikku-HarmonyOS/1.0',
    'Accept': 'application/json, text/html;q=0.9, */*;q=0.8',
    'Cache-Control': 'no-cache'
  };
}

function mergeHeaders(custom: Record<string, string> | undefined): Record<string, string> {
  const result: Record<string, string> = defaultHeaders();
  if (custom !== undefined) {
    const keys: string[] = Object.keys(custom);
    for (let i = 0; i < keys.length; i++) {
      result[keys[i]] = custom[keys[i]];
    }
  }
  return result;
}

function errorMessage(err: Object): string {
  const error: BusinessError = err as BusinessError;
  if (error.code !== undefined && error.message !== undefined) {
    return `${error.code}: ${error.message}`;
  }
  return String(err);
}

async function requestText(
  url: string,
  method: http.RequestMethod,
  headers: Record<string, string> | undefined,
  extraData: string | undefined
): Promise<string> {
  if (!url.startsWith('https://') && !url.startsWith('http://')) {
    throw new Error('Only http/https URLs are allowed');
  }
  const client: http.HttpRequest = http.createHttp();
  try {
    const options: http.HttpRequestOptions = {
      method: method,
      header: mergeHeaders(headers),
      extraData: extraData,
      expectDataType: http.HttpDataType.STRING,
      usingCache: false,
      connectTimeout: CONNECT_TIMEOUT,
      readTimeout: READ_TIMEOUT,
      priority: 1
    };
    const response: http.HttpResponse = await client.request(url, options);
    const body: string = response.result as string;
    const code: number = response.responseCode as number;
    if (code < 200 || code >= 300) {
      throw new Error(`HTTP ${code}`);
    }
    return body;
  } catch (err) {
    throw new Error(`Network request failed (${url}): ${errorMessage(err as Object)}`);
  } finally {
    client.destroy();
  }
}

export async function httpGet(url: string, headers?: Record<string, string>): Promise<string> {
  return await requestText(url, http.RequestMethod.GET, headers, undefined);
}

export async function httpGetBytes(url: string, headers?: Record<string, string>): Promise<ArrayBuffer> {
  if (!url.startsWith('https://') && !url.startsWith('http://')) {
    throw new Error('Only http/https URLs are allowed');
  }
  const client: http.HttpRequest = http.createHttp();
  try {
    const options: http.HttpRequestOptions = {
      method: http.RequestMethod.GET,
      header: mergeHeaders(headers),
      expectDataType: http.HttpDataType.ARRAY_BUFFER,
      usingCache: false,
      connectTimeout: CONNECT_TIMEOUT,
      readTimeout: READ_TIMEOUT,
      priority: 1
    };
    const response: http.HttpResponse = await client.request(url, options);
    const code: number = response.responseCode as number;
    if (code < 200 || code >= 300) {
      throw new Error(`HTTP ${code}`);
    }
    return response.result as ArrayBuffer;
  } catch (err) {
    throw new Error(`Binary download failed (${url}): ${errorMessage(err as Object)}`);
  } finally {
    client.destroy();
  }
}

export async function httpPostForm(
  url: string,
  form: string,
  headers?: Record<string, string>
): Promise<string> {
  const merged: Record<string, string> = mergeHeaders(headers);
  merged['Content-Type'] = 'application/x-www-form-urlencoded';
  return await requestText(url, http.RequestMethod.POST, merged, form);
}

export async function httpPostJson(
  url: string,
  body: string,
  headers?: Record<string, string>
): Promise<string> {
  const merged: Record<string, string> = mergeHeaders(headers);
  merged['Content-Type'] = 'application/json';
  return await requestText(url, http.RequestMethod.POST, merged, body);
}

export function formEncode(values: Map<string, string>): string {
  const parts: string[] = [];
  values.forEach((value: string, key: string): void => {
    parts.push(`${encodeURIComponent(key)}=${encodeURIComponent(value)}`);
  });
  return parts.join('&');
}
