package com.bayaan.nativeapp.media

import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiRawAyahTiming
import com.bayaan.core.ffi.FfiSurahTimingMapping
import com.bayaan.core.ffi.FfiTimingNumberingMode
import com.bayaan.nativeapp.core.MushafPlaybackError
import com.bayaan.nativeapp.core.RepeatStudioUiState
import com.bayaan.nativeapp.core.TimingLoadStatus
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.ReciterRewayah
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.uploadId
import com.bayaan.nativeapp.media.BayaanPlaybackController.Companion.SET_CLASS_VOTE_TIMEOUT_MS
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.guava.await
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.yield

/**
 * [track] with the file or address to play it from now. Queues live long, and a surah can be
 * downloaded, or its download removed, after its queue was built (`trackUrl.ts`). A remote address
 * is never replaced by another one: that could be another recording.
 */
internal suspend fun BayaanPlaybackController.trackForLoad(track: AudioTrack): AudioTrack =
    chooseFileOrAddress(track).also { lastLoadedQueueTrack = it }

internal suspend fun BayaanPlaybackController.chooseFileOrAddress(track: AudioTrack): AudioTrack {
    val surah = track.surah ?: return track
    val reciterId = track.reciterId?.takeIf { it.isNotBlank() } ?: return track
    if (track.uploadId != null) return track
    if (track.source != AudioSourceKind.MAIN && track.source != AudioSourceKind.MUSHAF) return track
    val isRemote = BayaanAudioUrlResolver.isHttpUrl(track.url.trim())
    // Same rule as verse-by-verse playback: the timings fit only the replaced recording.
    val streamsOnly = track.source == AudioSourceKind.MUSHAF &&
        BayaanAudioUrlResolver.hasCacheBustingQuery(track.url)
    return runSuspendCatching {
        val localPath = if (streamsOnly) {
            null
        } else {
            repository.resolveLocalSurahPath(reciterId, track.rewayahId, surah)
        }
        when {
            localPath != null -> track.copy(localPath = localPath)
            isRemote -> track.copy(localPath = null)
            else -> {
                val fresh = repository.buildSurahTrack(surah, reciterId, track.rewayahId)
                val isSameRecording = track.rewayahId.isNullOrBlank() || fresh.rewayahId == track.rewayahId
                if (isSameRecording && BayaanAudioUrlResolver.isHttpUrl(fresh.url)) {
                    track.copy(url = fresh.url, localPath = null)
                } else {
                    track
                }
            }
        }
    }.getOrDefault(track)
}

internal fun BayaanPlaybackController.loadTimestampsForTrack(track: AudioTrack) {
    if (track.source == AudioSourceKind.MAIN && track.surah != null) {
        val rewayatId = track.rewayahId ?: track.reciterId
        if (!rewayatId.isNullOrBlank()) {
            // Pass null reciterRewayahName so Rust TimingNumberingService resolves authoritatively
            // via ReciterCatalog + RewayahMemory without being poisoned by track.subtitle (R1-BLOCKER-2).
            scope.launch {
                loadLiveTimestamps(
                    rewayatId = rewayatId,
                    surah = track.surah,
                    reciterRewayahName = null,
                    mushafRewayah = streamRewayah(track) ?: RewayahId.HAFS,
                    reciterId = track.reciterId,
                )
            }
        }
    }
}

