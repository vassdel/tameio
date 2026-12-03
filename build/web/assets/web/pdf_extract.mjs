// Thin pdf.js wrapper used by the Flutter app (lib/src/pdf/pdf_text_web.dart).
//
// It only extracts raw text items with their page coordinates and returns them
// as a JSON string. All interpretation of the report happens in Dart
// (lib/src/parser/report_parser.dart), so this file should rarely change.
//
// pdf.js is bundled locally under web/pdfjs/ (Apache-2.0); no network access
// or CDN is needed at runtime and the PDF never leaves the browser.
import * as pdfjsLib from './pdfjs/pdf.min.mjs';

pdfjsLib.GlobalWorkerOptions.workerSrc =
  new URL('./pdfjs/pdf.worker.min.mjs', import.meta.url).href;

/**
 * @param {Uint8Array} bytes PDF file contents.
 * @returns {Promise<string>} JSON: {pages:[{n,w,h,items:[{s,x,y,w,h}]}]}
 *   x,y are in PDF points with the origin at the TOP-left of the page;
 *   y is the text baseline.
 */
async function extractPdfText(bytes) {
  const task = pdfjsLib.getDocument({ data: bytes, isEvalSupported: false });
  const doc = await task.promise;
  const pages = [];
  try {
    for (let p = 1; p <= doc.numPages; p++) {
      const page = await doc.getPage(p);
      const vp = page.getViewport({ scale: 1 });
      const tc = await page.getTextContent();
      const items = [];
      for (const it of tc.items) {
        if (!('str' in it) || it.str.trim() === '') continue;
        const [x, y] = vp.convertToViewportPoint(it.transform[4], it.transform[5]);
        items.push({
          s: it.str,
          x: Math.round(x * 100) / 100,
          y: Math.round(y * 100) / 100,
          w: Math.round(it.width * 100) / 100,
          h: Math.round(it.height * 100) / 100,
        });
      }
      pages.push({ n: p, w: vp.width, h: vp.height, items });
      page.cleanup();
    }
  } finally {
    await task.destroy();
  }
  return JSON.stringify({ pages });
}

window.tameioExtractPdfText = extractPdfText;
