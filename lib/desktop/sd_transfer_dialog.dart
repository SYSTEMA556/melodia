import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../models.dart';
import 'sd_transfer.dart';

/// A mounted Windows SD card appears as an ordinary drive/folder in the picker.
/// The user selects the destination explicitly; never guess a drive letter.
Future<void> deskSendToSdCard(BuildContext context, List<Song> songs) async {
  if (songs.isEmpty || !Platform.isWindows) return;
  String? path;
  try {
    path = await getDirectoryPath(confirmButtonText: 'ここに転送する');
  } catch (e) {
    if (context.mounted) {
      await showDialog<void>(
        context: context,
        builder: (d) => AlertDialog(
          title: const Text('転送先を選べませんでした'),
          content: Text('$e'),
          actions: [
            TextButton(onPressed: () => Navigator.of(d).pop(), child: const Text('閉じる')),
          ],
        ),
      );
    }
    return;
  }
  if (path == null || !context.mounted) return;
  final selectedPath = path;
  final destination = Directory(selectedPath);
  final size = songs.fold<int>(0, (sum, s) => sum + s.size);
  final sizeLabel = size >= 1024 * 1024 * 1024
      ? '${(size / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB'
      : '${(size / (1024 * 1024)).toStringAsFixed(1)} MB';
  final proceed = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text('${songs.length}曲をSDカードに転送'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('転送先', style: Theme.of(d).textTheme.labelLarge),
            const SizedBox(height: 4),
            SelectableText(selectedPath),
            const SizedBox(height: 16),
            if (size > 0) Text('合計サイズ（目安）: $sizeLabel'),
            const SizedBox(height: 8),
            const Text('アーティスト名 / アルバム名 / 曲ファイル'),
            const SizedBox(height: 12),
            const Text('元の音楽ファイルは変更しません。同じ内容のファイルはスキップし、同名で異なる曲は別名で保存します。'),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(d).pop(false),
            child: const Text('キャンセル')),
        FilledButton.icon(
          icon: const Icon(Icons.sd_card_rounded),
          onPressed: () => Navigator.of(d).pop(true),
          label: const Text('転送開始'),
        ),
      ],
    ),
  );
  if (proceed != true || !context.mounted) return;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _SdTransferDialog(songs: List.of(songs), destination: destination),
  );
}

class _SdTransferDialog extends StatefulWidget {
  final List<Song> songs;
  final Directory destination;

  const _SdTransferDialog({required this.songs, required this.destination});

  @override
  State<_SdTransferDialog> createState() => _SdTransferDialogState();
}

class _SdTransferDialogState extends State<_SdTransferDialog> {
  late SdTransferProgress _progress;
  bool _stop = false;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _progress = SdTransferProgress(copied: 0, skipped: 0, failed: 0,
        total: widget.songs.length);
    _run();
  }

  Future<void> _run() async {
    final result = await transferSongsToDirectory(
      songs: widget.songs,
      destination: widget.destination,
      isCancelled: () => _stop || !mounted,
      onProgress: (p) {
        if (mounted) setState(() => _progress = p);
      },
    );
    if (mounted) setState(() {
      _progress = result;
      _done = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = _progress;
    final title = !_done ? 'SDカードに転送しています…'
        : p.cancelled ? '転送を中止しました'
        : p.failed > 0 ? '一部の曲を転送できませんでした'
        : '転送完了';
    return PopScope(
      canPop: _done,
      child: AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.destination.path, maxLines: 2, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 16),
              LinearProgressIndicator(
                value: p.total == 0 ? 0 : p.processed / p.total,
                minHeight: 8,
                borderRadius: BorderRadius.circular(4),
              ),
              const SizedBox(height: 8),
              Text('${p.processed} / ${p.total} 曲'),
              if (p.current != null)
                Text(p.current!, maxLines: 1, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 16),
              Text('転送: ${p.copied}　スキップ: ${p.skipped}　失敗: ${p.failed}'),
              if (_done && p.errors.isNotEmpty) ...[
                const SizedBox(height: 10),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 150),
                  child: SingleChildScrollView(
                    child: SelectableText(p.errors.join('\n'),
                      style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  ),
                ),
              ],
              if (_done) ...[
                const SizedBox(height: 12),
                const Text('取り外す前にWindowsで「安全な取り外し」を行ってください。'),
              ],
            ],
          ),
        ),
        actions: [
          if (_done)
            FilledButton(onPressed: () => Navigator.of(context).pop(),
                child: const Text('閉じる'))
          else
            TextButton(
              onPressed: _stop ? null : () => setState(() => _stop = true),
              child: Text(_stop ? '中止処理中…' : '中止'),
            ),
        ],
      ),
    );
  }
}
