package org.dhiksn.yomika

import android.os.Handler
import android.os.Looper
import android.webkit.CookieManager
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import org.dhiksn.yomika.parsers.core.Chapter
import org.dhiksn.yomika.parsers.core.ChapterPages
import org.dhiksn.yomika.parsers.core.Genre
import org.dhiksn.yomika.parsers.core.MangaDetails
import org.dhiksn.yomika.parsers.core.MangaItem
import org.dhiksn.yomika.parsers.core.MangaParser
import org.dhiksn.yomika.parsers.core.PagedResult
import org.dhiksn.yomika.parsers.core.ParserRegistry
import org.dhiksn.yomika.parsers.core.SourceInfo
import org.dhiksn.yomika.parsers.util.HttpBlockedException
import org.dhiksn.yomika.parsers.util.HttpClientConfig
import org.dhiksn.yomika.parsers.util.HttpVerificationRequiredException
import org.dhiksn.yomika.parsers.util.LuvyaaDescramble
import org.dhiksn.yomika.parsers.util.NotFoundException
import org.dhiksn.yomika.parsers.util.downloadBytes
import java.io.File
import java.security.MessageDigest
import java.util.concurrent.ConcurrentHashMap

/**
 * MethodChannel bridge connecting Flutter to the native Kotlin parsers module
 * (`:manga-parsers`). Sources registered in [ParserRegistry] are served natively
 * through this channel; other sources continue using the REST API in Dart.
 */
