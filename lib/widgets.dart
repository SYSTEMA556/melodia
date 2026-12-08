import 'dart:io';
import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:just_audio/just_audio.dart';

import 'library_store.dart';
import 'models.dart';
import 'player.dart';
import 'design.dart';
import 'theme.dart';

/// タブごとのナビゲーターを覚えておき、どこからでも画面を開けるようにする
class AppNav {
  static final List<GlobalKey<NavigatorState>> tabKeys =
      List.generate(4, (_) => GlobalKey<NavigatorState>());
  static final ValueNotifier<int> currentTab = ValueNotifier(0);

  static NavigatorState? get _tab => tabKeys[currentTab.value].currentState;

  /// 今のタブの画面の BuildContext（再生画面を閉じた後に使う）
  static BuildContext? get tabContext => _tab?.context;

  static void push(BuildContext context, Widget page) {
    Navigator.of(context).push(CupertinoPageRoute(builder: (_) => page));
  }

  /// 再生画面など「上にかぶさった画面」から、今のタブへ画面を開く
  static void pushInCurrentTab(Widget page) {
    _tab?.push(CupertinoPageRoute(builder: (_) => page));
  }
}

// ------------------------------------------------------------
// ジャケット画像
// ------------------------------------------------------------

class ArtworkView extends StatelessWidget {
  final Song? song;
  final Album? album;
  final double size;
  final double radius;
  final bool shadow;
  final int resolution;

  const ArtworkView({
    super.key,
    this.song,
    this.album,
    required this.size,
    this.radius = 6,
    this.shadow = false,
    this.resolution = 300,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: UserData.instance.coverVersion,
      builder: (context, _, __) => _build(context),
    );
  }

  Widget _build(BuildContext context) {
    final data = UserData.instance;
    // 自分で設定した画像があればそれを優先
    final String? custom = album != null
        ? data.customCoverForAlbum(album!)
        : song != null
            ? data.customCoverForSong(song!)
            : null;
    final Future<String?> future = custom != null
        ? Future.value(custom)
        : album != null
            ? ArtworkCache.forAlbum(album!, size: resolution)
            : song != null
                ? ArtworkCache.forSong(song!, size: resolution)
                : Future.value(null);
    final String? initial = custom ??
        (album != null
            ? ArtworkCache.peekAlbum(album!, size: resolution)
            : song != null
                ? ArtworkCache.peekSong(song!, size: resolution)
                : null);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: shadow
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.28),
                  blurRadius: size * 0.08,
                  offset: Offset(0, size * 0.04),
                )
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: FutureBuilder<String?>(
          future: future,
          initialData: initial,
          builder: (context, snap) {
            final path = snap.data;
            if (path == null) return _Placeholder(size: size);
            return Image.file(
              File(path),
              width: size,
              height: size,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              // 読み込めたらふわっと出す（パッと出て目が疲れないように）
              frameBuilder: (context, child, frame, sync) => sync
                  ? child
                  : Stack(fit: StackFit.passthrough, children: [
                      _Placeholder(size: size),
                      AnimatedOpacity(
                        opacity: frame == null ? 0 : 1,
                        duration: const Duration(milliseconds: 280),
                        curve: Curves.easeOut,
                        child: child,
                      ),
                    ]),
              // 大きな画像でもメモリを食いすぎないよう縮めて読む
              cacheWidth: custom != null ? resolution : null,
              errorBuilder: (_, __, ___) => _Placeholder(size: size),
            );
          },
        ),
      ),
    );
  }
}

class _Placeholder extends StatelessWidget {
  final double size;
  const _Placeholder({required this.size});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? const [Color(0xFF3A3A3C), Color(0xFF2C2C2E)]
              : const [Color(0xFFE9E9EE), Color(0xFFD5D5DB)],
        ),
      ),
      child: Icon(Icons.music_note_rounded,
          size: size * 0.42,
          color: dark ? Colors.white30 : Colors.black26),
    );
  }
}

/// 背景用：ジャケットをぼかして敷く
class BlurredArtwork extends StatelessWidget {
  final Song? song;
  const BlurredArtwork({super.key, this.song});

