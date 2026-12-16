import { image } from '@kit.ImageKit';

/**
 * 图片切块还原。
 *
 * - 根据资源 id、文件名（不含扩展名）与 scrambleId 计算切块数 num；
 * - 若 num === 0 表示未加密，直接返回原始字节；
 * - 否则把图片按高度切为 num 段，每段首尾倒置后重新拼接。
 *
 * 纯算法模块，不依赖网络与具体站点，便于单独验证。
 */

const MD5_SHIFTS: number[] = [
  7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22,
  5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20,
  4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23,
  6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21
];

function md5Constants(): number[] {
  const result: number[] = [];
  for (let i = 0; i < 64; i++) {
    result.push(Math.floor(Math.abs(Math.sin(i + 1)) * 4294967296) >>> 0);
  }
  return result;
}

const MD5_K: number[] = md5Constants();

function hexWordLE(value: number): string {
  let text: string = '';
  for (let i = 0; i < 4; i++) {
    const b: number = (value >>> (i * 8)) & 0xff;
    text += (b < 16 ? '0' : '') + b.toString(16);
  }
  return text;
}

/** 标准 MD5，返回 32 位小写十六进制。 */
export function md5Hex(input: string): string {
  const bytes: number[] = [];
  for (let i = 0; i < input.length; i++) {
    const c: number = input.charCodeAt(i);
    if (c < 0x80) {
      bytes.push(c);
    } else if (c < 0x800) {
      bytes.push(0xc0 | (c >> 6), 0x80 | (c & 0x3f));
    } else {
      bytes.push(0xe0 | (c >> 12), 0x80 | ((c >> 6) & 0x3f), 0x80 | (c & 0x3f));
    }
  }
  const bitLength: number = bytes.length * 8;
  bytes.push(0x80);
  while (bytes.length % 64 !== 56) {
    bytes.push(0);
  }
  const low: number = bitLength >>> 0;
  const high: number = Math.floor(bitLength / 4294967296);
  bytes.push(low & 0xff, (low >>> 8) & 0xff, (low >>> 16) & 0xff, (low >>> 24) & 0xff);
  bytes.push(high & 0xff, (high >>> 8) & 0xff, (high >>> 16) & 0xff, (high >>> 24) & 0xff);

  let a0: number = 0x67452301;
  let b0: number = 0xefcdab89;
  let c0: number = 0x98badcfe;
  let d0: number = 0x10325476;
  for (let offset = 0; offset < bytes.length; offset += 64) {
    const words: number[] = [];
    for (let j = 0; j < 16; j++) {
      const p: number = offset + j * 4;
      words.push((bytes[p] | (bytes[p + 1] << 8) | (bytes[p + 2] << 16) | (bytes[p + 3] << 24)) >>> 0);
    }
    let a: number = a0;
    let b: number = b0;
    let c: number = c0;
    let d: number = d0;
    for (let i = 0; i < 64; i++) {
      let f: number = 0;
      let g: number = 0;
      if (i < 16) {
        f = (b & c) | (~b & d);
        g = i;
      } else if (i < 32) {
        f = (d & b) | (~d & c);
        g = (5 * i + 1) % 16;
      } else if (i < 48) {
        f = b ^ c ^ d;
        g = (3 * i + 5) % 16;
      } else {
        f = c ^ (b | ~d);
        g = (7 * i) % 16;
      }
      const temp: number = d;
      d = c;
      c = b;
      const sum: number = (a + f + MD5_K[i] + words[g]) >>> 0;
      const shift: number = MD5_SHIFTS[i];
      const rotated: number = ((sum << shift) | (sum >>> (32 - shift))) >>> 0;
      b = (b + rotated) >>> 0;
      a = temp;
    }
    a0 = (a0 + a) >>> 0;
    b0 = (b0 + b) >>> 0;
    c0 = (c0 + c) >>> 0;
    d0 = (d0 + d) >>> 0;
  }
  return hexWordLE(a0) + hexWordLE(b0) + hexWordLE(c0) + hexWordLE(d0);
}

