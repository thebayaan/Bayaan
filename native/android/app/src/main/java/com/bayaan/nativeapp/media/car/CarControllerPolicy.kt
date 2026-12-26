package com.bayaan.nativeapp.media.car

import android.os.Bundle
import androidx.media3.common.util.UnstableApi
import androidx.media3.session.CommandButton
import androidx.media3.session.MediaSession
import androidx.media3.session.SessionCommand
import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.nativeapp.core.model.RepeatMode
import com.google.common.collect.ImmutableList

/**
 * Custom Android Auto Now Playing session commands & button preferences matching
 * `origin/develop` (`modules/bayaan-car/android/.../BayaanLibraryService.kt`).
 */
@androidx.annotation.OptIn(UnstableApi::class)
object CarSessionCommands {
    const val ACTION_CYCLE_RATE: String = "bayaan.cycleRate"
    const val ACTION_TOGGLE_LOVE: String = "bayaan.toggleLove"
    const val ACTION_CYCLE_REPEAT: String = "bayaan.cycleRepeat"
    const val ACTION_SEEK_BACK: String = "bayaan.seekBack"
    const val ACTION_SEEK_FORWARD: String = "bayaan.seekForward"

    private fun emptyExtras(): Bundle = Bundle.EMPTY ?: Bundle()

    val CYCLE_RATE: SessionCommand = SessionCommand(ACTION_CYCLE_RATE, emptyExtras())
    val TOGGLE_LOVE: SessionCommand = SessionCommand(ACTION_TOGGLE_LOVE, emptyExtras())
    val CYCLE_REPEAT: SessionCommand = SessionCommand(ACTION_CYCLE_REPEAT, emptyExtras())
    val SEEK_BACK: SessionCommand = SessionCommand(ACTION_SEEK_BACK, emptyExtras())
    val SEEK_FORWARD: SessionCommand = SessionCommand(ACTION_SEEK_FORWARD, emptyExtras())

    val ALL_CUSTOM_ACTIONS: Set<String> = setOf(
        ACTION_CYCLE_RATE,
        ACTION_TOGGLE_LOVE,
        ACTION_CYCLE_REPEAT,
    )

    fun isCarCustomAction(action: String?): Boolean = action != null && action in ALL_CUSTOM_ACTIONS

    /**
     * Builds the Android Auto Now Playing action buttons (Speed, Repeat, Love) using
     * Media3's semantic [CommandButton] icons so head units render native vector icons.
     * Verse audio has no queue to repeat, so there Repeat would do nothing.
     */
    fun buildMediaButtonPreferences(
        isLoved: Boolean,
        repeatMode: RepeatMode,
        channel: FfiAudioChannel,
        speedLabel: String = "Speed",
        repeatLabel: String = "Repeat",
        loveLabel: String = "Love",
    ): ImmutableList<CommandButton> {
        val repeatIcon = when (repeatMode) {
            RepeatMode.ONE, RepeatMode.AYAH_RANGE -> CommandButton.ICON_REPEAT_ONE
            RepeatMode.ALL -> CommandButton.ICON_REPEAT_ALL
            RepeatMode.OFF -> CommandButton.ICON_REPEAT_OFF
        }
        val heartIcon = if (isLoved) {
            CommandButton.ICON_HEART_FILLED
        } else {
            CommandButton.ICON_HEART_UNFILLED
        }
        val repeat = CommandButton.Builder(repeatIcon)
            .setDisplayName(repeatLabel)
            .setSessionCommand(CYCLE_REPEAT)
            .build()
            .takeIf { channel != FfiAudioChannel.MUSHAF }
        return ImmutableList.copyOf(listOfNotNull(
            CommandButton.Builder(CommandButton.ICON_PLAYBACK_SPEED)
                .setDisplayName(speedLabel)
                .setSessionCommand(CYCLE_RATE)
                .build(),
            repeat,
            CommandButton.Builder(heartIcon)
                .setDisplayName(loveLabel)
                .setSessionCommand(TOGGLE_LOVE)
                .build(),
        ))
    }

