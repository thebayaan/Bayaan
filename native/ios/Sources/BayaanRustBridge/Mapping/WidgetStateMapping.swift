import BayaanCoreModels
import BayaanFFI
import Foundation

extension BayaanFFI.FfiWidgetAdhkarPeriodKind {
    func toCoreModel() -> BayaanCoreModels.WidgetAdhkarPeriodKindModel {
        self == .morning ? .morning : .evening
    }
}

extension BayaanCoreModels.WidgetAdhkarPeriodKindModel {
    func toFfi() -> BayaanFFI.FfiWidgetAdhkarPeriodKind {
        self == .morning ? .morning : .evening
    }
}

extension BayaanCoreModels.WidgetAdhkarSessionActionKind {
    func toFfi() -> BayaanFFI.FfiWidgetAdhkarSessionAction {
        switch self {
        case .next: return .next
        case .prev: return .prev
        case .count: return .count
        case .restart: return .restart
        }
    }
}

extension BayaanFFI.FfiWidgetAdhkarSessionState {
    func toCoreModel() -> BayaanCoreModels.WidgetAdhkarSessionStateModel {
        BayaanCoreModels.WidgetAdhkarSessionStateModel(
            period: period.toCoreModel(),
            day: day,
            index: index,
            remaining: remaining,
            completed: completed,
            startedAtMs: startedAtMs
        )
    }
}

extension BayaanCoreModels.WidgetAdhkarSessionStateModel {
    func toFfi() -> BayaanFFI.FfiWidgetAdhkarSessionState {
        BayaanFFI.FfiWidgetAdhkarSessionState(
            period: period.toFfi(),
            day: day,
            index: index,
            remaining: remaining,
            completed: completed,
            startedAtMs: startedAtMs
        )
    }
}

extension BayaanFFI.FfiWidgetAdhkarSessionStep {
    func toCoreModel() -> BayaanCoreModels.WidgetAdhkarSessionStepModel {
        BayaanCoreModels.WidgetAdhkarSessionStepModel(
            state: state.toCoreModel(),
            completion: completion.map {
                BayaanCoreModels.WidgetAdhkarSessionCompletionModel(
                    category: $0.category,
                    durationMs: $0.durationMs,
                    dhikrCount: $0.dhikrCount,
                    completedAtMs: $0.completedAtMs
                )
            }
        )
    }
}

