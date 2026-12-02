// @ai-generated
/**
 * A real Skia in a test, for code that measures text: CanvasKit
 * (canvaskit-wasm, the Skia react-native-skia draws with on the web, at the
 * version react-native-skia pins) behind react-native-skia's own web API.
 *
 *   const mockSkia: {api: unknown} = {api: null};
 *   jest.mock('@shopify/react-native-skia', () => ({
 *     ...jest.requireActual('@shopify/react-native-skia/lib/commonjs/skia/types'),
 *     Skia: mockSkia.api,
 *   }));
 *   beforeAll(async () => {
 *     mockSkia.api = await loadCanvasKitSkia();
 *     // Only now require the modules that import Skia.
 *   });
 */
import * as fs from 'fs';
import * as path from 'path';
import type {Skia, SkTypefaceFontProvider} from '@shopify/react-native-skia';

/** The Skia API, as react-native-skia's `Skia` has it. */
type SkiaApi = typeof Skia;

/** react-native-skia's web Skia, on CanvasKit. */
export async function loadCanvasKitSkia(): Promise<SkiaApi> {
  const skiaDir = path.dirname(
    require.resolve('@shopify/react-native-skia/package.json'),
  );
  const canvasKitJs = require.resolve('canvaskit-wasm/bin/full/canvaskit.js', {
    paths: [skiaDir],
  });
  const CanvasKitInit = jest.requireActual(canvasKitJs);
  const canvasKit = await CanvasKitInit({
    locateFile: (file: string) => path.join(path.dirname(canvasKitJs), file),
  });
  const {JsiSkApi} = jest.requireActual(
    '@shopify/react-native-skia/lib/commonjs/skia/web',
  );
  return JsiSkApi(canvasKit);
}

/** A font provider that holds each font file under its family name. */
export function fontProviderOf(
  skia: SkiaApi,
  fontFiles: Record<string, string>,
): SkTypefaceFontProvider {
  const fontMgr = skia.TypefaceFontProvider.Make();
  for (const [family, file] of Object.entries(fontFiles)) {
    const typeface = skia.Typeface.MakeFreeTypeFaceFromData(
      skia.Data.fromBytes(new Uint8Array(fs.readFileSync(file))),
    );
    if (!typeface) throw new Error(`[canvasKitSkia] ${file} is no font`);
    fontMgr.registerFont(typeface, family);
  }
  return fontMgr;
}
