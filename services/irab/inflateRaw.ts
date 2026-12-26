// @ai-generated
/* eslint-disable no-bitwise */
/**
 * Minimal pure-TypeScript RFC 1951 raw DEFLATE decompressor and UTF-8 decoder.
 *
 * Used by IrabDataService to decompress classical book passages stored per-row
 * as raw-deflated UTF-8 BLOBs (`zlib.deflateRawSync` at build time), keeping
 * the bundled database ~8 MB smaller without adding native or npm dependencies
 * or relying on Hermes's `TextDecoder` / `DecompressionStream` support.
 */

const MAX_BITS = 15;
const CODE_LENGTH_ORDER = [
  16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15,
];
const LENGTH_BASE = [
  3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67,
  83, 99, 115, 131, 163, 195, 227, 258,
];
const LENGTH_EXTRA = [
  0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5,
  5, 5, 0,
];
const DIST_BASE = [
  1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769,
  1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577,
];
const DIST_EXTRA = [
  0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11,
  11, 12, 12, 13, 13,
];

interface HuffmanTable {
  counts: Int32Array;
  symbols: Int32Array;
  maxBits: number;
}

function buildHuffmanTable(lengths: Uint8Array): HuffmanTable {
  const counts = new Int32Array(MAX_BITS + 1);
  let maxBits = 0;
  for (let i = 0; i < lengths.length; i++) {
    const len = lengths[i];
    if (len > MAX_BITS) {
      throw new Error(`inflateRaw: invalid Huffman code length ${len}`);
    }
    if (len > 0) {
      counts[len]++;
      if (len > maxBits) maxBits = len;
    }
  }
  const offsets = new Int32Array(MAX_BITS + 1);
  let total = 0;
  let left = 1;
  for (let bits = 1; bits <= maxBits; bits++) {
    offsets[bits] = total;
    total += counts[bits];
    left = (left << 1) - counts[bits];
    if (left < 0) {
      throw new Error('inflateRaw: oversubscribed Huffman tree');
    }
  }
  const symbols = new Int32Array(total);
  for (let sym = 0; sym < lengths.length; sym++) {
    const len = lengths[sym];
    if (len > 0) {
      symbols[offsets[len]++] = sym;
    }
  }
  return {counts, symbols, maxBits};
}

let fixedLitLenTable: HuffmanTable | null = null;
let fixedDistTable: HuffmanTable | null = null;

function getFixedTables(): {litLen: HuffmanTable; dist: HuffmanTable} {
  if (!fixedLitLenTable || !fixedDistTable) {
    const litLengths = new Uint8Array(288);
    litLengths.fill(8, 0, 144);
    litLengths.fill(9, 144, 256);
    litLengths.fill(7, 256, 280);
    litLengths.fill(8, 280, 288);
    fixedLitLenTable = buildHuffmanTable(litLengths);

    const distLengths = new Uint8Array(32);
    distLengths.fill(5);
    fixedDistTable = buildHuffmanTable(distLengths);
  }
  return {litLen: fixedLitLenTable, dist: fixedDistTable};
}

