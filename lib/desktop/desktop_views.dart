import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../library_store.dart';
import '../lyrics.dart';
import '../title_clean.dart';
import '../models.dart';
import '../widgets.dart' show ArtworkView, pickAlbumCover;
import 'desktop_actions.dart';
import 'phone_sync.dart';
import 'sd_transfer_dialog.dart';
import 'desktop_library.dart';
import 'desktop_player.dart';
import 'duplicates.dart';
import 'palette.dart';
import 'song_table.dart';

// ------------------------------------------------------------
// アルバムのグリッド
// ------------------------------------------------------------

class AlbumGrid extends StatelessWidget {
  final List<Album> albums;
  final void Function(Album) onOpen;
  const AlbumGrid({super.key, required this.albums, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    if (albums.isEmpty) {
      return Center(child: Text('アルバムがありません', style: TextStyle(color: p.tableSub)));
    }
    return Container(
      color: p.tableBg,
      child: Scrollbar(
        child: GridView.builder(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 180,
            mainAxisSpacing: 18,
            crossAxisSpacing: 18,
            childAspectRatio: 0.76,
          ),
          itemCount: albums.length,
          itemBuilder: (context, i) => _AlbumTile(album: albums[i], onOpen: onOpen),
        ),
      ),
    );
  }
}

class _AlbumTile extends StatelessWidget {
  final Album album;
  final void Function(Album) onOpen;
  const _AlbumTile({required this.album, required this.onOpen});

  Future<void> _menu(BuildContext context, Offset at) async {
    final player = DesktopPlayer.instance;
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx, at.dy),
      items: const [
        PopupMenuItem(value: 'play', height: 34, child: Text('再生')),
        PopupMenuItem(value: 'shuffle', height: 34, child: Text('シャッフル再生')),
        PopupMenuItem(value: 'next', height: 34, child: Text('次に再生')),
        PopupMenuItem(value: 'later', height: 34, child: Text('後で再生')),
        PopupMenuDivider(),
        PopupMenuItem(value: 'playlist', height: 34, child: Text('新規プレイリストに追加…')),
        PopupMenuItem(value: 'cover', height: 34, child: Text('アルバムの画像を設定…')),
        PopupMenuItem(value: 'uncover', height: 34, child: Text('設定した画像を外す')),
        PopupMenuItem(value: 'explorer', height: 34, child: Text('エクスプローラーで表示')),
        PopupMenuItem(value: 'phone', height: 34, child: Text('アルバムをスマホに送る…')),
        PopupMenuItem(value: 'sd', height: 34, child: Text('アルバムをSDカードに転送…')),
        PopupMenuDivider(),
        PopupMenuItem(
            value: 'trash',
            height: 34,
            child: Text('アルバムをごみ箱へ移動…', style: TextStyle(color: Colors.redAccent))),
      ],
    );
    if (!context.mounted) return;
    switch (choice) {
      case 'play':
        player.playSongs(album.songs, shuffle: false);
      case 'shuffle':
        player.playSongs(album.songs, shuffle: true);
      case 'next':
        player.playNext(album.songs);
      case 'later':
        player.addToQueue(album.songs);
      case 'playlist':
        deskAddToPlaylist(context, null, album.songs);
      case 'cover':
        pickAlbumCover(context, album);
      case 'uncover':
        UserData.instance.removeCustomCover(album);
      case 'explorer':
        DesktopLibrary.showInExplorer(album.firstSong.path);
      case 'phone':
        deskSendToPhone(context, album.songs);
      case 'sd':
        await deskSendToSdCard(context, album.songs);
      case 'trash':
        deskConfirmDelete(context, album.songs);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return LayoutBuilder(builder: (context, box) {
      final size = box.maxWidth;
      return GestureDetector(
        onTap: () => onOpen(album),
        onDoubleTap: () => DesktopPlayer.instance.playSongs(album.songs, shuffle: false),
        onSecondaryTapDown: (d) => _menu(context, d.globalPosition),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ArtworkView(album: album, size: size, radius: 4, shadow: true, resolution: 360),
              const SizedBox(height: 6),
              Text(album.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 12.5, fontWeight: FontWeight.w700, color: p.tableText)),
              Text(album.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: p.tableSub)),
            ],
          ),
        ),
      );
    });
  }
}

