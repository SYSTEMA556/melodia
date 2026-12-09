import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models.dart';

/// USB でつないだスマホ（MTP ＝「ファイル転送」モード）へ曲を送る。
///
/// Windows では、スマホは「PC\POCO F6\内部共有ストレージ」のように
/// エクスプローラーの中にしか見えない（ドライブ文字が無い）。
/// そこで、エクスプローラーと同じ仕組み（Shell.Application）を
/// PowerShell から使ってコピーする。
class PhoneDevice {
  final String name; // 例：POCO F6
  final List<String> storages; // 例：内部共有ストレージ
  const PhoneDevice(this.name, this.storages);
}

/// 送り先の既定値
const defaultPhoneFolder = 'Music';

// PowerShell の台本。日本語を含めず、名前などはすべて JSON の設定ファイルで渡す。
const _script = r'''
param([string]$Config)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
function Say($s) { [Console]::Out.WriteLine($s); [Console]::Out.Flush() }
try {
  $cfg = Get-Content -LiteralPath $Config -Raw -Encoding UTF8 | ConvertFrom-Json
  $shell = New-Object -ComObject Shell.Application
  $pc = $shell.NameSpace(17)
  # ドライブ（C:\ など）ではなく、USB の機器（\\?\usb#...）だけを拾う
  $devs = @($pc.Items() | Where-Object { $_.IsFolder -and $_.Path -like '*\\?\*' })
  if ($cfg.mode -eq 'list') {
    foreach ($d in $devs) {
      $st = @($d.GetFolder.Items() | Where-Object { $_.IsFolder })
      $names = ($st | ForEach-Object { $_.Name }) -join '|'
      Say ("DEV`t" + $d.Name + "`t" + $names)
    }
    Say 'DONE'
    exit 0
  }
  $dev = $devs | Where-Object { $_.Name -eq $cfg.device } | Select-Object -First 1
  if (-not $dev) { Say "FATAL`tnodevice"; exit 1 }
  $storages = @($dev.GetFolder.Items() | Where-Object { $_.IsFolder })
  if ($storages.Count -eq 0) { Say "FATAL`tnostorage"; exit 1 }
  $root = $storages[0].GetFolder
  if ($cfg.storage) {
    $m = $storages | Where-Object { $_.Name -eq $cfg.storage } | Select-Object -First 1
    if ($m) { $root = $m.GetFolder }
  }
  function Child($folder, $name) {
    $it = $folder.Items() | Where-Object { $_.IsFolder -and $_.Name -eq $name } | Select-Object -First 1
    if (-not $it) {
      $folder.NewFolder($name)
      for ($i = 0; $i -lt 60 -and -not $it; $i++) {
        Start-Sleep -Milliseconds 250
        $it = $folder.Items() | Where-Object { $_.IsFolder -and $_.Name -eq $name } | Select-Object -First 1
      }
      if (-not $it) { throw "cannot create folder: $name" }
    }
    return $it.GetFolder
  }
  $base = $root
  foreach ($seg in ($cfg.subPath -split '[\\/]')) { if ($seg) { $base = Child $base $seg } }
  $cache = @{}
  $n = -1
  foreach ($f in $cfg.files) {
    $n++
    try {
      $dest = $base
      if ($f.folder) {
        if (-not $cache.ContainsKey($f.folder)) { $cache[$f.folder] = Child $base $f.folder }
        $dest = $cache[$f.folder]
      }
      $name = [IO.Path]::GetFileName($f.src)
      $stem = [IO.Path]::GetFileNameWithoutExtension($f.src)
      # 拡張子を隠す設定だと、名前が「曲名」だけで見えることがあるので両方で探す
      $find = { $dest.Items() | Where-Object { -not $_.IsFolder -and ($_.Name -eq $name -or $_.Name -eq $stem) } | Select-Object -First 1 }
      if (& $find) { Say "SKIP`t$n"; continue }
      $len = (Get-Item -LiteralPath $f.src).Length
      Say "START`t$n"
      # 4=進み具合の窓を出さない 16=全部はい 512=フォルダ作成の確認なし 1024=エラー窓なし
      $dest.CopyHere($f.src, 4 + 16 + 512 + 1024)
      $limit = [DateTime]::Now.AddSeconds(90 + $len / 1MB * 4)
      $ok = $false
      while ([DateTime]::Now -lt $limit) {
        Start-Sleep -Milliseconds 400
        $it = & $find
        if ($it -and ($it.Size -ge $len -or $it.Size -eq 0)) { $ok = $true; break }
      }
      if ($ok) { Say "OK`t$n" } else { Say "ERR`t$n`ttimeout" }
    } catch { Say ("ERR`t$n`t" + $_.Exception.Message) }
  }
  # コピーの後片付けが終わるのを少し待ってから閉じる
  Start-Sleep -Seconds 2
  Say 'DONE'
} catch { Say ("FATAL`t" + $_.Exception.Message); exit 1 }
''';

