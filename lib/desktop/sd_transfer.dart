import 'dart:io';

import '../models.dart';

/// Windows / FAT 系のファイル名で禁止されている文字と予約名を避ける。
String safeTransferComponent(String value, {String fallback = '不明'}) {
  var name = value.replaceAll(RegExp(r'[\x00-\x1F<>:"/\\|?*]'), '_')
      .trim().replaceAll(RegExp(r'[. ]+$'), '');
  if (name.isEmpty || name == '.' || name == '..') name = fallback;
  if (RegExp(r'^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(?:\.|$)',
          caseSensitive: false).hasMatch(name)) {
    name = '_$name';
  }
  return name;
}

String _join(String a, String b) =>
    '${a.replaceFirst(RegExp(r'[\\/]+$'), '')}${Platform.pathSeparator}$b';

class SdTransferProgress {
  final int copied;
  final int skipped;
  final int failed;
  final int total;
  final String? current;
  final List<String> errors;
  final bool cancelled;

  const SdTransferProgress({
    required this.copied,
    required this.skipped,
    required this.failed,
    required this.total,
    this.current,
    this.errors = const [],
    this.cancelled = false,
  });

  int get processed => copied + skipped + failed;
}

class _Cancelled implements Exception {
  const _Cancelled();
}

/// Compare actual bytes, not just the name or the length.
Future<bool> _sameContents(File a, File b, bool Function() cancelled) async {
  if (await a.length() != await b.length()) return false;
  final first = await a.open();
  try {
    final second = await b.open();
    try {
      while (true) {
        if (cancelled()) throw const _Cancelled();
        final x = await first.read(64 * 1024);
        final y = await second.read(64 * 1024);
        if (x.length != y.length) return false;
        if (x.isEmpty) return true;
        for (var i = 0; i < x.length; i++) {
          if (x[i] != y[i]) return false;
        }
      }
    } finally {
      await second.close();
    }
  } finally {
    await first.close();
  }
}

/// Existing folder links/junctions must not redirect writes outside the chosen folder.
Future<Directory> _childDirectory(Directory parent, String name) async {
  final child = Directory(_join(parent.path, name));
  final type = await FileSystemEntity.type(child.path, followLinks: false);
  if (type == FileSystemEntityType.notFound) {
    await child.create();
  } else if (type != FileSystemEntityType.directory) {
    throw FileSystemException('保存先が通常のフォルダではありません', child.path);
  }
  final expected = _join(await parent.resolveSymbolicLinks(), name);
  final actual = await child.resolveSymbolicLinks();
  if (Platform.isWindows ? expected.toLowerCase() != actual.toLowerCase() : expected != actual) {
    throw FileSystemException('別の場所を指すフォルダにはコピーしません', child.path);
  }
  return child;
}

/// Copies a single file using exclusive creation. A failed/cancelled copy is removed;
/// existing destination files are never opened for writing.
Future<bool> _copyOne(
    File source, Directory directory, bool Function() cancelled) async {
  final sourceName = safeTransferComponent(source.uri.pathSegments.last,
      fallback: 'track');
  final dot = sourceName.lastIndexOf('.');
  final stem = dot > 0 ? sourceName.substring(0, dot) : sourceName;
  final ext = dot > 0 ? sourceName.substring(dot) : '';
  for (var n = 1; ; n++) {
    if (cancelled()) throw const _Cancelled();
    final name = n == 1 ? sourceName : '$stem ($n)$ext';
    final target = File(_join(directory.path, name));
    final type = await FileSystemEntity.type(target.path, followLinks: false);
    if (type == FileSystemEntityType.file) {
      if (await _sameContents(source, target, cancelled)) return false;
      continue;
    }
    if (type != FileSystemEntityType.notFound) continue;
    try {
      await target.create(exclusive: true);
    } on FileSystemException {
      // Another process may have just created this filename.
      if (await FileSystemEntity.type(target.path, followLinks: false) !=
          FileSystemEntityType.notFound) {
        continue;
      }
      rethrow;
    }

    try {
      final expected = await source.length();
      var bytes = 0;
      final output = await target.open(mode: FileMode.writeOnly);
      try {
        await for (final chunk in source.openRead()) {
          if (cancelled()) throw const _Cancelled();
          await output.writeFrom(chunk);
          bytes += chunk.length;
        }
        if (cancelled()) throw const _Cancelled();
        await output.flush();
      } finally {
        await output.close();
      }
      if (bytes != expected || await target.length() != expected) {
        throw FileSystemException('コピーしたファイルサイズが一致しません', target.path);
      }
      return true;
    } catch (_) {
      // Only the file exclusively created by this operation is removed.
      try {
        await target.delete();
      } on FileSystemException {
        // The card may have been physically removed.
      }
      rethrow;
    }
  }
}

/// Transfer selected local library files without transcoding or modifying sources.
/// Layout: destination / album artist / album / original filename.
Future<SdTransferProgress> transferSongsToDirectory({
  required List<Song> songs,
  required Directory destination,
  required bool Function() isCancelled,
  void Function(SdTransferProgress)? onProgress,
}) async {
  var copied = 0;
  var skipped = 0;
  var failed = 0;
  var cancelled = false;
  final errors = <String>[];
  SdTransferProgress snapshot([String? current]) => SdTransferProgress(
    copied: copied,
    skipped: skipped,
    failed: failed,
    total: songs.length,
    current: current,
    errors: List.unmodifiable(errors),
    cancelled: cancelled,
  );

  for (final song in songs) {
    if (isCancelled()) {
      cancelled = true;
      break;
    }
    onProgress?.call(snapshot(song.title));
    try {
      // Do not recreate a disconnected drive or a missing selected directory.
      if (!await destination.exists()) {
        final remaining = songs.length - copied - skipped - failed;
        failed += remaining;
        errors.add('転送先が見つかりません: ${destination.path}（未転送: $remaining 曲）');
        break;
      }
      final source = File(song.path);
      if (!await source.exists()) {
        throw FileSystemException('元の曲ファイルが見つかりません', source.path);
      }
      final artist = await _childDirectory(destination,
          safeTransferComponent(song.displayAlbumArtist, fallback: unknownArtist));
      final album = await _childDirectory(artist,
          safeTransferComponent(song.album, fallback: unknownAlbum));
      if (await _copyOne(source, album, isCancelled)) {
        copied++;
      } else {
        skipped++;
      }
    } on _Cancelled {
      cancelled = true;
      break;
    } catch (e) {
      failed++;
      errors.add('${song.title}: $e');
    }
    onProgress?.call(snapshot());
  }

  final result = snapshot();
  onProgress?.call(result);
  return result;
}
