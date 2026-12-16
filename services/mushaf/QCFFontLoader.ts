// @ai-start
// On-demand Mushaf 1440 page fonts (KFGQPC QCF V4, the 1441H print). Each of
// the 604 page fonts (~250 KB) is downloaded once into the app's
// documentDirectory the first time its page is shown; later requests are
// served from disk, and a loaded typeface is served synchronously.
//
// One downloaded file serves three variants, made in memory
// (QCFColorPalette.ts):
//   'v4'       tajweed colours, day palette (the file as published)
//   'v4-dark'  tajweed colours, night palette
//   'v4-mono'  plain outlines drawn in the text colour (tajweed off, and any
//              word drawn in its own colour)
//
// The pages draw glyphs straight from these typefaces (QCFPage), so they are
// not registered with a font manager. The most recently used typefaces are
// kept; older ones are released (a page still drawing one keeps it alive).

import * as FileSystem from 'expo-file-system/legacy';
import {File} from 'expo-file-system';
import {Skia, type SkTypeface} from '@shopify/react-native-skia';
import {withQCFDarkPalette, withoutQCFColor} from './QCFColorPalette';

const TOTAL_PAGES = 604;
// Quran Foundation's copy of the KFGQPC QCF V4 tajweed page fonts (the files
// Quran.com uses).
const REMOTE_BASE =
  'https://verses.quran.foundation/fonts/quran/hafs/v4/colrv1/ttf';
/**
 * The revision of the fonts at REMOTE_BASE, which names the cached files
 * (p{page}-{FONT_REVISION}.ttf). Change it when the files there change: each
 * page then moves to the new revision the next time it is shown, and its older
 * file is kept, and shown, until the new one has loaded (an offline reader
 * keeps every page).
 */
const FONT_REVISION = '2026-06';
// QUL has newer glyphs here. Drop this list after quran/quran.com-fe#2111
// refreshes the host. Keep QUL's cache name as well as its URL until then.
const QUL_PAGES = new Set([55, 90, 132, 247, 250, 253, 266, 316, 372, 597]);
const QUL_BASE =
  'https://static-cdn.tarteel.ai/qul/fonts/quran_fonts/v4-tajweed/ttf';
const LOCAL_DIR = `${FileSystem.documentDirectory}qcf-fonts/`;
/** A page font of any revision, e.g. p12-v4.ttf (an earlier release's). */
const PAGE_FONT = /^p(\d{1,3})-(.+)\.ttf$/;
/** Typefaces kept in memory (a handful of pages in three variants). */
const MAX_TYPEFACES = 24;

function fontFileName(page: number, useQul = QUL_PAGES.has(page)): string {
  return `p${page}-${useQul ? 'v4' : FONT_REVISION}.ttf`;
}

export type QCFFontVariant = 'v4' | 'v4-dark' | 'v4-mono';

/**
 * The variant a page draws: tajweed colours in the day or night palette, or
 * plain outlines when tajweed is off.
 */
export function getQCFFontVariant(
  showTajweed: boolean,
  isDark: boolean,
): QCFFontVariant {
  if (!showTajweed) return 'v4-mono';
  return isDark ? 'v4-dark' : 'v4';
}

export function qcfFontFamilyForPage(
  page: number,
  variant: QCFFontVariant = 'v4-mono',
): string {
  return `p${page}-${variant}`;
}

class QCFFontLoader {
  private typefaces = new Map<string, SkTypeface>();
  private inFlight = new Map<string, Promise<SkTypeface>>();
  private downloads = new Map<string, Promise<string>>();
  private dirEnsured = false;
  private olderFonts: Promise<Map<number, string[]>> | null = null;
  /** Loads in progress, by page (an older file in use is not deleted). */
  private loading = new Map<number, number>();

  isReady(page: number, variant: QCFFontVariant = 'v4-mono'): boolean {
    return this.typefaces.has(qcfFontFamilyForPage(page, variant));
  }

