import React, {useEffect, useMemo} from 'react';
import {
  Text as SkiaText,
  Paragraph,
  Group,
  Skia,
  BlendMode,
  type SkFont,
  type SkTypefaceFontProvider,
} from '@shopify/react-native-skia';
import {
  SURAH_DIVIDER_CHAR,
  SURAH_ICON_CHAR,
  getSurahNameChar,
  getQCFSurahNameChar,
} from '@/constants/surahNameGlyphs';
import {disposeAfterPendingDraws} from '@/utils/skiaDeferredDispose';

/** 'withIcon' — QCF font, single glyph includes decorative "سورة" icon.
 *  'withoutIcon' — V4 font, name-only glyph + separate icon glyph. */
type SurahNameVariant = 'withIcon' | 'withoutIcon';

interface SkiaSurahHeaderProps {
  dividerFont: SkFont;
  fontMgr: SkTypefaceFontProvider;
  nameFontSize: number;
  surahNumber: number;
  yPos: number;
  pageWidth: number;
  dividerColor: string;
  nameColor: string;
  lineHeight: number;
  variant?: SurahNameVariant;
  xOffset?: number;
  // @ai-start
  /** Whether a line is drawn right above the header, whose marks can reach
   *  down into it: the header then takes the inset below. When left out, a
   *  header has such a line unless it is at the top (yPos 0). */
  hasLineAbove?: boolean;
  // @ai-end
}

