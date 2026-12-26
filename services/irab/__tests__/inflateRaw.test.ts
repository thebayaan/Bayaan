// @ai-generated
import zlib from 'zlib';
import {decodeUtf8, inflateRaw, inflateRawUtf8} from '../inflateRaw';

describe('inflateRaw', () => {
  it('round-trips empty, short, repeated and Arabic UTF-8 strings across zlib levels', () => {
    const samples = [
      '',
      'a',
      'a'.repeat(5000),
      'بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ\nالتبيان في إعراب القرآن\n'.repeat(
        60,
      ),
      'Unicode astral: 🕌📖✨ and mixed Latin/Arabic 123',
      // Triggers overlapping LZ77 copies (distance < length) and multi-block output.
      Array.from({length: 1200}, (_, i) => `آية ${i % 17}: «الحمد لله»`).join(
        '\n',
      ),
    ];

    for (const sample of samples) {
      const raw = Buffer.from(sample, 'utf8');
      for (const level of [0, 1, 6, 9]) {
        const compressed = zlib.deflateRawSync(raw, {level});
        expect(Buffer.from(inflateRaw(compressed))).toEqual(raw);
        expect(inflateRawUtf8(compressed)).toBe(sample);
      }
    }
  });

  it('handles stored (uncompressed) blocks including multi-block streams', () => {
    // Two back-to-back stored blocks: first non-final ("abc"), second final ("def").
    const stream = new Uint8Array([
      0x00, // BFINAL=0, BTYPE=00
      0x03,
      0x00,
      0xfc,
      0xff,
      0x61,
      0x62,
      0x63,
      0x01, // BFINAL=1, BTYPE=00
      0x03,
      0x00,
      0xfc,
      0xff,
      0x64,
      0x65,
      0x66,
    ]);
    expect(inflateRawUtf8(stream)).toBe('abcdef');
  });

  it('handles fixed Huffman blocks (BTYPE=01)', () => {
    const raw = Buffer.from('fixed huffman test payload', 'utf8');
    const compressed = zlib.deflateRawSync(raw, {
      strategy: zlib.constants.Z_FIXED,
    });
    expect(inflateRawUtf8(compressed)).toBe(raw.toString('utf8'));
  });

  it('rejects corrupt or truncated streams cleanly', () => {
    // Reserved block type 3 (bits: BFINAL=1, BTYPE=11 -> 0b111)
    expect(() => inflateRaw(new Uint8Array([0x07]))).toThrow(
      /reserved block type/,
    );
    // Stored block with bad NLEN
    expect(() =>
      inflateRaw(new Uint8Array([0x01, 0x02, 0x00, 0x00, 0x00, 0x61, 0x62])),
    ).toThrow(/length mismatch/);
    // Truncated stream
    const valid = zlib.deflateRawSync(Buffer.from('hello world '.repeat(20)));
    expect(() => inflateRaw(valid.subarray(0, 4))).toThrow(
      /unexpected end of input/,
    );
  });
});

describe('decodeUtf8', () => {
  it('decodes 1-, 2-, 3-, and 4-byte UTF-8 sequences and replaces malformed bytes', () => {
    const text = 'ASCII · إِعْرَابُ الْقُرْآنِ · ۝١ · 🕌';
    expect(decodeUtf8(Buffer.from(text, 'utf8'))).toBe(text);
    // Lone continuation byte -> U+FFFD
    expect(decodeUtf8(new Uint8Array([0x41, 0x80, 0x42]))).toBe('A\uFFFDB');
  });
});