// ------------------------------------------------------------
// アルバムの曲（グリッドから開いた時）
// ------------------------------------------------------------

class AlbumDetail extends StatelessWidget {
  final Album album;
  final VoidCallback onBack;
  final void Function(String artist) onOpenArtist;
  const AlbumDetail(
      {super.key, required this.album, required this.onBack, required this.onOpenArtist});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final player = DesktopPlayer.instance;
    final info = [
      if (album.genre.isNotEmpty) album.genre,
      if (album.year > 0) '${album.year}',
      '${album.songs.length}曲',
      formatTotal(album.totalDuration),
    ].join(' ・ ');
    return Column(
      children: [
        Container(
          color: p.panel,
          padding: const EdgeInsets.fromLTRB(12, 12, 20, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              IconButton(
                tooltip: '戻る',
                icon: Icon(Icons.arrow_back_rounded, color: p.panelText),
                onPressed: onBack,
              ),
              const SizedBox(width: 6),
              GestureDetector(
                onTap: () => pickAlbumCover(context, album),
                child: Tooltip(
                  message: 'クリックで画像を設定',
                  child: ArtworkView(album: album, size: 150, radius: 6, shadow: true, resolution: 400),
                ),
              ),
              const SizedBox(width: 20),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(album.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 24, fontWeight: FontWeight.w800, color: p.panelText)),
                    const SizedBox(height: 4),
                    InkWell(
                      onTap: () => onOpenArtist(album.artist),
                      child: Text(album.artist,
                          style: TextStyle(fontSize: 17, color: p.accent)),
                    ),
                    const SizedBox(height: 4),
                    Text(info, style: TextStyle(fontSize: 12.5, color: p.panelSub)),
                    const SizedBox(height: 12),
                    Row(children: [
                      FilledButton.icon(
                        onPressed: () => player.playSongs(album.songs, shuffle: false),
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: const Text('再生'),
                      ),
                      const SizedBox(width: 10),
                      OutlinedButton.icon(
                        onPressed: () => player.playSongs(album.songs, shuffle: true),
                        icon: const Icon(Icons.shuffle_rounded),
                        label: const Text('シャッフル'),
                      ),
                    ]),
                  ],
                ),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: p.tableLine),
        Expanded(
          child: SongTable(
            songs: album.songs,
            numbered: true,
            onOpenArtist: onOpenArtist,
          ),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------
// アーティスト・ジャンル・フォルダ（左に一覧、右に曲）
// ------------------------------------------------------------

class GroupBrowser extends StatefulWidget {
  final String title;
  final Map<String, List<Song>> groups;
  final String? initial;
  final IconData icon;
  final void Function(Album)? onOpenAlbum;
  final void Function(String)? onOpenArtist;

  const GroupBrowser({
    super.key,
    required this.title,
    required this.groups,
    required this.icon,
    this.initial,
    this.onOpenAlbum,
    this.onOpenArtist,
  });

  @override
  State<GroupBrowser> createState() => _GroupBrowserState();
}

class _GroupBrowserState extends State<GroupBrowser> {
  String? selected;
  late List<String> names;
  final scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _names();
    selected = widget.initial;
    if (widget.initial != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final i = names.indexOf(widget.initial!);
        if (i > 0 && scroll.hasClients) {
          scroll.jumpTo((i * 28.0).clamp(0.0, scroll.position.maxScrollExtent));
        }
      });
    }
  }

  @override
  void didUpdateWidget(covariant GroupBrowser old) {
    super.didUpdateWidget(old);
    if (!identical(old.groups, widget.groups)) _names();
    if (old.initial != widget.initial && widget.initial != null) selected = widget.initial;
  }

  void _names() {
    names = widget.groups.keys.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final List<Song> songs;
    if (selected == null) {
      songs = [for (final n in names) ...widget.groups[n]!];
    } else {
      songs = widget.groups[selected] ?? const [];
    }
    return Row(
      children: [
        Container(
          width: 250,
          color: p.panel,
          child: Column(
            children: [
              Container(
                height: 24,
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  gradient: p.vertical(p.headerTop, p.headerBottom),
                  border: Border(bottom: BorderSide(color: p.tableLine)),
                ),
                child: Text('${widget.title}（${names.length}）',
                    style: TextStyle(fontSize: 11.5, color: p.headerText)),
              ),
              Expanded(
                child: Scrollbar(
                  controller: scroll,
                  child: ListView.builder(
                    controller: scroll,
                    itemExtent: 28,
                    itemCount: names.length + 1,
                    itemBuilder: (context, i) {
                      final name = i == 0 ? null : names[i - 1];
                      final active = name == selected;
                      final count = name == null
                          ? songs.length
                          : widget.groups[name]!.length;
                      return InkWell(
                        onTap: () => setState(() => selected = name),
                        onDoubleTap: () => DesktopPlayer.instance.playSongs(
                            name == null ? songs : widget.groups[name]!,
                            shuffle: false),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: active
                              ? BoxDecoration(gradient: p.vertical(p.selectTop, p.selectBottom))
                              : null,
                          child: Row(
                            children: [
                              Icon(name == null ? Icons.all_inclusive_rounded : widget.icon,
                                  size: 15, color: active ? Colors.white : p.tableSub),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  name == null ? 'すべて' : (name.isEmpty ? '（なし）' : _short(name)),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontSize: 12.5,
                                      color: active ? Colors.white : p.tableText,
                                      fontWeight: name == null ? FontWeight.w700 : FontWeight.w400),
                                ),
                              ),
                              if (name != null)
                                Text('$count',
                                    style: TextStyle(
                                        fontSize: 11,
                                        color: active ? Colors.white70 : p.tableSub)),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
        VerticalDivider(width: 1, color: p.tableLine),
        Expanded(
          child: SongTable(
            songs: songs,
            onOpenAlbum: widget.onOpenAlbum,
            onOpenArtist: widget.onOpenArtist,
          ),
        ),
      ],
    );
  }

  /// フォルダはフルパスだと長いので、最後の2階層だけ見せる
  String _short(String name) {
    if (!name.contains('\\')) return name;
    final parts = name.split('\\');
    return parts.length <= 2 ? name : '…\\${parts.sublist(parts.length - 2).join('\\')}';
  }
}

// ------------------------------------------------------------
// 右側のパネル：歌詞
// ------------------------------------------------------------

class LyricsPane extends StatefulWidget {
  const LyricsPane({super.key});

  @override
  State<LyricsPane> createState() => _LyricsPaneState();
}

class _LyricsPaneState extends State<LyricsPane> {
  final player = DesktopPlayer.instance;
  int? _songId;
  Future<(LyricsResult, Lyrics?)>? _future;
  final List<GlobalKey> _keys = [];
  int _last = -2;

  @override
  void initState() {
    super.initState();
    player.addListener(_onPlayer);
    _onPlayer();
  }

  @override
  void dispose() {
    player.removeListener(_onPlayer);
    super.dispose();
  }

  void _onPlayer() {
    final s = player.current;
    if (s?.id != _songId) {
      setState(() {
        _songId = s?.id;
        _future = s == null ? null : LyricsLoader.load(s);
        _keys.clear();
        _last = -2;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final s = player.current;
    return Container(
      color: p.panel,
      child: s == null
          ? Center(child: Text('再生中の曲はありません', style: TextStyle(color: p.panelSub)))
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: ArtworkView(song: s, size: 260, radius: 6, shadow: true, resolution: 600),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(children: [
                    Text(s.title,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w800, color: p.panelText)),
                    Text('${s.artist} — ${s.album}',
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: p.panelSub)),
                  ]),
                ),
                Divider(color: p.tableLine, height: 20),
                Expanded(child: _lyrics(p)),
              ],
            ),
    );
  }

  Widget _lyrics(Palette p) {
    return FutureBuilder<(LyricsResult, Lyrics?)>(
      future: _future,
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator(strokeWidth: 2));
        }
        final lyrics = snap.data!.$2;
        if (lyrics == null || lyrics.lines.isEmpty) {
          return Padding(
            padding: const EdgeInsets.all(20),
            child: Text(
              '歌詞がありません\n\n曲と同じフォルダに同じ名前の .lrc を置くか、'
              '曲のタグに歌詞を入れると表示されます',
              textAlign: TextAlign.center,
              style: TextStyle(color: p.panelSub, fontSize: 12.5, height: 1.6),
            ),
          );
        }
        if (!lyrics.synced) {
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 30),
            children: [
              for (final l in lyrics.lines)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Text(l.text,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 14, color: p.panelText, height: 1.5)),
                ),
            ],
          );
        }
        while (_keys.length < lyrics.lines.length) {
          _keys.add(GlobalKey());
        }
        return ValueListenableBuilder<Duration>(
          valueListenable: player.position,
          builder: (context, pos, _) {
            final cur = lyrics.indexAt(pos + const Duration(milliseconds: 200));
            if (cur != _last) {
              _last = cur;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (cur < 0 || cur >= _keys.length) return;
                final ctx = _keys[cur].currentContext;
                if (ctx != null) {
                  Scrollable.ensureVisible(ctx,
                      alignment: 0.35,
                      duration: const Duration(milliseconds: 350),
                      curve: Curves.easeOutCubic);
                }
              });
            }
            return ListView.builder(
              padding: const EdgeInsets.fromLTRB(18, 20, 18, 200),
              cacheExtent: 100000,
              itemCount: lyrics.lines.length,
              itemBuilder: (context, i) {
                final line = lyrics.lines[i];
                final active = i == cur;
                return GestureDetector(
                  key: _keys[i],
                  onTap: () => player.seek(line.time),
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 250),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: deskFont,
                        fontSize: active ? 16 : 14,
                        height: 1.5,
                        fontWeight: active ? FontWeight.w800 : FontWeight.w400,
                        color: active ? p.panelText : p.panelSub,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Text(line.text.isEmpty ? '♪' : line.text,
                            textAlign: TextAlign.center),
                      ),
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }
}

