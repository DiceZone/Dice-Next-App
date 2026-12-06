package zone.dice.dicenext

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import kotlin.concurrent.thread

/** Uses system grants for selected pictures without requesting access to the photo library. */
internal class AndroidChatPhotos(private val activity: Activity) {
    private var pending: MethodChannel.Result? = null
    private var capture: File? = null
    private var selectionLimit = LIMIT
    private val uploadCache get() = File(activity.cacheDir, "uploads").apply { mkdirs() }

    fun open(takePhoto: Boolean, limit: Int, result: MethodChannel.Result) {
        if (pending != null) {
            result.error("picker_busy", null, null)
            return
        }
        pending = result
        selectionLimit = limit.coerceIn(1, LIMIT)
        try {
            if (takePhoto) {
                val file = File.createTempFile("chat-camera-", ".jpg", uploadCache)
                capture = file
                val uri = FileProvider.getUriForFile(activity, "${activity.packageName}.files", file)
                val intent = Intent(MediaStore.ACTION_IMAGE_CAPTURE).apply {
                    putExtra(MediaStore.EXTRA_OUTPUT, uri)
                    clipData = ClipData.newRawUri("image", uri)
                    addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
                activity.startActivityForResult(intent, REQUEST)
                return
            }
            if (Build.VERSION.SDK_INT >= 33) {
                val picker = Intent(MediaStore.ACTION_PICK_IMAGES).apply {
                    type = "image/*"
                    if (selectionLimit > 1) {
                        putExtra(MediaStore.EXTRA_PICK_IMAGES_MAX, minOf(selectionLimit, MediaStore.getPickImagesMaxLimit()))
                    }
                }
                try {
                    activity.startActivityForResult(picker, REQUEST)
                    return
                } catch (_: ActivityNotFoundException) {
                    // Some Android builds provide only the document picker.
                }
            }
            activity.startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                type = "image/*"
                addCategory(Intent.CATEGORY_OPENABLE)
                putExtra(Intent.EXTRA_ALLOW_MULTIPLE, selectionLimit > 1)
            }, REQUEST)
        } catch (error: Exception) {
            pending = null
            capture?.delete()
            capture = null
            result.error("picker_unavailable", error.localizedMessage, null)
        }
    }

    fun handle(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST) return false
        val reply = pending ?: return true
        val limit = selectionLimit
        val cameraFile = capture
        capture = null
        if (resultCode != Activity.RESULT_OK) {
            pending = null
            cameraFile?.delete()
            reply.success(emptyList<String>())
            return true
        }
        val uris = linkedSetOf<Uri>()
        data?.clipData?.let { clip ->
            for (index in 0 until clip.itemCount) clip.getItemAt(index).uri?.let(uris::add)
        }
        data?.data?.let(uris::add)
        thread(name = "chat-photo-import") {
            val files = mutableListOf<File>()
            try {
                if (cameraFile != null) {
                    files.add(cameraFile)
                    if (cameraFile.length() !in 1..MAX_FILE_BYTES) throw IOException("20 MB")
                } else {
                    if (uris.size > limit) throw IOException("$limit images")
                    var total = 0L
                    val buffer = ByteArray(64 * 1024)
                    for (uri in uris) {
                        val file = File.createTempFile("chat-photo-", ".image", uploadCache)
                        files.add(file)
                        val source = activity.contentResolver.openInputStream(uri)
                            ?: throw IOException("Unable to read the selected image")
                        source.use { input ->
                            file.outputStream().use { output ->
                                var length = 0L
                                while (true) {
                                    val count = input.read(buffer)
                                    if (count == -1) break
                                    length += count
                                    total += count
                                    if (length > MAX_FILE_BYTES || total > MAX_TOTAL_BYTES) {
                                        throw IOException("20 MB per image, 90 MB total")
                                    }
                                    output.write(buffer, 0, count)
                                }
                                if (length == 0L) throw IOException("Empty image")
                            }
                        }
                    }
                }
                activity.runOnUiThread {
                    if (pending === reply) {
                        pending = null
                        reply.success(files.map { it.absolutePath })
                    } else {
                        files.forEach { it.delete() }
                    }
                }
            } catch (error: Exception) {
                files.forEach { it.delete() }
                activity.runOnUiThread {
                    if (pending === reply) {
                        pending = null
                        reply.error("photo_import", error.localizedMessage, null)
                    }
                }
            }
        }
        return true
    }

    fun dispose() {
        pending?.success(emptyList<String>())
        pending = null
        capture?.delete()
        capture = null
    }

    private companion object {
        const val REQUEST = 1002
        const val LIMIT = 9
        const val MAX_FILE_BYTES = 20L * 1024 * 1024
        const val MAX_TOTAL_BYTES = 90L * 1024 * 1024
    }
}