  @override
  Widget build(BuildContext context) {
    final s = song;
    return ValueListenableBuilder<int>(
      valueListenable: UserData.instance.coverVersion,
      builder: (context, _, __) => _build(s),
    );
  }

  Widget _build(Song? s) {
    final custom = s == null ? null : UserData.instance.customCoverForSong(s);
    return FutureBuilder<String?>(
      future: custom != null
          ? Future.value(custom)
          : s == null
              ? Future.value(null)
              : ArtworkCache.forSong(s, size: 300),
      initialData:
          custom ?? (s == null ? null : ArtworkCache.peekSong(s, size: 300)),
      builder: (context, snap) {
        final path = snap.data;
        return AnimatedSwitcher(
          duration: const Duration(milliseconds: 600),
          child: path == null
              ? Container(
                  key: const ValueKey('none'),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xFF4A4A55), Color(0xFF1C1C22)],
                    ),
                  ),
                )
              : ClipRect(
                  key: ValueKey(path),
                  child: SizedBox.expand(
                  child: ImageFiltered(
                    imageFilter: ImageFilter.blur(sigmaX: 70, sigmaY: 70),
                    child: Transform.scale(
                      scale: 1.6,
                      child: Image.file(File(path),
                          fit: BoxFit.cover,
                          gaplessPlayback: true,
                          cacheWidth: 300),
                    ),
                  ),
                ),
                ),
        );
      },
    );
  }
}

// ------------------------------------------------------------
// 曲の行
// ------------------------------------------------------------

/// 再生中を示す小さな動くバー
class PlayingBars extends StatefulWidget {
  final double size;
  final Color color;
  const PlayingBars({super.key, this.size = 14, this.color = accent});

  @override
  State<PlayingBars> createState() => _PlayingBarsState();
}