// ------------------------------------------------------------
// 右側のパネル：次に再生
// ------------------------------------------------------------

class QueuePane extends StatelessWidget {
  const QueuePane({super.key});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final player = DesktopPlayer.instance;
    return ListenableBuilder(
      listenable: player,
      builder: (context, _) {
        final items = player.upNext();
        return Container(
          color: p.panel,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 10, 8),
                child: Row(children: [
                  Expanded(
                    child: Text('次に再生',
                        style: TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w800, color: p.panelText)),
                  ),
                  Text(items.length >= 200 ? '200曲以上' : '${items.length}曲',
                      style: TextStyle(fontSize: 12, color: p.panelSub)),
                ]),
              ),
              Divider(height: 1, color: p.tableLine),
              Expanded(
                child: items.isEmpty
                    ? Center(child: Text('キューは空です', style: TextStyle(color: p.panelSub)))
                    : ListView.builder(
                        itemExtent: 48,
                        itemCount: items.length,
                        itemBuilder: (context, i) {
                          final s = items[i];
                          return InkWell(
                            onDoubleTap: () => player.jumpToUpNext(i),
                            onTap: () {},
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              child: Row(children: [
                                ArtworkView(song: s, size: 36, radius: 3, resolution: 120),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(s.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(fontSize: 12.5, color: p.panelText)),
                                      Text(s.artist,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(fontSize: 11.5, color: p.panelSub)),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'キューから外す',
                                  iconSize: 16,
                                  icon: Icon(Icons.close_rounded, color: p.panelSub),
                                  onPressed: () => player.removeUpNext(i),
                                ),
                              ]),
                            ),
                          );
                        },
                      ),
              ),
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text('ダブルクリックでその曲へ',
                    style: TextStyle(fontSize: 11, color: p.panelSub)),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ------------------------------------------------------------
