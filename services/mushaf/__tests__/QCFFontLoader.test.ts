// @ai-generated
jest.mock('expo-file-system/legacy', () => ({
  documentDirectory: 'file:///test/',
  getInfoAsync: jest.fn(async () => ({exists: false})),
  makeDirectoryAsync: jest.fn().mockResolvedValue(undefined),
  downloadAsync: jest.fn(async () => ({status: 200})),
  moveAsync: jest.fn().mockResolvedValue(undefined),
  deleteAsync: jest.fn().mockResolvedValue(undefined),
  readDirectoryAsync: jest.fn(async () => []),
}));
jest.mock('expo-file-system', () => ({
  File: jest.fn(() => ({
    bytes: jest.fn(async () => new Uint8Array([1, 2, 3])),
  })),
}));
jest.mock('../QCFColorPalette', () => ({
  withQCFDarkPalette: jest.fn((bytes: Uint8Array) => bytes),
  withoutQCFColor: jest.fn((bytes: Uint8Array) => bytes),
}));
jest.mock('@shopify/react-native-skia', () => ({
  Skia: {
    Data: {fromURI: jest.fn(async () => ({})), fromBytes: jest.fn(() => ({}))},
    Typeface: {MakeFreeTypeFaceFromData: jest.fn(() => ({face: true}))},
  },
}));

import * as FileSystem from 'expo-file-system/legacy';
import {Skia} from '@shopify/react-native-skia';
import {withQCFDarkPalette, withoutQCFColor} from '../QCFColorPalette';
import {getQCFFontVariant, qcfFontLoader} from '../QCFFontLoader';

const V4_CDN = 'https://verses.quran.foundation/fonts/quran/hafs/v4/colrv1/ttf';

