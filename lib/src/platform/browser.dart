/// Browser-only helpers (Flutter web): PDF text extraction through the
/// bundled pdf.js shim, file picking, drag & drop, downloads, localStorage.
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

@JS('tameioExtractPdfText')
external JSPromise<JSString> _extractPdfText(JSUint8Array bytes);

@JS('tameioExtractPdfText')
external JSAny? get _extractPdfTextFn;

/// Returns the JSON produced by web/pdf_extract.mjs for [bytes].
Future<String> extractPdfTextJson(Uint8List bytes) async {
  // The shim is an ES module and may still be loading on first use.
  for (var i = 0; i < 100 && _extractPdfTextFn == null; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  if (_extractPdfTextFn == null) {
    throw StateError('Η βιβλιοθήκη ανάγνωσης PDF (pdf.js) δεν φορτώθηκε.');
  }
  final result = await _extractPdfText(bytes.toJS).toDart;
  return result.toDart;
}

class PickedFile {
  const PickedFile(this.name, this.bytes);
  final String name;
  final Uint8List bytes;
}

Future<PickedFile> _read(web.File f) async {
  final buffer = await f.arrayBuffer().toDart;
  return PickedFile(f.name, buffer.toDart.asUint8List());
}

/// Opens the browser's file dialog for a single PDF. Null if cancelled.
Future<PickedFile?> pickPdfFile() {
  final completer = Completer<PickedFile?>();
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = '.pdf,application/pdf';
  input.addEventListener(
    'change',
    ((web.Event _) {
      final files = input.files;
      if (files == null || files.length == 0) {
        if (!completer.isCompleted) completer.complete(null);
        return;
      }
      _read(files.item(0)!).then(completer.complete, onError: completer.completeError);
    }).toJS,
  );
  input.addEventListener(
    'cancel',
    ((web.Event _) {
      if (!completer.isCompleted) completer.complete(null);
    }).toJS,
  );
  input.click();
  return completer.future;
}

/// Page-wide drag & drop of files. Calls [onHover] while a file is dragged
/// over the window and [onDrop] with the first dropped file.
class WindowFileDrop {
  WindowFileDrop({required this.onHover, required this.onDrop});

  final void Function(bool hovering) onHover;
  final void Function(PickedFile file) onDrop;

  int _depth = 0;
  final List<(String, JSFunction)> _listeners = [];

  static bool _hasFiles(web.DragEvent e) {
    final types = e.dataTransfer?.types.toDart ?? const <JSString>[];
    return types.any((t) => t.toDart == 'Files');
  }

  void attach() {
    void on(String type, void Function(web.DragEvent) handler) {
      final fn = ((web.Event e) => handler(e as web.DragEvent)).toJS;
      web.window.addEventListener(type, fn);
      _listeners.add((type, fn));
    }

    on('dragenter', (e) {
      if (!_hasFiles(e)) return;
      e.preventDefault();
      if (_depth++ == 0) onHover(true);
    });
    on('dragover', (e) {
      if (!_hasFiles(e)) return;
      e.preventDefault();
      e.dataTransfer?.dropEffect = 'copy';
    });
    on('dragleave', (e) {
      if (!_hasFiles(e)) return;
      if (--_depth <= 0) {
        _depth = 0;
        onHover(false);
      }
    });
    on('drop', (e) {
      e.preventDefault();
      _depth = 0;
      onHover(false);
      final files = e.dataTransfer?.files;
      if (files != null && files.length > 0) {
        _read(files.item(0)!).then(onDrop);
      }
    });
  }

  void detach() {
    for (final (type, fn) in _listeners) {
      web.window.removeEventListener(type, fn);
    }
    _listeners.clear();
  }
}

/// Triggers a browser download of [bytes].
void downloadBytes(Uint8List bytes, String fileName, String mimeType) {
  final blob = web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: mimeType));
  final url = web.URL.createObjectURL(blob);
  final a = web.HTMLAnchorElement()
    ..href = url
    ..download = fileName
    ..style.display = 'none';
  web.document.body!.append(a);
  a.click();
  a.remove();
  Timer(const Duration(seconds: 5), () => web.URL.revokeObjectURL(url));
}

String? loadLocal(String key) => web.window.localStorage.getItem(key);

void saveLocal(String key, String value) => web.window.localStorage.setItem(key, value);
