package com.systema556.melodia

import android.Manifest
import android.content.ContentUris
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.Settings
import android.util.Size
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors

/**
 * 端末の音楽ライブラリ（MediaStore）を Flutter 側へ渡す窓口。
 * AudioServiceActivity を継承するのはバックグラウンド再生のため。
 */
class MainActivity : AudioServiceActivity() {
    private val channelName = "melodia/library"
    private val permissionRequestCode = 4201
    private val deleteRequestCode = 4301
    private var pendingDeleteResult: MethodChannel.Result? = null
    private val worker = Executors.newFixedThreadPool(3)
    private val mainHandler = Handler(Looper.getMainLooper())
    private var pendingPermissionResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasAudioPermission" -> result.success(hasAudioPermission())
                    "requestAudioPermission" -> requestAudioPermission(result)
                    "querySongs" -> runInBackground(result) { querySongs() }
                    "artwork" -> {
                        val songId = (call.argument<Number>("songId") ?: 0).toLong()
                        val albumId = (call.argument<Number>("albumId") ?: 0).toLong()
                        val size = (call.argument<Number>("size") ?: 512).toInt()
                        runInBackground(result) { artworkFile(songId, albumId, size) }
                    }
                    "hasAllFilesAccess" -> result.success(hasAllFilesAccess())
                    "requestAllFilesAccess" -> {
                        requestAllFilesAccess()
                        result.success(null)
                    }
                    "analyzeBeats" -> {
                        val songId = (call.argument<Number>("songId") ?: 0).toLong()
                        val startMs = (call.argument<Number>("startMs") ?: 0).toLong()
                        val lengthMs = (call.argument<Number>("lengthMs") ?: 30000).toLong()
                        runInBackground(result) {
                            BeatAnalyzer.analyze(
                                this,
                                ContentUris.withAppendedId(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, songId),
                                startMs,
                                lengthMs
                            )
                        }
                    }
                    "deleteSongs" -> {
                        val ids = (call.argument<List<Number>>("ids") ?: emptyList()).map { it.toLong() }
                        deleteSongs(ids, result)
                    }
                    "clearArtworkCache" -> runInBackground(result) {
                        File(cacheDir, "art").deleteRecursively()
                        true
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun runInBackground(result: MethodChannel.Result, block: () -> Any?) {
        worker.execute {
            try {
                val value = block()
                mainHandler.post { result.success(value) }
            } catch (e: Exception) {
                mainHandler.post { result.error("ERROR", e.message, null) }
            }
        }
    }

    // ---------- 権限 ----------

    private fun audioPermissions(): Array<String> {
        return if (Build.VERSION.SDK_INT >= 33) {
            arrayOf(Manifest.permission.READ_MEDIA_AUDIO, Manifest.permission.POST_NOTIFICATIONS)
        } else if (Build.VERSION.SDK_INT >= 30) {
            arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE)
        } else {
            // Android 10 以前は、曲の削除に書き込み権限が要る
            arrayOf(
                Manifest.permission.READ_EXTERNAL_STORAGE,
                Manifest.permission.WRITE_EXTERNAL_STORAGE
            )
        }
    }

    private fun hasAudioPermission(): Boolean {
        val permission = if (Build.VERSION.SDK_INT >= 33) {
            Manifest.permission.READ_MEDIA_AUDIO
        } else {
            Manifest.permission.READ_EXTERNAL_STORAGE
        }
        return checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED
    }