extension BayaanFFI.FfiCompleteWidgetBundle {
    func toCoreModel() -> BayaanCoreModels.CompleteWidgetBundleModel {
        let mappedTheme: BayaanCoreModels.WidgetThemeModeKind = switch snapshot.theme {
        case .light: .light
        case .dark: .dark
        case .system: .system
        }
        let snapModel = BayaanCoreModels.WidgetSnapshotDocumentModel(
            version: snapshot.version,
            generatedAt: snapshot.generatedAt,
            theme: mappedTheme,
            nowPlaying: snapshot.nowPlaying.map {
                BayaanCoreModels.WidgetNowPlayingModel(
                    track: $0.track.toCoreModel(),
                    isPlaying: $0.isPlaying,
                    positionSec: $0.positionSec,
                    durationSec: $0.durationSec,
                    rate: $0.rate
                )
            },
            upNext: snapshot.upNext.map { $0.toCoreModel() },
            recent: snapshot.recent.map { $0.toCoreModel() },
            defaultReciter: snapshot.defaultReciter.map {
                BayaanCoreModels.WidgetReciterModel(id: $0.id, name: $0.name, artworkFile: $0.artworkFile)
            },
            reciterRecents: snapshot.reciterRecents.mapValues { $0.map { $0.toCoreModel() } },
            lastRead: snapshot.lastRead.map {
                BayaanCoreModels.WidgetLastReadModel(
                    page: $0.page,
                    surahId: $0.surahId,
                    surahName: $0.surahName,
                    juz: $0.juz,
                    openingText: $0.openingText
                )
            },
            tasbeeh: snapshot.tasbeeh.mapValues { $0.toCoreModel() },
            adhkar: snapshot.adhkar.map {
                BayaanCoreModels.WidgetAdhkarPlaybackModel(
                    superId: $0.superId,
                    dhikrId: $0.dhikrId,
                    isPlaying: $0.isPlaying
                )
            }
        )
        let contentModel = BayaanCoreModels.WidgetContentDocumentModel(
            version: content.version,
            generatedAt: content.generatedAt,
            downloads: content.downloads.map { $0.toCoreModel() },
            downloadCount: content.downloadCount,
            playlists: content.playlists.map { $0.toCoreModel() },
            spotlight: content.spotlight.map { $0.toCoreModel() },
            sleepTimerEndsAt: content.sleepTimerEndsAt
        )
        let catalogModel = BayaanCoreModels.WidgetCatalogDocumentModel(
            version: catalog.version,
            reciters: catalog.reciters.map {
                BayaanCoreModels.WidgetCatalogReciterModel(
                    id: $0.id,
                    name: $0.name,
                    artworkFile: $0.artworkFile
                )
            },
            adhkar: catalog.adhkar.map {
                BayaanCoreModels.WidgetCatalogDhikrModel(
                    id: $0.id,
                    arabic: $0.arabic,
                    translation: $0.translation,
                    repeatCount: $0.repeatCount
                )
            },
            surahDefaults: catalog.surahDefaults,
            sleepMinuteOptions: catalog.sleepMinuteOptions,
            ambientOptions: catalog.ambientOptions,
            librarySources: catalog.librarySources.map {
                BayaanCoreModels.WidgetLibrarySourceOptionModel(id: $0.id, title: $0.title)
            }
        )
        let nowMode: BayaanCoreModels.WidgetBayaanNowModeKind = switch situational.bayaanNow.mode {
        case .listening: .listening
        case .morningAdhkar: .morningAdhkar
        case .eveningAdhkar: .eveningAdhkar
        case .bedtime: .bedtime
        }
        let libShelf: BayaanCoreModels.LibraryShelfWidgetStateModel = switch situational.defaultLibraryShelf {
        case let .downloads(items, count, deepLink):
            .downloads(items: items.map { $0.toCoreModel() }, count: count, deepLink: deepLink)
        case let .playlist(playlist, deepLink):
            .playlist(playlist: playlist.toCoreModel(), deepLink: deepLink)
        case let .playlistUnavailable(deepLink):
            .playlistUnavailable(deepLink: deepLink)
        case let .noContent(deepLink):
            .noContent(deepLink: deepLink)
        }
        let pinnedState: BayaanCoreModels.PinnedReciterWidgetStateModel = switch situational.defaultPinnedReciter {
        case let .ready(id, name, artworkFile, rows):
            .ready(
                id: id,
                name: name,
                artworkFile: artworkFile,
                rows: rows.map { BayaanCoreModels.PinnedReciterRowModel(surahId: $0.surahId, rewayatId: $0.rewayatId) }
            )
        case .unavailable: .unavailable
        case .unset: .unset
        }
        let sitModel = BayaanCoreModels.WidgetSituationalBundleModel(
            localYmd: situational.localYmd,
            surahOfTheDay: situational.surahOfTheDay,
            ayahOfTheDay: situational.ayahOfTheDay.map {
                BayaanCoreModels.AyahOfTheDayStateModel(
                    ayah: BayaanCoreModels.StaticAyahEntryModel(
                        key: $0.ayah.key,
                        surahId: $0.ayah.surahId,
                        ayah: $0.ayah.ayah,
                        surahName: $0.ayah.surahName,
                        arabic: $0.ayah.arabic,
                        translation: $0.ayah.translation
                    ),
                    reference: $0.reference,
                    deepLink: $0.deepLink
                )
            },
            bedtime: BayaanCoreModels.BedtimeWidgetStateModel(
                config: BayaanCoreModels.BedtimeWidgetConfigModel(
                    surahId: situational.bedtime.config.surahId,
                    reciterId: situational.bedtime.config.reciterId,
                    reciterName: situational.bedtime.config.reciterName,
                    sleepMinutes: situational.bedtime.config.sleepMinutes,
                    ambient: situational.bedtime.config.ambient?.toCoreModel()
                ),
                surahName: situational.bedtime.surahName,
                sleepTimerActive: situational.bedtime.sleepTimerActive,
                sleepTimerEndsAtMs: situational.bedtime.sleepTimerEndsAtMs,
                relevance: situational.bedtime.relevance
            ),
            spotlightReciter: situational.spotlightReciter?.toCoreModel(),
            adhkar: BayaanCoreModels.AdhkarWidgetStateModel(
                period: situational.adhkar.period.toCoreModel(),
                superId: situational.adhkar.superId,
                sessionDay: situational.adhkar.sessionDay,
                relevance: situational.adhkar.relevance,
                smallDeepLink: situational.adhkar.smallDeepLink,
                sessionDeepLink: situational.adhkar.sessionDeepLink
            ),
            bayaanNow: BayaanCoreModels.BayaanNowWidgetStateModel(
                mode: nowMode,
                relevance: situational.bayaanNow.relevance,
                nextBoundaryMinutes: situational.bayaanNow.nextBoundaryMinutes
            ),
            recentlyPlayed: BayaanCoreModels.RecentlyPlayedWidgetShelfModel(
                tracks: situational.recentlyPlayed.tracks.map { $0.toCoreModel() },
                isSuggestion: situational.recentlyPlayed.isSuggestion
            ),
            defaultLibraryShelf: libShelf,
            defaultPinnedReciter: pinnedState,
            quickSurahIds: situational.quickSurahIds
        )
        let controlsModel = BayaanCoreModels.ControlWidgetsBundleModel(
            playbackControl: BayaanCoreModels.PlaybackControlSnapshotModel(
                isPlaying: controls.playbackControl.isPlaying,
                hasTrack: controls.playbackControl.hasTrack,
                surahName: controls.playbackControl.surahName,
                reciterName: controls.playbackControl.reciterName
            ),
            playSurahControl: BayaanCoreModels.PlaySurahControlSnapshotModel(
                surahId: controls.playSurahControl.surahId,
                surahName: controls.playSurahControl.surahName,
                defaultReciterId: controls.playSurahControl.defaultReciterId,
                defaultReciterName: controls.playSurahControl.defaultReciterName
            )
        )
        let liveModel = BayaanCoreModels.LiveActivitiesBundleModel(
            nowPlaying: liveActivities.nowPlaying.map {
                BayaanCoreModels.NowPlayingActivityStateModel(
                    surahId: $0.surahId,
                    surahName: $0.surahName,
                    reciterName: $0.reciterName,
                    artworkFile: $0.artworkFile,
                    isPlaying: $0.isPlaying,
                    positionSec: $0.positionSec,
                    durationSec: $0.durationSec,
                    rate: $0.rate,
                    anchorAt: $0.anchorAt,
                    ayah: $0.ayah.map {
                        BayaanCoreModels.NowPlayingActivityAyahModel(
                            number: $0.number,
                            count: $0.count,
                            text: $0.text
                        )
                    },
                    deepLink: $0.deepLink
                )
            },
            adhkarSession: liveActivities.adhkarSession.map {
                BayaanCoreModels.AdhkarSessionActivityStateModel(
                    listTitle: $0.listTitle,
                    preview: $0.preview,
                    position: $0.position,
                    total: $0.total,
                    isPlaying: $0.isPlaying,
                    deepLink: $0.deepLink
                )
            }
        )
        return BayaanCoreModels.CompleteWidgetBundleModel(
            snapshot: snapModel,
            content: contentModel,
            catalog: catalogModel,
            situational: sitModel,
            controls: controlsModel,
            liveActivities: liveModel
        )
    }
}