  /**
   * The loaded typeface of a page variant, or null, without counting as a
   * use (safe to call while rendering).
   */
  peekTypeface(
    page: number,
    variant: QCFFontVariant = 'v4-mono',
  ): SkTypeface | null {
    return this.typefaces.get(qcfFontFamilyForPage(page, variant)) ?? null;
  }

  /** The loaded typeface of a page variant, or null (nothing is loaded). */
  getTypeface(
    page: number,
    variant: QCFFontVariant = 'v4-mono',
  ): SkTypeface | null {
    const family = qcfFontFamilyForPage(page, variant);
    const typeface = this.typefaces.get(family);
    if (!typeface) return null;
    // Most recently used last.
    this.typefaces.delete(family);
    this.typefaces.set(family, typeface);
    return typeface;
  }

  async ensure(
    page: number,
    variant: QCFFontVariant = 'v4-mono',
  ): Promise<SkTypeface> {
    if (!Number.isInteger(page) || page < 1 || page > TOTAL_PAGES) {
      throw new Error(`QCF font: page ${page} out of range`);
    }
    const ready = this.getTypeface(page, variant);
    if (ready) return ready;
    const family = qcfFontFamilyForPage(page, variant);
    const pending = this.inFlight.get(family);
    if (pending) return pending;
    const task = this.load(page, variant)
      .then(typeface => {
        this.keep(family, typeface);
        return typeface;
      })
      .finally(() => this.inFlight.delete(family));
    this.inFlight.set(family, task);
    return task;
  }

  // Best-effort prefetch of nearby pages. Errors are swallowed: the visible
  // page's own ensure() reports them.
  prefetch(pages: number[], variant: QCFFontVariant = 'v4-mono'): void {
    for (const p of pages) {
      if (p >= 1 && p <= TOTAL_PAGES && !this.isReady(p, variant)) {
        this.ensure(p, variant).catch(() => undefined);
      }
    }
  }

  private keep(family: string, typeface: SkTypeface): void {
    this.typefaces.delete(family);
    this.typefaces.set(family, typeface);
    while (this.typefaces.size > MAX_TYPEFACES) {
      const oldest = this.typefaces.keys().next().value;
      if (oldest === undefined) break;
      this.typefaces.delete(oldest);
    }
  }

  private async load(
    page: number,
    variant: QCFFontVariant,
  ): Promise<SkTypeface> {
    // Reads the font folder (once) and starts its sweep.
    this.olderFontsByPage();
    this.loading.set(page, (this.loading.get(page) ?? 0) + 1);
    let fromCurrent = false;
    try {
      try {
        const localUri = await this.downloadIfNeeded(page);
        const typeface = await this.makeTypeface(page, variant, localUri);
        fromCurrent = true;
        return typeface;
      } catch (error) {
        // Until the current revision downloads and loads, the older file shows.
        // Same words: the codes in qcf-pages.json are QUL's; cmaps match (#602)
        const files = await this.olderFontsByPage();
        let older = files.get(page)?.[0];
        if (!older) {
          if (!QUL_PAGES.has(page)) throw error;
          older = await this.downloadIfNeeded(page, false);
          files.set(page, [older]);
        }
        return await this.makeTypeface(page, variant, older);
      }
    } finally {
      const count = (this.loading.get(page) ?? 1) - 1;
      if (count > 0) this.loading.set(page, count);
      else this.loading.delete(page);
      if (fromCurrent) await this.deleteOlderFonts(page);
    }
  }

  private async makeTypeface(
    page: number,
    variant: QCFFontVariant,
    localUri: string,
  ): Promise<SkTypeface> {
    try {
      const data =
        variant === 'v4'
          ? await Skia.Data.fromURI(localUri)
          : Skia.Data.fromBytes(
              (variant === 'v4-dark' ? withQCFDarkPalette : withoutQCFColor)(
                await new File(localUri).bytes(),
              ),
            );
      const typeface = Skia.Typeface.MakeFreeTypeFaceFromData(data);
      if (!typeface) {
        throw new Error(`QCF page ${page}: typeface creation returned null`);
      }
      return typeface;
    } catch (error) {
      // A corrupt cached font must not make every future retry fail.
      await FileSystem.deleteAsync(localUri, {idempotent: true}).catch(
        () => undefined,
      );
      const olderFonts = await this.olderFontsByPage();
      const rest = (olderFonts.get(page) ?? []).filter(uri => uri !== localUri);
      if (rest.length > 0) olderFonts.set(page, rest);
      else olderFonts.delete(page);
      throw error;
    }
  }