    /**
     * The phone notification's 10-second buttons, for the main player only. They are session
     * commands because Media3 leaves player-command buttons out of the platform session, which is
     * what Android 13 and later draws its media controls from. The overflow slots keep Previous and
     * Next where they are.
     */
    fun buildPhoneMediaButtonPreferences(
        channel: FfiAudioChannel,
        skipBackLabel: String,
        skipForwardLabel: String,
    ): ImmutableList<CommandButton> {
        if (channel != FfiAudioChannel.MAIN) return ImmutableList.of()
        return ImmutableList.of(
            CommandButton.Builder(CommandButton.ICON_SKIP_BACK_10)
                .setDisplayName(skipBackLabel)
                .setSessionCommand(SEEK_BACK)
                .setSlots(CommandButton.SLOT_OVERFLOW)
                .build(),
            CommandButton.Builder(CommandButton.ICON_SKIP_FORWARD_10)
                .setDisplayName(skipForwardLabel)
                .setSessionCommand(SEEK_FORWARD)
                .setSlots(CommandButton.SLOT_OVERFLOW)
                .build(),
        )
    }
}

/**
 * Strict Media3 `MediaLibrarySession` caller allowlist & command gating policy.
 *
 * Any installed package can bind to an exported `MediaLibraryService`, so only
 * Android Auto / Android Automotive controllers, system-trusted controllers, this
 * app itself, and explicitly allowlisted Android media hosts are permitted to
 * browse listening history, search the library, or dispatch playback commands.
 */
object CarControllerPolicy {
    const val GEARHEAD_PACKAGE: String = "com.google.android.projection.gearhead"

    val knownMediaHosts: Set<String> = setOf(
        GEARHEAD_PACKAGE,
        "com.google.android.googlequicksearchbox",
        "com.google.android.wearable.app",
        "com.android.systemui",
        "com.google.android.carassistant",
    )

    /**
     * Pure JVM-testable package & trust check (`develop-ref/CarControllerPolicy.kt` parity).
     * Rejects blank packages, lookalike prefixes (`gearhead.evil`), and third-party apps.
     */
    fun isAllowed(
        controllerPackage: String,
        ownPackage: String,
        isCar: Boolean,
        isTrusted: Boolean,
    ): Boolean {
        if (isCar || isTrusted) return true
        if (controllerPackage.isEmpty()) return false
        if (ownPackage.isNotEmpty() && controllerPackage == ownPackage) return true
        return controllerPackage in knownMediaHosts
    }

    /** Identifies whether [controller] is an Android Auto or Android Automotive OS client. */
    @androidx.annotation.OptIn(UnstableApi::class)
    fun isCarController(
        session: MediaSession,
        controller: MediaSession.ControllerInfo,
    ): Boolean =
        session.isAutoCompanionController(controller) ||
            session.isAutomotiveController(controller) ||
            controller.packageName == GEARHEAD_PACKAGE

    /**
     * Evaluates `MediaLibrarySession.Callback.onConnect` for [controller], returning
     * [MediaSession.ConnectionResult.reject] for unauthorized callers and granting
     * library + custom car session commands to allowlisted controllers.
     */
    @androidx.annotation.OptIn(UnstableApi::class)
    fun evaluateConnection(
        session: MediaSession,
        controller: MediaSession.ControllerInfo,
        ownPackage: String,
    ): MediaSession.ConnectionResult {
        val isCar = isCarController(session, controller)
        if (!isAllowed(
                controllerPackage = controller.packageName,
                ownPackage = ownPackage,
                isCar = isCar,
                isTrusted = controller.isTrusted,
            )
        ) {
            return MediaSession.ConnectionResult.reject()
        }
        val sessionCommands = MediaSession.ConnectionResult.DEFAULT_SESSION_AND_LIBRARY_COMMANDS
            .buildUpon()
            .add(CarSessionCommands.CYCLE_RATE)
            .add(CarSessionCommands.TOGGLE_LOVE)
            .add(CarSessionCommands.CYCLE_REPEAT)
            .add(CarSessionCommands.SEEK_BACK)
            .add(CarSessionCommands.SEEK_FORWARD)
            .build()
        return MediaSession.ConnectionResult.AcceptedResultBuilder(session)
            .setAvailableSessionCommands(sessionCommands)
            .build()
    }
}