class _PlayingBarsState extends State<PlayingBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 900))
    ..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<bool>(
      stream: PlayerController.instance.player.playingStream,
      builder: (context, snap) {
        final playing = snap.data ?? false;
        return AnimatedBuilder(
          animation: _c,
          builder: (context, _) {
            const phases = [0.0, 0.33, 0.66];
            return SizedBox(
              width: widget.size,
              height: widget.size,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final p in phases)
                    Container(
                      width: widget.size / 4.5,
                      height: playing
                          ? widget.size *
                              (0.3 +
                                  0.7 *
                                      (0.5 +
                                          0.5 *
                                              _wave((_c.value + p) % 1.0)))
                          : widget.size * 0.3,
                      decoration: BoxDecoration(
                        color: widget.color,
                        borderRadius: BorderRadius.circular(1),
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  double _wave(double t) {
    // 0→1→0 の三角波を -1〜1 へ
    final tri = t < 0.5 ? t * 2 : (1 - t) * 2;
    return tri * 2 - 1;
  }
}

class SongTile extends StatelessWidget {
  final Song song;
  final VoidCallback onTap;
  final bool showArtwork;
  final int? trackNumber;
  final Widget? trailing;
  final String? subtitle;

  const SongTile({
    super.key,
    required this.song,
    required this.onTap,
    this.showArtwork = true,
    this.trackNumber,
    this.trailing,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final pc = PlayerController.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([pc, UserData.instance]),
      builder: (context, _) {
        final isCurrent = pc.current?.id == song.id;
        final fav = UserData.instance.isFavorite(song.id);
        Widget leading;
        if (showArtwork) {
          leading = Stack(
            alignment: Alignment.center,
            children: [
              ArtworkView(song: song, size: 48, radius: 5, resolution: 160),
              if (isCurrent)
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: Colors.black38,
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: const Center(
                      child: PlayingBars(size: 16, color: Colors.white)),
                ),
            ],
          );
        } else {
          leading = SizedBox(
            width: 28,
            child: Center(
              child: isCurrent
                  ? const PlayingBars(size: 14)
                  : Text(
                      trackNumber != null && trackNumber! > 0
                          ? '$trackNumber'
                          : '',
                      style: TextStyle(
                          color: subtleColor(context), fontSize: 15)),
            ),
          );
        }
        return InkWell(
          onTap: onTap,
          onLongPress: () => showSongMenu(context, song),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
                showArtwork ? 16 : 14, showArtwork ? 6 : 12, 4, showArtwork ? 6 : 12),
            child: Row(
              children: [
                leading,
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        song.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          color: isCurrent ? accent : null,
                        ),
                      ),
                      if (showArtwork || subtitle != null)
                        Text(
                          subtitle ?? song.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 13.5, color: subtleColor(context)),
                        ),
                    ],
                  ),
                ),
                if (fav)
                  const Padding(
                    padding: EdgeInsets.only(left: 6),
                    child: Icon(Icons.star_rounded, size: 14, color: accent),
                  ),
                if (trailing != null) trailing!,
                IconButton(
                  icon: Icon(Icons.more_horiz, color: subtleColor(context)),
                  onPressed: () => showSongMenu(context, song),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// 「再生」「シャッフル」の2つ並びボタン
class PlayShuffleButtons extends StatelessWidget {
  final List<Song> songs;
  const PlayShuffleButtons({super.key, required this.songs});

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).colorScheme.surfaceContainerHighest;
    Widget button(IconData icon, String label, VoidCallback onTap) => Expanded(
          child: Pressable(
            onTap: songs.isEmpty ? null : onTap,
            child: DecoratedBox(
              decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
              child: SizedBox(
                height: 50,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, color: accent, size: 22),
                    const SizedBox(width: 6),
                    Text(label,
                        style: const TextStyle(
                            color: accent,
                            fontSize: 16,
                            fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
            ),
          ),
        );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Row(
        children: [
          button(Icons.play_arrow_rounded, '再生',
              () => PlayerController.instance.playSongs(songs)),
          const SizedBox(width: 14),
          button(Icons.shuffle_rounded, 'シャッフル',
              () => PlayerController.instance.playSongs(songs, shuffle: true)),
        ],
      ),
    );
  }
}

/// アルバムのカード（グリッド・横スクロール用）
class AlbumCard extends StatelessWidget {
  final Album album;
  final double width;
  final VoidCallback onTap;
  const AlbumCard(
      {super.key,
      required this.album,
      required this.width,
      required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      onLongPress: () => showAlbumMenu(context, album),
      child: SizedBox(
        width: width,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ArtworkView(album: album, size: width, radius: 10, resolution: 400, shadow: true),
            const SizedBox(height: 8),
            Text(album.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: 14, fontWeight: FontWeight.w600, letterSpacing: -0.1)),
            const SizedBox(height: 1),
            Text(album.artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: subtleColor(context))),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------
// メニュー
// ------------------------------------------------------------

Future<void> showSongMenu(BuildContext context, Song song,
    {bool fromNowPlaying = false}) {
  final data = UserData.instance;
  final pc = PlayerController.instance;
  final store = LibraryStore.instance;
  return showModalBottomSheet(
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    builder: (sheet) {
      void close() => Navigator.of(sheet).pop();
      void open(Widget page) {
        close();
        if (fromNowPlaying) {
          Navigator.of(context).pop();
          AppNav.pushInCurrentTab(page);
        } else {
          AppNav.push(context, page);
        }
      }

      final album = store.albumOf(song);
      final artist = store.artistNamed(song.displayAlbumArtist);
      return SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: ArtworkView(song: song, size: 48, radius: 5),
                title: Text(song.title,
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text('${song.artist} — ${song.album}',
                    maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.queue_play_next_rounded),
                title: const Text('次に再生'),
                onTap: () {
                  close();
                  pc.playNext([song]);
                  _toast(context, '次に再生します');
                },
              ),
              ListTile(
                leading: const Icon(Icons.playlist_play_rounded),
                title: const Text('後で再生'),
                onTap: () {
                  close();
                  pc.addToQueue([song]);
                  _toast(context, 'キューの最後に追加しました');
                },
              ),
              ListTile(
                leading: Icon(data.isFavorite(song.id)
                    ? Icons.star_rounded
                    : Icons.star_outline_rounded),
                title: Text(data.isFavorite(song.id)
                    ? 'お気に入りから外す'
                    : 'お気に入りに追加'),
                onTap: () {
                  close();
                  data.toggleFavorite(song.id);
                },
              ),
              ListTile(
                leading: const Icon(Icons.playlist_add_rounded),
                title: const Text('プレイリストに追加…'),
                onTap: () {
                  close();
                  showAddToPlaylist(context, [song]);
                },
              ),
              if (album != null)
                ListTile(
                  leading: const Icon(Icons.album_rounded),
                  title: const Text('アルバムへ移動'),
                  onTap: () => open(AlbumPageLink.build(album)),
                ),
              if (artist != null)
                ListTile(
                  leading: const Icon(Icons.person_rounded),
                  title: const Text('アーティストへ移動'),
                  onTap: () => open(ArtistPageLink.build(artist)),
                ),
              ListTile(
                leading: const Icon(Icons.delete_outline_rounded,
                    color: Colors.redAccent),
                title: const Text('端末から削除…',
                    style: TextStyle(color: Colors.redAccent)),
                onTap: () {
                  close();
                  if (fromNowPlaying) Navigator.of(context).pop();
                  confirmAndDelete(
                      fromNowPlaying ? AppNav.tabContext ?? context : context,
                      [song],
                      '「${song.title}」');
                },
              ),
              ListTile(
                leading: const Icon(Icons.info_outline_rounded),
                title: Text([
                  '再生回数 ${data.playCount(song.id)}回',
                  formatDuration(song.duration),
                  if (song.bitrateLabel.isNotEmpty) song.bitrateLabel,
                ].join(' ・ ')),
                enabled: false,
              ),
            ],
          ),
        ),
      );
    },
  );
}

Future<void> showAlbumMenu(BuildContext context, Album album) {
  final pc = PlayerController.instance;
  return showModalBottomSheet(
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    builder: (sheet) {
      void close() => Navigator.of(sheet).pop();
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: ArtworkView(album: album, size: 48, radius: 5),
              title: Text(album.title,
                  maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(album.artist),
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.play_arrow_rounded),
              title: const Text('再生'),
              onTap: () {
                close();
                pc.playSongs(album.songs);
              },
            ),
            ListTile(
              leading: const Icon(Icons.shuffle_rounded),
              title: const Text('シャッフル'),
              onTap: () {
                close();
                pc.playSongs(album.songs, shuffle: true);
              },
            ),
            ListTile(
              leading: const Icon(Icons.queue_play_next_rounded),
              title: const Text('次に再生'),
              onTap: () {
                close();
                pc.playNext(album.songs);
              },
            ),
            ListTile(
              leading: const Icon(Icons.playlist_add_rounded),
              title: const Text('プレイリストに追加…'),
              onTap: () {
                close();
                showAddToPlaylist(context, album.songs);
              },
            ),
            ListTile(
              leading: const Icon(Icons.image_rounded),
              title: const Text('アルバムの画像を設定…'),
              onTap: () {
                close();
                pickAlbumCover(context, album);
              },
            ),
            if (UserData.instance.customCoverForAlbum(album) != null)
              ListTile(
                leading: const Icon(Icons.hide_image_rounded),
                title: const Text('設定した画像を外す'),
                onTap: () {
                  close();
                  UserData.instance.removeCustomCover(album);
                },
              ),
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded,
                  color: Colors.redAccent),
              title: const Text('アルバムを端末から削除…',
                  style: TextStyle(color: Colors.redAccent)),
              onTap: () {
                close();
                confirmAndDelete(context, [...album.songs],
                    'アルバム「${album.title}」の${album.songs.length}曲');
              },
            ),
          ],
        ),
      );
    },
  );
}