Future<File> _writeScript() async {
  final dir = await Directory.systemTemp.createTemp('barefoot_phone');
  final f = File('${dir.path}\\phone_send.ps1');
  // Windows PowerShell 5.1 が UTF-8 と分かるよう BOM を付ける
  await f.writeAsBytes([0xEF, 0xBB, 0xBF, ...utf8.encode(_script)]);
  return f;
}

Future<Process> _run(Map<String, dynamic> config) async {
  final script = await _writeScript();
  final cfg = File('${script.parent.path}\\config.json');
  await cfg.writeAsString(jsonEncode(config), encoding: utf8);
  return Process.start('powershell.exe', [
    '-NoProfile',
    '-NonInteractive',
    '-ExecutionPolicy',
    'Bypass',
    '-File',
    script.path,
    '-Config',
    cfg.path,
  ]);
}

/// つながっているスマホ（ポータブルデバイス）の一覧
Future<List<PhoneDevice>> findPhones() async {
  final p = await _run({'mode': 'list'});
  final out = <PhoneDevice>[];
  final lines = p.stdout.transform(utf8.decoder).transform(const LineSplitter());
  unawaited(p.stderr.drain<void>());
  await for (final line in lines) {
    final parts = line.split('\t');
    if (parts.first == 'DEV' && parts.length >= 2) {
      final st = parts.length >= 3 && parts[2].isNotEmpty ? parts[2].split('|') : <String>[];
      out.add(PhoneDevice(parts[1], st));
    }
  }
  await p.exitCode.timeout(const Duration(seconds: 30), onTimeout: () {
    p.kill();
    return -1;
  });
  return out;
}

/// ファイル名・フォルダ名に使えない文字を置き換える
String _safeName(String s) {
  final t = s.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
  return t.replaceAll(RegExp(r'[. ]+$'), '');
}

/// 曲の入っているフォルダ名（＝アルバムのフォルダ）
String _folderOf(Song s) {
  final parts = s.path.split(RegExp(r'[\\/]'));
  if (parts.length >= 2) {
    final f = _safeName(parts[parts.length - 2]);
    if (f.isNotEmpty) return f;
  }
  return _safeName(s.album);
}

// ============================================================
// 画面
// ============================================================

/// 右クリックの「スマホに送る…」から呼ぶ
Future<void> deskSendToPhone(BuildContext context, List<Song> songs) async {
  if (songs.isEmpty || !Platform.isWindows) return;
  final prefs = await SharedPreferences.getInstance();

  // 1) スマホを探す
  List<PhoneDevice> phones = [];
  if (!context.mounted) return;
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const AlertDialog(
      content: Row(children: [
        SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
        SizedBox(width: 16),
        Text('スマホを探しています…'),
      ]),
    ),
  );
  try {
    phones = await findPhones();
  } catch (_) {}
  if (!context.mounted) return;
  Navigator.of(context, rootNavigator: true).pop();

  if (phones.isEmpty) {
    await showDialog<void>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('スマホが見つかりません'),
        content: const Text('1. スマホを USB ケーブルでパソコンにつなぎます。\n'
            '2. スマホの通知にある「USB の設定」（「充電中」など）を開きます。\n'
            '3. 「ファイル転送」を選びます。\n'
            '4. スマホの画面ロックを解除して、もう一度お試しください。'),
        actions: [
          FilledButton(onPressed: () => Navigator.of(d).pop(), child: const Text('OK')),
        ],
      ),
    );
    return;
  }

  // 2) どのスマホに送るか（前回のスマホを優先）
  PhoneDevice phone = phones.first;
  final last = prefs.getString('phoneDevice');
  if (phones.length > 1) {
    final picked = await showDialog<PhoneDevice>(
      context: context,
      builder: (d) => SimpleDialog(
        title: const Text('送り先のスマホ'),
        children: [
          for (final p in phones)
            SimpleDialogOption(
              onPressed: () => Navigator.of(d).pop(p),
              child: Row(children: [
                Icon(Icons.smartphone_rounded,
                    color: p.name == last ? Theme.of(d).colorScheme.primary : null),
                const SizedBox(width: 12),
                Text(p.name),
              ]),
            ),
        ],
      ),
    );
    if (picked == null) return;
    phone = picked;
  }
  final storage = phone.storages.isNotEmpty ? phone.storages.first : '';

  // 3) 確認
  if (!context.mounted) return;
  final folderCtl = TextEditingController(text: prefs.getString('phoneFolder') ?? defaultPhoneFolder);
  var totalBytes = 0;
  for (final s in songs) {
    try {
      totalBytes += File(s.path).lengthSync();
    } catch (_) {}
  }
  final sizeLabel = totalBytes >= 1 << 30
      ? '${(totalBytes / (1 << 30)).toStringAsFixed(1)}GB'
      : '${(totalBytes / (1 << 20)).toStringAsFixed(0)}MB';
  final go = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text('${songs.length}曲（$sizeLabel）をスマホに送ります'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              const Icon(Icons.smartphone_rounded, size: 20),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                    [phone.name, if (storage.isNotEmpty) storage].join('  ›  '),
                    style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
            ]),
            const SizedBox(height: 12),
            TextField(
              controller: folderCtl,
              decoration: const InputDecoration(
                labelText: '送り先のフォルダ',
                helperText: 'この中に、アルバム（フォルダ）ごとに分けて入れます',
              ),
            ),
            const SizedBox(height: 12),
            const Text('すでにスマホにある同じ名前の曲は飛ばします。',
                style: TextStyle(fontSize: 12.5)),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('キャンセル')),
        FilledButton.icon(
          onPressed: () => Navigator.of(d).pop(true),
          icon: const Icon(Icons.send_to_mobile_rounded, size: 18),
          label: const Text('送る'),
        ),
      ],
    ),
  );
  if (go != true || !context.mounted) return;
  final folder = folderCtl.text.trim().isEmpty ? defaultPhoneFolder : folderCtl.text.trim();
  await prefs.setString('phoneFolder', folder);
  await prefs.setString('phoneDevice', phone.name);

  // 4) 送る（進み具合を表示）
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _SendDialog(phone: phone, storage: storage, folder: folder, songs: songs),
  );
}

