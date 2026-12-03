import 'dart:typed_data';

/// A file the user picked or dropped.
class PickedFile {
  const PickedFile(this.name, this.bytes);
  final String name;
  final Uint8List bytes;
}

/// A file the app produced and hands to the platform to save.
class OutputFile {
  const OutputFile(this.name, this.bytes, this.mimeType);
  final String name;
  final Uint8List bytes;
  final String mimeType;
}
