/// Windows desktop helpers: PDF text extraction through the bundled pdf.js
/// shim running in a hidden WebView2, native file dialogs, drag & drop and a
/// settings file under %APPDATA%.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/widgets.dart';
import 'package:webview_windows/webview_windows.dart';

import 'types.dart';

const String storageHint = 'Αποθηκεύονται μόνο σε αυτόν τον υπολογιστή.';
const String localProcessingHint =
    'Το PDF διαβάζεται τοπικά, σε αυτόν τον υπολογιστή. Τίποτα δεν αποστέλλεται σε διακομιστή.';

String _appDir(String envVar) {
  final base = Platform.environment[envVar] ?? Directory.systemTemp.path;
  return '$base${Platform.pathSeparator}Tameio';
}

// ---- PDF text extraction ------------------------------------------------------

/// Hosts web/pdf_host.html (pdf.js + web/pdf_extract.mjs) in an off-screen
/// WebView2, served from the app's own asset folder through a virtual host.
/// Nothing is loaded from the network.
class _PdfEngine {
  _PdfEngine._();

  static const _host = 'tameio.local';
  static Future<_PdfEngine>? _instance;

  static Future<_PdfEngine> instance() {
    final existing = _instance;
    if (existing != null) return existing;
    final created = _create();
    _instance = created;
    // A failed start (e.g. WebView2 missing) may be retried later.
    created.then<void>((_) {}, onError: (Object _) {
      _instance = null;
    });
    return created;
  }

  final WebviewController _controller = WebviewController();
  final Map<int, Completer<String>> _pending = {};
  int _nextId = 1;

  static Future<_PdfEngine> _create() async {
    if (await WebviewController.getWebViewVersion() == null) {
      throw StateError(
        'Δεν βρέθηκε το Microsoft Edge WebView2 Runtime, που χρειάζεται για την ανάγνωση PDF. '
        'Εγκαταστήστε το από https://developer.microsoft.com/microsoft-edge/webview2/ '
        'και ανοίξτε ξανά την εφαρμογή.',
      );
    }
    final sep = Platform.pathSeparator;
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final webDir = '$exeDir${sep}data${sep}flutter_assets${sep}web';
    if (!File('$webDir${sep}pdf_host.html').existsSync()) {
      throw StateError('Λείπουν τα αρχεία του pdf.js από την εγκατάσταση ($webDir).');
    }
    try {
      await WebviewController.initializeEnvironment(
        userDataPath: '${_appDir('LOCALAPPDATA')}${sep}WebView2',
      );
    } catch (_) {
      // Already initialised (hot restart).
    }
    final engine = _PdfEngine._();
    final c = engine._controller;
    await c.initialize();
    await c.addVirtualHostNameMapping(_host, webDir, WebviewHostResourceAccessKind.deny);
    c.webMessage.listen(engine._onMessage);
    await c.loadUrl('https://$_host/pdf_host.html');
    for (var i = 0; i < 100; i++) {
      Object? ready;
      try {
        ready = await c.executeScript(
          "typeof window.tameioExtractPdfText === 'function' && "
          "typeof window.tameioExtractFromBase64 === 'function'",
        );
      } catch (_) {
        // The page is still navigating.
      }
      if (ready == true) return engine;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    await c.dispose();
    throw StateError('Η βιβλιοθήκη ανάγνωσης PDF (pdf.js) δεν φορτώθηκε.');
  }

  void _onMessage(dynamic message) {
    if (message is! Map) return;
    final completer = _pending.remove(message['id']);
    if (completer == null) return;
    final error = message['error'];
    if (error != null) {
      completer.completeError(FormatException('$error'));
    } else {
      completer.complete(message['json'] as String);
    }
  }

  Future<String> extract(Uint8List bytes) {
    final id = _nextId++;
    final completer = Completer<String>();
    _pending[id] = completer;
    _controller
        .executeScript("window.tameioExtractFromBase64($id, '${base64Encode(bytes)}'); null")
        .catchError((Object e) {
      _pending.remove(id);
      if (!completer.isCompleted) completer.completeError(e);
    });
    return completer.future.timeout(const Duration(seconds: 60), onTimeout: () {
      _pending.remove(id);
      throw TimeoutException('Η ανάγνωση του PDF δεν ολοκληρώθηκε.');
    });
  }
}

/// Returns the JSON produced by web/pdf_extract.mjs for [bytes].
Future<String> extractPdfTextJson(Uint8List bytes) async => (await _PdfEngine.instance()).extract(bytes);

// ---- picking and dropping -----------------------------------------------------

/// Opens the Windows file dialog for one or more PDFs. Empty if cancelled.
Future<List<PickedFile>> pickPdfFiles() async {
  final files = await openFiles(
    acceptedTypeGroups: const [XTypeGroup(label: 'PDF', extensions: ['pdf'])],
  );
  return [for (final f in files) PickedFile(f.name, await f.readAsBytes())];
}

/// Window-wide drag & drop of files. Calls [onHover] while files are dragged
/// over the window and [onDrop] with the dropped files.
class FileDropRegion extends StatelessWidget {
  const FileDropRegion({super.key, required this.onHover, required this.onDrop, required this.child});