class MangaChannel(
    private val cacheDirProvider: () -> File? = { null },
) {
    companion object {
        const val CHANNEL = "org.dhiksn.yomika/manga"
    }

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val mainHandler = Handler(Looper.getMainLooper())
    private val descrambleLocks = ConcurrentHashMap<String, Any>()

    private fun replySuccess(result: MethodChannel.Result, value: Any?) {
        mainHandler.post { result.success(value) }
    }

    private fun replyError(
        result: MethodChannel.Result,
        code: String,
        message: String?,
        details: Any? = null,
    ) {
        mainHandler.post { result.error(code, message, details) }
    }

    private fun requireParser(call: MethodCall, result: MethodChannel.Result): MangaParser? {
        val sourceId = call.argument<String>("source")?.trim().orEmpty()
        if (sourceId.isEmpty()) {
            replyError(result, "INVALID_ARGUMENT", "Missing 'source' argument")
            return null
        }
        val parser = ParserRegistry.get(sourceId)
        if (parser == null) {
            replyError(result, "SOURCE_NOT_FOUND", "Parser not found for source: $sourceId")
            return null
        }
        return parser
    }

    private fun launchParserCall(
        sourceId: String,
        result: MethodChannel.Result,
        block: suspend () -> Any?,
    ) {
        scope.launch {
            try {
                replySuccess(result, block())
            } catch (e: NotFoundException) {
                replyError(result, "NOT_FOUND", e.message)
            } catch (e: HttpVerificationRequiredException) {
                val ua = e.requestHeaders.entries
                    .firstOrNull { it.key.equals("User-Agent", ignoreCase = true) }
                    ?.value
                    ?.takeIf { it.isNotBlank() }
                    ?: HttpClientConfig.effectiveDefaultUserAgent()
                val referer = e.requestHeaders.entries
                    .firstOrNull { it.key.equals("Referer", ignoreCase = true) }
                    ?.value
                val details: Map<String, Any?> = mapOf(
                    "url" to e.url,
                    "statusCode" to e.statusCode,
                    "reason" to e.reason,
                    "source" to sourceId,
                    "sourceName" to (ParserRegistry.get(sourceId)?.name ?: sourceId),
                    "userAgent" to ua,
                    "referer" to referer,
                    "requestHeaders" to e.requestHeaders,
                )
                replyError(
                    result,
                    "HTTP_VERIFICATION_REQUIRED",
                    "HTTP ${e.statusCode} verification required for ${e.url}",
                    details,
                )
            } catch (e: HttpBlockedException) {
                val details: Map<String, Any?> = mapOf(
                    "url" to e.url,
                    "statusCode" to e.statusCode,
                    "source" to sourceId,
                    "sourceName" to (ParserRegistry.get(sourceId)?.name ?: sourceId),
                )
                replyError(
                    result,
                    "HTTP_BLOCKED",
                    "HTTP ${e.statusCode} blocked for ${e.url}",
                    details,
                )
            } catch (e: Exception) {
                replyError(result, "PARSER_ERROR", e.message ?: e.javaClass.simpleName)
            }
        }
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getSources" -> {
                scope.launch {
                    try {
                        val list = ParserRegistry.listSources().map { it.toMap() }
                        replySuccess(result, list)
                    } catch (e: Exception) {
                        replyError(result, "PARSER_ERROR", e.message ?: e.javaClass.simpleName)
                    }
                }
            }

            "getPopular" -> {
                val parser = requireParser(call, result) ?: return
                val page = call.argument<Int>("page") ?: 1
                launchParserCall(parser.id, result) {
                    parser.getPopular(page).toMap()
                }
            }

            "getLatest" -> {
                val parser = requireParser(call, result) ?: return
                val page = call.argument<Int>("page") ?: 1
                val category = call.argument<String>("category") ?: "all"
                launchParserCall(parser.id, result) {
                    parser.getLatest(page, category).toMap()
                }
            }

            "search" -> {
                val parser = requireParser(call, result) ?: return
                val query = call.argument<String>("query") ?: ""
                val page = call.argument<Int>("page") ?: 1
                launchParserCall(parser.id, result) {
                    parser.search(query, page).toMap()
                }
            }

            "getList" -> {
                val parser = requireParser(call, result) ?: return
                val page = call.argument<Int>("page") ?: 1
                val sort = call.argument<String>("sort")
                val status = call.argument<String>("status")
                val genre = call.argument<String>("genre")
                val type = call.argument<String>("type")
                val category = call.argument<String>("category")
                launchParserCall(parser.id, result) {
                    parser.getList(
                        page = page,
                        sort = sort,
                        status = status,
                        genre = genre,
                        type = type,
                        category = category,
                    ).toMap()
                }
            }

            "getGenres" -> {
                val parser = requireParser(call, result) ?: return
                launchParserCall(parser.id, result) {
                    parser.getGenres().map { it.toMap() }
                }
            }

            "getByGenre" -> {
                val parser = requireParser(call, result) ?: return
                val genre = call.argument<String>("genre") ?: ""
                val page = call.argument<Int>("page") ?: 1
                launchParserCall(parser.id, result) {
                    parser.getByGenre(genre, page).toMap()
                }
            }

            "getTypes" -> {
                val parser = requireParser(call, result) ?: return
                launchParserCall(parser.id, result) {
                    parser.getTypes()
                }
            }

            "getByType" -> {
                val parser = requireParser(call, result) ?: return
                val type = call.argument<String>("type") ?: ""
                val page = call.argument<Int>("page") ?: 1
                launchParserCall(parser.id, result) {
                    parser.getByType(type, page).toMap()
                }
            }

            "getDetails" -> {
                val parser = requireParser(call, result) ?: return
                val slug = call.argument<String>("slug") ?: ""
                launchParserCall(parser.id, result) {
                    parser.getDetails(slug).toMap()
                }
            }

            "getPages" -> {
                val parser = requireParser(call, result) ?: return
                val slug = call.argument<String>("slug") ?: ""
                val chapter = call.argument<String>("chapter") ?: ""
                val server = when (val raw = call.argument<Any?>("server")) {
                    is Number -> raw.toInt()
                    is String -> raw.toIntOrNull() ?: 1
                    else -> 1
                }
                launchParserCall(parser.id, result) {
                    parser.getPages(slug, chapter, server).toMap()
                }
            }

            "setDohConfig" -> {
                val provider = call.argument<String>("provider")?.trim()?.lowercase().orEmpty()
                val customUrl = call.argument<String>("customUrl")?.trim()
                HttpClientConfig.dohProvider = if (provider.isEmpty()) "none" else provider
                HttpClientConfig.customDohUrl = if (customUrl.isNullOrEmpty()) null else customUrl
                HttpClientConfig.clearDnsCache()
                replySuccess(result, true)
            }

            "getDefaultUserAgent" -> {
                replySuccess(result, HttpClientConfig.effectiveDefaultUserAgent())
            }

            "setVerifiedUserAgent" -> {
                val url = call.argument<String>("url")?.trim().orEmpty()
                val userAgent = call.argument<String>("userAgent")?.trim().orEmpty()
                if (url.isEmpty() || userAgent.isEmpty()) {
                    replyError(result, "INVALID_ARGUMENT", "Missing 'url' or 'userAgent'")
                } else {
                    HttpClientConfig.setVerifiedUserAgent(url, userAgent)
                    replySuccess(result, true)
                }
            }

            "clearVerifiedUserAgent" -> {
                val url = call.argument<String>("url")?.trim().orEmpty()
                if (url.isEmpty()) {
                    replyError(result, "INVALID_ARGUMENT", "Missing 'url'")
                } else {
                    HttpClientConfig.clearVerifiedUserAgent(url)
                    replySuccess(result, true)
                }
            }

            "flushCookies" -> {
                runCatching { CookieManager.getInstance().flush() }
                replySuccess(result, true)
            }

            "getDescrambledImage" -> {
                val url = call.argument<String>("url")?.trim().orEmpty()
                val referer = call.argument<String>("referer")?.trim()
                val cacheRoot = cacheDirProvider()?.let { File(it, "descrambled_pages") }
                if (url.isEmpty() || cacheRoot == null) {
                    replyError(result, "INVALID_ARGUMENT", "Missing 'url' or cache directory")
                    return
                }
                scope.launch {
                    try {
                        val key = sha1(url)
                        val lock = descrambleLocks.getOrPut(key) { Any() }
                        val path = synchronized(lock) {
                            val outFile = File(cacheRoot, "$key.webp")
                            if (outFile.exists() && outFile.length() > 100L) {
                                return@synchronized outFile.absolutePath
                            }
                            if (!cacheRoot.exists()) cacheRoot.mkdirs()
                            val headers = mutableMapOf<String, String>()
                            if (!referer.isNullOrEmpty()) headers["Referer"] = referer
                            val rawBytes = downloadBytes(url, headers)
                            val finalBytes = LuvyaaDescramble.descrambleIfNeeded(url, rawBytes)
                            val tmpFile = File(cacheRoot, "$key.tmp")
                            tmpFile.writeBytes(finalBytes)
                            if (!tmpFile.renameTo(outFile)) {
                                outFile.writeBytes(finalBytes)
                                tmpFile.delete()
                            }
                            outFile.absolutePath
                        }
                        descrambleLocks.remove(key)
                        replySuccess(result, path)
                    } catch (e: Exception) {
                        replyError(result, "DESCRAMBLE_ERROR", e.message ?: e.javaClass.simpleName)
                    }
                }
            }

            else -> {
                result.notImplemented()
            }
        }
    }

    private fun sha1(value: String): String {
        val digest = MessageDigest.getInstance("SHA-1").digest(value.toByteArray())
        return digest.joinToString("") { "%02x".format(it) }
    }

    // ── Model Serialization Helpers ──────────────────────────────────────────

    private fun SourceInfo.toMap(): Map<String, Any?> = mapOf(
        "id" to id,
        "name" to name,
        "lang" to lang,
        "baseUrl" to baseUrl,
        "icon" to iconUrl,
        "isNsfw" to isNsfw,
        "sorts" to sorts.map { mapOf("id" to it.id, "name" to it.name) },
    )

    private fun Genre.toMap(): Map<String, Any?> = mapOf(
        "name" to name,
        "slug" to slug,
    )

    private fun MangaItem.toMap(): Map<String, Any?> = mapOf(
        "id" to id,
        "title" to title,
        "slug" to slug,
        "cover" to cover,
        "type" to type,
        "status" to status,
        "latestChapter" to latestChapter,
        "rating" to rating,
        "contentRating" to contentRating,
        "updatedAt" to updatedAt,
        "source" to source,
        "genres" to genres,
    )

    private fun Chapter.toMap(): Map<String, Any?> = mapOf(
        "id" to id,
        "slug" to slug,
        "chapter" to (chapterNumber?.let {
            if (it % 1f == 0f) it.toInt().toString() else it.toString()
        } ?: slug),
        "chapterNumber" to chapterNumber?.toDouble(),
        "title" to title,
        "date" to uploadDate,
        "uploadDate" to uploadDate,
    )

    private fun MangaDetails.toMap(): Map<String, Any?> = mapOf(
        "id" to (id ?: slug),
        "source" to source,
        "title" to title,
        "slug" to slug,
        "altTitle" to altTitle,
        "cover" to cover,
        "synopsis" to synopsis,
        "author" to author,
        "year" to year,
        "status" to status,
        "type" to type,
        "rating" to rating,
        "genres" to genres.map { it.toMap() },
        "totalChapters" to totalChapters,
        "chapters" to chapters.map { it.toMap() },
        "similar" to similar.map { it.toMap() },
        "series" to series.map { mapOf("title" to it.title, "slug" to it.slug) },
    )

    private fun ChapterPages.toMap(): Map<String, Any?> = mapOf(
        "source" to source,
        "title" to title,
        "manga" to slug,
        "slug" to slug,
        "chapter" to chapter,
        "totalPages" to totalPages,
        "pages" to pages.map { mapOf("page" to it.page, "url" to it.url) },
        "referer" to referer,
    )

    private fun PagedResult<MangaItem>.toMap(): Map<String, Any?> = mapOf(
        "source" to source,
        "page" to page,
        "hasNextPage" to hasNextPage,
        "data" to data.map { it.toMap() },
    )
}
