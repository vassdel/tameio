/// Browser-only helpers (Flutter web): PDF text extraction through the
/// bundled pdf.js shim, file picking, drag & drop, downloads, localStorage.
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

import 'types.dart';

const String storageHint = 'Αποθηκεύονται μόνο σε αυτόν τον browser.';
const String localProcessingHint =
    'Το PDF διαβάζεται μέσα στον browser. Τίποτα δεν αποστέλλεται σε διακομιστή.';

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

Future<PickedFile> _read(web.File f) async {
  final buffer = await f.arrayBuffer().toDart;
  return PickedFile(f.name, buffer.toDart.asUint8List());
}

Future<List<PickedFile>> _readAll(web.FileList files) =>
    Future.wait([for (var i = 0; i < files.length; i++) _read(files.item(i)!)]);

/// Opens the browser's file dialog for one or more PDFs. Empty if cancelled.
Future<List<PickedFile>> pickPdfFiles() {
  final completer = Completer<List<PickedFile>>();
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..multiple = true
    ..accept = '.pdf,application/pdf';
  input.addEventListener(
    'change',
    ((web.Event _) {
      final files = input.files;
      if (files == null || files.length == 0) {
        if (!completer.isCompleted) completer.complete(const []);
        return;
      }
      _readAll(files).then(completer.complete, onError: completer.completeError);
    }).toJS,
  );
  input.addEventListener(
    'cancel',
    ((web.Event _) {
      if (!completer.isCompleted) completer.complete(const []);
    }).toJS,
  );
  input.click();
  return completer.future;
}

class _WindowFileDrop {
  _WindowFileDrop({required this.onHover, required this.onDrop});

  final void Function(bool hovering) onHover;
  final void Function(List<PickedFile> files) onDrop;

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
        _readAll(files).then(onDrop);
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

/// Page-wide drag & drop of files. Calls [onHover] while files are dragged
/// over the window and [onDrop] with the dropped files.
class FileDropRegion extends StatefulWidget {
  const FileDropRegion({super.key, required this.onHover, required this.onDrop, required this.child});

  final void Function(bool hovering) onHover;
  final void Function(List<PickedFile> files) onDrop;
  final Widget child;

  @override
  State<FileDropRegion> createState() => _FileDropRegionState();
}

class _FileDropRegionState extends State<FileDropRegion> {
  late final _WindowFileDrop _drop = _WindowFileDrop(
    onHover: (h) => widget.onHover(h),
    onDrop: (f) => widget.onDrop(f),
  );

  @override
  void initState() {
    super.initState();
    _drop.attach();
  }

  @override
  void dispose() {
    _drop.detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

void _download(OutputFile file) {
  final blob = web.Blob([file.bytes.toJS].toJS, web.BlobPropertyBag(type: file.mimeType));
  final url = web.URL.createObjectURL(blob);
  final a = web.HTMLAnchorElement()
    ..href = url
    ..download = file.name
    ..style.display = 'none';
  web.document.body!.append(a);
  a.click();
  a.remove();
  Timer(const Duration(seconds: 5), () => web.URL.revokeObjectURL(url));
}

/// Triggers a browser download of [file]. Always true: a browser download
/// cannot be cancelled from here.
Future<bool> saveFile(OutputFile file) async {
  _download(file);
  return true;
}

/// Downloads all [files]. Returns the destination to show the user (empty:
/// the browser's own downloads folder).
Future<String?> saveFiles(List<OutputFile> files) async {
  for (var i = 0; i < files.length; i++) {
    // Browsers throttle bursts of downloads; space them out a little.
    if (i > 0) await Future<void>.delayed(const Duration(milliseconds: 600));
    _download(files[i]);
  }
  return '';
}

String? loadLocal(String key) => web.window.localStorage.getItem(key);

void saveLocal(String key, String value) => web.window.localStorage.setItem(key, value);