// イコライザー
// ------------------------------------------------------------

Future<void> showEqualizerDialog(BuildContext context) {
  return showDialog(context: context, builder: (_) => const _EqDialog());
}

class _EqDialog extends StatefulWidget {
  const _EqDialog();

  @override
  State<_EqDialog> createState() => _EqDialogState();
}

class _EqDialogState extends State<_EqDialog> {
  final data = UserData.instance;
  Timer? _apply;

  void _changed({bool? enabled, String? preset, List<double>? gains, double? preamp}) {
    data.saveDeskEq(enabled: enabled, preset: preset, gains: gains, preamp: preamp);
    _apply?.cancel();
    _apply = Timer(const Duration(milliseconds: 120), DesktopPlayer.instance.applyEq);
    setState(() {});
  }

  @override
  void dispose() {
    _apply?.cancel();
    DesktopPlayer.instance.applyEq();
    super.dispose();
  }

  String _hz(int f) => f >= 1000 ? '${f ~/ 1000}K' : '$f';

  Widget _vslider(String label, double value, ValueChanged<double> onChanged) {
    return Column(
      children: [
        Text('${value >= 0 ? '+' : ''}${value.toStringAsFixed(1)}',
            style: const TextStyle(fontSize: 10.5)),
        Expanded(
          child: RotatedBox(
            quarterTurns: 3,
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                  trackHeight: 3,
                  thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7)),
              child: Slider(
                value: value.clamp(-12.0, 12.0),
                min: -12,
                max: 12,
                onChanged: data.deskEqEnabled ? onChanged : null,
              ),
            ),
          ),
        ),
        Text(label, style: const TextStyle(fontSize: 11)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final presets = deskEqPresets.keys.toList();
    return AlertDialog(
      title: Row(children: [
        const Text('イコライザー'),
        const Spacer(),
        Switch(value: data.deskEqEnabled, onChanged: (v) => _changed(enabled: v)),
      ]),
      content: SizedBox(
        width: 600,
        height: 380,
        child: Column(
          children: [
            Row(children: [
              const Text('プリセット：'),
              const SizedBox(width: 8),
              DropdownButton<String>(
                value: presets.contains(data.deskEqPreset) ? data.deskEqPreset : null,
                hint: const Text('カスタム'),
                items: [for (final n in presets) DropdownMenuItem(value: n, child: Text(n))],
                onChanged: !data.deskEqEnabled
                    ? null
                    : (n) {
                        if (n == null) return;
                        _changed(
                            preset: n,
                            gains: List.of(deskEqPresets[n]!),
                            preamp: deskEqPresetPreamp[n] ?? 0);
                      },
              ),
              const Spacer(),
              TextButton(
                onPressed: !data.deskEqEnabled
                    ? null
                    : () => _changed(
                        preset: 'フラット', gains: List.filled(10, 0.0), preamp: 0),
                child: const Text('リセット'),
              ),
            ]),
            const SizedBox(height: 10),
            Expanded(
              child: Row(
                children: [
                  SizedBox(
                    width: 52,
                    child: _vslider('プリアンプ', data.deskEqPreamp,
                        (v) => _changed(preamp: v)),
                  ),
                  const VerticalDivider(),
                  for (var i = 0; i < 10; i++)
                    Expanded(
                      child: _vslider(_hz(eqFrequencies[i]), data.deskEqGains[i], (v) {
                        final g = List.of(data.deskEqGains)..[i] = v;
                        _changed(preset: 'カスタム', gains: g);
                      }),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Text('音が割れる時は、プリアンプを下げてください',
                style: TextStyle(fontSize: 11, color: Palette.of(context).panelSub)),
            const Divider(height: 22),
            Row(children: [
              const Icon(Icons.headphones_rounded, size: 20),
              const SizedBox(width: 8),
              const Text('クロスフィード', style: TextStyle(fontWeight: FontWeight.w700)),
              const Spacer(),
              SegmentedButton<int>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 0, label: Text('オフ')),
                  ButtonSegment(value: 1, label: Text('控えめ')),
                  ButtonSegment(value: 2, label: Text('標準')),
                  ButtonSegment(value: 3, label: Text('強め')),
                ],
                selected: {data.deskCrossfeed},
                onSelectionChanged: (v) {
                  data.setDeskCrossfeed(v.first);
                  _apply?.cancel();
                  _apply = Timer(const Duration(milliseconds: 120),
                      DesktopPlayer.instance.applyEq);
                  setState(() {});
                },
              ),
            ]),
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'ヘッドホン・イヤホン向け。左右の音を少し混ぜて、頭の中で鳴る感じや左右に分かれすぎる疲れをやわらげます'
                '（イコライザーのオン／オフとは別に効きます）',
                style: TextStyle(fontSize: 11, color: Palette.of(context).panelSub),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('閉じる')),
      ],
    );
  }
}

// ------------------------------------------------------------
// 設定
// ------------------------------------------------------------

Future<void> showDeskSettings(BuildContext context) {
  return showDialog(context: context, builder: (_) => const _SettingsDialog());
}

class _SettingsDialog extends StatefulWidget {
  const _SettingsDialog();

  @override
  State<_SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends State<_SettingsDialog> {
  final data = UserData.instance;
  late List<String> folders = List.of(data.musicFolders);
  bool changed = false;
  late bool titleClean = data.titleClean;
  late final pattern = TextEditingController(text: data.titlePattern);
  bool titleChanged = false;

  @override
  void dispose() {
    pattern.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final dir = await getDirectoryPath(confirmButtonText: 'このフォルダを追加');
    if (dir == null || folders.contains(dir)) return;
    setState(() {
      folders.add(dir);
      changed = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final store = LibraryStore.instance;
    return AlertDialog(
      title: const Text('設定'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('音楽フォルダ', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text('この中（サブフォルダも含む）の曲を読み込みます',
                  style: TextStyle(fontSize: 12, color: p.panelSub)),
              const SizedBox(height: 6),
              for (final f in folders)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.folder_rounded),
                  title: Text(f),
                  trailing: IconButton(
                    tooltip: '外す',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => setState(() {
                      folders.remove(f);
                      changed = true;
                    }),
                  ),
                ),
              TextButton.icon(
                onPressed: _add,
                icon: const Icon(Icons.create_new_folder_rounded),
                label: const Text('フォルダを追加…'),
              ),
              const Divider(height: 28),
              const Text('曲名の整え方', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('曲名の頭の番号を取り除く（例：「002 Touch Me」→「Touch Me」）'),
                value: titleClean,
                onChanged: (v) => setState(() {
                  titleClean = v;
                  titleChanged = true;
                }),
              ),
              TextField(
                controller: pattern,
                enabled: titleClean,
                style: const TextStyle(fontFamily: 'Consolas', fontSize: 13),
                decoration: InputDecoration(
                  isDense: true,
                  labelText: '取り除く部分の正規表現（空なら既定）',
                  hintText: defaultTitlePattern,
                  helperText: '既定では「01」のように0で始まる番号か、曲番号と同じ番号だけを取り除きます'
                      '（「1 Second」などの本物の曲名は残します）',
                  helperMaxLines: 2,
                  suffixIcon: IconButton(
                    tooltip: '既定に戻す',
                    icon: const Icon(Icons.restart_alt_rounded),
                    onPressed: () => setState(() {
                      pattern.clear();
                      titleChanged = true;
                    }),
                  ),
                ),
                onChanged: (_) => titleChanged = true,
              ),
              const Divider(height: 28),
              Row(children: [
                Expanded(
                  child: Text(
                      'ライブラリ：${store.songs.length}曲・${store.albums.length}アルバム・${store.artists.length}アーティスト'),
                ),
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.of(context).pop();
                    store.load();
                  },
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('読み直す'),
                ),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: Text('再生回数と「最近再生した曲」',
                      style: TextStyle(fontSize: 13, color: p.panelText)),
                ),
                TextButton.icon(
                  onPressed: () async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (d) => AlertDialog(
                        title: const Text('再生回数をリセットしますか？'),
                        content: const Text('すべての曲の再生回数と「最近再生した曲」を消します。'
                            'お気に入り・プレイリストはそのままです。'),
                        actions: [
                          TextButton(
                              onPressed: () => Navigator.of(d).pop(false),
                              child: const Text('キャンセル')),
                          FilledButton(
                              onPressed: () => Navigator.of(d).pop(true),
                              child: const Text('リセット')),
                        ],
                      ),
                    );
                    if (ok == true) data.resetPlayStats();
                  },
                  icon: const Icon(Icons.restart_alt_rounded),
                  label: const Text('リセット…'),
                ),
              ]),
              const Divider(height: 28),
              const Text('見た目', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 0, label: Text('Windows に合わせる')),
                  ButtonSegment(value: 1, label: Text('ライト')),
                  ButtonSegment(value: 2, label: Text('ダーク')),
                ],
                selected: {data.desktopTheme},
                onSelectionChanged: (v) => setState(() => data.setDesktopTheme(v.first)),
              ),
              const Divider(height: 28),
              const Text('キーボード操作', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text(
                'スペース：再生／一時停止　Ctrl+→／←：次／前の曲\n'
                'Ctrl+Shift+→／←：10秒進む／戻る　Ctrl+↑／↓：音量\n'
                'Ctrl+F：検索　Ctrl+L：再生中の曲を表示　Enter：選んだ曲を再生\n'
                'Delete：ごみ箱へ（プレイリストでは一覧から外す）　Ctrl+A：すべて選択\n'
                'キーボードの再生ボタンや、Windows の音量パネルからも操作できます',
                style: TextStyle(fontSize: 12, color: p.panelSub, height: 1.6),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('キャンセル')),
        FilledButton(
          onPressed: () {
            Navigator.of(context).pop();
            if (titleChanged) {
              data.setTitleClean(enabled: titleClean, pattern: pattern.text.trim());
              if (!changed) store.refreshDesktopTitles();
            }
            if (changed) {
              data.setMusicFolders(folders);
              store.load();
            }
          },
          child: const Text('OK'),
        ),
      ],
    );
  }
}