extension BayaanFFI.FfiWidgetReloadCascadePlan {
    func toCoreModel() -> BayaanCoreModels.WidgetReloadCascadePlanModel {
        BayaanCoreModels.WidgetReloadCascadePlanModel(
            widgets: widgets.map { $0.toCoreModel() },
            controlWidgets: controlWidgets
        )
    }
}

extension BayaanFFI.FfiWidgetCoverageReport {
    func toCoreModel() -> BayaanCoreModels.WidgetCoverageReportModel {
        BayaanCoreModels.WidgetCoverageReportModel(
            iosWidgetsCovered: iosWidgetsCovered.map { $0.toCoreModel() },
            androidGlanceWidgetsCovered: androidGlanceWidgetsCovered.map { $0.toCoreModel() },
            configurableWidgetsCovered: configurableWidgetsCovered.map { $0.toCoreModel() },
            iosControlWidgetsCovered: iosControlWidgetsCovered,
            iosLiveActivitiesCovered: iosLiveActivitiesCovered,
            errors: errors,
            isComplete: isComplete
        )
    }
}

extension BayaanFFI.FfiWidgetSnapshot {
    func toCoreModel() -> BayaanCoreModels.WidgetSnapshotModel {
        BayaanCoreModels.WidgetSnapshotModel(
            generatedAtMs: generatedAtMs,
            localYmd: localYmd,
            surahOfTheDay: surahOfTheDay,
            situationalSurah: situationalSurah.map {
                BayaanCoreModels.SituationalSurahPromptModel(surah: $0.surah, reasonKey: $0.reasonKey)
            },
            adhkarTimeWindow: adhkarTimeWindow.toCoreModel(),
            situationalAdhkarSuperId: situationalAdhkarSuperId,
            adhkarDailySummary: adhkarDailySummary.toCoreModel(),
            lastListened: lastListened?.toCoreModel(),
            readingProgress: readingProgress?.toCoreModel(),
            activeChannel: activeChannel.toCoreModel(),
            playbackState: playbackState.toCoreModel(),
            bundle: bundle?.toCoreModel(),
            snapshotJson: snapshotJson,
            contentJson: contentJson,
            catalogJson: catalogJson,
            coveredIosWidgets: coveredIosWidgets.map { $0.toCoreModel() },
            coveredAndroidGlanceWidgets: coveredAndroidGlanceWidgets.map { $0.toCoreModel() },
            configurableWidgets: configurableWidgets.map { $0.toCoreModel() }
        )
    }
}

