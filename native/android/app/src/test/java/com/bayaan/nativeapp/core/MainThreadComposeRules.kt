// @ai-generated
@file:OptIn(ExperimentalTestApi::class)

package com.bayaan.nativeapp.core

import androidx.activity.ComponentActivity
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.junit4.AndroidComposeTestRule
import androidx.compose.ui.test.junit4.ComposeContentTestRule
import androidx.compose.ui.test.junit4.ComposeTestRule
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.junit4.createEmptyComposeRule
import androidx.test.ext.junit.rules.ActivityScenarioRule
import kotlin.coroutines.CoroutineContext

// The compose rules for all tests here: what a page loads in the background comes back on the main thread.

/** [createComposeRule] with a [MainThreadTestDispatcher]. */
fun createMainThreadComposeRule(): ComposeContentTestRule = createComposeRule(MainThreadTestDispatcher())

/** [createAndroidComposeRule] with a [MainThreadTestDispatcher]. */
inline fun <reified A : ComponentActivity> createMainThreadAndroidComposeRule(): AndroidComposeTestRule<ActivityScenarioRule<A>, A> =
    createAndroidComposeRule<A>(mainThreadTestDispatcher())

/** [createEmptyComposeRule] with a [MainThreadTestDispatcher]. */
fun createMainThreadEmptyComposeRule(): ComposeTestRule = createEmptyComposeRule(MainThreadTestDispatcher())

@PublishedApi
internal fun mainThreadTestDispatcher(): CoroutineContext = MainThreadTestDispatcher()
