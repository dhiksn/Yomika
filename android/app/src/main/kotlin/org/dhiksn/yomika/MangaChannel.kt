package org.dhiksn.yomika

import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * MethodChannel bridge for legacy or native image utility calls.
 * All manga parsing has been migrated to REST API client in Dart.
 */
class MangaChannel(
    private val cacheDirProvider: () -> File? = { null },
) {
    companion object {
        const val CHANNEL = "org.dhiksn.yomika/manga"
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getPageSlices" -> {
                // Slicing handled natively or falling back to Flutter image rendering
                result.success(null)
            }
            "clearPageSliceCache" -> {
                result.success(null)
            }
            "setDohConfig" -> {
                result.success(true)
            }
            else -> {
                result.notImplemented()
            }
        }
    }
}
