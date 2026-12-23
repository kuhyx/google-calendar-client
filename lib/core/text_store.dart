import 'dart:io';

/// Keeps one text.
abstract interface class TextStore {
  /// The kept text, or null when nothing was kept yet.
  Future<String?> read();

  /// Replaces the kept text.
  Future<void> write(String text);
}

/// Keeps the text as long as the app runs.
class MemoryStore implements TextStore {
  /// Starts with [text].
  new([this.text]);

  /// What is kept.
  String? text;

  @override
  Future<String?> read() async => text;

  @override
  Future<void> write(String text) async => this.text = text;
}

/// Keeps the text in a file.
class FileStore implements TextStore {
  /// [path] tells where the file is; it is asked at the first use.
  new(this.path);

  /// The file's path.
  final Future<String> Function() path;

  late final Future<File> _file = path().then(File.new);

  @override
  Future<String?> read() async {
    final file = await _file;
    return file.existsSync() ? await file.readAsString() : null;
  }

  Future<void> _last = Future.value();

  // One after the other: two at once would share the file they write first.
  @override
  Future<void> write(String text) {
    final before = _last.catchError((_) {});
    return _last = before.then((_) => _replace(text));
  }

  // Renamed into place, so a crash leaves the old text and not half a file.
  Future<void> _replace(String text) async {
    final file = await _file;
    await file.parent.create(recursive: true);
    final fresh = File('${file.path}.new');
    await fresh.writeAsString(text, flush: true);
    await fresh.rename(file.path);
  }
}