internal suspend fun BayaanPlaybackController.fetchAndProvideMushafTimestamps(
    rewayatId: String,
    surah: Int,
    cdnUrl: String,
) {
    val localStatus = repository.timestampsLocalSurahStatus(rewayatId, surah)
    val localRaw = if (localStatus.isCached) {
        repository.timestampsRawForSurah(rewayatId, surah)
    } else {
        emptyList()
    }
    if (localRaw.isNotEmpty() && localStatus.isFresh) {
        // Local timestamps_v5.db became fresh concurrently: still provide payload into
        // MushafPlaybackController so Rust transitions out of LOADING (R1-MAJOR-2).
        provideLocalRawTimestampsToMushaf(rewayatId = rewayatId, surah = surah, raw = localRaw)
        return
    }

    val fetcher = timestampsCdnFetcher
    if (fetcher == null) {
        if (localRaw.isNotEmpty()) {
            provideLocalRawTimestampsToMushaf(rewayatId = rewayatId, surah = surah, raw = localRaw)
            return
        }
        // Yield once so callers that inject applyCdnTimestampsJson synchronously can cancel
        // this fetch cleanly, then fail out of LOADING per #503 Invariant 5 (R1-MAJOR-2).
        yield()
        failMushafTimestampsLoadIfStillWaiting(
            rewayatId = rewayatId,
            surah = surah,
            reason = "Couldn't load the verse timings. Download service unavailable.",
        )
        return
    }

    val json = try {
        fetcher.fetchJson(cdnUrl)
    } catch (cancel: CancellationException) {
        throw cancel
    } catch (err: Throwable) {
        if (localRaw.isNotEmpty()) {
            provideLocalRawTimestampsToMushaf(rewayatId = rewayatId, surah = surah, raw = localRaw)
            return
        }
        failMushafTimestampsLoadIfStillWaiting(
            rewayatId = rewayatId,
            surah = surah,
            reason = err.localizedMessage ?: "Couldn't load the verse timings.",
        )
        return
    }

    if (json.isNullOrBlank()) {
        if (localRaw.isNotEmpty()) {
            provideLocalRawTimestampsToMushaf(rewayatId = rewayatId, surah = surah, raw = localRaw)
            return
        }
        failMushafTimestampsLoadIfStillWaiting(
            rewayatId = rewayatId,
            surah = surah,
            reason = "Couldn't load the verse timings for surah $surah.",
        )
        return
    }

    try {
        ingestCdnTimestampsJson(
            rewayatId = rewayatId,
            surah = surah,
            json = json,
            reciterRewayahName = lastLoadedMushafReciterRewayahName,
            mushafRewayah = unitRewayah(),
            cancelPendingMushafFetch = false,
        )
    } catch (cancel: CancellationException) {
        throw cancel
    } catch (err: Throwable) {
        if (localRaw.isNotEmpty()) {
            provideLocalRawTimestampsToMushaf(rewayatId = rewayatId, surah = surah, raw = localRaw)
            return
        }
        failMushafTimestampsLoadIfStillWaiting(
            rewayatId = rewayatId,
            surah = surah,
            reason = err.localizedMessage ?: "Couldn't parse the verse timings for surah $surah.",
        )
    }
}

internal suspend fun BayaanPlaybackController.provideLocalRawTimestampsToMushaf(
    rewayatId: String,
    surah: Int,
    raw: List<FfiRawAyahTiming>,
) {
    try {
        val localJson = serializeRawTimingsToJson(raw)
        transitionMutex.withLock {
            if (mushafWantsTimestamps(rewayatId, surah)) {
                feedMushafPlayer {
                    repository.mushafPlayerProvideTimestampsJson(
                        rewayatId = rewayatId,
                        surah = surah,
                        json = localJson,
                    )
                }
            }
        }
    } catch (cancel: CancellationException) {
        throw cancel
    } catch (err: Throwable) {
        failMushafTimestampsLoadIfStillWaiting(
            rewayatId = rewayatId,
            surah = surah,
            reason = err.localizedMessage ?: "Couldn't apply cached verse timings for surah $surah.",
        )
        return
    }
    val mapping = repository.timingResolveLocalSurahNumbering(
        rewayatId = rewayatId,
        surah = surah,
        reciterRewayahName = lastLoadedMushafReciterRewayahName,
        mushafRewayah = unitRewayah(),
    )
    if (mapping != null) {
        applyResolvedSurahMapping(
            rewayatId = rewayatId,
            surah = surah,
            reciterRewayahName = lastLoadedMushafReciterRewayahName,
            mushafRewayah = unitRewayah(),
            mapping = mapping,
            rawTimings = raw,
        )
    }
}

