import 'cp932_table.dart';

/// 曲のタグの文字化けを直す。
///
/// よくある2つの化け方に対応する：
/// 1) UTF-16 の上下のバイトが逆（ビッグエンディアンをリトルエンディアンとして読んだ）
///    → 「□匂栃涜最」のような、意味のない漢字や記号の並びになる
/// 2) Shift_JIS（CP932）を Latin-1 として読んだ
///    → 「ƒAƒjƒ」のような、アクセント付きの欧文字の並びになる
String fixTagText(String s) {
  if (s.isEmpty) return s;
  var t = s;

  // 1) 逆向き UTF-16
  final swapped = _swapBytes(t);
  if (t.codeUnitAt(0) == 0xFFFE || _score(swapped) > _score(t)) {
    t = swapped;
  }
  // BOM が文字として残っていたら消す
  t = t.replaceAll('﻿', '').replaceAll('￾', '');

  // 2) Latin-1 として読まれた Shift_JIS
  // （欧米の名前の「é」「ü」を巻き込まないよう、Shift_JIS らしい時だけ）
  final units = t.codeUnits;
  if (units.every((c) => c <= 0xFF) && _looksLikeSjis(units)) {
    final sjis = decodeCp932(t.codeUnits);
    if (sjis != null) t = sjis;
  }
  return t.trim();
}

/// Shift_JIS らしさ：2バイト文字の2バイト目が 0x80 以上のものがある、
/// または8ビットの文字が半分以上（カタカナだけの曲名など）
bool _looksLikeSjis(List<int> b) {
  final high = b.where((c) => c >= 0x80).length;
  if (high < 2) return false;
  if (high / b.length >= 0.5) return true;
  for (var i = 0; i + 1 < b.length; i++) {
    final c = b[i];
    if ((c >= 0x81 && c <= 0x9F) || (c >= 0xE0 && c <= 0xFC)) {
      if (b[i + 1] >= 0x80) return true;
      i++;
    }
  }
  return false;
}

String _swapBytes(String s) => String.fromCharCodes([
      for (final c in s.codeUnits) ((c & 0xFF) << 8) | (c >> 8),
    ]);

/// 「普通の文章らしさ」の点数（英数字・かな・よく使う漢字・全角記号が多いほど高い）
int _score(String s) {
  var n = 0;
  for (final c in s.codeUnits) {
    if (c >= 0x20 && c <= 0x7E) {
      n += 2;
    } else if (c >= 0x3040 && c <= 0x30FF) {
      n += 3; // ひらがな・カタカナ
    } else if (c >= 0x3000 && c <= 0x303F) {
      n += 2; // 句読点など
    } else if (c >= 0xFF01 && c <= 0xFF9F) {
      n += 1; // 全角英数・半角カナ
    } else if (c >= 0x4E00 && c <= 0x9FFF) {
      n += 1; // 漢字（逆向きでも漢字になることがあるので低め）
    } else if (c >= 0xA0 && c <= 0x24F) {
      n += 1; // アクセント付き欧文字
    } else if (c == 0xFFFE || c == 0xFFFD || (c >= 0xE000 && c <= 0xF8FF)) {
      n -= 4; // 化けた時に出る文字
    } else if ((c >= 0x3400 && c <= 0x4DBF) || (c >= 0xA000 && c <= 0xA4CF)) {
      n -= 2; // 普段まず使わない漢字拡張・イ文字（逆向き UTF-16 でよく出る）
    }
  }
  return n;
}

/// バイト列を CP932（Shift_JIS）として読む。読めないバイトがあれば null
String? decodeCp932(List<int> bytes) {
  final out = StringBuffer();
  var hasJapanese = false;
  for (var i = 0; i < bytes.length; i++) {
    final b = bytes[i];
    if (b < 0x80) {
      out.writeCharCode(b);
    } else if (b >= 0xA1 && b <= 0xDF) {
      out.write(cp932Halfwidth[b - 0xA1]);
      hasJapanese = true;
    } else if ((b >= 0x81 && b <= 0x9F) || (b >= 0xE0 && b <= 0xFC)) {
      if (i + 1 >= bytes.length) return null;
      final t = bytes[i + 1];
      if (t < 0x40 || t > 0xFC || t == 0x7F) return null;
      final lead = b <= 0x9F ? b - 0x81 : b - 0xE0 + 31;
      final ch = cp932Double[lead * 189 + (t - 0x40)];
      if (ch == '�') return null;
      out.write(ch);
      hasJapanese = true;
      i++;
    } else {
      return null;
    }
  }
  return hasJapanese ? out.toString() : null;
}
