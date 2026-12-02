package com.asterlink.app

import android.content.Context
import android.graphics.Bitmap
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.media.MediaMuxer
import android.net.Uri
import java.io.File
import java.nio.ByteBuffer
import java.util.Locale

internal object EaxMediaTools {
    fun cover(context: Context, cache: File, path: String): File {
        val originalUri = Uri.parse(path)
        val reader = MediaMetadataRetriever()
        val output = File.createTempFile("eax-cover-", ".jpg", cache)
        var bitmap: Bitmap? = null
        try {
            when (originalUri.scheme) {
                "content" -> reader.setDataSource(context, originalUri)
                "file" -> reader.setDataSource(requireNotNull(originalUri.path))
                null -> reader.setDataSource(path)
                else -> throw IllegalArgumentException("请选择已下载的视频")
            }
            val frame = reader.getFrameAtTime(1_000_000L, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                ?: reader.getFrameAtTime(0L, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                ?: throw IllegalArgumentException("当前文件无法读取视频画面")
            bitmap = frame
            output.outputStream().use { check(frame.compress(Bitmap.CompressFormat.JPEG, 90, it)) }
            return output
        } catch (error: Exception) {
            output.delete()
            throw error
        } finally {
            bitmap?.recycle()
            runCatching { reader.release() }
        }
    }

    fun audio(context: Context, cache: File, path: String): File {
        val uri = Uri.parse(path)
        val output = File.createTempFile("eax-audio-", ".m4a", cache)
        val reader = MediaExtractor()
        var writer: MediaMuxer? = null
        var started = false
        try {
            when (uri.scheme) {
                "content" -> reader.setDataSource(context, uri, null)
                "file" -> reader.setDataSource(requireNotNull(uri.path))
                null -> reader.setDataSource(path)
                else -> throw IllegalArgumentException("请选择已下载的视频")
            }
            val track = (0 until reader.trackCount).firstOrNull {
                reader.getTrackFormat(it).getString(MediaFormat.KEY_MIME) == MediaFormat.MIMETYPE_AUDIO_AAC
            } ?: throw IllegalArgumentException("当前文件没有可导出的 AAC 音轨")
            val format = reader.getTrackFormat(track)
            reader.selectTrack(track)
            val muxer = MediaMuxer(output.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
            writer = muxer
            val outputTrack = muxer.addTrack(format)
            muxer.start()
            started = true
            val buffer = ByteBuffer.allocateDirect(1024 * 1024)
            val info = MediaCodec.BufferInfo()
            val origin = reader.sampleTime
            var samples = 0
            while (reader.sampleTrackIndex >= 0) {
                require((reader.sampleFlags and MediaExtractor.SAMPLE_FLAG_ENCRYPTED) == 0) { "此音轨受保护，无法导出" }
                buffer.clear()
                val size = reader.readSampleData(buffer, 0)
                if (size < 0) break
                require(size <= buffer.capacity()) { "音轨数据包超出处理范围" }
                info.set(0, size, (reader.sampleTime - origin).coerceAtLeast(0), 0)
                muxer.writeSampleData(outputTrack, buffer, info)
                samples++
                reader.advance()
            }
            require(samples > 0) { "音轨没有可导出的数据" }
            muxer.stop()
            started = false
            return output
        } catch (error: Exception) {
            output.delete()
            throw error
        } finally {
            if (started) runCatching { writer?.stop() }
            runCatching { writer?.release() }
            reader.release()
        }
    }

    fun subtitles(context: Context, cache: File, path: String): File {
        val uri = Uri.parse(path)
        val output = File.createTempFile("eax-subtitles-", ".srt", cache)
        val reader = MediaExtractor()
        try {
            when (uri.scheme) {
                "content" -> reader.setDataSource(context, uri, null)
                "file" -> reader.setDataSource(requireNotNull(uri.path))
                null -> reader.setDataSource(path)
                else -> throw IllegalArgumentException("请选择已下载的视频")
            }
            val track = (0 until reader.trackCount).firstOrNull {
                reader.getTrackFormat(it).getString(MediaFormat.KEY_MIME) == "text/3gpp-tt"
            } ?: throw IllegalArgumentException("当前文件没有可导出的 MP4 文本字幕")
            reader.selectTrack(track)
            val buffer = ByteBuffer.allocateDirect(256 * 1024)
            var previous = ""
            var start = 0L
            var sequence = 0
            output.bufferedWriter().use { writer ->
                fun writePrevious(end: Long) {
                    if (previous.isBlank() || end <= start) return
                    sequence++
                    writer.appendLine(sequence.toString())
                    writer.appendLine("${srtTime(start)} --> ${srtTime(end)}")
                    writer.appendLine(previous)
                    writer.appendLine()
                }
                while (reader.sampleTrackIndex >= 0) {
                    val timestamp = reader.sampleTime.coerceAtLeast(0)
                    require((reader.sampleFlags and MediaExtractor.SAMPLE_FLAG_ENCRYPTED) == 0) { "字幕受保护" }
                    buffer.clear()
                    val size = reader.readSampleData(buffer, 0)
                    if (size < 0) break
                    require(size in 2..buffer.capacity()) { "字幕数据无效" }
                    val length = ((buffer.get(0).toInt() and 0xff) shl 8) or (buffer.get(1).toInt() and 0xff)
                    require(length <= size - 2) { "字幕数据不完整" }
                    writePrevious(timestamp)
                    start = timestamp
                    val text = ByteArray(length)
                    buffer.position(2)
                    buffer.get(text)
                    val unicode = length >= 2 && (
                        text[0] == 0xfe.toByte() && text[1] == 0xff.toByte() ||
                            text[0] == 0xff.toByte() && text[1] == 0xfe.toByte()
                        )
                    previous = text.toString(if (unicode) Charsets.UTF_16 else Charsets.UTF_8)
                        .replace("\r\n", "\n").replace('\r', '\n').trim()
                    reader.advance()
                }
                writePrevious(start + 2_000_000L)
            }
            require(sequence > 0) { "字幕轨没有文字" }
            return output
        } catch (error: Exception) {
            output.delete()
            throw error
        } finally {
            reader.release()
        }
    }

    private fun srtTime(microseconds: Long): String {
        val milliseconds = microseconds / 1000
        return String.format(Locale.ROOT, "%02d:%02d:%02d,%03d",
            milliseconds / 3600000, milliseconds / 60000 % 60, milliseconds / 1000 % 60, milliseconds % 1000)
    }
}