internal suspend fun BayaanPlaybackController.failMushafTimestampsLoadIfStillWaiting(
    rewayatId: String,
    surah: Int,
    reason: String,
) = transitionMutex.withLock {
    val state = _uiState.value
    val mushaf = state.mushafState
    if (state.activeChannel == FfiAudioChannel.MUSHAF &&
        mushaf?.active == true &&
        mushaf.rewayatId == rewayatId &&
        mushaf.currentSurah.toInt() == surah &&
        !mushaf.hasTimestamps
    ) {
        val hasTimings = isTimedSurah(mushaf.reciterId, rewayatId, surah)
        val failed = repository.mushafPlayerOnLoadFailed(reason)
        applyUnifiedTransition(transition = failed, owned = true, refreshQueue = true)
        // With older timings stored, Rust plays on with those.
        if (failed.mushafState.active) return@withLock
        showMushafPlaybackError(
            if (hasTimings) {
                MushafPlaybackError.TIMESTAMPS_LOAD_FAILED
            } else {
                MushafPlaybackError.TIMESTAMPS_UNAVAILABLE
            },
        )
    }
}

/** Whether the catalogue lists verse timings for [surah]; `true` for a stream it does not know. */
internal suspend fun BayaanPlaybackController.isTimedSurah(reciterId: String?, rewayatId: String, surah: Int): Boolean {
    val stream = catalogueStream(reciterId, rewayatId) ?: return true
    return stream.hasTimestamps && stream.coversTimings(surah)
}

internal suspend fun BayaanPlaybackController.catalogueStream(reciterId: String?, rewayatId: String): ReciterRewayah? =
    runSuspendCatching { reciterId?.let { repository.getReciter(it) } }.getOrNull()
        ?.rewayat
        ?.firstOrNull { it.id == rewayatId }

internal fun BayaanPlaybackController.serializeRawTimingsToJson(raw: List<FfiRawAyahTiming>): String =
    raw.joinToString(separator = ",", prefix = "[", postfix = "]") { entry ->
        """{"surahNumber":${entry.surah},"ayah":${entry.ayah},"timestamp_from":${entry.timestampFromMs},"timestamp_to":${entry.timestampToMs}}"""
    }

internal suspend fun BayaanPlaybackController.applyResolvedSurahMapping(
    rewayatId: String,
    surah: Int,
    reciterRewayahName: String?,
    mushafRewayah: RewayahId,
    mapping: FfiSurahTimingMapping,
    rawTimings: List<FfiRawAyahTiming>,
) {
    transitionMutex.withLock {
        attachSurahMappingLocked(rewayatId, surah, reciterRewayahName, mapping, rawTimings)
    }

    // If Rust needs discriminating cross-surah vote samples, start non-blocking 5,000 ms vote
    // with post-timeout background completion.
    if (mapping.needsSetClass) {
        val missingSurahs = repository.timingMissingSampleSurahs(rewayatId, reciterRewayahName)
        if (missingSurahs.isEmpty()) {
            repository.timingCompleteSetVote(rewayatId, reciterRewayahName, timedOut = false)
            reResolveActiveSurahAfterVote(rewayatId, reciterRewayahName, mushafRewayah)
        } else {
            val urls = missingSurahs.map { sampleSurah ->
                repository.buildTimestampsCdnUrl(rewayatId, sampleSurah)
            }
            scope.launch {
                fetchTimingVoteSamplesWithBackgroundCompletion(
                    rewayatId = rewayatId,
                    reciterRewayahName = reciterRewayahName,
                    sampleSurahs = missingSurahs,
                    cdnUrls = urls,
                    forMushaf = false,
                )
            }
        }
    }
}

internal suspend fun BayaanPlaybackController.attachSurahMappingLocked(
    rewayatId: String,
    surah: Int,
    reciterRewayahName: String?,
    mapping: FfiSurahTimingMapping,
    rawTimings: List<FfiRawAyahTiming>,
) {
    val current = _uiState.value
    if (current.recitedSurah() == surah && current.recitedRewayatId() == rewayatId) {
        currentSurahMapping = mapping
        if (!reciterRewayahName.isNullOrBlank()) {
            activeReciterRewayahName = reciterRewayahName
        }
        val followAlongAvailable = mapping.entries.isNotEmpty() &&
            mapping.mode != FfiTimingNumberingMode.DISABLED
        _uiState.update { state ->
            state.copy(
                timingNumberingMode = mapping.mode,
                isFollowAlongAvailable = followAlongAvailable,
            )
        }
        refreshFollowAlongAtPosition(livePositionMs(current))
    }

    if (rawTimings.isNotEmpty()) {
        val key = "$rewayatId:$surah"
        failedTimingLoads.remove(key)
        // Until the vote is over, unknown numbering is not yet a failure.
        val awaitsVote = mapping.needsSetClass && mapping.mode == FfiTimingNumberingMode.DISABLED
        setTimingStatus(key, if (awaitsVote) TimingLoadStatus.LOADING else TimingLoadStatus.READY)
    }

    // Attach timings to Repeat Studio if active on this surah (executes deferred fromAyah > 1 seek).
    if (rawTimings.isNotEmpty()) {
        attachRepeatStudioTimingsIfActive(
            surah = surah,
            rewayatId = rewayatId,
            reciterRewayahName = reciterRewayahName,
            rawTimings = rawTimings,
        )
    }
}

