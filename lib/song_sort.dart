import 'library_store.dart';
import 'models.dart';

/// ライブラリの並び替えの種類
enum SongSortKey {
  title('タイトル', false),
  artist('アーティスト', false),
  album('アルバム名', false),
  genre('ジャンル', false),
  albumAdded('アルバム追加日', true),
  dateAdded('曲の追加日', true),
  playCount('再生回数', true),
  lastPlayed('最後に再生した日', true),
  bitrate('ビットレート', true),
  bpm('BPM（テンポ）', true),
  duration('再生時間', true),
  year('リリース年', true),
  size('ファイルサイズ', true),
  folder('フォルダ', false);

  final String label;

  /// 選んだ時の最初の向き（true = 大きい・新しい順）
  final bool defaultDesc;
  const SongSortKey(this.label, this.defaultDesc);

  static SongSortKey fromName(String? name) {
    for (final k in values) {
      if (k.name == name) return k;
    }
    return title;
  }

  /// 向きの表示（「高い順」「新しい順」など）
  String directionLabel(bool desc) {
    switch (this) {
      case title:
      case artist:
      case album:
      case genre:
      case folder:
        return desc ? 'Z→A' : 'A→Z';
      case albumAdded:
      case dateAdded:
      case lastPlayed:
      case year:
        return desc ? '新しい順' : '古い順';
      case playCount:
        return desc ? '多い順' : '少ない順';
      case bitrate:
        return desc ? '高い順' : '低い順';
      case bpm:
        return desc ? '速い順' : '遅い順';
      case duration:
        return desc ? '長い順' : '短い順';
      case size:
        return desc ? '大きい順' : '小さい順';
    }
  }

  /// アルバムやフォルダごとにまとめて見出しを出す並び
  bool get grouped =>
      this == albumAdded || this == album || this == folder;
}

/// 並び替えでは、先頭の引用符や記号（"J" 'Round #1 など）を無視する
final _leading = RegExp(r'''^[\s"'“”‘’「」『』（）()\[\]【】#＃\-_.・*!?！？~〜…]+''');
final Map<String, String> _sortTextCache = {};
String _sortText(String s) {
  // 27000曲の並び替えでも速いよう、一度作った比較用の文字は覚えておく
  if (_sortTextCache.length > 200000) _sortTextCache.clear();
  return _sortTextCache.putIfAbsent(
      s, () => s.replaceFirst(_leading, '').toLowerCase());
}
/// 並び替えに使う文字（先頭の記号を除き小文字に）。索引（A〜Z・あ〜わ）にも使う
String sortTextOf(String s) => _sortText(s);

int _text(String a, String b) => _sortText(a).compareTo(_sortText(b));

int _inAlbum(Song a, Song b) {
  final d = a.disc.compareTo(b.disc);
  if (d != 0) return d;
  final t = a.track.compareTo(b.track);
  if (t != 0) return t;
  return _text(a.title, b.title);
}

