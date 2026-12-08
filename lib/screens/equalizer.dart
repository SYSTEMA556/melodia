import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../library_store.dart';
import '../player.dart';
import '../theme.dart';

/// プリセット：帯域の位置 t（0=低音 〜 1=高音）と中心周波数 hz から dB を決める
final Map<String, double Function(double t, double hz)> eqPresets = {
  'フラット': (t, _) => 0,
  '格安イヤホン補正': (_, hz) => cheapEarphoneCurve(hz),
  '低音強調': (t, _) => 7 * math.pow(1 - t, 2).toDouble(),
  '高音強調': (t, _) => 7 * math.pow(t, 2).toDouble(),
  'ボーカル': (t, _) => 5 * math.sin(math.pi * t) - 1.5,
  'ラウドネス': (t, _) =>
      6 * math.pow(1 - t, 2).toDouble() + 5 * math.pow(t, 2).toDouble() - 1,
  'アコースティック': (t, _) => 3 + 2 * math.cos(math.pi * 2 * t),
};

/// 安いイヤホン（100均の Bluetooth など）向けの補正カーブ。
/// 低音のスカスカを補い、3〜8kHz の刺さりを抑える。
/// スマホのイコライザーにはプリアンプが無いので、全体を 2dB 下げて音割れを防ぐ。
double cheapEarphoneCurve(double hz) {
  const pts = <List<double>>[
    [32, 2.5], [64, 3.5], [125, 3], [250, 1], [500, 0], [1000, 0],
    [2000, -0.5], [4000, -2.5], [8000, -1.5], [16000, 0.5],
  ];
  const offset = -2.0;
  if (hz <= pts.first[0]) return pts.first[1] + offset;
  if (hz >= pts.last[0]) return pts.last[1] + offset;
  for (var i = 0; i < pts.length - 1; i++) {
    final a = pts[i], b = pts[i + 1];
    if (hz <= b[0]) {
      // 周波数は対数で間を取る
      final r = (math.log(hz) - math.log(a[0])) / (math.log(b[0]) - math.log(a[0]));
      return a[1] + (b[1] - a[1]) * r + offset;
    }
  }
  return offset;
}

class EqualizerScreen extends StatefulWidget {
  const EqualizerScreen({super.key});

  @override
  State<EqualizerScreen> createState() => _EqualizerScreenState();
}

class _EqualizerScreenState extends State<EqualizerScreen> {
  final pc = PlayerController.instance;
  final data = UserData.instance;
  late final Future<AndroidEqualizerParameters?> _params = pc.eqParameters();
  List<double> gains = [];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('イコライザー')),
      body: FutureBuilder<AndroidEqualizerParameters?>(
        future: _params,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator(color: accent));
          }
          final params = snap.data;
          if (params == null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text('曲を再生している間に開くと\nイコライザーを調整できます',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: subtleColor(context), fontSize: 16)),
              ),
            );
          }
          if (gains.length != params.bands.length) {
            gains = [for (final b in params.bands) b.gain];
          }
          return ListView(
            padding: const EdgeInsets.symmetric(vertical: 8),
            children: [
              StreamBuilder<bool>(
                stream: pc.equalizer.enabledStream,
                initialData: pc.equalizer.enabled,
                builder: (context, s) => SwitchListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                  activeTrackColor: accent,
                  title: const Text('イコライザー',
                      style: TextStyle(fontSize: 17)),
                  subtitle: const Text('端末の音声エフェクトで音質を調整します'),
                  value: s.data ?? false,
                  onChanged: (v) async {
                    await pc.equalizer.setEnabled(v);
                    data.saveEq(enabled: v);
                  },
                ),
              ),
              const Divider(indent: 20),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                child: Text('プリセット',
                    style: TextStyle(
                        color: subtleColor(context),
                        fontWeight: FontWeight.w600)),
              ),
              SizedBox(
                height: 48,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    for (final name in eqPresets.keys)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: ChoiceChip(
                          label: Text(name),
                          selected: data.eqPreset == name,
                          selectedColor: accent.withValues(alpha: 0.2),
                          onSelected: (_) => _applyPreset(name, params),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 300,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    for (var i = 0; i < params.bands.length; i++)
                      _bandSlider(params, i),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                child: Text(
                  '調整範囲 ${params.minDecibels.toStringAsFixed(0)}〜'
                  '+${params.maxDecibels.toStringAsFixed(0)} dB',
                  style: TextStyle(color: subtleColor(context), fontSize: 13),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _bandSlider(AndroidEqualizerParameters params, int i) {
    final band = params.bands[i];
    final hz = band.centerFrequency;
    final label =
        hz >= 1000 ? '${(hz / 1000).toStringAsFixed(hz >= 10000 ? 0 : 1)}k' : hz.toStringAsFixed(0);
    return Column(
      children: [
        Text('${gains[i] >= 0 ? '+' : ''}${gains[i].toStringAsFixed(1)}',
            style: const TextStyle(fontSize: 12)),
        Expanded(
          child: RotatedBox(
            quarterTurns: 3,
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                activeTrackColor: accent,
                thumbColor: accent,
                trackHeight: 4,
              ),
              child: Slider(
                value: gains[i].clamp(params.minDecibels, params.maxDecibels),
                min: params.minDecibels,
                max: params.maxDecibels,
                onChanged: (v) {
                  setState(() => gains[i] = v);
                  band.setGain(v);
                },
                onChangeEnd: (_) =>
                    data.saveEq(preset: 'カスタム', gains: [...gains]),
              ),
            ),
          ),
        ),
        Text('${label}Hz', style: const TextStyle(fontSize: 12)),
      ],
    );
  }

  Future<void> _applyPreset(
      String name, AndroidEqualizerParameters params) async {
    final f = eqPresets[name]!;
    final n = params.bands.length;
    final next = [
      for (var i = 0; i < n; i++)
        f(n == 1 ? 0.5 : i / (n - 1),
                params.bands[i].centerFrequency.toDouble())
            .clamp(params.minDecibels, params.maxDecibels)
            .toDouble()
    ];
    setState(() => gains = next);
    for (var i = 0; i < n; i++) {
      await params.bands[i].setGain(next[i]);
    }
    if (!pc.equalizer.enabled) await pc.equalizer.setEnabled(true);
    data.saveEq(enabled: true, preset: name, gains: next);
  }
}