    private fun requestAudioPermission(result: MethodChannel.Result) {
        if (hasAudioPermission()) {
            result.success(true)
            return
        }
        pendingPermissionResult?.success(false)
        pendingPermissionResult = result
        requestPermissions(audioPermissions(), permissionRequestCode)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == permissionRequestCode) {
            pendingPermissionResult?.success(hasAudioPermission())
            pendingPermissionResult = null
        }
    }

    private fun hasAllFilesAccess(): Boolean {
        return if (Build.VERSION.SDK_INT >= 30) {
            Environment.isExternalStorageManager()
        } else {
            checkSelfPermission(Manifest.permission.READ_EXTERNAL_STORAGE) ==
                PackageManager.PERMISSION_GRANTED
        }
    }

    private fun requestAllFilesAccess() {
        if (Build.VERSION.SDK_INT >= 30) {
            try {
                val intent = Intent(
                    Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                    Uri.parse("package:$packageName")
                )
                startActivity(intent)
            } catch (e: Exception) {
                startActivity(Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION))
            }
        } else {
            requestPermissions(arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE), permissionRequestCode + 1)
        }
    }

    // ---------- 曲の削除 ----------

    /**
     * 端末から曲のファイルを消す。Android 11 以降は、システムの確認画面
     * （「〇件の音声ファイルの削除を許可しますか？」）を出して、許可されたら消える。
     * 結果は true（消した）/ false（やめた・失敗）。
     */
    private fun deleteSongs(ids: List<Long>, result: MethodChannel.Result) {
        if (ids.isEmpty()) {
            result.success(false)
            return
        }
        val uris = ids.map {
            ContentUris.withAppendedId(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, it)
        }
        if (Build.VERSION.SDK_INT >= 30) {
            try {
                val pending = MediaStore.createDeleteRequest(contentResolver, uris)
                pendingDeleteResult?.success(false)
                pendingDeleteResult = result
                startIntentSenderForResult(pending.intentSender, deleteRequestCode, null, 0, 0, 0)
            } catch (e: Exception) {
                pendingDeleteResult = null
                result.error("DELETE", e.message, null)
            }
            return
        }
        // Android 10 以前：直接消す
        runInBackground(result) {
            var all = true
            for (uri in uris) {
                try {
                    if (contentResolver.delete(uri, null, null) <= 0) all = false
                } catch (e: Exception) {
                    all = false
                }
            }
            all
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == deleteRequestCode) {
            pendingDeleteResult?.success(resultCode == RESULT_OK)
            pendingDeleteResult = null
        }
    }

    // ---------- 曲の一覧 ----------

    private fun querySongs(): List<Map<String, Any?>> {
        val columns = mutableListOf(
            MediaStore.Audio.Media._ID,
            MediaStore.Audio.Media.TITLE,
            MediaStore.Audio.Media.ARTIST,
            MediaStore.Audio.Media.ALBUM,
            MediaStore.Audio.Media.ALBUM_ID,
            MediaStore.Audio.Media.DURATION,
            MediaStore.Audio.Media.TRACK,
            MediaStore.Audio.Media.YEAR,
            MediaStore.Audio.Media.DATA,
            MediaStore.Audio.Media.DATE_ADDED,
            MediaStore.Audio.Media.SIZE,
        )
        if (Build.VERSION.SDK_INT >= 30) {
            columns.add("album_artist")
            columns.add("genre")
            columns.add("bitrate")
        }
        val songs = mutableListOf<Map<String, Any?>>()
        val cursor = contentResolver.query(
            MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
            columns.toTypedArray(),
            "${MediaStore.Audio.Media.IS_MUSIC} != 0",
            null,
            "${MediaStore.Audio.Media.TITLE} ASC"
        ) ?: return songs

        cursor.use { c ->
            fun idx(name: String) = c.getColumnIndex(name)
            val iId = idx(MediaStore.Audio.Media._ID)
            val iTitle = idx(MediaStore.Audio.Media.TITLE)
            val iArtist = idx(MediaStore.Audio.Media.ARTIST)
            val iAlbum = idx(MediaStore.Audio.Media.ALBUM)
            val iAlbumId = idx(MediaStore.Audio.Media.ALBUM_ID)
            val iDuration = idx(MediaStore.Audio.Media.DURATION)
            val iTrack = idx(MediaStore.Audio.Media.TRACK)
            val iYear = idx(MediaStore.Audio.Media.YEAR)
            val iData = idx(MediaStore.Audio.Media.DATA)
            val iAdded = idx(MediaStore.Audio.Media.DATE_ADDED)
            val iAlbumArtist = idx("album_artist")
            val iGenre = idx("genre")
            val iSize = idx(MediaStore.Audio.Media.SIZE)
            val iBitrate = idx("bitrate")

            fun str(i: Int): String = if (i >= 0) (c.getString(i) ?: "") else ""
            fun num(i: Int): Long = if (i >= 0 && !c.isNull(i)) c.getLong(i) else 0L

            while (c.moveToNext()) {
                songs.add(
                    mapOf(
                        "id" to num(iId),
                        "title" to str(iTitle),
                        "artist" to str(iArtist),
                        "album" to str(iAlbum),
                        "albumId" to num(iAlbumId),
                        "duration" to num(iDuration),
                        "track" to num(iTrack),
                        "year" to num(iYear),
                        "path" to str(iData),
                        "dateAdded" to num(iAdded),
                        "albumArtist" to str(iAlbumArtist),
                        "genre" to str(iGenre),
                        "size" to num(iSize),
                        "bitrate" to num(iBitrate),
                    )
                )
            }
        }
        return songs
    }

    // ---------- ジャケット画像 ----------

    /** ジャケット画像をキャッシュに書き出してパスを返す。無ければ null。 */
    private fun artworkFile(songId: Long, albumId: Long, size: Int): String? {
        val dir = File(cacheDir, "art")
        if (!dir.exists()) dir.mkdirs()
        val key = if (albumId > 0) "a$albumId" else "s$songId"
        val file = File(dir, "${key}_$size.jpg")
        val none = File(dir, "${key}_$size.none")
        if (file.exists() && file.length() > 0) return file.absolutePath
        if (none.exists()) return null

        var bitmap: Bitmap? = null
        if (Build.VERSION.SDK_INT >= 29) {
            if (albumId > 0) {
                bitmap = tryLoadThumbnail(
                    ContentUris.withAppendedId(MediaStore.Audio.Albums.EXTERNAL_CONTENT_URI, albumId),
                    size
                )
            }
            if (bitmap == null && songId > 0) {
                bitmap = tryLoadThumbnail(
                    ContentUris.withAppendedId(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, songId),
                    size
                )
            }
        }
        if (bitmap == null && songId > 0) {
            bitmap = embeddedPicture(songId, size)
        }
        val bmp: Bitmap = bitmap ?: run {
            none.createNewFile()
            return null
        }
        FileOutputStream(file).use { out ->
            bmp.compress(Bitmap.CompressFormat.JPEG, 90, out)
        }
        return file.absolutePath
    }

    private fun tryLoadThumbnail(uri: Uri, size: Int): Bitmap? {
        return try {
            if (Build.VERSION.SDK_INT >= 29) {
                contentResolver.loadThumbnail(uri, Size(size, size), null)
            } else {
                null
            }
        } catch (e: Exception) {
            null
        }
    }

    private fun embeddedPicture(songId: Long, size: Int): Bitmap? {
        val retriever = MediaMetadataRetriever()
        return try {
            val uri = ContentUris.withAppendedId(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, songId)
            retriever.setDataSource(this, uri)
            val bytes = retriever.embeddedPicture ?: return null
            val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
            var sample = 1
            while (options.outWidth / (sample * 2) >= size && options.outHeight / (sample * 2) >= size) {
                sample *= 2
            }
            val decode = BitmapFactory.Options().apply { inSampleSize = sample }
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, decode)
        } catch (e: Exception) {
            null
        } finally {
            try {
                retriever.release()
            } catch (e: Exception) {
                // 無視
            }
        }
    }
}
