import 'package:flutter/material.dart';

import '../library_store.dart';
import '../models.dart';
import 'desktop_player.dart';
import 'palette.dart';

/// 表からサイドバーへドラッグする時に運ぶもの
class DragSongs {
  final List<Song> songs;
  const DragSongs(this.songs);
}

void deskToast(BuildContext context, String message) {
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
    content: Text(message),
    behavior: SnackBarBehavior.floating,
    width: 420,
    duration: const Duration(seconds: 2),
  ));
}

Future<String?> deskAskText(BuildContext context,
    {required String title, String initial = '', String hint = ''}) {
  final c = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 360,
        child: TextField(
          controller: c,
          autofocus: true,
          decoration: InputDecoration(hintText: hint),
          onSubmitted: (v) => Navigator.of(d).pop(v),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.of(d).pop(), child: const Text('キャンセル')),
        FilledButton(
            onPressed: () => Navigator.of(d).pop(c.text), child: const Text('OK')),
      ],
    ),
  );
}

/// プレイリストに追加（新規作成も）
Future<void> deskAddToPlaylist(
    BuildContext context, Playlist? target, List<Song> songs) async {
  final data = UserData.instance;
  var p = target;
  if (p == null) {
    final name = await deskAskText(context,
        title: '新規プレイリスト', hint: 'プレイリスト名');
    if (name == null || name.trim().isEmpty) return;
    p = data.createPlaylist(name.trim());
  }
  data.addToPlaylist(p, songs.map((s) => s.id).toList());
  if (context.mounted) deskToast(context, '「${p.name}」に${songs.length}曲を追加しました');
}

/// 確認してから、曲をごみ箱へ移す
Future<void> deskConfirmDelete(BuildContext context, List<Song> songs) async {
  if (songs.isEmpty) return;
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: const Text('ごみ箱へ移動しますか？'),
      content: Text(songs.length == 1
          ? '「${songs.first.title}」のファイルを Windows のごみ箱へ移します。'
          : '${songs.length}曲のファイルを Windows のごみ箱へ移します。'),
      actions: [
        TextButton(
            onPressed: () => Navigator.of(d).pop(false),
            child: const Text('キャンセル')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
          onPressed: () => Navigator.of(d).pop(true),
          child: const Text('ごみ箱へ移動'),
        ),
      ],
    ),
  );
  if (ok != true) return;
  final ids = songs.map((s) => s.id).toSet();
  await DesktopPlayer.instance.removeDeleted(ids);
  final done = await LibraryStore.instance.deleteSongs(songs);
  if (context.mounted) {
    deskToast(context, done ? '${songs.length}曲をごみ箱へ移しました' : '一部のファイルを移動できませんでした');
  }
}

/// 小さな丸い（つやのある）ボタン。昔の iTunes の再生ボタン風
class GlossButton extends StatelessWidget {
  final IconData icon;
  final double size;
  final VoidCallback? onPressed;
  final VoidCallback? onLongPressStart;
  final VoidCallback? onLongPressEnd;
  final String? tooltip;
  final bool active;

  const GlossButton({
    super.key,
    required this.icon,
    this.size = 34,
    this.onPressed,
    this.onLongPressStart,
    this.onLongPressEnd,
    this.tooltip,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final button = GestureDetector(
      onLongPressStart: onLongPressStart == null ? null : (_) => onLongPressStart!(),
      onLongPressEnd: onLongPressEnd == null ? null : (_) => onLongPressEnd!(),
      onLongPressCancel: onLongPressEnd,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: active
                  ? p.vertical(p.selectTop, p.selectBottom)
                  : p.vertical(p.buttonTop, p.buttonBottom),
              border: Border.all(color: p.buttonBorder, width: 0.8),
              boxShadow: const [
                BoxShadow(color: Color(0x33000000), blurRadius: 2, offset: Offset(0, 1)),
              ],
            ),
            child: Icon(icon,
                size: size * 0.55, color: active ? Colors.white : p.buttonIcon),
          ),
        ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}