/**
 * Parallel discriminating sample-surah downloader with non-blocking `SET_CLASS_VOTE_TIMEOUT_MS`
 * (`5_000L` ms) foreground race AND post-timeout background vote completion (`MAJOR-1`).
 *
 * Never uses `withTimeout` so slow networks finish caching into `timestamps_v5.db` in the
 * background and upgrade the rewayat's timing set class once all sample surahs settle.
 */
internal suspend fun BayaanPlaybackController.fetchTimingVoteSamplesWithBackgroundCompletion(
    rewayatId: String,
    reciterRewayahName: String?,
    sampleSurahs: List<Int>,
    cdnUrls: List<String>,
    forMushaf: Boolean,
) {
    if (rewayatId.isBlank() || sampleSurahs.isEmpty()) return
    if (!inFlightTimingVotes.add(rewayatId)) {
        // The running vote answers the Mushaf player too, but may take longer than a start can wait.
        if (forMushaf) {
            delay(timingVoteTimeoutMs)
            completeMushafTimingVote(rewayatId = rewayatId, timedOut = true, onlyIfWaiting = true)
        }
        return
    }

    val fetcher = timestampsCdnFetcher
    if (fetcher == null) {
        inFlightTimingVotes.remove(rewayatId)
        completeTimingVoteForeground(
            rewayatId = rewayatId,
            reciterRewayahName = reciterRewayahName,
            timedOut = true,
        )
        return
    }

    val raceResult = CompletableDeferred<Boolean>()
    val timeoutJob = scope.launch {
        delay(timingVoteTimeoutMs)
        raceResult.complete(false)
    }

    // Launch background download job that survives timeout and upgrades the vote on completion.
    scope.launch {
        try {
            val pairs = sampleSurahs.mapIndexed { idx, surah ->
                val url = cdnUrls.getOrNull(idx) ?: repository.buildTimestampsCdnUrl(rewayatId, surah)
                surah to url
            }
            val fetchedPairs = pairs.map { (surah, url) ->
                async(ioDispatcher) {
                    val json = fetcher.fetchJson(url)
                    surah to json
                }
            }.awaitAll()

            var cachedCount = 0
            for ((surah, json) in fetchedPairs) {
                if (!json.isNullOrBlank()) {
                    val cached = runSuspendCatching {
                        repository.timestampsCacheSurahJson(
                            rewayatId = rewayatId,
                            surah = surah,
                            json = json,
                            source = "r2",
                        )
                    }.isSuccess
                    if (cached) {
                        cachedCount += 1
                    }
                }
            }

            // Only report completedInTime = true when at least one sample succeeded (R1-MINOR-5).
            val finishedBeforeTimeout = raceResult.complete(cachedCount > 0)
            timeoutJob.cancel()

            if (!finishedBeforeTimeout && cachedCount > 0) {
                // Post-timeout background completion: upgrade vote & re-resolve active surah!
                repository.timingCompleteSetVote(
                    rewayatId = rewayatId,
                    reciterRewayahName = reciterRewayahName,
                    timedOut = false,
                )
                completeMushafTimingVote(rewayatId = rewayatId, timedOut = false)
                reResolveActiveSurahAfterVote(
                    rewayatId = rewayatId,
                    reciterRewayahName = reciterRewayahName,
                    mushafRewayah = unitRewayah(),
                )
            }
        } finally {
            timeoutJob.cancel()
            raceResult.complete(false)
            inFlightTimingVotes.remove(rewayatId)
        }
    }

    val completedInTime = raceResult.await()
    completeTimingVoteForeground(
        rewayatId = rewayatId,
        reciterRewayahName = reciterRewayahName,
        timedOut = !completedInTime,
    )
}