extension BayaanCoreModels.WidgetSnapshotOptionsModel {
    func toFfi() -> BayaanFFI.FfiWidgetSnapshotOptions {
        BayaanFFI.FfiWidgetSnapshotOptions(
            cachedSurahArtworkIds: cachedSurahArtworkIds,
            cachedReciterArtworkIds: cachedReciterArtworkIds,
            configuredPlaySurahControlId: configuredPlaySurahControlId,
            adhkarFeatureEnabled: adhkarFeatureEnabled,
            bedtimeFeatureEnabled: bedtimeFeatureEnabled,
            lastReadOpeningTextOverride: lastReadOpeningTextOverride
        )
    }
}

extension BayaanFFI.FfiWidgetArtworkRequests {
    func toCoreModel() -> BayaanCoreModels.WidgetArtworkRequestsModel {
        BayaanCoreModels.WidgetArtworkRequestsModel(
            surahIds: surahIds,
            reciterIds: reciterIds
        )
    }
}

extension BayaanFFI.FfiWidgetPendingEvent {
    func toCoreModel() -> BayaanCoreModels.WidgetPendingEventModel {
        BayaanCoreModels.WidgetPendingEventModel(
            name: name,
            propsJson: propsJson,
            completedAtMs: completedAtMs
        )
    }
}