/// グループ分け（アーティスト・ジャンル・フォルダ）
Map<String, List<Song>> groupSongs(List<Song> songs, String Function(Song) key) {
  final m = <String, List<Song>>{};
  for (final s in songs) {
    m.putIfAbsent(key(s), () => []).add(s);
  }
  for (final list in m.values) {
    list.sort((a, b) {
      final c = a.album.toLowerCase().compareTo(b.album.toLowerCase());
      if (c != 0) return c;
      final d = a.disc.compareTo(b.disc);
      return d != 0 ? d : a.track.compareTo(b.track);
    });
  }
  return m;
}

/// 曲の一覧の合計（ステータスバー用）
String summaryOf(List<Song> songs) {
  if (songs.isEmpty) return '0曲';
  var ms = 0;
  var bytes = 0;
  for (final s in songs) {
    ms += s.durationMs;
    bytes += s.size;
  }
  final d = Duration(milliseconds: ms);
  final time = d.inDays >= 1
      ? '${d.inDays}日${d.inHours.remainder(24)}時間'
      : (d.inHours >= 1 ? '${d.inHours}時間${d.inMinutes.remainder(60)}分' : '${d.inMinutes}分');
  final gb = bytes / (1024 * 1024 * 1024);
  final size = gb >= 1 ? '${gb.toStringAsFixed(1)} GB' : '${(bytes / (1024 * 1024)).round()} MB';
  return '${songs.length}曲、$time、$size';
}