class _SendDialog extends StatefulWidget {
  final PhoneDevice phone;
  final String storage;
  final String folder;
  final List<Song> songs;
  const _SendDialog(
      {required this.phone, required this.storage, required this.folder, required this.songs});

  @override
  State<_SendDialog> createState() => _SendDialogState();
}

class _SendDialogState extends State<_SendDialog> {
  Process? _proc;
  int ok = 0, skipped = 0, failed = 0;
  int? current;
  String? fatal;
  bool done = false;
  bool cancelled = false;
  final errors = <String>[];

  int get handled => ok + skipped + failed;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      final p = await _run({
        'mode': 'send',
        'device': widget.phone.name,
        'storage': widget.storage,
        'subPath': widget.folder,
        'files': [
          for (final s in widget.songs) {'src': s.path, 'folder': _folderOf(s)},
        ],
      });
      _proc = p;
      unawaited(p.stderr.drain<void>());
      final lines = p.stdout.transform(utf8.decoder).transform(const LineSplitter());
      await for (final line in lines) {
        final parts = line.split('\t');
        final i = parts.length >= 2 ? int.tryParse(parts[1]) : null;
        if (!mounted) break;
        setState(() {
          switch (parts.first) {
            case 'START':
              current = i;
            case 'OK':
              ok++;
            case 'SKIP':
              skipped++;
            case 'ERR':
              failed++;
              if (i != null && i < widget.songs.length) {
                errors.add(widget.songs[i].title);
              }
            case 'FATAL':
              fatal = parts.length >= 2 ? parts[1] : 'error';
          }
        });
      }
      await p.exitCode;
    } catch (e) {
      fatal = '$e';
    }
    if (mounted) setState(() => done = true);
  }

  void _cancel() {
    cancelled = true;
    _proc?.kill();
  }

  String _fatalText(String f) => switch (f) {
        'nodevice' => 'スマホとの接続が切れました。もう一度つないでお試しください。',
        'nostorage' => 'スマホの中身が見えません。スマホの画面ロックを解除して、「ファイル転送」になっているか確かめてください。',
        _ => '送れませんでした（$f）',
      };

  @override
  Widget build(BuildContext context) {
    final total = widget.songs.length;
    final cur = current != null && current! < total ? widget.songs[current!] : null;
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(done
          ? (fatal != null ? '送れませんでした' : cancelled ? '中止しました' : '送り終わりました')
          : 'スマホに送っています…'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              [widget.phone.name, if (widget.storage.isNotEmpty) widget.storage, widget.folder]
                  .join('  ›  '),
              style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: done ? 1 : (total == 0 ? null : handled / total),
                minHeight: 8,
              ),
            ),
            const SizedBox(height: 10),
            Text('$handled / $total 曲',
                style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
            if (!done && cur != null) ...[
              const SizedBox(height: 4),
              Text('${cur.title} — ${cur.artist}',
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: scheme.onSurfaceVariant)),
            ],
            if (done) ...[
              const SizedBox(height: 10),
              Text('送った曲：$ok　すでにあった曲：$skipped'
                  '${failed > 0 ? '　失敗：$failed' : ''}'),
              if (fatal != null) ...[
                const SizedBox(height: 8),
                Text(_fatalText(fatal!), style: const TextStyle(color: Colors.redAccent)),
              ],
              if (errors.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text('送れなかった曲：${errors.take(5).join('、')}'
                    '${errors.length > 5 ? ' ほか${errors.length - 5}曲' : ''}',
                    style: const TextStyle(fontSize: 12.5, color: Colors.redAccent)),
              ],
              if (ok > 0) ...[
                const SizedBox(height: 8),
                const Text('スマホの barefoot で、ライブラリを下に引いて更新すると曲が並びます。',
                    style: TextStyle(fontSize: 12.5)),
              ],
            ],
          ],
        ),
      ),
      actions: [
        if (!done)
          TextButton(onPressed: cancelled ? null : _cancel, child: const Text('中止'))
        else
          FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('閉じる')),
      ],
    );
  }
}
