import 'package:flutter/material.dart';

import '../library_store.dart';
import '../lyrics.dart';
import '../theme.dart';
import '../widgets.dart';
import 'equalizer.dart';
import 'missing_covers.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen>
    with WidgetsBindingObserver {
  bool? lyricsAccess;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    final ok = await NativeLibrary.hasAllFilesAccess();
    if (mounted) setState(() => lyricsAccess = ok);
  }

  @override
  Widget build(BuildContext context) {
    final store = LibraryStore.instance;
    return Scaffold(
      appBar: AppBar(title: const Text('設定')),
      body: ListView(
        children: [
          _header('ライブラリ'),
          ListTile(
            leading: const Icon(Icons.refresh_rounded),
            title: const Text('ライブラリを再読み込み'),
            subtitle: Text(
                '${store.songs.length}曲 ・ ${store.albums.length}アルバム ・ ${store.artists.length}アーティスト'),
            onTap: () async {
              Navigator.of(context).pop();
              LyricsLoader.clearCache();
              await store.rescan();
            },
          ),
          ListTile(
            leading: const Icon(Icons.add_photo_alternate_rounded),
            title: const Text('画像のないアルバム'),
            subtitle: const Text('ジャケットが無いアルバムに写真を設定'),
            trailing: Icon(Icons.chevron_right_rounded,
                color: subtleColor(context)),
            onTap: () => AppNav.push(context, const MissingCoversScreen()),
          ),
          _header('歌詞'),
          ListTile(
            leading: const Icon(Icons.lyrics_outlined),
            title: const Text('歌詞ファイルの読み込み'),
            subtitle: Text(lyricsAccess == null
                ? '確認中…'
                : lyricsAccess!
                    ? '許可されています（曲と同じフォルダの .lrc を表示）'
                    : '許可が必要です（タップして設定を開く）'),
            trailing: lyricsAccess == true
                ? const Icon(Icons.check_circle_rounded, color: accent)
                : null,
            onTap: lyricsAccess == true
                ? null
                : () => NativeLibrary.requestAllFilesAccess(),
          ),
          _header('再生画面'),
          ListenableBuilder(
            listenable: UserData.instance,
            builder: (context, _) => Column(
              children: [
                SwitchListTile(
                  activeTrackColor: accent,
                  secondary: const Icon(Icons.blur_on_rounded),
                  title: const Text('背景をゆっくり動かす'),
                  subtitle: const Text('ジャケットのぼかしが、ゆるく漂います（音には反応しません）'),
                  value: UserData.instance.ambientMotion,
                  onChanged: UserData.instance.setAmbientMotion,
                ),
                SwitchListTile(
                  activeTrackColor: accent,
                  secondary: const Icon(Icons.speed_rounded),
                  title: const Text('BPM を分析して表示'),
                  subtitle: const Text(
                      '再生中の曲を30秒ずつスマホの中だけで分析します（マイク・通信なし）。'
                      'ライブラリを BPM で並べられるようになります'),
                  value: UserData.instance.bpmAnalysis,
                  onChanged: UserData.instance.setBpmAnalysis,
                ),
              ],
            ),
          ),
          _header('サウンド'),
          ListTile(
            leading: const Icon(Icons.equalizer_rounded),
            title: const Text('イコライザー'),
            trailing: Icon(Icons.chevron_right_rounded,
                color: subtleColor(context)),
            onTap: () => AppNav.push(context, const EqualizerScreen()),
          ),
          _header('情報'),
          ListTile(
            leading: const Icon(Icons.info_outline_rounded),
            title: const Text('barefoot について'),
            subtitle: const Text('バージョン 1.0.0'),
            onTap: () => showLicensePage(
              context: context,
              applicationName: 'barefoot',
              applicationVersion: '1.0.0',
            ),
          ),
        ],
      ),
    );
  }

  Widget _header(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 4),
        child: Text(text,
            style: TextStyle(
                color: subtleColor(context),
                fontSize: 13,
                fontWeight: FontWeight.w600)),
      );
}
