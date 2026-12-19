package vn.aevor.aevor

import android.content.Context
import android.net.Uri
import android.provider.OpenableColumns
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.InputStream
import java.util.concurrent.Executors

// Only one file is opened at a time. URI grants come from ACTION_OPEN_DOCUMENT.
object UploadSource {
    private val worker = Executors.newSingleThreadExecutor()
    private var input: InputStream? = null

    fun handle(ctx: Context, call: MethodCall, result: MethodChannel.Result) {
        worker.execute {
            try {
                when (call.method) {
                    "sourceOpen" -> {
                        input?.close()
                        input = null
                        val uri = Uri.parse(call.arguments as String)
                        require(uri.scheme == "content")
                        val resolver = ctx.contentResolver
                        val columns = arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE)
                        val info = requireNotNull(resolver.query(uri, columns, null, null, null)).use {
                            check(it.moveToFirst() && !it.isNull(0) && !it.isNull(1))
                            val size = it.getLong(1)
                            require(size >= 0)
                            mapOf("name" to it.getString(0), "size" to size)
                        }
                        input = requireNotNull(resolver.openInputStream(uri))
                        result.success(info)
                    }
                    "sourceRead" -> {
                        val bytes = ByteArray(1024 * 1024)
                        val stream = requireNotNull(input)
                        var count = 0
                        while (count < bytes.size) {
                            val n = stream.read(bytes, count, bytes.size - count)
                            if (n < 0) break
                            check(n > 0)
                            count += n
                        }
                        result.success(if (count == bytes.size) bytes else bytes.copyOf(count))
                    }
                    "sourceClose" -> {
                        input?.close()
                        input = null
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("SOURCE_UNAVAILABLE", e.javaClass.simpleName, null)
            }
        }
    }
}