/// 確認してから端末の曲ファイルを削除する。
/// 削除すると、その曲の BPM・再生回数・お気に入り・プレイリスト内の項目も消える。
Future<bool> confirmAndDelete(
    BuildContext context, List<Song> songs, String label) async {
  final ok = await showDialog<bool>(
    context: context,
    useRootNavigator: true,
    builder: (d) => AlertDialog(
      title: const Text('端末から削除しますか？'),
      content: Text('$labelを、スマホのストレージから完全に削除します。\n'
          '元に戻すことはできません。'),
      actions: [
        TextButton(
            onPressed: () => Navigator.of(d).pop(false),
            child: const Text('キャンセル')),
        TextButton(
            onPressed: () => Navigator.of(d).pop(true),
            child: const Text('削除',
                style: TextStyle(
                    color: Colors.redAccent, fontWeight: FontWeight.w700))),
      ],
    ),
  );
  if (ok != true) return false;
  try {
    // この後、Android の確認画面が出る（そこで「許可」を押すと削除される）
    final deleted = await LibraryStore.instance.deleteSongs(songs);
    if (deleted) {
      await PlayerController.instance
          .removeDeleted(songs.map((s) => s.id).toSet());
      if (context.mounted) _toast(context, '${songs.length}曲を削除しました');
    }
    return deleted;
  } catch (e) {
    if (context.mounted) _toast(context, '削除できませんでした：$e');
    return false;
  }
}

