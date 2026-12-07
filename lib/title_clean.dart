/// 曲名の頭に付いた番号（「002 」「01  」「003-」「002-12 」など）を取り除く。
library;

/// 既定の正規表現：
///   (ディスク番号-)? 曲番号 そのあとに 区切り（- . _ や空白）
/// 例）"002 Touch Me" "01  How'd Ja" "003-ビビビビ" "002-12 ルー=ガルーガール"
const defaultTitlePattern = r'^(?:(\d{1,3})[-.])?(\d{1,3})(?:\s*[-._]\s*|\s+)';

/// [fromFileName] … タグに曲名が無く、ファイル名から作った曲名か
/// [track] … タグの曲番号（無ければ 0）
///
/// 既定の正規表現では、本物の曲名（「1 Second」「39 Steps」など）を削らないよう、
/// 次のどれかの時だけ取り除く：
///  ・ファイル名から作った曲名
///  ・番号が 0 で始まる（"01" "002"）
///  ・2桁以上の番号がタグの曲番号と同じ
///  ・「002-12 」「1-05 」のようにディスク番号と2桁の曲番号が並んでいる
/// 自分で書いた正規表現の時は、そのまま当てはめる。
String cleanTitle(
  String title, {
  required int track,
  required bool fromFileName,
  String pattern = defaultTitlePattern,
}) {
  if (title.isEmpty || pattern.isEmpty) return title;
  RegExp re;
  try {
    re = RegExp(pattern);
  } catch (_) {
    return title; // 正規表現の書き間違いは無視
  }
  final m = re.firstMatch(title);
  if (m == null || m.start != 0 || m.end == 0) return title;
  final rest = title.substring(m.end).trim();
  if (rest.isEmpty) return title; // 番号だけの曲名は残す

  if (pattern == defaultTitlePattern) {
    final disc = m.group(1);
    final digits = m.group(2) ?? '';
    final n = int.tryParse(digits);
    final ok = fromFileName ||
        (disc != null && digits.length >= 2) || // 「1-05」「002-12」（「2.5 …」は除く）
        digits.startsWith('0') ||
        (digits.length >= 2 && n != null && n == track);
    if (!ok) return title;
  }
  return rest;
}
