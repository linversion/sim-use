// SPDX-License-Identifier: Apache-2.0
package com.linecorp.simuse.devicebridge

import android.accessibilityservice.AccessibilityService
import android.util.Base64
import android.view.accessibility.AccessibilityNodeInfo
import com.linecorp.simuse.devicebridge.config.AuthManager
import com.linecorp.simuse.devicebridge.server.ActionRouter
import com.linecorp.simuse.devicebridge.server.HttpResponse
import io.mockk.every
import io.mockk.mockk
import io.mockk.mockkStatic
import io.mockk.verify
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.CompletableFuture
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

class ActionRouterRootTest {
    private val auth = mockk<AuthManager> { every { getOrCreateToken() } returns "test" }
    private val service = mockk<AccessibilityService>()
    private var timeoutMs = 5_000L
    private val router by lazy { ActionRouter({ service }, auth, rootWaitMs = 25, rootTimeoutMs = timeoutMs) }

    @After
    fun close() = router.close()

    private val headers = mapOf("authorization" to "Bearer test")
    private fun read() = router.route("GET", "/a11y_tree_full", emptyMap(), headers)

    private fun assertFailure(
        response: HttpResponse,
        reason: String,
        status: Int = 504,
        code: String = "root_window_timeout",
        minimumMs: Long = 0,
    ) {
        assertEquals(status, response.statusCode)
        val body = JSONObject(response.body)
        assertEquals(setOf("status", "code", "error"), body.keySet())
        assertEquals("error", body.getString("status"))
        assertEquals(code, body.getString("code"))
        val message = body.getString("error")
        val match = Regex("""${Regex.escape(reason)} \(elapsed (\d+) ms\)""").matchEntire(message)
        assertTrue(message, match != null && match.groupValues[1].toLong() >= minimumMs)
    }

    @Test
    fun occupiedSlotTimesOutWithoutStartingAnotherQuery() {
        val started = CountDownLatch(1)
        val release = CountDownLatch(1)
        every { service.rootInActiveWindow } answers {
            started.countDown()
            release.await()
            null
        }
        every { service.windows } returns emptyList()
        val first = CompletableFuture.supplyAsync { read() }
        try {
            assertTrue(started.await(5, TimeUnit.SECONDS))
            assertFailure(read(), "Timed out waiting for a root query slot", minimumMs = 25)
            verify(exactly = 1) { service.rootInActiveWindow }
        } finally {
            release.countDown()
        }
        assertFailure(first.get(5, TimeUnit.SECONDS), "No window root available")
    }

    @Test
    fun noRootAfterCheckingFallbackWindowsIsNotATimeout() {
        every { service.rootInActiveWindow } returns null
        every { service.windows } returns emptyList()
        assertFailure(read(), "No window root available")
        verify(exactly = 1) { service.windows }
    }

    @Test
    fun blockedQueryTimesOutAndReleasesTheSlot() {
        timeoutMs = 250
        val release = CountDownLatch(1)
        every { service.rootInActiveWindow } answers {
            release.await()
            null
        }
        try {
            assertFailure(read(), "Root query timed out", minimumMs = timeoutMs)
        } finally {
            release.countDown()
        }
        every { service.rootInActiveWindow } returns null
        every { service.windows } returns emptyList()
        assertFailure(read(), "No window root available")
    }

    @Test
    fun queryExceptionDoesNotExposeItsMessage() {
        every { service.rootInActiveWindow } returns null
        every { service.windows } throws IllegalStateException("private window title")
        assertFailure(read(), "Internal error querying the window root")
    }

    @Test
    fun inputAndPasteReportTheRootFailureBeforeTouchingTheFieldOrClipboard() {
        every { service.rootInActiveWindow } returns null
        every { service.windows } returns emptyList()
        mockkStatic(Base64::class) {
            every { Base64.decode(any<String>(), any()) } returns "private input".toByteArray()
            for (path in listOf("/keyboard/input", "/paste")) {
                val response = router.route("POST", path, mapOf("base64_text" to "aGk="), headers)
                assertFailure(response, "No window root available")
            }
        }
        verify(exactly = 0) { service.getSystemService(any<String>()) }
    }

    @Test
    fun stoppedExecutorKeepsItsInternalErrorCode() {
        router.close()
        assertFailure(read(), "Could not start the root query", 500, "internal_error")
    }

    @Test
    fun treeExceptionKeepsItsOwnCodeWithoutExposingNodeText() {
        val root = mockk<AccessibilityNodeInfo>(relaxed = true)
        every { root.childCount } throws IllegalStateException("private node text")
        every { service.rootInActiveWindow } returns root
        assertFailure(read(), "Internal error reading the accessibility tree", 500, "internal_error")
    }
}