/// 並び替えた新しいリストを返す
List<Song> sortSongs(List<Song> songs, SongSortKey key, bool desc) {
  final store = LibraryStore.instance;
  final data = UserData.instance;
  final list = [...songs];
  final dir = desc ? -1 : 1;

  // 値で比べて、同じなら曲名順
  void byValue(Comparable Function(Song) value) {
    list.sort((a, b) {
      final c = value(a).compareTo(value(b)) * dir;
      return c != 0 ? c : _text(a.title, b.title);
    });
  }

  switch (key) {
    case SongSortKey.title:
      list.sort((a, b) => _text(a.title, b.title) * dir);
    case SongSortKey.artist:
      list.sort((a, b) {
        final c = _text(a.artist, b.artist) * dir;
        if (c != 0) return c;
        final al = _text(a.album, b.album);
        return al != 0 ? al : _inAlbum(a, b);
      });
    case SongSortKey.album:
      list.sort((a, b) {
        final c = _text(a.album, b.album) * dir;
        if (c != 0) return c;
        final id = a.albumId.compareTo(b.albumId);
        return id != 0 ? id : _inAlbum(a, b);
      });
    case SongSortKey.genre:
      list.sort((a, b) {
        if (a.genre.isEmpty != b.genre.isEmpty) return a.genre.isEmpty ? 1 : -1;
        final c = _text(a.genre, b.genre) * dir;
        if (c != 0) return c;
        final ar = _text(a.artist, b.artist);
        return ar != 0 ? ar : _text(a.title, b.title);
      });
    case SongSortKey.albumAdded:
      // アルバムごとにまとめ、アルバムの追加日で並べる（中は曲順のまま）
      int added(Song s) => store.albumOf(s)?.latestAdded ?? s.dateAdded;
      list.sort((a, b) {
        final c = added(a).compareTo(added(b)) * dir;
        if (c != 0) return c;
        final id = a.albumId.compareTo(b.albumId);
        return id != 0 ? id : _inAlbum(a, b);
      });
    case SongSortKey.dateAdded:
      byValue((s) => s.dateAdded);
    case SongSortKey.playCount:
      byValue((s) => data.playCount(s.id));
    case SongSortKey.lastPlayed:
      // 「最近再生した」の並びが新しい順。再生したことのない曲は最後
      final order = {
        for (var i = 0; i < data.recent.length; i++) data.recent[i]: i
      };
      list.sort((a, b) {
        final ra = order[a.id];
        final rb = order[b.id];
        if (ra == null && rb == null) return _text(a.title, b.title);
        if (ra == null) return 1;
        if (rb == null) return -1;
        return desc ? ra.compareTo(rb) : rb.compareTo(ra);
      });
    case SongSortKey.bitrate:
      byValue((s) => s.bitrate);
    case SongSortKey.bpm:
      // まだ分析していない曲は最後
      list.sort((a, b) {
        final x = data.bpmOf(a.id);
        final y = data.bpmOf(b.id);
        if (x == null && y == null) return _text(a.title, b.title);
        if (x == null) return 1;
        if (y == null) return -1;
        final c = x.compareTo(y) * dir;
        return c != 0 ? c : _text(a.title, b.title);
      });
    case SongSortKey.duration:
      byValue((s) => s.durationMs);
    case SongSortKey.year:
      byValue((s) => s.year);
    case SongSortKey.size:
      byValue((s) => s.size);
    case SongSortKey.folder:
      list.sort((a, b) {
        final c = _text(a.folder, b.folder) * dir;
        if (c != 0) return c;
        final t = a.track.compareTo(b.track);
        return t != 0 ? t : _text(a.fileName, b.fileName);
      });
  }
  return list;
}

/// 並びに合わせて、曲の行に出す補足（「320kbps」「12回」など）
String sortDetail(Song s, SongSortKey key) {
  final data = UserData.instance;
  final parts = <String>[s.artist];
  switch (key) {
    case SongSortKey.bitrate:
      if (s.bitrateLabel.isNotEmpty) parts.add(s.bitrateLabel);
    case SongSortKey.bpm:
      final b = data.bpmOf(s.id);
      parts.add(b == null ? 'BPM 未分析' : '${b.round()} BPM');
    case SongSortKey.playCount:
      parts.add('${data.playCount(s.id)}回');
    case SongSortKey.dateAdded:
      if (s.addedLabel.isNotEmpty) parts.add(s.addedLabel);
    case SongSortKey.duration:
      parts.add(formatDuration(s.duration));
    case SongSortKey.year:
      if (s.year > 0) parts.add('${s.year}');
    case SongSortKey.size:
      if (s.sizeLabel.isNotEmpty) parts.add(s.sizeLabel);
    case SongSortKey.genre:
      if (s.genre.isNotEmpty) parts.add(s.genre);
    case SongSortKey.album:
    case SongSortKey.albumAdded:
    case SongSortKey.folder:
    case SongSortKey.title:
    case SongSortKey.artist:
    case SongSortKey.lastPlayed:
      parts.add(s.album);
  }
  return parts.join(' ・ ');
}

/// まとめ表示の見出し（アルバム／フォルダが変わる所で出す）
String? groupKey(Song s, SongSortKey key) {
  switch (key) {
    case SongSortKey.album:
    case SongSortKey.albumAdded:
      return 'a${s.albumId}';
    case SongSortKey.folder:
      return 'f${s.folder}';
    default:
      return null;
  }
}