  final void Function(bool hovering) onHover;
  final void Function(List<PickedFile> files) onDrop;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DropTarget(
      onDragEntered: (_) => onHover(true),
      onDragExited: (_) => onHover(false),
      onDragDone: (details) async {
        onHover(false);
        final files = details.files.where((f) => FileSystemEntity.isFileSync(f.path));
        if (files.isEmpty) return;
        onDrop([for (final f in files) PickedFile(f.name, await f.readAsBytes())]);
      },
      child: child,
    );
  }
}

// ---- saving -------------------------------------------------------------------

String _extensionOf(String name) {
  final dot = name.lastIndexOf('.');
  return dot < 0 ? '' : name.substring(dot + 1);
}

/// Asks where to save [file]. Returns false if the user cancelled.
Future<bool> saveFile(OutputFile file) async {
  final ext = _extensionOf(file.name);
  final location = await getSaveLocation(
    suggestedName: file.name,
    acceptedTypeGroups: [
      if (ext.isNotEmpty) XTypeGroup(label: '${ext == 'xml' ? 'XML' : 'Excel'} (.$ext)', extensions: [ext]),
    ],
  );
  if (location == null) return false;
  var path = location.path;
  if (ext.isNotEmpty && !path.toLowerCase().endsWith('.$ext')) path = '$path.$ext';
  await File(path).writeAsBytes(file.bytes, flush: true);
  return true;
}

/// Asks once for a folder and writes all [files] there, replacing files with
/// the same name. Returns the folder, or null if the user cancelled.
Future<String?> saveFiles(List<OutputFile> files) async {
  final dir = await getDirectoryPath(confirmButtonText: 'Αποθήκευση εδώ');
  if (dir == null) return null;
  for (final f in files) {
    await File('$dir${Platform.pathSeparator}${f.name}').writeAsBytes(f.bytes, flush: true);
  }
  return dir;
}

// ---- settings storage ---------------------------------------------------------

File get _storeFile => File('${_appDir('APPDATA')}${Platform.pathSeparator}settings.json');

Map<String, dynamic> _readStore() {
  try {
    final f = _storeFile;
    if (!f.existsSync()) return {};
    final decoded = jsonDecode(f.readAsStringSync());
    return decoded is Map<String, dynamic> ? decoded : {};
  } catch (_) {
    return {};
  }
}

String? loadLocal(String key) {
  final v = _readStore()[key];
  return v is String ? v : null;
}

void saveLocal(String key, String value) {
  final store = _readStore()..[key] = value;
  final f = _storeFile;
  f.parent.createSync(recursive: true);
  f.writeAsStringSync(jsonEncode(store), flush: true);
}
