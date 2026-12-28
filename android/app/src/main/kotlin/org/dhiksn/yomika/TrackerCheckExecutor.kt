package org.dhiksn.yomika

import android.content.Context
import android.webkit.WebSettings
import kotlinx.coroutines.*
import okhttp3.Call
import okhttp3.Callback
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import org.dhiksn.yomika.parsers.core.ParserRegistry
import org.dhiksn.yomika.parsers.util.HttpClientConfig
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.net.URLEncoder
import java.util.concurrent.TimeUnit
import kotlin.coroutines.resume

object TrackerCheckExecutor {

    private const val CONFIG_FILE = "tracker_config.json"
    private const val PENDING_UPDATES_FILE = "pending_feed_updates.json"
    private const val PENDING_BASELINES_FILE = "pending_baselines.json"
    private const val ITEM_TIMEOUT_MS = 15_000L
    private const val API_BASE_URL = "https://manga.dhiksn.my.id/api"

    private val httpClient = OkHttpClient.Builder()
        .connectTimeout(12, TimeUnit.SECONDS)
        .readTimeout(15, TimeUnit.SECONDS)
        .callTimeout(ITEM_TIMEOUT_MS, TimeUnit.MILLISECONDS)
        .build()

    private suspend fun executeCancellable(request: Request): String? =
        suspendCancellableCoroutine { continuation ->
            val call = httpClient.newCall(request)
            continuation.invokeOnCancellation {
                try {
                    call.cancel()
                } catch (_: Exception) {}
            }
            call.enqueue(object : Callback {
                override fun onFailure(call: Call, e: IOException) {
                    if (continuation.isActive) {
                        continuation.resume(null)
                    }
                }

                override fun onResponse(call: Call, response: Response) {
                    val body = try {
                        response.use { res ->
                            if (res.isSuccessful) res.body?.string() else null
                        }
                    } catch (_: Exception) {
                        null
                    }
                    if (continuation.isActive) {
                        continuation.resume(body)
                    }
                }
            })
        }

    data class TrackerChapter(
        val title: String,
        val slug: String,
        val chapterNumber: Float?,
    )

    fun getConfigFile(context: Context): File = File(context.filesDir, CONFIG_FILE)
    fun getPendingUpdatesFile(context: Context): File = File(context.filesDir, PENDING_UPDATES_FILE)
    fun getPendingBaselinesFile(context: Context): File = File(context.filesDir, PENDING_BASELINES_FILE)

    data class CheckResult(
        val totalChecked: Int,
        val updatedMangaCount: Int,
        val totalNewChapters: Int,
        val pendingNotificationItems: List<TrackerNotificationManager.UpdateNotificationItem> = emptyList(),
    )