  private downloadIfNeeded(
    page: number,
    useQul = QUL_PAGES.has(page),
  ): Promise<string> {
    const localUri = `${LOCAL_DIR}${fontFileName(page, useQul)}`;
    const pending = this.downloads.get(localUri);
    if (pending) return pending;
    const task = this.download(
      page,
      useQul ? QUL_BASE : REMOTE_BASE,
      localUri,
    ).finally(() => this.downloads.delete(localUri));
    this.downloads.set(localUri, task);
    return task;
  }

  private async download(
    page: number,
    base: string,
    localUri: string,
  ): Promise<string> {
    const info = await FileSystem.getInfoAsync(localUri);
    if (info.exists && info.size && info.size > 0) return localUri;

    await this.ensureLocalDir();

    const temporaryUri = `${localUri}.download`;
    try {
      const result = await FileSystem.downloadAsync(
        `${base}/p${page}.ttf`,
        temporaryUri,
      );
      if (result.status !== 200) {
        throw new Error(`QCF page ${page}: download HTTP ${result.status}`);
      }
      await FileSystem.moveAsync({from: temporaryUri, to: localUri});
    } catch (error) {
      await FileSystem.deleteAsync(temporaryUri, {idempotent: true}).catch(
        () => undefined,
      );
      throw error;
    }
    return localUri;
  }

  // A typeface was made from the page's current revision, so its older files
  // can go, unless another load of the page (maybe reading one) is running.
  private async deleteOlderFonts(page: number): Promise<void> {
    const olderFonts = await this.olderFontsByPage();
    if (this.loading.has(page)) return;
    const uris = olderFonts.get(page) ?? [];
    olderFonts.delete(page);
    for (const uri of uris) {
      await FileSystem.deleteAsync(uri, {idempotent: true}).catch(
        () => undefined,
      );
    }
  }

  private async ensureLocalDir(): Promise<void> {
    if (this.dirEnsured) return;
    const info = await FileSystem.getInfoAsync(LOCAL_DIR);
    if (!info.exists) {
      await FileSystem.makeDirectoryAsync(LOCAL_DIR, {intermediates: true});
    }
    this.dirEnsured = true;
  }

  /**
   * Page fonts of other revisions, by page. The folder is read once (only the
   * current revision and tracked fallbacks are written afterwards); older files are deleted
   * once a typeface is made from its current revision (deleteOlderFonts).
   * Files that are no page font are deleted in the background: the 1421H
   * glyph fonts (QCF2xxx.ttf) earlier releases downloaded, and unfinished
   * downloads. An unfinished download of the current revision is kept: one
   * may be in progress, and the next download overwrites it.
   */
  private olderFontsByPage(): Promise<Map<number, string[]>> {
    this.olderFonts ??= this.scanFonts().catch(() => new Map());
    return this.olderFonts;
  }

  private async scanFonts(): Promise<Map<number, string[]>> {
    const files = (await FileSystem.readDirectoryAsync(LOCAL_DIR)) ?? [];
    const older = new Map<number, string[]>();
    const unused: string[] = [];
    for (const name of files) {
      const match = PAGE_FONT.exec(name.replace(/\.download$/, ''));
      const page = Number(match?.[1]);
      if (match?.[0] === fontFileName(page)) continue;
      if (match?.[0] === name && page >= 1 && page <= TOTAL_PAGES) {
        older.set(page, [...(older.get(page) ?? []), `${LOCAL_DIR}${name}`]);
      } else {
        unused.push(`${LOCAL_DIR}${name}`);
      }
    }
    (async () => {
      for (const uri of unused) {
        await FileSystem.deleteAsync(uri, {idempotent: true});
      }
    })().catch(() => undefined);
    return older;
  }
}

export const qcfFontLoader = new QCFFontLoader();
// @ai-end
