/// Platform services: PDF text extraction, file picking, drag & drop, saving
/// files and small key/value storage. Web uses browser APIs; Windows uses
/// native dialogs and runs the same pdf.js inside a hidden WebView2.
library;

export 'platform_io.dart' if (dart.library.js_interop) 'browser.dart';
export 'types.dart';