internal suspend fun BayaanPlaybackController.completeTimingVoteForeground(
    rewayatId: String,
    reciterRewayahName: String?,
    timedOut: Boolean,
) {
    repository.timingCompleteSetVote(
        rewayatId = rewayatId,
        reciterRewayahName = reciterRewayahName,
        timedOut = timedOut,
    )
    // Also when the main player asked: a Mushaf session started meanwhile waits for the same vote.
    completeMushafTimingVote(rewayatId = rewayatId, timedOut = timedOut)
    reResolveActiveSurahAfterVote(
        rewayatId = rewayatId,
        reciterRewayahName = reciterRewayahName,
        mushafRewayah = unitRewayah(),
    )
}

internal suspend fun BayaanPlaybackController.completeMushafTimingVote(
    rewayatId: String,
    timedOut: Boolean,
    onlyIfWaiting: Boolean = false,
) = transitionMutex.withLock {
    val state = _uiState.value
    val mushaf = state.mushafState
    if (mushaf?.active == true &&
        mushaf.rewayatId == rewayatId &&
        (!mushaf.hasTimestamps || (state.activeChannel == FfiAudioChannel.MUSHAF && !onlyIfWaiting))
    ) {
        feedMushafPlayer {
            repository.mushafPlayerCompleteTimingVote(rewayatId = rewayatId, timedOut = timedOut)
        }
    }
}

internal suspend fun BayaanPlaybackController.reResolveActiveSurahAfterVote(
    rewayatId: String,
    reciterRewayahName: String?,
    mushafRewayah: RewayahId,
) = transitionMutex.withLock {
    reResolveActiveSurahLocked(rewayatId, reciterRewayahName, mushafRewayah)
}

internal suspend fun BayaanPlaybackController.reResolveActiveSurahLocked(
    rewayatId: String,
    reciterRewayahName: String?,
    mushafRewayah: RewayahId,
) {
    val current = _uiState.value
    val activeSurah = current.recitedSurah() ?: return
    if (current.recitedRewayatId() != rewayatId) return

    val updatedMapping = repository.timingResolveLocalSurahNumbering(
        rewayatId = rewayatId,
        surah = activeSurah,
        reciterRewayahName = reciterRewayahName,
        mushafRewayah = mushafRewayah,
    )
    if (updatedMapping != null) {
        currentSurahMapping = updatedMapping
        val followAlongAvailable = updatedMapping.entries.isNotEmpty() &&
            updatedMapping.mode != FfiTimingNumberingMode.DISABLED
        _uiState.update { state ->
            state.copy(
                timingNumberingMode = updatedMapping.mode,
                isFollowAlongAvailable = followAlongAvailable,
            )
        }
        refreshFollowAlongAtPosition(livePositionMs(current))
        setTimingStatus("$rewayatId:$activeSurah", TimingLoadStatus.READY)
    }

    val rawTimings = repository.timestampsRawForSurah(rewayatId, activeSurah)
    if (rawTimings.isNotEmpty()) {
        attachRepeatStudioTimingsIfActive(
            surah = activeSurah,
            rewayatId = rewayatId,
            reciterRewayahName = reciterRewayahName,
            rawTimings = rawTimings,
        )
    }
}

internal suspend fun BayaanPlaybackController.attachRepeatStudioTimingsIfActive(
    surah: Int,
    rewayatId: String?,
    reciterRewayahName: String?,
    rawTimings: List<FfiRawAyahTiming>,
) {
    val rsSnapshot = runSuspendCatching { repository.audioRepeatStudioSnapshot() }.getOrNull() ?: return
    if (!rsSnapshot.active || rsSnapshot.surah.toInt() != surah) return
    val attachTransition = repository.audioRepeatStudioAttachTimings(
        surah = surah,
        rewayatId = rewayatId,
        reciterRewayahName = reciterRewayahName,
        rawTimings = rawTimings,
    )
    applyUnifiedTransition(transition = attachTransition, owned = true)
    val refreshed = runSuspendCatching { repository.audioRepeatStudioSnapshot() }.getOrNull()
    if (refreshed != null) {
        _uiState.update { it.copy(repeatStudio = RepeatStudioUiState.fromFfi(refreshed)) }
    }
}
