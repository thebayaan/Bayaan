package com.bayaan.nativeapp.media.car

import androidx.media3.common.util.UnstableApi
import androidx.media3.session.CommandButton
import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.nativeapp.core.model.RepeatMode
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Verifies [CarControllerPolicy] caller allowlist/denylist rules and [CarSessionCommands]
 * button preferences matching `origin/develop` (`CarControllerPolicyTest.kt`).
 */
@androidx.annotation.OptIn(UnstableApi::class)
class CarControllerPolicyTest {
    private val ownPackage = "com.bayaan.app"

    private fun allowed(
        pkg: String,
        isCar: Boolean = false,
        isTrusted: Boolean = false,
    ): Boolean = CarControllerPolicy.isAllowed(
        controllerPackage = pkg,
        ownPackage = ownPackage,
        isCar = isCar,
        isTrusted = isTrusted,
    )

    @Test
    fun carControllersAreAllowed() {
        assertTrue(allowed("com.some.headunit", isCar = true))
        assertTrue(allowed("", isCar = true))
    }

    @Test
    fun trustedControllersAreAllowed() {
        assertTrue(allowed("com.oem.media", isTrusted = true))
    }

    @Test
    fun ownPackageIsAllowed() {
        assertTrue(allowed(ownPackage))
    }

    @Test
    fun knownMediaHostsAreAllowed() {
        val hosts = listOf(
            "com.google.android.projection.gearhead",
            "com.google.android.googlequicksearchbox",
            "com.google.android.wearable.app",
            "com.android.systemui",
            "com.google.android.carassistant",
        )
        assertEquals(hosts.toSet(), CarControllerPolicy.knownMediaHosts)
        hosts.forEach { pkg ->
            assertTrue("Expected known host $pkg to be allowed", allowed(pkg))
        }
    }

    @Test
    fun unauthorizedLookalikeAndBlankPackagesAreRejected() {
        listOf(
            "com.random.app",
            "com.google.android.projection.gearhead.evil",
            "com.bayaan.app.helper",
            "org.example.fork",
            "android.media.session.MediaController",
            "",
            "   ",
        ).forEach { pkg ->
            assertFalse("Expected unauthorized package '$pkg' to be rejected", allowed(pkg))
        }
    }

    @Test
    fun blankOwnPackageDoesNotAllowBlankCaller() {
        assertFalse(
            CarControllerPolicy.isAllowed(
                controllerPackage = "",
                ownPackage = "",
                isCar = false,
                isTrusted = false,
            ),
        )
    }

    @Test
    fun customSessionCommandsAndButtonPreferencesMatchDevelopRef() {
        assertTrue(CarSessionCommands.isCarCustomAction("bayaan.cycleRate"))
        assertTrue(CarSessionCommands.isCarCustomAction("bayaan.toggleLove"))
        assertTrue(CarSessionCommands.isCarCustomAction("bayaan.cycleRepeat"))
        assertFalse(CarSessionCommands.isCarCustomAction("bayaan.unknown"))
        assertFalse(CarSessionCommands.isCarCustomAction(null))

        val buttonsUnlovedOff = CarSessionCommands.buildMediaButtonPreferences(
            isLoved = false,
            repeatMode = RepeatMode.OFF,
            channel = FfiAudioChannel.MAIN,
        )
        assertEquals(3, buttonsUnlovedOff.size)
        assertEquals(CarSessionCommands.ACTION_CYCLE_RATE, buttonsUnlovedOff[0].sessionCommand?.customAction)
        assertEquals(CommandButton.ICON_PLAYBACK_SPEED, buttonsUnlovedOff[0].icon)
        assertEquals(CarSessionCommands.ACTION_CYCLE_REPEAT, buttonsUnlovedOff[1].sessionCommand?.customAction)
        assertEquals(CommandButton.ICON_REPEAT_OFF, buttonsUnlovedOff[1].icon)
        assertEquals(CarSessionCommands.ACTION_TOGGLE_LOVE, buttonsUnlovedOff[2].sessionCommand?.customAction)
        assertEquals(CommandButton.ICON_HEART_UNFILLED, buttonsUnlovedOff[2].icon)

        val buttonsLovedOne = CarSessionCommands.buildMediaButtonPreferences(
            isLoved = true,
            repeatMode = RepeatMode.ONE,
            channel = FfiAudioChannel.MAIN,
        )
        assertEquals(CommandButton.ICON_REPEAT_ONE, buttonsLovedOne[1].icon)
        assertEquals(CommandButton.ICON_HEART_FILLED, buttonsLovedOne[2].icon)

        val buttonsLovedAll = CarSessionCommands.buildMediaButtonPreferences(
            isLoved = true,
            repeatMode = RepeatMode.ALL,
            channel = FfiAudioChannel.MAIN,
        )
        assertEquals(CommandButton.ICON_REPEAT_ALL, buttonsLovedAll[1].icon)
    }

    // @ai-start
    @Test
    fun theCarOffersNoRepeatWhileVerseAudioPlays() {
        fun actions(channel: FfiAudioChannel) =
            CarSessionCommands.buildMediaButtonPreferences(isLoved = false, repeatMode = RepeatMode.OFF, channel = channel)
                .map { it.sessionCommand?.customAction }

        assertTrue(CarSessionCommands.ACTION_CYCLE_REPEAT in actions(FfiAudioChannel.MAIN))
        assertEquals(
            listOf(CarSessionCommands.ACTION_CYCLE_RATE, CarSessionCommands.ACTION_TOGGLE_LOVE),
            actions(FfiAudioChannel.MUSHAF),
        )
    }
    // @ai-end

    // @ai-start
    @Test
    fun phoneControlsOfferTenSecondSkipsForTheMainPlayerOnly() {
        fun buttons(channel: FfiAudioChannel) =
            CarSessionCommands.buildPhoneMediaButtonPreferences(channel, "Back", "Forward")

        val main = buttons(FfiAudioChannel.MAIN)
        assertEquals(
            listOf(CarSessionCommands.ACTION_SEEK_BACK, CarSessionCommands.ACTION_SEEK_FORWARD),
            main.map { it.sessionCommand?.customAction },
        )
        assertEquals(
            listOf(CommandButton.ICON_SKIP_BACK_10, CommandButton.ICON_SKIP_FORWARD_10),
            main.map { it.icon },
        )
        // Previous and Next keep their own slots.
        assertTrue(main.all { it.slots.asList() == listOf(CommandButton.SLOT_OVERFLOW) })

        for (channel in listOf(FfiAudioChannel.MUSHAF, FfiAudioChannel.ADHKAR, FfiAudioChannel.IDLE)) {
            assertTrue("$channel", buttons(channel).isEmpty())
        }
    }
    // @ai-end
}
