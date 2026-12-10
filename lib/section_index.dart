import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'models.dart';
import 'song_sort.dart';

/// 索引の一つ分：表示する文字と、その文字で始まる最初の曲の位置
class IndexSection {
  final String label;
  final int index;
  const IndexSection(this.label, this.index);
}

/// 文字列の頭文字から索引の文字を決める。
/// 英字は A〜Z、かな（ひらがな・カタカナ）は あ・か・さ…わ の行、
/// 漢字は読みが分からないので「漢」、数字や記号は「#」。
String indexBucket(String text) {
  final t = sortTextOf(text);
  if (t.isEmpty) return '#';
  var c = t.runes.first;
  // 全角英数字 → 半角
  if (c >= 0xFF21 && c <= 0xFF3A) c -= 0xFEE0;
  if (c >= 0xFF41 && c <= 0xFF5A) c -= 0xFEE0;
  if (c >= 0xFF10 && c <= 0xFF19) return '#';
  if (c >= 0x61 && c <= 0x7A) c -= 0x20; // 小文字 → 大文字
  if (c >= 0x41 && c <= 0x5A) return String.fromCharCode(c);
  // 英字の飾り文字（é など）はもとの英字へ
  const accents = {
    'À': 'A', 'Á': 'A', 'Â': 'A', 'Ä': 'A', 'Ç': 'C', 'È': 'E', 'É': 'E',
    'Ê': 'E', 'Ë': 'E', 'Í': 'I', 'Ñ': 'N', 'Ó': 'O', 'Ö': 'O', 'Ú': 'U', 'Ü': 'U',
  };
  final up = String.fromCharCode(c).toUpperCase();
  if (accents.containsKey(up)) return accents[up]!;
  // カタカナ → ひらがな
  if (c >= 0x30A1 && c <= 0x30F6) c -= 0x60;
  // 半角カタカナはおおまかに全角の行へ
  if (c >= 0xFF66 && c <= 0xFF9D) return _halfKanaRow(c);
  if (c >= 0x3041 && c <= 0x3096) return _kanaRow(c);
  if ((c >= 0x4E00 && c <= 0x9FFF) || (c >= 0x3400 && c <= 0x4DBF) || c == 0x3005) {
    return '漢';
  }
  return '#';
}

String _kanaRow(int c) {
  if (c <= 0x304A) return 'あ';
  if (c <= 0x3054) return 'か';
  if (c <= 0x305E) return 'さ';
  if (c <= 0x3069) return 'た';
  if (c <= 0x306E) return 'な';
  if (c <= 0x307D) return 'は';
  if (c <= 0x3082) return 'ま';
  if (c <= 0x3088) return 'や';
  if (c <= 0x308D) return 'ら';
  if (c <= 0x3093) return 'わ';
  if (c == 0x3094) return 'あ'; // ゔ
  return 'か'; // ゕ ゖ
}

String _halfKanaRow(int c) {
  // ｦ(FF66) ｧ-ｫ ｬ-ｮ ｯ ｰ ｱ-ｵ ｶ-ｺ ｻ-ｿ ﾀ-ﾄ ﾅ-ﾉ ﾊ-ﾎ ﾏ-ﾓ ﾔ-ﾖ ﾗ-ﾛ ﾜ ﾝ
  if (c == 0xFF66 || c == 0xFF9C || c == 0xFF9D) return 'わ';
  if (c <= 0xFF6B) return 'あ';
  if (c <= 0xFF6E) return 'や';
  if (c <= 0xFF70) return 'た';
  if (c <= 0xFF75) return 'あ';
  if (c <= 0xFF7A) return 'か';
  if (c <= 0xFF7F) return 'さ';
  if (c <= 0xFF84) return 'た';
  if (c <= 0xFF89) return 'な';
  if (c <= 0xFF8E) return 'は';
  if (c <= 0xFF93) return 'ま';
  if (c <= 0xFF96) return 'や';
  return 'ら';
}

/// この並び順で索引を出すか
bool hasIndex(SongSortKey? key) => switch (key) {
      SongSortKey.title ||
      SongSortKey.artist ||
      SongSortKey.album ||
      SongSortKey.genre ||
      SongSortKey.folder ||
      SongSortKey.year =>
        true,
      _ => false,
    };

String? _labelOf(Song s, SongSortKey key) => switch (key) {
      SongSortKey.title => indexBucket(s.title),
      SongSortKey.artist => indexBucket(s.artist),
      SongSortKey.album => indexBucket(s.album),
      SongSortKey.genre => s.genre.isEmpty ? '?' : indexBucket(s.genre),
      SongSortKey.folder => indexBucket(s.folderName),
      // 年は 10 年ごと（'90 '00 '10 …）
      SongSortKey.year => s.year <= 0 ? '?' : "'${(s.year ~/ 10 * 10 % 100).toString().padLeft(2, '0')}",
      _ => null,
    };