// ------------------------------------------------------------
// 重複している曲
// ------------------------------------------------------------

class DuplicatesView extends StatefulWidget {
  const DuplicatesView({super.key});

  @override
  State<DuplicatesView> createState() => _DuplicatesViewState();
}

class _DuplicatesViewState extends State<DuplicatesView> {
  final store = LibraryStore.instance;
  final data = UserData.instance;
  List<DupGroup> groups = [];

  /// 消す曲（チェックが付いている曲）
  final Set<int> remove = {};

  /// 長さの差をどこまで同じとみなすか（秒）。-1 は長さを見ない
  int tolerance = 3;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _find();
  }

  void _find() {
    groups = findDuplicates(store.songs, toleranceSec: tolerance);
    remove
      ..clear()
      ..addAll([for (final g in groups) ...g.songs.skip(1).map((s) => s.id)]);
  }

  int get _count => remove.length;

  Future<void> _delete() async {
    if (_count == 0) return;
    // どのグループも1曲は残っているか
    for (final g in groups) {
      if (g.songs.every((s) => remove.contains(s.id))) {
        deskToast(context, '「${g.keep.title}」がすべて消える選び方になっています。1曲は残してください');
        return;
      }
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('$_count曲をごみ箱へ移動しますか？'),
        content: const Text('消す曲の再生回数・★・プレイリスト内の場所は、残す曲へ引き継ぎます。\n'
            'ファイルは Windows のごみ箱へ移るので、間違えた時はごみ箱から戻せます。'),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('キャンセル')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.of(d).pop(true),
            child: const Text('ごみ箱へ移動'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => busy = true);
    final targets = <Song>[];
    for (final g in groups) {
      final gone = g.songs.where((s) => remove.contains(s.id)).toList();
      if (gone.isEmpty) continue;
      final keep = g.songs.firstWhere((s) => !remove.contains(s.id));
      data.mergeStats(keep.id, gone.map((s) => s.id));
      targets.addAll(gone);
    }
    await DesktopPlayer.instance.removeDeleted(targets.map((s) => s.id).toSet());
    final done = await store.deleteSongs(targets);
    if (!mounted) return;
    deskToast(context,
        done ? '${targets.length}曲をごみ箱へ移しました' : '一部のファイルを移動できませんでした（読み直すと一覧に反映されます）');
    setState(() {
      busy = false;
      _find();
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Container(
      color: p.tableBg,
      child: Column(
        children: [
          Container(
            color: p.panel,
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: Row(children: [
              Icon(Icons.copy_all_rounded, color: p.panelText),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('重複している曲：${groups.length}組',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.panelText)),
                    Text(
                      '曲名とアーティストが同じ曲です。☑ が消す曲。残すのは '
                      'ビットレートが高い → 再生回数が多い → 追加日が新しい → ★付き の順で選んであります',
                      style: TextStyle(fontSize: 11.5, color: p.panelSub),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              DropdownButton<int>(
                value: tolerance,
                items: const [
                  DropdownMenuItem(value: 3, child: Text('長さの差 3秒まで')),
                  DropdownMenuItem(value: 10, child: Text('長さの差 10秒まで')),
                  DropdownMenuItem(value: -1, child: Text('長さは見ない')),
                ],
                onChanged: (v) => setState(() {
                  tolerance = v ?? 3;
                  _find();
                }),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: () => setState(_find),
                child: const Text('おすすめに戻す'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
                onPressed: busy || _count == 0 ? null : _delete,
                icon: const Icon(Icons.delete_outline_rounded),
                label: Text('$_count曲をごみ箱へ…'),
              ),
            ]),
          ),
          Divider(height: 1, color: p.tableLine),
          Expanded(
            child: groups.isEmpty
                ? Center(child: Text('重複している曲はありません', style: TextStyle(color: p.tableSub)))
                : Scrollbar(
                    child: ListView.builder(
                      itemCount: groups.length,
                      itemBuilder: (context, gi) => _group(p, groups[gi]),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _group(Palette p, DupGroup g) {
    final head = g.keep;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Row(children: [
            ArtworkView(song: head, size: 28, radius: 3, resolution: 120),
            const SizedBox(width: 8),
            Expanded(
              child: Text('${head.title} — ${head.artist}（${g.songs.length}件）',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: p.tableText)),
            ),
          ]),
        ),
        for (var i = 0; i < g.songs.length; i++) _row(p, g.songs[i], i),
        Divider(height: 10, color: p.tableLine),
      ],
    );
  }

  Widget _row(Palette p, Song s, int i) {
    final del = remove.contains(s.id);
    final style = TextStyle(
      fontSize: 12.5,
      color: del ? p.tableSub : p.tableText,
      decoration: del ? TextDecoration.lineThrough : null,
    );
    Widget cell(String t, double w, {bool right = false}) => SizedBox(
          width: w,
          child: Text(t,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: right ? TextAlign.right : TextAlign.left,
              style: style),
        );
    return InkWell(
      onTap: () => setState(() => del ? remove.remove(s.id) : remove.add(s.id)),
      onDoubleTap: () => DesktopPlayer.instance.playSongs([s], shuffle: false),
      child: Container(
        height: 26,
        color: i.isOdd ? p.tableAlt : p.tableBg,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(children: [
          SizedBox(
            width: 28,
            child: Checkbox(
              value: del,
              visualDensity: VisualDensity.compact,
              onChanged: (v) => setState(() => v == true ? remove.add(s.id) : remove.remove(s.id)),
            ),
          ),
          SizedBox(
            width: 46,
            child: del
                ? Text('消す', style: TextStyle(fontSize: 11, color: Colors.redAccent.shade200))
                : Text('残す', style: TextStyle(fontSize: 11, color: p.selectBottom, fontWeight: FontWeight.w700)),
          ),
          cell(s.title, 220),
          const SizedBox(width: 8),
          cell(s.album, 180),
          const SizedBox(width: 8),
          cell(formatDuration(s.duration), 50, right: true),
          const SizedBox(width: 12),
          cell(s.bitrateLabel, 70, right: true),
          const SizedBox(width: 12),
          cell('${UserData.instance.playCount(s.id)}回', 50, right: true),
          const SizedBox(width: 12),
          cell(s.addedLabel, 80),
          SizedBox(
            width: 22,
            child: UserData.instance.isFavorite(s.id)
                ? Icon(Icons.star_rounded, size: 14, color: p.accent)
                : null,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Tooltip(
              message: s.path,
              child: Text(s.path,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: p.tableSub)),
            ),
          ),
        ]),
      ),
    );
  }
}