/** Decompresses an RFC 1951 raw DEFLATE byte stream. */
export function inflateRaw(input: Uint8Array): Uint8Array {
  let pos = 0;
  let bitBuf = 0;
  let bitCount = 0;

  let out = new Uint8Array(Math.max(256, input.length * 3));
  let outLen = 0;

  const ensureOut = (extra: number) => {
    const need = outLen + extra;
    if (need <= out.length) return;
    let nextLen = out.length;
    while (nextLen < need) nextLen *= 2;
    const grown = new Uint8Array(nextLen);
    grown.set(out.subarray(0, outLen));
    out = grown;
  };

  const readBits = (n: number): number => {
    while (bitCount < n) {
      if (pos >= input.length) {
        throw new Error('inflateRaw: unexpected end of input');
      }
      bitBuf |= input[pos++] << bitCount;
      bitCount += 8;
    }
    const val = bitBuf & ((1 << n) - 1);
    bitBuf >>>= n;
    bitCount -= n;
    return val;
  };

  const decodeSymbol = (table: HuffmanTable): number => {
    const {counts, symbols, maxBits} = table;
    let code = 0;
    let first = 0;
    let index = 0;
    for (let len = 1; len <= maxBits; len++) {
      if (bitCount === 0) {
        if (pos >= input.length) {
          throw new Error('inflateRaw: unexpected end of input');
        }
        bitBuf = input[pos++];
        bitCount = 8;
      }
      code |= bitBuf & 1;
      bitBuf >>>= 1;
      bitCount--;
      const count = counts[len];
      if (code - count < first) {
        return symbols[index + (code - first)];
      }
      index += count;
      first = (first + count) << 1;
      code <<= 1;
    }
    throw new Error('inflateRaw: invalid Huffman code');
  };

  let isFinal = 0;
  do {
    isFinal = readBits(1);
    const blockType = readBits(2);

    if (blockType === 0) {
      // Stored (uncompressed) block: align to byte boundary.
      const drop = bitCount & 7;
      bitBuf >>>= drop;
      bitCount -= drop;
      // Pull any buffered whole bytes back into the stream cursor.
      pos -= bitCount >>> 3;
      bitBuf = 0;
      bitCount = 0;

      if (pos + 4 > input.length) {
        throw new Error('inflateRaw: truncated stored block header');
      }
      const len = input[pos] | (input[pos + 1] << 8);
      const nlen = input[pos + 2] | (input[pos + 3] << 8);
      pos += 4;
      if ((len ^ 0xffff) !== nlen) {
        throw new Error('inflateRaw: stored block length mismatch');
      }
      if (pos + len > input.length) {
        throw new Error('inflateRaw: truncated stored block');
      }
      ensureOut(len);
      out.set(input.subarray(pos, pos + len), outLen);
      pos += len;
      outLen += len;
      continue;
    }

    let litLenTable: HuffmanTable;
    let distTable: HuffmanTable;

    if (blockType === 1) {
      const fixed = getFixedTables();
      litLenTable = fixed.litLen;
      distTable = fixed.dist;
    } else if (blockType === 2) {
      const hlit = readBits(5) + 257;
      const hdist = readBits(5) + 1;
      const hclen = readBits(4) + 4;
      if (hlit > 286 || hdist > 32) {
        throw new Error('inflateRaw: invalid dynamic block header');
      }
      const codeLenLengths = new Uint8Array(19);
      for (let i = 0; i < hclen; i++) {
        codeLenLengths[CODE_LENGTH_ORDER[i]] = readBits(3);
      }
      const codeLenTable = buildHuffmanTable(codeLenLengths);

      const totalLengths = hlit + hdist;
      const lengths = new Uint8Array(totalLengths);
      let idx = 0;
      while (idx < totalLengths) {
        const sym = decodeSymbol(codeLenTable);
        if (sym < 16) {
          lengths[idx++] = sym;
        } else if (sym === 16) {
          if (idx === 0) {
            throw new Error('inflateRaw: repeat code with no previous length');
          }
          const repeat = 3 + readBits(2);
          if (idx + repeat > totalLengths) {
            throw new Error('inflateRaw: code length repeat overflow');
          }
          const prev = lengths[idx - 1];
          lengths.fill(prev, idx, idx + repeat);
          idx += repeat;
        } else if (sym === 17) {
          const repeat = 3 + readBits(3);
          if (idx + repeat > totalLengths) {
            throw new Error('inflateRaw: zero repeat overflow');
          }
          idx += repeat;
        } else if (sym === 18) {
          const repeat = 11 + readBits(7);
          if (idx + repeat > totalLengths) {
            throw new Error('inflateRaw: long zero repeat overflow');
          }
          idx += repeat;
        } else {
          throw new Error(`inflateRaw: invalid code-length symbol ${sym}`);
        }
      }
      litLenTable = buildHuffmanTable(lengths.subarray(0, hlit));
      distTable = buildHuffmanTable(lengths.subarray(hlit));
    } else {
      throw new Error('inflateRaw: reserved block type 3');
    }

    for (;;) {
      const sym = decodeSymbol(litLenTable);
      if (sym < 256) {
        ensureOut(1);
        out[outLen++] = sym;
      } else if (sym === 256) {
        break;
      } else if (sym <= 285) {
        const lenIdx = sym - 257;
        const length = LENGTH_BASE[lenIdx] + readBits(LENGTH_EXTRA[lenIdx]);
        const distSym = decodeSymbol(distTable);
        if (distSym >= 30) {
          throw new Error(`inflateRaw: invalid distance symbol ${distSym}`);
        }
        const distance = DIST_BASE[distSym] + readBits(DIST_EXTRA[distSym]);
        if (distance > outLen) {
          throw new Error('inflateRaw: distance exceeds output buffer');
        }
        ensureOut(length);
        let src = outLen - distance;
        if (distance >= length) {
          out.copyWithin(outLen, src, src + length);
          outLen += length;
        } else {
          for (let i = 0; i < length; i++) {
            out[outLen++] = out[src++];
          }
        }
      } else {
        throw new Error(`inflateRaw: invalid literal/length symbol ${sym}`);
      }
    }
  } while (!isFinal);

  return out.subarray(0, outLen);
}

/** Decodes UTF-8 bytes into a JS string without depending on `TextDecoder`. */
export function decodeUtf8(bytes: Uint8Array): string {
  const chunks: string[] = [];
  const codes: number[] = [];
  const flush = () => {
    if (codes.length === 0) return;
    chunks.push(String.fromCharCode(...codes));
    codes.length = 0;
  };
  let i = 0;
  const n = bytes.length;
  while (i < n) {
    const b0 = bytes[i++];
    if (b0 < 0x80) {
      codes.push(b0);
    } else if ((b0 & 0xe0) === 0xc0 && i < n) {
      const b1 = bytes[i++];
      codes.push(((b0 & 0x1f) << 6) | (b1 & 0x3f));
    } else if ((b0 & 0xf0) === 0xe0 && i + 1 < n) {
      const b1 = bytes[i++];
      const b2 = bytes[i++];
      codes.push(((b0 & 0x0f) << 12) | ((b1 & 0x3f) << 6) | (b2 & 0x3f));
    } else if ((b0 & 0xf8) === 0xf0 && i + 2 < n) {
      const b1 = bytes[i++];
      const b2 = bytes[i++];
      const b3 = bytes[i++];
      const cp =
        (((b0 & 0x07) << 18) |
          ((b1 & 0x3f) << 12) |
          ((b2 & 0x3f) << 6) |
          (b3 & 0x3f)) -
        0x10000;
      codes.push(0xd800 + (cp >> 10), 0xdc00 + (cp & 0x3ff));
    } else {
      codes.push(0xfffd);
    }
    if (codes.length >= 4096) flush();
  }
  flush();
  return chunks.join('');
}

/** Decompresses a raw-deflated UTF-8 byte sequence into a string. */
export function inflateRawUtf8(input: Uint8Array): string {
  return decodeUtf8(inflateRaw(input));
}