/// 写真を選んでアルバムの画像にする
Future<void> pickAlbumCover(BuildContext context, Album album) async {
  try {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1200,
      maxHeight: 1200,
      imageQuality: 92,
    );
    if (picked == null) return;
    await UserData.instance.setCustomCover(album, picked.path);
    if (context.mounted) _toast(context, '「${album.title}」の画像を設定しました');
  } catch (e) {
    if (context.mounted) _toast(context, '画像を設定できませんでした：$e');
  }
}

Future<void> showAddToPlaylist(BuildContext context, List<Song> songs) {
  final data = UserData.instance;
  return showModalBottomSheet(
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheet) {
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
              maxHeight: MediaQuery.of(sheet).size.height * 0.7),
          child: ListView(
            shrinkWrap: true,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text('プレイリストに追加',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              ),
              ListTile(
                leading: const Icon(Icons.add_rounded),
                title: const Text('新規プレイリスト…',
                    style: TextStyle(color: accent)),
                onTap: () async {
                  final name = await askText(sheet,
                      title: '新規プレイリスト', hint: 'プレイリスト名');
                  if (name == null || name.trim().isEmpty) return;
                  final p = data.createPlaylist(name.trim());
                  data.addToPlaylist(p, songs.map((s) => s.id).toList());
                  if (sheet.mounted) Navigator.of(sheet).pop();
                  _toast(context, '「${p.name}」に追加しました');
                },
              ),
              for (final p in data.playlists)
                ListTile(
                  leading: const Icon(Icons.queue_music_rounded),
                  title: Text(p.name),
                  subtitle: Text('${p.songIds.length}曲'),
                  onTap: () {
                    data.addToPlaylist(p, songs.map((s) => s.id).toList());
                    Navigator.of(sheet).pop();
                    _toast(context, '「${p.name}」に追加しました');
                  },
                ),
            ],
          ),
        ),
      );
    },
  );
}

Future<String?> askText(BuildContext context,
    {required String title, String hint = '', String initial = ''}) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    useRootNavigator: true,
    builder: (dialog) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        decoration: InputDecoration(hintText: hint),
        onSubmitted: (v) => Navigator.of(dialog).pop(v),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.of(dialog).pop(),
            child: const Text('キャンセル')),
        TextButton(
            onPressed: () => Navigator.of(dialog).pop(controller.text),
            child: const Text('OK')),
      ],
    ),
  );
}

void _toast(BuildContext context, String message) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  messenger?.showSnackBar(SnackBar(
    content: Text(message),
    behavior: SnackBarBehavior.floating,
    duration: const Duration(seconds: 2),
  ));
}

/// 画面同士の循環 import を避けるため、アルバム画面・アーティスト画面の
/// 作り方をここに登録しておく（main.dart で設定）
class AlbumPageLink {
  static late Widget Function(Album) build;
}

class ArtistPageLink {
  static late Widget Function(Artist) build;
}

class NowPlayingLink {
  static late void Function(BuildContext) open;
}

// ------------------------------------------------------------
// ミニプレーヤー
// ------------------------------------------------------------

class MiniPlayer extends StatefulWidget {
  const MiniPlayer({super.key});

  @override
  State<MiniPlayer> createState() => _MiniPlayerState();
}