/** 根据规则参数计算图片切块数。 */
export function scrambleSliceCount(scrambleId: number, aid: number, fileName: string): number {
  if (aid < scrambleId) {
    return 0;
  }
  if (aid < 268850) {
    return 10;
  }
  const x: number = aid < 421926 ? 10 : 8;
  const digest: string = md5Hex(`${aid}${fileName}`);
  const last: string = digest.substring(digest.length - 1);
  return (last.charCodeAt(0) % x) * 2 + 2;
}

/** 从图片 URL 中解析 aid（/photos/{aid}/ 或 /albums/{aid}/ 中的数字）。 */
export function parseAidFromUrl(url: string): number {
  const match: RegExpExecArray | null = /(?:photos|albums)\/(\d+)\//.exec(url);
  if (match === null) {
    return 0;
  }
  return Number.parseInt(match[1]);
}

/** 从图片 URL 中解析不含扩展名的文件名。 */
export function parseFileNameFromUrl(url: string): string {
  const clean: string = url.split('?')[0];
  const slash: number = clean.lastIndexOf('/');
  const name: string = slash >= 0 ? clean.substring(slash + 1) : clean;
  const dot: number = name.lastIndexOf('.');
  return dot > 0 ? name.substring(0, dot) : name;
}

/**
 * 把切块打乱的图片还原为正常图片字节（PNG）。
 * num === 0 时无需还原，返回 null，调用方直接使用原始字节。
 */
export async function descrambleBytes(
  bytes: ArrayBuffer,
  aid: number,
  fileName: string,
  scrambleId: number
): Promise<ArrayBuffer | null> {
  const num: number = scrambleSliceCount(scrambleId, aid, fileName);
  if (num === 0 || aid === 0) {
    return null;
  }

  const source: image.ImageSource = image.createImageSource(bytes);
  const pixelMap: image.PixelMap = await source.createPixelMap({
    desiredPixelFormat: image.PixelMapFormat.RGBA_8888
  });
  try {
    const info: image.ImageInfo = pixelMap.getImageInfoSync();
    const width: number = info.size.width;
    const height: number = info.size.height;
    const stride: number = pixelMap.getBytesNumberPerRow();
    const bufferSize: number = stride * height;
    const sourceBuffer: ArrayBuffer = new ArrayBuffer(bufferSize);
    pixelMap.readPixelsToBufferSync(sourceBuffer);
    const outputBuffer: ArrayBuffer = new ArrayBuffer(bufferSize);
    const sourceView: Uint8Array = new Uint8Array(sourceBuffer);
    const outputView: Uint8Array = new Uint8Array(outputBuffer);

    const remainder: number = height % num;
    const baseHeight: number = Math.floor(height / num);
    for (let i = 0; i < num; i++) {
      let copyHeight: number = baseHeight;
      let destY: number = baseHeight * i;
      const srcY: number = height - (baseHeight * (i + 1)) - remainder;
      if (i === 0) {
        copyHeight += remainder;
      } else {
        destY += remainder;
      }
      const srcOffset: number = srcY * stride;
      const destOffset: number = destY * stride;
      const length: number = copyHeight * stride;
      if (srcOffset >= 0 && destOffset >= 0 && srcOffset + length <= bufferSize && destOffset + length <= bufferSize) {
        outputView.set(sourceView.subarray(srcOffset, srcOffset + length), destOffset);
      }
    }

    const resultMap: image.PixelMap = image.createPixelMapSync(outputBuffer, {
      size: { height: height, width: width },
      srcPixelFormat: image.PixelMapFormat.RGBA_8888
    });
    try {
      const packer: image.ImagePacker = image.createImagePacker();
      try {
        const option: image.PackingOption = { format: 'image/png', quality: 100 };
        return await packer.packing(resultMap, option);
      } finally {
        packer.release();
      }
    } finally {
      resultMap.release();
    }
  } finally {
    pixelMap.release();
  }
}