describe('Mushaf 1440 font variants', () => {
  beforeEach(() => jest.clearAllMocks());

  it('picks tajweed palettes or plain outlines', () => {
    expect(getQCFFontVariant(true, false)).toBe('v4');
    expect(getQCFFontVariant(true, true)).toBe('v4-dark');
    expect(getQCFFontVariant(false, false)).toBe('v4-mono');
    expect(getQCFFontVariant(false, true)).toBe('v4-mono');
  });

  it('downloads a page once for all variants and deduplicates requests', async () => {
    const [day, dayAgain, night, plain] = await Promise.all([
      qcfFontLoader.ensure(2, 'v4'),
      qcfFontLoader.ensure(2, 'v4'),
      qcfFontLoader.ensure(2, 'v4-dark'),
      qcfFontLoader.ensure(2, 'v4-mono'),
    ]);
    expect(dayAgain).toBe(day);
    expect(FileSystem.downloadAsync).toHaveBeenCalledTimes(1);
    expect(FileSystem.downloadAsync).toHaveBeenCalledWith(
      `${V4_CDN}/p2.ttf`,
      'file:///test/qcf-fonts/p2-2026-06.ttf.download',
    );
    // The published file is the day palette; the others are made in memory.
    expect(Skia.Data.fromURI).toHaveBeenCalledTimes(1);
    expect(withQCFDarkPalette).toHaveBeenCalledTimes(1);
    expect(withoutQCFColor).toHaveBeenCalledTimes(1);
    expect(night).toBeTruthy();
    expect(plain).toBeTruthy();
    for (const variant of ['v4', 'v4-dark', 'v4-mono'] as const) {
      expect(qcfFontLoader.isReady(2, variant)).toBe(true);
      expect(qcfFontLoader.peekTypeface(2, variant)).not.toBeNull();
    }
    expect(qcfFontLoader.getTypeface(2, 'v4')).toBe(day);
  });

  it('serves a cached file without downloading it again', async () => {
    jest
      .mocked(FileSystem.getInfoAsync)
      .mockResolvedValueOnce({exists: true, size: 1000} as never);
    await qcfFontLoader.ensure(8, 'v4-mono');
    expect(FileSystem.getInfoAsync).toHaveBeenCalledWith(
      'file:///test/qcf-fonts/p8-2026-06.ttf',
    );
    expect(FileSystem.downloadAsync).not.toHaveBeenCalled();
  });

  it('cleans up failed downloads and allows a retry', async () => {
    jest.mocked(FileSystem.downloadAsync).mockResolvedValueOnce({
      status: 503,
    } as FileSystem.FileSystemDownloadResult);
    await expect(qcfFontLoader.ensure(3, 'v4')).rejects.toThrow('HTTP 503');
    expect(qcfFontLoader.isReady(3, 'v4')).toBe(false);
    expect(FileSystem.deleteAsync).toHaveBeenCalledWith(
      'file:///test/qcf-fonts/p3-2026-06.ttf.download',
      {idempotent: true},
    );
    await qcfFontLoader.ensure(3, 'v4');
    expect(qcfFontLoader.isReady(3, 'v4')).toBe(true);
  });

  it('removes a partially downloaded file after a network rejection', async () => {
    jest
      .mocked(FileSystem.downloadAsync)
      .mockRejectedValueOnce(new Error('offline'));
    await expect(qcfFontLoader.ensure(6, 'v4')).rejects.toThrow('offline');
    expect(FileSystem.moveAsync).not.toHaveBeenCalled();
    expect(FileSystem.deleteAsync).toHaveBeenCalledWith(
      'file:///test/qcf-fonts/p6-2026-06.ttf.download',
      {idempotent: true},
    );
    await qcfFontLoader.ensure(6, 'v4');
    expect(qcfFontLoader.isReady(6, 'v4')).toBe(true);
  });

  it('evicts an unreadable font so a retry can download a fresh copy', async () => {
    jest
      .mocked(Skia.Typeface.MakeFreeTypeFaceFromData)
      .mockReturnValueOnce(null);
    await expect(qcfFontLoader.ensure(7, 'v4')).rejects.toThrow(
      'typeface creation',
    );
    expect(qcfFontLoader.isReady(7, 'v4')).toBe(false);
    expect(FileSystem.deleteAsync).toHaveBeenCalledWith(
      'file:///test/qcf-fonts/p7-2026-06.ttf',
      {idempotent: true},
    );
    await qcfFontLoader.ensure(7, 'v4');
    expect(qcfFontLoader.isReady(7, 'v4')).toBe(true);
  });

  it('rejects pages outside the mushaf', async () => {
    await expect(qcfFontLoader.ensure(0)).rejects.toThrow('out of range');
    await expect(qcfFontLoader.ensure(605)).rejects.toThrow('out of range');
  });

  it('keeps the most recently used typefaces only', async () => {
    for (let page = 100; page < 130; page++) {
      await qcfFontLoader.ensure(page, 'v4-mono');
    }
    expect(qcfFontLoader.isReady(129, 'v4-mono')).toBe(true);
    expect(qcfFontLoader.isReady(100, 'v4-mono')).toBe(false);
  });

  it('prefetches neighbours without surfacing their errors', async () => {
    jest
      .mocked(FileSystem.downloadAsync)
      .mockRejectedValueOnce(new Error('offline'));
    qcfFontLoader.prefetch([0, 200, 201, 605], 'v4-mono');
    await new Promise(resolve => setTimeout(resolve, 0));
    await qcfFontLoader.ensure(201, 'v4-mono');
    expect(qcfFontLoader.isReady(201, 'v4-mono')).toBe(true);
  });

  // A loader that finds `files` in its font folder.
  function loaderWithFiles(files: string[]) {
    jest.resetModules();
    const fs = jest.requireMock('expo-file-system/legacy');
    const skia = jest.requireMock('@shopify/react-native-skia');
    fs.readDirectoryAsync.mockResolvedValueOnce(files);
    const {qcfFontLoader: loader} = require('../QCFFontLoader');
    const deleted = () =>
      fs.deleteAsync.mock.calls.map((call: unknown[]) => call[0]);
    return {fs, skia, loader, deleted};
  }
  const flush = () => new Promise(resolve => setTimeout(resolve, 0));

  it.each([55, 90, 132, 247, 250, 253, 266, 316, 372, 597])(
    'downloads the newer QUL file for page %i',
    async page => {
      const temporary = `p${page}-v4.ttf.download`;
      const {fs, loader} = loaderWithFiles([temporary]);
      await loader.ensure(page, 'v4');
      expect(fs.downloadAsync).toHaveBeenCalledWith(
        `https://static-cdn.tarteel.ai/qul/fonts/quran_fonts/v4-tajweed/ttf/p${page}.ttf`,
        `file:///test/qcf-fonts/${temporary}`,
      );
      expect(fs.deleteAsync).not.toHaveBeenCalled();
    },
  );

  const older = 'p55-2026-06.ttf';
  const fallbackUri = `file:///test/qcf-fonts/${older}`;
  it('shares and saves one fallback across variants and prefetches', async () => {
    const {fs, loader, deleted} = loaderWithFiles([`${older}.download`]);
    fs.downloadAsync.mockResolvedValueOnce({status: 503});
    loader.prefetch([55], 'v4-dark');
    const face = await loader.ensure(55, 'v4');
    await loader.ensure(55, 'v4-mono');
    expect(await loader.ensure(55, 'v4')).toBe(face);
    expect(loader.isReady(55, 'v4-dark')).toBe(true);
    expect(fs.downloadAsync).toHaveBeenCalledTimes(2);
    expect(fs.downloadAsync).toHaveBeenLastCalledWith(
      `${V4_CDN}/p55.ttf`,
      `${fallbackUri}.download`,
    );
    expect(fs.moveAsync).toHaveBeenCalledWith({
      from: `${fallbackUri}.download`,
      to: fallbackUri,
    });
    expect(deleted()).not.toContain(`${fallbackUri}.download`);
    const next = loaderWithFiles([older]);
    await next.loader.ensure(55, 'v4');
    expect(next.fs.downloadAsync).toHaveBeenCalledTimes(1);
    expect(next.deleted()).toContain(fallbackUri);
  });

  it('retries QUL in the same session after five minutes', async () => {
    const {fs, loader} = loaderWithFiles([older]);
    const clock = jest.spyOn(Date, 'now').mockReturnValue(0);
    try {
      fs.downloadAsync.mockRejectedValueOnce(new Error('offline'));
      await loader.ensure(55, 'v4');
      clock.mockReturnValue(299_999);
      await loader.ensure(55, 'v4-dark');
      expect(fs.downloadAsync).toHaveBeenCalledTimes(1);
      clock.mockReturnValue(300_000);
      await loader.ensure(55, 'v4');
      expect(fs.downloadAsync).toHaveBeenCalledTimes(2);
      expect(loader.isReady(55, 'v4-dark')).toBe(false);
    } finally {
      clock.mockRestore();
    }
  });

  it('uses the offline copy until a current file supersedes every fallback variant', async () => {
    const {fs, skia, loader, deleted} = loaderWithFiles([older]);
    fs.downloadAsync.mockRejectedValueOnce(new Error('offline'));
    await loader.ensure(55, 'v4');
    await loader.ensure(55, 'v4-dark');
    expect(skia.Skia.Data.fromURI).toHaveBeenCalledWith(fallbackUri);
    expect(loader.isReady(55, 'v4')).toBe(true);
    expect(fs.downloadAsync).toHaveBeenCalledTimes(1);
    expect(deleted()).not.toContain(fallbackUri);
    fs.getInfoAsync.mockResolvedValueOnce({exists: true, size: 1000});
    await loader.ensure(55, 'v4-mono');
    expect(loader.isReady(55, 'v4')).toBe(false);
    expect(loader.isReady(55, 'v4-dark')).toBe(false);
    expect(deleted()).toContain(fallbackUri);
  });

  it('deletes a corrupt older file and downloads a replacement', async () => {
    const {fs, skia, loader, deleted} = loaderWithFiles([older]);
    fs.downloadAsync.mockResolvedValueOnce({status: 503});
    skia.Skia.Typeface.MakeFreeTypeFaceFromData.mockReturnValueOnce(null);
    await loader.ensure(55, 'v4');
    expect(deleted()).toContain(fallbackUri);
    expect(fs.downloadAsync).toHaveBeenLastCalledWith(
      `${V4_CDN}/p55.ttf`,
      `${fallbackUri}.download`,
    );
    expect(loader.isReady(55, 'v4')).toBe(true);
  });

  it('preserves the QUL error if both hosts fail', async () => {
    const {fs, loader} = loaderWithFiles([]);
    const cause = new Error('offline');
    fs.downloadAsync
      .mockRejectedValueOnce(cause)
      .mockResolvedValueOnce({status: 502});
    await expect(loader.ensure(55, 'v4')).rejects.toMatchObject({
      cause,
      message: expect.stringContaining('502'),
    });
  });

  it('uses the cached QUL file even when both copies exist', async () => {
    const {fs, skia, loader, deleted} = loaderWithFiles([
      'p55-2026-06.ttf',
      'p55-v4.ttf',
      'p55-v4.ttf.download',
    ]);
    fs.getInfoAsync.mockResolvedValueOnce({exists: true, size: 1000});
    await loader.ensure(55, 'v4');
    expect(skia.Skia.Data.fromURI).toHaveBeenCalledWith(
      'file:///test/qcf-fonts/p55-v4.ttf',
    );
    expect(fs.downloadAsync).not.toHaveBeenCalled();
    expect(deleted()).toEqual(['file:///test/qcf-fonts/p55-2026-06.ttf']);
  });

  it('only current-revision files survive once their pages load', async () => {
    const {fs, loader, deleted} = loaderWithFiles([
      'QCF2001.ttf',
      'QCF2604.ttf.download',
      'p1-v4.ttf',
      'p1-2026-06.ttf',
      'p300-v4qf.ttf',
      'p604-v4.ttf.download',
      'p12-2026-06.ttf.download',
    ]);
    fs.getInfoAsync.mockResolvedValueOnce({exists: true, size: 1000});
    await loader.ensure(1, 'v4');
    await flush();
    const url = (name: string) => `file:///test/qcf-fonts/${name}`;
    expect(deleted().sort()).toEqual(
      [
        'QCF2001.ttf',
        'QCF2604.ttf.download',
        'p1-v4.ttf',
        'p604-v4.ttf.download',
      ]
        .map(url)
        .sort(),
    );
    // Page 300 keeps its older file until its current revision loads.
    await loader.ensure(300, 'v4');
    expect(deleted()).toContain(url('p300-v4qf.ttf'));
    expect(deleted()).not.toContain(url('p12-2026-06.ttf.download'));
  });

  it('deletes an older page font only once its current revision loads', async () => {
    const {fs, skia, loader, deleted} = loaderWithFiles([
      'p9-v4.ttf',
      'p10-v4.ttf',
    ]);
    await loader.ensure(9, 'v4');
    await flush();
    expect(skia.Skia.Data.fromURI).toHaveBeenCalledWith(
      'file:///test/qcf-fonts/p9-2026-06.ttf',
    );
    expect(deleted()).toEqual(['file:///test/qcf-fonts/p9-v4.ttf']);
    expect(fs.deleteAsync.mock.invocationCallOrder[0]).toBeGreaterThan(
      skia.Skia.Typeface.MakeFreeTypeFaceFromData.mock.invocationCallOrder[0],
    );
  });

  it('shows the older page font while the current revision cannot be downloaded', async () => {
    const {fs, skia, loader, deleted} = loaderWithFiles(['p9-v4.ttf']);
    fs.downloadAsync.mockRejectedValueOnce(new Error('offline'));
    await loader.ensure(9, 'v4');
    expect(loader.isReady(9, 'v4')).toBe(true);
    expect(skia.Skia.Data.fromURI).toHaveBeenCalledWith(
      'file:///test/qcf-fonts/p9-v4.ttf',
    );
    fs.downloadAsync.mockResolvedValueOnce({status: 503});
    await loader.ensure(9, 'v4-dark');
    await flush();
    expect(deleted()).not.toContain('file:///test/qcf-fonts/p9-v4.ttf');

    // Back online: the current revision replaces the older file.
    await loader.ensure(9, 'v4-mono');
    expect(fs.moveAsync).toHaveBeenCalledTimes(1);
    expect(deleted()).toContain('file:///test/qcf-fonts/p9-v4.ttf');
  });

  it('keeps the older page font when a download saves a bad body', async () => {
    const {skia, loader, deleted} = loaderWithFiles(['p9-v4.ttf']);
    // HTTP 200, but not a font (a captive portal page, say).
    skia.Skia.Typeface.MakeFreeTypeFaceFromData.mockReturnValueOnce(null);
    await loader.ensure(9, 'v4');
    expect(loader.isReady(9, 'v4')).toBe(true);
    expect(skia.Skia.Data.fromURI).toHaveBeenLastCalledWith(
      'file:///test/qcf-fonts/p9-v4.ttf',
    );
    await flush();
    expect(deleted()).toEqual(['file:///test/qcf-fonts/p9-2026-06.ttf']);
  });

  it('keeps the older page font next to an empty current file', async () => {
    const {fs, skia, loader, deleted} = loaderWithFiles([
      'p9-2026-06.ttf',
      'p9-v4.ttf',
    ]);
    fs.getInfoAsync.mockResolvedValueOnce({exists: true, size: 0});
    fs.downloadAsync.mockRejectedValueOnce(new Error('offline'));
    await loader.ensure(9, 'v4');
    await flush();
    expect(skia.Skia.Data.fromURI).toHaveBeenCalledWith(
      'file:///test/qcf-fonts/p9-v4.ttf',
    );
    expect(deleted()).not.toContain('file:///test/qcf-fonts/p9-v4.ttf');
  });

  it('does not delete an older page font another load is reading', async () => {
    const {fs, skia, loader, deleted} = loaderWithFiles(['p9-v4.ttf']);
    let release: (data: object) => void = () => undefined;
    skia.Skia.Data.fromURI.mockImplementationOnce(
      () => new Promise(resolve => (release = resolve)),
    );
    fs.downloadAsync.mockRejectedValueOnce(new Error('offline'));
    const reading = loader.ensure(9, 'v4');
    await flush();
    expect(skia.Skia.Data.fromURI).toHaveBeenCalledWith(
      'file:///test/qcf-fonts/p9-v4.ttf',
    );

    // Another variant downloads and loads the current revision meanwhile.
    await loader.ensure(9, 'v4-mono');
    expect(fs.moveAsync).toHaveBeenCalledTimes(1);
    expect(deleted()).not.toContain('file:///test/qcf-fonts/p9-v4.ttf');

    release({});
    await reading;
    await flush();
    expect(deleted()).not.toContain('file:///test/qcf-fonts/p9-v4.ttf');

    // The next load of the current revision, with no other running, cleans up.
    await loader.ensure(9, 'v4-dark');
    expect(deleted()).toContain('file:///test/qcf-fonts/p9-v4.ttf');
  });
});