    suspend fun executeCheck(
        context: Context,
        isHistoryRefresh: Boolean = false,
        onItemProgress: ((current: Int, total: Int, title: String, slug: String, source: String, coverUrl: String?) -> Unit)? = null,
        onProgress: ((current: Int, total: Int, title: String) -> Unit)? = null,
    ): CheckResult = withContext(Dispatchers.IO) {
        val configFile = getConfigFile(context)
        if (!configFile.exists()) {
            return@withContext CheckResult(0, 0, 0)
        }

        val configJson = try {
            JSONObject(configFile.readText(Charsets.UTF_8))
        } catch (_: Exception) {
            return@withContext CheckResult(0, 0, 0)
        }

        val isEnabled = configJson.optBoolean("enabled", true)
        if (!isEnabled) {
            return@withContext CheckResult(0, 0, 0)
        }

        val itemsArray = configJson.optJSONArray("items") ?: JSONArray()
        val totalItems = itemsArray.length()
        if (totalItems == 0) {
            return@withContext CheckResult(0, 0, 0)
        }

        val notificationManager = TrackerNotificationManager(context)
        var updatedMangaCount = 0
        var totalNewChapters = 0
        val updatedTitles = mutableListOf<String>()
        val newUpdatesJson = mutableListOf<JSONObject>()
        val pendingNotificationItems = mutableListOf<TrackerNotificationManager.UpdateNotificationItem>()

        for (i in 0 until totalItems) {
            if (!coroutineContext.isActive) break

            val itemObj = itemsArray.getJSONObject(i)
            val slug = itemObj.optString("slug")
            val source = itemObj.optString("source")
            val title = itemObj.optString("title", slug)
            val currentNumber = i + 1

            val cover = itemObj.optString("cover").takeIf { it.isNotBlank() }

            // Notify progress sequentially so comic order strictly matches display
            onItemProgress?.invoke(currentNumber, totalItems, title, slug, source, cover)
            onProgress?.invoke(currentNumber, totalItems, title)
            val prevLastSlug = itemObj.optString("lastChapterSlug", "").trim()
            val prevTotal = itemObj.optInt("totalChapters", 0)
            val percent = itemObj.optDouble("percent", 0.0)
            val isCompleted = itemObj.optBoolean("isCompleted", percent >= 0.99)
            val modeId = itemObj.optString("modeId", "normal")
            val modeName = itemObj.optString("modeName", "Normal")

            val readChapterSlugs = itemObj.optJSONArray("readChapterSlugs")?.let { arr ->
                val set = mutableSetOf<String>()
                for (idx in 0 until arr.length()) set.add(arr.getString(idx).trim())
                set
            } ?: emptySet()
            val lastReadSlug = itemObj.optString("lastReadSlug", "").trim()

            val feedChapterSlugs = itemObj.optJSONArray("feedChapterSlugs")?.let { arr ->
                val set = mutableSetOf<String>()
                for (idx in 0 until arr.length()) set.add(arr.getString(idx).trim())
                set
            } ?: emptySet()

            try {
                if (source.isBlank() || slug.isBlank()) continue

                val cleanSlug = slug.trim().trim('/').removePrefix("manga/").trim('/')
                val parser = ParserRegistry.get(source)

                val detailsCover: String?
                val rawChapters: List<TrackerChapter>

                if (parser != null) {
                    runCatching {
                        HttpClientConfig.init(context)
                    }
                    if (HttpClientConfig.defaultUserAgent.isNullOrBlank()) {
                        runCatching {
                            val ua = WebSettings.getDefaultUserAgent(context)
                            if (!ua.isNullOrBlank()) {
                                HttpClientConfig.defaultUserAgent = ua
                            }
                        }
                    }
                    val details = withTimeoutOrNull(ITEM_TIMEOUT_MS) {
                        parser.getDetails(cleanSlug)
                    }
                    if (details == null) {
                        android.util.Log.w("TrackerCheckExecutor", "Failed or timeout fetching $slug ($source) via parser")
                        continue
                    }
                    detailsCover = details.cover?.takeIf { it.isNotBlank() }
                    rawChapters = details.chapters.map { ch ->
                        val parsedNum = ch.chapterNumber
                            ?: Regex("""\d+(\.\d+)?""").find(ch.title)?.value?.toFloatOrNull()
                        TrackerChapter(ch.title, ch.slug, parsedNum)
                    }
                } else {
                    val encodedSlug = URLEncoder.encode(cleanSlug, "UTF-8")
                    val requestUrl = "$API_BASE_URL/sources/$source/manga/$encodedSlug"

                    val request = Request.Builder()
                        .url(requestUrl)
                        .header("User-Agent", "MangaReader/1.3.5")
                        .header("Accept", "application/json")
                        .build()

                    val responseBodyStr = withTimeoutOrNull(ITEM_TIMEOUT_MS) {
                        executeCancellable(request)
                    }

                    if (responseBodyStr.isNullOrBlank()) {
                        android.util.Log.w("TrackerCheckExecutor", "Failed or timeout fetching $slug ($source)")
                        continue
                    }

                    val resJson = JSONObject(responseBodyStr)
                    val dataObj = resJson.optJSONObject("data") ?: continue
                    detailsCover = dataObj.optString("cover").takeIf { it.isNotBlank() }
                    val chaptersArr = dataObj.optJSONArray("chapters") ?: JSONArray()

                    val parsedList = mutableListOf<TrackerChapter>()
                    for (ci in 0 until chaptersArr.length()) {
                        val chObj = chaptersArr.getJSONObject(ci)
                        val chTitle = chObj.optString("title", "")
                        val chSlug = chObj.optString("slug", chObj.optString("chapter", ""))
                        val rawNumStr = chObj.optString("chapter", "")
                        val parsedNum = rawNumStr.toFloatOrNull()
                            ?: Regex("""\d+(\.\d+)?""").find(chTitle)?.value?.toFloatOrNull()
                        parsedList.add(TrackerChapter(chTitle, chSlug, parsedNum))
                    }
                    rawChapters = parsedList
                }

                if (rawChapters.isNotEmpty()) {
                    val sortedChapters = sortChaptersChronologically(rawChapters)
                    val currentTotal = sortedChapters.size
                    val latestChapter = sortedChapters.last()
                    val latestSlug = latestChapter.slug

                    fun normalizeSlug(s: String): String {
                        return s.trim().trim('/').split('/').lastOrNull()?.trim() ?: s.trim()
                    }

                    fun fnv1aHash(s: String): String {
                        val clean = s.trim().trim('/').split('/').lastOrNull()?.trim()?.lowercase() ?: s.trim().lowercase()
                        var hash = java.lang.Long.parseUnsignedLong("cbf29ce484222325", 16).toULong()
                        val prime = java.lang.Long.parseUnsignedLong("100000001b3", 16).toULong()
                        val maxMask = 0x7FFFFFFFFFFFFFFFL.toULong()
                        val target = if (clean.isNotEmpty()) clean else s.lowercase()
                        for (b in target.toByteArray(Charsets.UTF_8)) {
                            val bVal = b.toUByte().toULong()
                            hash = hash xor bVal
                            hash = (hash * prime) and maxMask
                        }
                        return (hash % maxMask).toString()
                    }

                    fun isChapterRead(ch: TrackerChapter): Boolean {
                        val chIndex = sortedChapters.indexOf(ch)
                        if (isCompleted) {
                            if (prevTotal > 0 && (chIndex in 0 until prevTotal)) {
                                return true
                            }
                        }

                        val norm = normalizeSlug(ch.slug)
                        val chHash = fnv1aHash(ch.slug)
                        val numStr = ch.chapterNumber?.let { if (it % 1.0f == 0.0f) it.toInt().toString() else it.toString() }

                        if (lastReadSlug.isNotBlank()) {
                            val normLast = normalizeSlug(lastReadSlug)
                            if (normLast == norm || ch.slug == lastReadSlug || lastReadSlug == chHash) {
                                return true
                            }
                            if (numStr != null && (normLast == numStr || normLast == "chapter-$numStr" || normLast == "ch-$numStr" || normLast == "bab-$numStr")) {
                                return true
                            }
                        }
                        return readChapterSlugs.any { r ->
                            val normR = normalizeSlug(r)
                            normR == norm || r == ch.slug || r == chHash ||
                            (numStr != null && (normR == numStr || normR == "chapter-$numStr" || normR == "ch-$numStr" || normR == "bab-$numStr"))
                        }
                    }

                    // Determine candidate new/unread chapters
                    val candidateChapters = mutableListOf<TrackerChapter>()
                    val hasBaseline = prevLastSlug.isNotBlank() || prevTotal > 0

                    if (isHistoryRefresh) {
                        // Refresh riwayat: tetap cek meskipun progres sebelumnya 100% / centang,
                        // karena source bisa saja merilis bab baru setelah user selesai membaca.
                        val lastReadIdx = if (lastReadSlug.isNotBlank()) {
                            val normLast = normalizeSlug(lastReadSlug)
                            sortedChapters.indexOfFirst { ch ->
                                val norm = normalizeSlug(ch.slug)
                                val chHash = fnv1aHash(ch.slug)
                                val numStr = ch.chapterNumber?.let { if (it % 1.0f == 0.0f) it.toInt().toString() else it.toString() }
                                normLast == norm || ch.slug == lastReadSlug || lastReadSlug == chHash ||
                                    (numStr != null && (normLast == numStr || normLast == "chapter-$numStr" || normLast == "ch-$numStr" || normLast == "bab-$numStr"))
                            }
                        } else -1

                        val highestReadIdx = if (lastReadIdx >= 0) {
                            lastReadIdx
                        } else {
                            sortedChapters.indexOfLast { isChapterRead(it) }
                        }

                        if (highestReadIdx >= 0 && highestReadIdx < currentTotal - 1) {
                            candidateChapters.addAll(sortedChapters.subList(highestReadIdx + 1, currentTotal))
                        } else if (prevTotal > 0 && currentTotal > prevTotal) {
                            candidateChapters.addAll(sortedChapters.takeLast(currentTotal - prevTotal))
                        } else if (highestReadIdx < 0 && percent > 0.0 && percent < 0.999 && currentTotal > 1) {
                            val approxReadCount = (percent * currentTotal).toInt().coerceIn(1, currentTotal - 1)
                            candidateChapters.addAll(sortedChapters.subList(approxReadCount, currentTotal))
                        }

                        val unreadNewChapters = candidateChapters.distinctBy { normalizeSlug(it.slug) }.filter { ch ->
                            !isChapterRead(ch) && !feedChapterSlugs.any { normalizeSlug(it) == normalizeSlug(ch.slug) }
                        }

                        if (unreadNewChapters.isNotEmpty()) {
                            updatedMangaCount++
                            val newChTitles = unreadNewChapters.map { it.title }
                            val newChSlugs = unreadNewChapters.map { it.slug }
                            totalNewChapters += unreadNewChapters.size

                            val notifTitle = if (modeId == "normal" || modeName.equals("Normal", ignoreCase = true)) {
                                title
                            } else {
                                "[$modeName] $title"
                            }
                            updatedTitles.add(notifTitle)

                            val createdAt = System.currentTimeMillis()

                            pendingNotificationItems.add(
                                TrackerNotificationManager.UpdateNotificationItem(
                                    title = notifTitle,
                                    newChaptersCount = unreadNewChapters.size,
                                    chapters = newChTitles,
                                    slug = slug,
                                    source = source,
                                    coverUrl = cover ?: detailsCover,
                                    timestamp = createdAt,
                                    modeId = modeId,
                                )
                            )

                            val updateEntry = JSONObject().apply {
                                put("id", "${modeId}_${slug}_$createdAt")
                                put("mangaSlug", slug)
                                put("mangaTitle", title)
                                put("mangaCover", cover ?: detailsCover)
                                put("mangaSource", source)
                                put("newChaptersCount", unreadNewChapters.size)
                                put("newChapters", JSONArray(newChTitles))
                                put("newChapterSlugs", JSONArray(newChSlugs))
                                put("createdAt", createdAt)
                                put("isNew", true)
                                put("modeId", modeId)
                                put("modeName", modeName)
                            }
                            newUpdatesJson.add(updateEntry)
                        }

                        itemObj.put("lastChapterSlug", latestSlug)
                        itemObj.put("totalChapters", sortedChapters.size)
                    } else if (!hasBaseline) {
                        // First check of a brand new manga with 0 baseline: establish baseline silently without notifying
                        itemObj.put("lastChapterSlug", latestSlug)
                        itemObj.put("totalChapters", currentTotal)
                    } else {
                        // If prevTotal is known and current total hasn't grown, no new chapters published by source!
                        if (prevTotal > 0 && currentTotal <= prevTotal) {
                            // Count has not increased: no candidate new chapters
                        } else {
                            val prevIndex = if (prevLastSlug.isNotBlank()) {
                                sortedChapters.indexOfFirst {
                                    val norm = normalizeSlug(it.slug)
                                    norm == normalizeSlug(prevLastSlug) || fnv1aHash(it.slug) == prevLastSlug || it.slug == prevLastSlug
                                }
                            } else -1

                            if (prevIndex != -1 && prevIndex < currentTotal - 1) {
                                // Regular check: chapters added after previous tracked baseline
                                candidateChapters.addAll(sortedChapters.subList(prevIndex + 1, currentTotal))
                            } else if (prevTotal > 0 && currentTotal > prevTotal) {
                                val diff = currentTotal - prevTotal
                                candidateChapters.addAll(sortedChapters.takeLast(diff))
                            } else if (prevLastSlug.isNotBlank() && normalizeSlug(latestSlug) != normalizeSlug(prevLastSlug) && fnv1aHash(latestSlug) != prevLastSlug) {
                                candidateChapters.add(latestChapter)
                            }
                        }

                        // Filter out chapters that the user has already read OR are already present in the feed
                        val unreadNewChapters = candidateChapters.distinctBy { normalizeSlug(it.slug) }.filter { ch ->
                            !isChapterRead(ch) && !feedChapterSlugs.any { normalizeSlug(it) == normalizeSlug(ch.slug) }
                        }

                        if (unreadNewChapters.isNotEmpty()) {
                            updatedMangaCount++
                            val newChTitles = unreadNewChapters.map { it.title }
                            val newChSlugs = unreadNewChapters.map { it.slug }
                            totalNewChapters += unreadNewChapters.size

                            val notifTitle = if (modeId == "normal" || modeName.equals("Normal", ignoreCase = true)) {
                                title
                            } else {
                                "[$modeName] $title"
                            }
                            updatedTitles.add(notifTitle)

                            val createdAt = System.currentTimeMillis()

                            // Queue notification item to be posted in batch once checking completes
                            pendingNotificationItems.add(
                                TrackerNotificationManager.UpdateNotificationItem(
                                    title = notifTitle,
                                    newChaptersCount = unreadNewChapters.size,
                                    chapters = newChTitles,
                                    slug = slug,
                                    source = source,
                                    coverUrl = cover ?: detailsCover,
                                    timestamp = createdAt,
                                    modeId = modeId,
                                )
                            )

                            // Queue pending update for Flutter to import on launch
                            val updateEntry = JSONObject().apply {
                                put("id", "${modeId}_${slug}_$createdAt")
                                put("mangaSlug", slug)
                                put("mangaTitle", title)
                                put("mangaCover", cover ?: detailsCover)
                                put("mangaSource", source)
                                put("newChaptersCount", unreadNewChapters.size)
                                put("newChapters", JSONArray(newChTitles))
                                put("newChapterSlugs", JSONArray(newChSlugs))
                                put("createdAt", createdAt)
                                put("isNew", true)
                                put("modeId", modeId)
                                put("modeName", modeName)
                            }
                            newUpdatesJson.add(updateEntry)
                        }

                        // Always advance baseline so subsequent checks won't repeat notifications
                        itemObj.put("lastChapterSlug", latestSlug)
                        itemObj.put("totalChapters", sortedChapters.size)
                    }
                }
            } catch (e: Exception) {
                android.util.Log.e("TrackerCheckExecutor", "Failed checking $slug ($source): ${e.message}")
            }
        }

        // Save updated baseline back to tracker_config.json
        try {
            configFile.writeText(configJson.toString(2), Charsets.UTF_8)
        } catch (e: Exception) {
            android.util.Log.e("TrackerCheckExecutor", "Failed saving updated config: ${e.message}")
        }

        // Save pending baselines so Flutter can sync them back to LocalStorage
        try {
            val baselinesFile = getPendingBaselinesFile(context)
            val baselinesArray = JSONArray()
            for (i in 0 until totalItems) {
                val itemObj = itemsArray.getJSONObject(i)
                val mSlug = itemObj.optString("slug")
                val mModeId = itemObj.optString("modeId", "normal")
                val mLastSlug = itemObj.optString("lastChapterSlug")
                val mTotal = itemObj.optInt("totalChapters", 0)
                if (mSlug.isNotBlank() && mLastSlug.isNotBlank()) {
                    baselinesArray.put(JSONObject().apply {
                        put("slug", mSlug)
                        put("modeId", mModeId)
                        put("lastChapterSlug", mLastSlug)
                        put("totalChapters", mTotal)
                    })
                }
            }
            baselinesFile.writeText(baselinesArray.toString(2), Charsets.UTF_8)
        } catch (e: Exception) {
            android.util.Log.e("TrackerCheckExecutor", "Failed saving pending baselines: ${e.message}")
        }

        // Save pending feed updates
        if (newUpdatesJson.isNotEmpty()) {
            try {
                val pendingFile = getPendingUpdatesFile(context)
                val existingPending = if (pendingFile.exists()) {
                    try {
                        JSONArray(pendingFile.readText(Charsets.UTF_8))
                    } catch (_: Exception) {
                        JSONArray()
                    }
                } else {
                    JSONArray()
                }

                for (update in newUpdatesJson) {
                    existingPending.put(update)
                }
                pendingFile.writeText(existingPending.toString(2), Charsets.UTF_8)
            } catch (e: Exception) {
                android.util.Log.e("TrackerCheckExecutor", "Failed saving pending updates: ${e.message}")
            }
        }

        // Cancel progress notification so the progress bar disappears cleanly
        try {
            notificationManager.cancelProgressNotification()
        } catch (_: Exception) {}

        return@withContext CheckResult(
            totalChecked = totalItems,
            updatedMangaCount = updatedMangaCount,
            totalNewChapters = totalNewChapters,
            pendingNotificationItems = pendingNotificationItems,
        )
    }

    private fun sortChaptersChronologically(chapters: List<TrackerChapter>): List<TrackerChapter> {
        if (chapters.size <= 1) return chapters
        val firstNum = chapters.firstOrNull { it.chapterNumber != null }?.chapterNumber
        val lastNum = chapters.lastOrNull { it.chapterNumber != null }?.chapterNumber
        if (firstNum != null && lastNum != null && firstNum > lastNum) {
            return chapters.reversed()
        }
        return chapters
    }
}