/// 下のミニプレーヤー。
/// ・タップ／上へスワイプ … 再生画面を開く
/// ・左右にスワイプ … 次の曲／前の曲
/// ・下の細い線 … 再生位置
class _MiniPlayerState extends State<MiniPlayer> with SingleTickerProviderStateMixin {
  final pc = PlayerController.instance;
  late final AnimationController _icon =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 220));
  double _dx = 0;

  @override
  void dispose() {
    _icon.dispose();
    super.dispose();
  }

  void _endDrag(DragEndDetails d) {
    final v = d.primaryVelocity ?? 0;
    if (_dx < -70 || v < -600) {
      Haptics.light();
      pc.next();
    } else if (_dx > 70 || v > 600) {
      Haptics.light();
      pc.previous();
    }
    setState(() => _dx = 0);
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ListenableBuilder(
      listenable: pc,
      builder: (context, _) {
        final song = pc.current;
        return AnimatedSize(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
          child: song == null
              ? const SizedBox(width: double.infinity)
              : GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    Haptics.tap();
                    NowPlayingLink.open(context);
                  },
                  onVerticalDragEnd: (d) {
                    if ((d.primaryVelocity ?? 0) < -200) NowPlayingLink.open(context);
                  },
                  onHorizontalDragUpdate: (d) => setState(() => _dx += d.delta.dx),
                  onHorizontalDragEnd: _endDrag,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 8, 8, 2),
                    child: AnimatedContainer(
                      duration: Duration(milliseconds: _dx == 0 ? 250 : 0),
                      curve: Curves.easeOutBack,
                      transform: Matrix4.translationValues(_dx * 0.6, 0, 0),
                      height: 60,
                      decoration: BoxDecoration(
                        color: dark ? Colors.white.withValues(alpha: 0.08) : Colors.white.withValues(alpha: 0.85),
                        borderRadius: BorderRadius.circular(14),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: dark ? 0.35 : 0.10),
                            blurRadius: 18,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: Stack(
                          children: [
                            Row(
                              children: [
                                const SizedBox(width: 8),
                                Hero(
                                  tag: 'now-art',
                                  child: ArtworkView(song: song, size: 44, radius: 7, resolution: 160),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 250),
                                    child: Column(
                                      key: ValueKey(song.id),
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(song.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                                        Text(song.artist,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(fontSize: 13, color: subtleColor(context))),
                                      ],
                                    ),
                                  ),
                                ),
                                StreamBuilder<PlayerState>(
                                  stream: pc.player.playerStateStream,
                                  builder: (context, snap) {
                                    final playing = snap.data?.playing ?? false;
                                    playing ? _icon.forward() : _icon.reverse();
                                    return IconButton(
                                      iconSize: 34,
                                      tooltip: playing ? '一時停止' : '再生',
                                      icon: AnimatedIcon(icon: AnimatedIcons.play_pause, progress: _icon),
                                      onPressed: () {
                                        Haptics.light();
                                        pc.togglePlay();
                                      },
                                    );
                                  },
                                ),
                                IconButton(
                                  iconSize: 30,
                                  tooltip: '次の曲',
                                  icon: const Icon(Icons.fast_forward_rounded),
                                  onPressed: () {
                                    Haptics.light();
                                    pc.next();
                                  },
                                ),
                                const SizedBox(width: 2),
                              ],
                            ),
                            // 再生位置の細い線
                            Positioned(
                              left: 0,
                              right: 0,
                              bottom: 0,
                              height: 2.5,
                              child: StreamBuilder<Duration>(
                                stream: pc.player.positionStream,
                                builder: (context, snap) {
                                  final dur = pc.player.duration ?? song.duration;
                                  final p = dur.inMilliseconds <= 0
                                      ? 0.0
                                      : ((snap.data ?? Duration.zero).inMilliseconds / dur.inMilliseconds)
                                          .clamp(0.0, 1.0);
                                  return Align(
                                    alignment: Alignment.centerLeft,
                                    child: FractionallySizedBox(
                                      widthFactor: p,
                                      child: const ColoredBox(color: accent),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
        );
      },
    );
  }
}
