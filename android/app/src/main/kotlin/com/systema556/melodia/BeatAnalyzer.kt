package com.systema556.melodia

import android.content.Context
import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import java.nio.ByteOrder
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.sqrt

/**
 * 曲の一部（例：30秒）を端末の中だけで展開して、
 * 「低音の強さ」を 10ミリ秒ごとに数え、BPM（テンポ）を推定する。
 * マイクもインターネットも使わない。
 */
object BeatAnalyzer {
    const val FRAME_MS = 10

    fun analyze(context: Context, uri: Uri, startMs: Long, lengthMs: Long): Map<String, Any?> {
        val extractor = MediaExtractor()
        var codec: MediaCodec? = null
        try {
            extractor.setDataSource(context, uri, null)
            var track = -1
            var format: MediaFormat? = null
            for (i in 0 until extractor.trackCount) {
                val f = extractor.getTrackFormat(i)
                val mime = f.getString(MediaFormat.KEY_MIME) ?: continue
                if (mime.startsWith("audio/")) {
                    track = i
                    format = f
                    break
                }
            }
            if (track < 0 || format == null) return empty(startMs)
            extractor.selectTrack(track)
            val startUs = startMs * 1000
            val endUs = (startMs + lengthMs) * 1000
            extractor.seekTo(startUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)

            val mime = format.getString(MediaFormat.KEY_MIME)!!
            val decoder = MediaCodec.createDecoderByType(mime)
            codec = decoder
            decoder.configure(format, null, null, 0)
            decoder.start()

            var sampleRate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            var channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            var floatPcm = false

            val frames = ArrayList<Double>((lengthMs / FRAME_MS).toInt() + 8)
            var lowPass = 0.0
            var alpha = 1.0 - exp(-2.0 * Math.PI * 150.0 / sampleRate)
            var frameSum = 0.0
            var frameCount = 0
            var samplesPerFrame = sampleRate * FRAME_MS / 1000

            val info = MediaCodec.BufferInfo()
            var inputDone = false
            var outputDone = false
            var safety = 0
            while (!outputDone && safety < 200000) {
                safety++
                if (!inputDone) {
                    val inIndex = decoder.dequeueInputBuffer(5000)
                    if (inIndex >= 0) {
                        val buf = decoder.getInputBuffer(inIndex)!!
                        val size = extractor.readSampleData(buf, 0)
                        val time = extractor.sampleTime
                        if (size < 0 || time > endUs) {
                            decoder.queueInputBuffer(inIndex, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            inputDone = true
                        } else {
                            decoder.queueInputBuffer(inIndex, 0, size, time, 0)
                            extractor.advance()
                        }
                    }
                }
                val outIndex = decoder.dequeueOutputBuffer(info, 5000)
                if (outIndex == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    val f = decoder.outputFormat
                    sampleRate = f.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                    channels = f.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                    floatPcm = f.containsKey(MediaFormat.KEY_PCM_ENCODING) &&
                        f.getInteger(MediaFormat.KEY_PCM_ENCODING) == AudioFormat.ENCODING_PCM_FLOAT
                    alpha = 1.0 - exp(-2.0 * Math.PI * 150.0 / sampleRate)
                    samplesPerFrame = sampleRate * FRAME_MS / 1000
                } else if (outIndex >= 0) {
                    val buf = decoder.getOutputBuffer(outIndex)
                    if (buf != null && info.size > 0) {
                        buf.position(info.offset)
                        buf.limit(info.offset + info.size)
                        buf.order(ByteOrder.nativeOrder())
                        val bytesPerSample = if (floatPcm) 4 else 2
                        val totalSamples = info.size / bytesPerSample / max(channels, 1)
                        var t = info.presentationTimeUs
                        val usPerSample = 1_000_000.0 / sampleRate
                        for (i in 0 until totalSamples) {
                            var mono = 0.0
                            for (c in 0 until channels) {
                                mono += if (floatPcm) buf.float.toDouble()
                                else buf.short.toDouble() / 32768.0
                            }
                            mono /= channels
                            val sampleUs = t + (i * usPerSample).toLong()
                            if (sampleUs < startUs) continue
                            if (sampleUs >= endUs) break
                            // 150Hz 以下だけを残す（キックやベースの強さ）
                            lowPass += alpha * (mono - lowPass)
                            frameSum += lowPass * lowPass
                            frameCount++
                            if (frameCount >= samplesPerFrame) {
                                frames.add(sqrt(frameSum / frameCount))
                                frameSum = 0.0
                                frameCount = 0
                            }
                        }
                    }
                    decoder.releaseOutputBuffer(outIndex, false)
                    if ((info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                        outputDone = true
                    }
                } else if (inputDone && outIndex == MediaCodec.INFO_TRY_AGAIN_LATER) {
                    // 入力を全部渡し終えたのに出てこない場合も、いずれ終わる
                    safety += 100
                }
            }
            val energy = frames.toDoubleArray()
            return mapOf(
                "startMs" to startMs,
                "frameMs" to FRAME_MS,
                "energy" to energy,
                "bpm" to estimateBpm(energy),
            )
        } finally {
            try {
                codec?.stop()
            } catch (e: Exception) {
                // 無視
            }
            try {
                codec?.release()
            } catch (e: Exception) {
                // 無視
            }
            extractor.release()
        }
    }

    private fun empty(startMs: Long) = mapOf(
        "startMs" to startMs,
        "frameMs" to FRAME_MS,
        "energy" to DoubleArray(0),
        "bpm" to 0.0,
    )

    /**
     * 低音が「強くなった瞬間」の並びから、繰り返しの間隔を探して BPM を出す。
     * 70〜180BPM の範囲で探し、75〜180 に収まるよう倍・半分に直す。
     */
    fun estimateBpm(energy: DoubleArray): Double {
        if (energy.size < 400) return 0.0
        val onset = DoubleArray(energy.size)
        for (i in 1 until energy.size) {
            onset[i] = max(0.0, energy[i] - energy[i - 1])
        }
        val mean = onset.average()
        for (i in onset.indices) onset[i] -= mean

        val fps = 1000.0 / FRAME_MS
        val minLag = (60.0 * fps / 180.0).toInt()
        val maxLag = (60.0 * fps / 70.0).toInt() + 1
        val scores = DoubleArray(maxLag + 2)
        var bestLag = -1
        var best = 0.0
        for (lag in minLag..maxLag) {
            var sum = 0.0
            for (i in lag until onset.size) sum += onset[i] * onset[i - lag]
            scores[lag] = sum
            if (sum > best) {
                best = sum
                bestLag = lag
            }
        }
        if (bestLag <= 0 || best <= 0.0) return 0.0
        // 半分の間隔にも強い山があれば、そちらが本当の拍（倍テンポの取り違え防止）
        val half = bestLag / 2.0
        var halfBest = -1
        for (l in intArrayOf(kotlin.math.floor(half).toInt(), kotlin.math.ceil(half).toInt())) {
            if (l in minLag..maxLag && (halfBest < 0 || scores[l] > scores[halfBest])) halfBest = l
        }
        if (halfBest > 0 && scores[halfBest] >= 0.5 * best) bestLag = halfBest
        // 前後の値から山の頂上を細かく推定
        var lag = bestLag.toDouble()
        if (bestLag > minLag && bestLag < maxLag) {
            val a = scores[bestLag - 1]
            val b = scores[bestLag]
            val c = scores[bestLag + 1]
            val denom = a - 2 * b + c
            if (denom != 0.0) lag += 0.5 * (a - c) / denom
        }
        var bpm = 60.0 * fps / lag
        while (bpm < 75.0) bpm *= 2
        while (bpm > 180.0) bpm /= 2
        return Math.round(bpm * 10) / 10.0
    }
}