const SkiaSurahHeader: React.FC<SkiaSurahHeaderProps> = ({
  dividerFont,
  fontMgr,
  nameFontSize,
  surahNumber,
  yPos,
  pageWidth,
  dividerColor,
  nameColor,
  lineHeight,
  variant = 'withIcon',
  xOffset = 0,
  hasLineAbove, // @ai
}) => {
  const divColor = useMemo(() => Skia.Color(dividerColor), [dividerColor]);

  // Mid-page headers: shift content down slightly to avoid tashkeel overlap from line above
  // @ai — or headers whose caller says a line is drawn above (hasLineAbove).
  const topInset = (hasLineAbove ?? yPos >= 1) ? lineHeight * 0.08 : 0; // @ai
  const contentHeight = lineHeight - topInset;

  // Measure and position divider frame (centered within lineHeight)
  const dividerLayout = useMemo(() => {
    const ids = dividerFont.getGlyphIDs(SURAH_DIVIDER_CHAR);
    const widths = dividerFont.getGlyphWidths(ids);
    const glyphWidth = widths[0] || 0;
    const metrics = dividerFont.getMetrics();
    const x = xOffset + (pageWidth - glyphWidth) / 2;
    const glyphHeight = Math.abs(metrics.ascent) + metrics.descent;
    const verticalOffset =
      topInset + Math.max(0, (contentHeight - glyphHeight) / 2);
    const baselineY = yPos + verticalOffset + Math.abs(metrics.ascent);

    // Squish the ornament vertically so it doesn't overflow into adjacent lines
    const scaleY = 0.85;
    const origin = {
      x: xOffset + pageWidth / 2,
      y: yPos + topInset + contentHeight / 2,
    };

    return {x, baselineY, scaleY, origin};
  }, [dividerFont, yPos, pageWidth, xOffset, topInset, contentHeight]);

  // ── withIcon: QCF font — single glyph includes name + icon ──
  const qcfNameStr = useMemo(
    () => (variant === 'withIcon' ? getQCFSurahNameChar(surahNumber) : ''),
    [variant, surahNumber],
  );

  const qcfParagraph = useMemo(() => {
    if (!qcfNameStr) return null;
    const builder = Skia.ParagraphBuilder.Make({}, fontMgr);
    try {
      builder.pushStyle({
        color: Skia.Color(nameColor),
        fontFamilies: ['SurahNameQCF'],
        fontSize: nameFontSize,
      });
      builder.addText(qcfNameStr);
      builder.pop();
      const p = builder.build();
      p.layout(pageWidth);
      return p;
    } finally {
      builder?.dispose?.();
    }
  }, [qcfNameStr, fontMgr, nameColor, nameFontSize, pageWidth]);

  useEffect(() => {
    return () => {
      disposeAfterPendingDraws([qcfParagraph]);
    };
  }, [qcfParagraph]);

  const qcfLayout = useMemo(() => {
    if (!qcfParagraph) return null;
    const w = qcfParagraph.getLongestLine();
    const h = qcfParagraph.getHeight();
    return {
      x: xOffset + (pageWidth - w) / 2,
      y: yPos + topInset + (contentHeight - h) / 2,
      w,
      h,
    };
  }, [qcfParagraph, yPos, pageWidth, xOffset, topInset, contentHeight]);

  // Bounding clip around the surah header so saveLayer allocates a small
  // header-sized GPU target instead of a full-canvas offscreen render target.
  const qcfClip = useMemo(() => {
    if (!qcfLayout) return undefined;
    const padX = Math.ceil(nameFontSize * 0.5);
    const padY = Math.ceil(lineHeight * 0.25);
    const left = Math.max(xOffset, qcfLayout.x - padX);
    const top = Math.max(0, yPos - padY);
    const right = Math.min(
      xOffset + pageWidth,
      qcfLayout.x + qcfLayout.w + padX,
    );
    return {
      x: left,
      y: top,
      width: Math.max(1, right - left),
      height: Math.max(1, lineHeight + padY * 2),
    };
  }, [qcfLayout, nameFontSize, lineHeight, xOffset, yPos, pageWidth]);

  // QCF font has hardcoded black SVG fills — recolor with a SrcIn color filter
  const qcfColorPaint = useMemo(() => {
    if (variant !== 'withIcon') return null;
    const paint = Skia.Paint();
    const filter = Skia.ColorFilter.MakeBlend(
      Skia.Color(nameColor),
      BlendMode.SrcIn,
    );
    try {
      paint.setColorFilter(filter);
    } finally {
      filter?.dispose?.();
    }
    return paint;
  }, [variant, nameColor]);

  useEffect(() => {
    return () => {
      disposeAfterPendingDraws([qcfColorPaint]);
    };
  }, [qcfColorPaint]);

  // ── withoutIcon: V4 font — separate icon + name paragraphs ──
  const v4NameStr = useMemo(
    () => (variant === 'withoutIcon' ? getSurahNameChar(surahNumber) : ''),
    [variant, surahNumber],
  );

  const v4IconParagraph = useMemo(() => {
    if (variant !== 'withoutIcon') return null;
    const builder = Skia.ParagraphBuilder.Make({}, fontMgr);
    try {
      builder.pushStyle({
        color: Skia.Color(nameColor),
        fontFamilies: ['SurahNameV4'],
        fontSize: nameFontSize,
      });
      builder.addText(SURAH_ICON_CHAR);
      builder.pop();
      const p = builder.build();
      p.layout(pageWidth);
      return p;
    } finally {
      builder?.dispose?.();
    }
  }, [variant, fontMgr, nameColor, nameFontSize, pageWidth]);

  const v4NameParagraph = useMemo(() => {
    if (!v4NameStr) return null;
    const builder = Skia.ParagraphBuilder.Make({}, fontMgr);
    try {
      builder.pushStyle({
        color: Skia.Color(nameColor),
        fontFamilies: ['SurahNameV4'],
        fontSize: nameFontSize,
      });
      builder.addText(v4NameStr);
      builder.pop();
      const p = builder.build();
      p.layout(pageWidth);
      return p;
    } finally {
      builder?.dispose?.();
    }
  }, [v4NameStr, fontMgr, nameColor, nameFontSize, pageWidth]);

  useEffect(() => {
    return () => {
      disposeAfterPendingDraws([v4IconParagraph, v4NameParagraph]);
    };
  }, [v4IconParagraph, v4NameParagraph]);

  const v4Layout = useMemo(() => {
    if (!v4NameParagraph || !v4IconParagraph) return null;
    const iconW = v4IconParagraph.getLongestLine();
    const nameW = v4NameParagraph.getLongestLine();
    const gap = nameFontSize * 0.15;
    const totalW = iconW + gap + nameW;
    const startX = xOffset + (pageWidth - totalW) / 2;
    const iconH = v4IconParagraph.getHeight();
    const nameH = v4NameParagraph.getHeight();
    return {
      nameX: startX,
      nameY: yPos + topInset + (contentHeight - nameH) / 2,
      nameW,
      iconX: startX + nameW + gap,
      iconY: yPos + topInset + (contentHeight - iconH) / 2,
      iconW,
    };
  }, [
    v4IconParagraph,
    v4NameParagraph,
    yPos,
    pageWidth,
    lineHeight,
    nameFontSize,
    xOffset,
    topInset,
    contentHeight,
  ]);

  return (
    <>
      <Group
        transform={[{scaleY: dividerLayout.scaleY}]}
        origin={dividerLayout.origin}>
        <SkiaText
          text={SURAH_DIVIDER_CHAR}
          font={dividerFont}
          x={dividerLayout.x}
          y={dividerLayout.baselineY}
          color={divColor}
        />
      </Group>

      {/* withIcon: QCF single glyph (recolored via SrcIn filter).
          Clip in an outer Group BEFORE layer saveLayer runs (RN Skia's
          SaveCTMCmd calls saveLayer before clipRect on the same Group). */}
      {qcfLayout && qcfParagraph && qcfColorPaint && (
        <Group clip={qcfClip}>
          <Group layer={qcfColorPaint}>
            <Paragraph
              paragraph={qcfParagraph}
              x={qcfLayout.x}
              y={qcfLayout.y}
              width={qcfLayout.w}
            />
          </Group>
        </Group>
      )}

      {/* withoutIcon: V4 icon + name */}
      {v4Layout && (
        <>
          <Paragraph
            paragraph={v4IconParagraph!}
            x={v4Layout.iconX}
            y={v4Layout.iconY}
            width={v4Layout.iconW}
          />
          {v4NameParagraph && (
            <Paragraph
              paragraph={v4NameParagraph}
              x={v4Layout.nameX}
              y={v4Layout.nameY}
              width={v4Layout.nameW}
            />
          )}
        </>
      )}
    </>
  );
};

export default React.memo(SkiaSurahHeader);
