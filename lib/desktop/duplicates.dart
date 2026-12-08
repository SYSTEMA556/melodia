import '../library_store.dart';
import '../models.dart';

/// 同じ曲のまとまり。songs[0] がおすすめで残す曲
class DupGroup {
  final List<Song> songs;
  DupGroup(this.songs);
  Song get keep => songs.first;
}

/// 比べるための曲名・アーティスト名（大文字小文字・全角半角・空白・記号の違いを無視）
String dupKey(String s) {
  final b = StringBuffer();
  for (var c in s.toLowerCase().runes) {
    if (c >= 0xFF01 && c <= 0xFF5E) c -= 0xFEE0; // 全角英数 → 半角
    if (c == 0x3000) continue; // 全角空白
    final isLetter = (c >= 0x30 && c <= 0x39) ||
        (c >= 0x61 && c <= 0x7A) ||
        (c >= 0xC0 && c <= 0x24F) ||
        (c >= 0x3040 && c <= 0x30FF) ||
        (c >= 0x3400 && c <= 0x9FFF) ||
        (c >= 0xAC00 && c <= 0xD7AF);
    if (isLetter) b.writeCharCode(c);
  }
  return b.toString();
}

/// 残す順番：ビットレートが高い → 再生回数が多い → 追加日が新しい → ★が付いている
/// （★＝お気に入りが付いていないものは優先度が低く、消す側に回りやすい）
int keepOrder(Song a, Song b) {
  final data = UserData.instance;
  var c = b.bitrate.compareTo(a.bitrate);
  if (c != 0) return c;
  c = data.playCount(b.id).compareTo(data.playCount(a.id));
  if (c != 0) return c;
  c = b.dateAdded.compareTo(a.dateAdded);
  if (c != 0) return c;
  final fa = data.isFavorite(a.id) ? 1 : 0;
  final fb = data.isFavorite(b.id) ? 1 : 0;
  return fb.compareTo(fa);
}

/// 重複を探す。曲名とアーティストが同じで、長さの差が [toleranceSec] 秒以内なら同じ曲
/// （ライブ版など長さの違う別録音を巻き込まないため）。
/// [toleranceSec] が負なら長さは見ない。
List<DupGroup> findDuplicates(List<Song> songs, {int toleranceSec = 3}) {
  final byKey = <String, List<Song>>{};
  for (final s in songs) {
    final t = dupKey(s.title);
    if (t.isEmpty) continue;
    byKey.putIfAbsent('$t\u0001${dupKey(s.artist)}', () => []).add(s);
  }
  final groups = <DupGroup>[];
  for (final list in byKey.values) {
    if (list.length < 2) continue;
    if (toleranceSec < 0) {
      groups.add(DupGroup(list..sort(keepOrder)));
      continue;
    }
    list.sort((a, b) => a.durationMs.compareTo(b.durationMs));
    var cluster = <Song>[list.first];
    for (var i = 1; i < list.length; i++) {
      final gap = list[i].durationMs - cluster.last.durationMs;
      if (gap <= toleranceSec * 1000) {
        cluster.add(list[i]);
      } else {
        if (cluster.length > 1) groups.add(DupGroup(cluster..sort(keepOrder)));
        cluster = [list[i]];
      }
    }
    if (cluster.length > 1) groups.add(DupGroup(cluster..sort(keepOrder)));
  }
  groups.sort((a, b) => a.keep.title.toLowerCase().compareTo(b.keep.title.toLowerCase()));
  return groups;
}