/// 並んだ曲から索引を作る。並び順どおりに、文字が初めて出てきた位置を拾う
List<IndexSection> buildIndex(List<Song> songs, SongSortKey? key) {
  if (key == null || !hasIndex(key)) return const [];
  final out = <IndexSection>[];
  final seen = <String>{};
  String? last;
  for (var i = 0; i < songs.length; i++) {
    final l = _labelOf(songs[i], key);
    if (l == null || l == last) continue;
    last = l;
    if (seen.add(l)) out.add(IndexSection(l, i));
  }
  return out;
}

/// 右端の縦の索引（A〜Z・あ〜わ）。なぞる・押すとその文字の位置へ飛ぶ
class IndexRail extends StatefulWidget {
  final List<IndexSection> sections;
  final void Function(IndexSection section) onSelect;
  final double width;
  final double fontSize;
  final Color color;
  final Color bubbleColor;
  final Color bubbleTextColor;
  final bool haptics;

  const IndexRail({
    super.key,
    required this.sections,
    required this.onSelect,
    required this.color,
    required this.bubbleColor,
    required this.bubbleTextColor,
    this.width = 22,
    this.fontSize = 10.5,
    this.haptics = true,
  });

  @override
  State<IndexRail> createState() => _IndexRailState();
}

class _IndexRailState extends State<IndexRail> {
  IndexSection? active;
  double activeY = 0;

  void _hit(double y, double height, [double top = 0, double? span]) {
    final n = widget.sections.length;
    if (n == 0) return;
    final frac = ((y - top) / (span ?? height)).clamp(0.0, 0.9999);
    final s = widget.sections[(frac * n).floor()];
    if (!identical(s, active)) {
      if (widget.haptics) HapticFeedback.selectionClick();
      widget.onSelect(s);
    }
    setState(() {
      active = s;
      activeY = y.clamp(0.0, height);
    });
  }

  void _end() => setState(() => active = null);

  @override
  Widget build(BuildContext context) {
    final n = widget.sections.length;
    return LayoutBuilder(builder: (context, box) {
      final h = box.maxHeight;
      final slot = widget.fontSize * 1.55;
      // 入りきらない時は間引いて「•」でつなぐ（なぞれば全部の文字に止まる）
      final room = math.max(3, (h / slot).floor());
      final List<String> labels;
      if (n <= room) {
        labels = [for (final s in widget.sections) s.label];
      } else {
        final keep = (room + 1) ~/ 2; // 文字と • を交互に
        labels = [];
        for (var k = 0; k < keep; k++) {
          final i = keep == 1 ? 0 : (k * (n - 1) / (keep - 1)).round();
          if (k > 0) labels.add('•');
          labels.add(widget.sections[i].label);
        }
      }
      // 文字の並んでいる範囲（上下の余白を除く）で位置を決める
      final itemH = math.min(slot, h / labels.length);
      final span = itemH * labels.length;
      final top = (h - span) / 2;
      void hit(double y) => _hit(y, h, top, span);
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (d) => hit(d.localPosition.dy),
        onTapUp: (_) => _end(),
        onTapCancel: _end,
        onVerticalDragStart: (d) => hit(d.localPosition.dy),
        onVerticalDragUpdate: (d) => hit(d.localPosition.dy),
        onVerticalDragEnd: (_) => _end(),
        onVerticalDragCancel: _end,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            SizedBox(
              width: widget.width,
              height: h,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final l in labels)
                    SizedBox(
                      height: itemH,
                      child: Center(
                        child: Text(
                          l,
                          style: TextStyle(
                            fontSize: l == '•' ? widget.fontSize * 0.8 : widget.fontSize,
                            fontWeight: FontWeight.w600,
                            height: 1,
                            color: widget.color,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            // なぞっている文字を大きく見せる吹き出し
            if (active != null)
              Positioned(
                right: widget.width + 14,
                top: activeY - 30,
                child: IgnorePointer(
                  child: Container(
                    width: 60,
                    height: 60,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: widget.bubbleColor,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: const [
                        BoxShadow(color: Color(0x33000000), blurRadius: 14, offset: Offset(0, 4)),
                      ],
                    ),
                    child: Text(
                      active!.label,
                      style: TextStyle(
                        fontSize: active!.label.length > 2 ? 22 : 30,
                        fontWeight: FontWeight.w700,
                        color: widget.bubbleTextColor,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    });
  }
}

/// 「再生中の曲へ」戻る小さなボタン
class JumpToCurrentButton extends StatelessWidget {
  final VoidCallback onPressed;
  final Color background;
  final Color foreground;
  final bool compact;
  const JumpToCurrentButton({
    super.key,
    required this.onPressed,
    required this.background,
    required this.foreground,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: background,
      elevation: 6,
      shadowColor: const Color(0x55000000),
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onPressed,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 14, vertical: compact ? 5 : 9),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.graphic_eq_rounded, size: compact ? 14 : 18, color: foreground),
            SizedBox(width: compact ? 5 : 7),
            Text('再生中の曲へ',
                style: TextStyle(
                    fontSize: compact ? 12 : 13.5,
                    fontWeight: FontWeight.w600,
                    color: foreground)),
          ]),
        ),
      ),
    );
  }
}
