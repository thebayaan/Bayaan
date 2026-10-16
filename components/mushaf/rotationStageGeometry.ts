// @ai — geometry for the rotation stage (modules/rotation-stage).
//
// A Mushaf page in landscape is the portrait page scaled to the width: the
// font size follows the content width, and the 15 lines keep their order.
// So one uniform scale plus a translation maps the text block of the old page
// onto the text block of the new page. The stage uses this map to move the
// old frame and the new content in step with the UIKit rotation.
import {getPageEdgeLayout, type MushafLayoutMetrics} from './constants';

export type StageRect = {x: number; y: number; width: number};

export type StageGeometry = {
  orientation: 'portrait' | 'landscape';
  metrics: MushafLayoutMetrics;
  page: number;
  /** True when the stage shows the paged single-page reader. */
  paged: boolean;
  isBookLayout: boolean;
  /** Vertical offset of the phone-landscape page scroller. */
  scrollY: number;
};

/**
 * Where the text block of `page` sits in the stage, or `null` when the layout
 * has no single text block to follow (two facing pages, list and continuous
 * modes). Mirrors DKSpreadView, DKPageView and SkiaPage in main.tsx:
 *   - DKSpreadView puts the page at `pageOffsetX` (centred iPad page, or the
 *     cutout inset in phone landscape; 0 in phone portrait);
 *   - DKPageView gives the canvas `contentMarginLeft` in the book layout, and
 *     `paddingHorizontal` otherwise;
 *   - SkiaPage puts the canvas `paddingTop` below the page top.
 */
export function pageTextRect(geometry: StageGeometry): StageRect | null {
  const {metrics: m, page, paged, isBookLayout, scrollY} = geometry;
  if (!paged || m.facingPages || m.contentWidth <= 0) return null;
  // Same rule as DKPageView `useSymmetricEdges`.
  const useSymmetricEdges =
    isBookLayout &&
    !m.facingPages &&
    !m.scrollContainerHeight &&
    m.pageWidth < m.screenWidth;
  const marginLeft =
    isBookLayout && !useSymmetricEdges
      ? getPageEdgeLayout(page).contentMarginLeft
      : m.paddingHorizontal;
  return {
    x: m.pageOffsetX + marginLeft,
    y: m.paddingTop - (m.scrollContainerHeight ? scrollY : 0),
    width: m.contentWidth,
  };
}

/**
 * The stage mapping from the geometry before a turn to the geometry after it.
 * When either side has no text block, the map scales the full width from the
 * top left corner, which keeps the content full-width during the turn.
 */
export function stageMapping(
  token: number,
  from: StageGeometry,
  to: StageGeometry,
): {
  token: number;
  orientation: 'portrait' | 'landscape';
  fromX: number;
  fromY: number;
  fromWidth: number;
  toX: number;
  toY: number;
  toWidth: number;
} {
  const fromRect = pageTextRect(from);
  const toRect = pageTextRect(to);
  const precise = fromRect && toRect && from.page === to.page;
  const a: StageRect = precise
    ? fromRect
    : {x: 0, y: 0, width: from.metrics.screenWidth};
  const b: StageRect = precise
    ? toRect
    : {x: 0, y: 0, width: to.metrics.screenWidth};
  return {
    token,
    orientation: to.orientation,
    fromX: a.x,
    fromY: a.y,
    fromWidth: a.width,
    toX: b.x,
    toY: b.y,
    toWidth: b.width,
  };
}
