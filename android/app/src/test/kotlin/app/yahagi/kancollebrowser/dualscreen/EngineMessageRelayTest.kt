package app.yahagi.kancollebrowser.dualscreen

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.ByteBuffer

private class FakeRelayMessenger : RelayMessenger {
    val handlers = mutableMapOf<String, RelayMessageHandler?>()
    val received = mutableListOf<Pair<String, ByteArray?>>()
    var responder: ((String, ByteBuffer?) -> ByteBuffer?)? = null

    override fun setMessageHandler(channel: String, handler: RelayMessageHandler?) {
        handlers[channel] = handler
    }

    override fun send(channel: String, message: ByteBuffer?, callback: RelayReply?) {
        val copy = message?.let { buf ->
            val dup = buf.duplicate()
            ByteArray(dup.remaining()).also { dup.get(it) }
        }
        received += channel to copy
        val replyBytes = responder?.invoke(channel, message)
        callback?.reply(replyBytes)
    }

    fun dispatchFromDart(channel: String, payload: ByteArray?, onReply: (ByteArray?) -> Unit = {}) {
        val handler = handlers[channel]
        val buf = payload?.let { ByteBuffer.wrap(it) }
        if (handler == null) {
            onReply(null)
            return
        }
        handler.onMessage(buf) { replyBuf ->
            val bytes = replyBuf?.let { r ->
                val dup = r.duplicate()
                ByteArray(dup.remaining()).also { dup.get(it) }
            }
            onReply(bytes)
        }
    }
}

class EngineMessageRelayTest {
    @Test
    fun `forwards raw state bytes from primary to secondary untouched`() {
        val primary = FakeRelayMessenger()
        val secondary = FakeRelayMessenger()
        val relay = EngineMessageRelay()
        relay.attachPrimary(primary)
        relay.attachSecondary(secondary)

        val payload = byteArrayOf(0x01, 0x7F, -12, 0x42, 0x00, 0x5A)
        val expectedAck = byteArrayOf(0x0A, 0x0B)
        secondary.responder = { _, _ -> ByteBuffer.wrap(expectedAck) }

        var actualReply: ByteArray? = null
        primary.dispatchFromDart(EngineMessageRelay.STATE_CHANNEL, payload) {
            actualReply = it
        }

        assertEquals(1, secondary.received.size)
        assertEquals(EngineMessageRelay.STATE_CHANNEL, secondary.received.single().first)
        assertArrayEquals(payload, secondary.received.single().second)
        assertArrayEquals(expectedAck, actualReply)
    }

    @Test
    fun `forwards command bytes from secondary to primary and propagates reply back`() {
        val primary = FakeRelayMessenger()
        val secondary = FakeRelayMessenger()
        val relay = EngineMessageRelay()
        relay.attachPrimary(primary)
        relay.attachSecondary(secondary)

        val cmdBytes = """{"v":1,"id":"c-1","command":"bridge.ready","args":{}}""".toByteArray()
        val ackBytes = """{"v":1,"id":"c-1","ok":true}""".toByteArray()
        primary.responder = { _, _ -> ByteBuffer.wrap(ackBytes) }

        var replyPayload: ByteArray? = null
        secondary.dispatchFromDart(EngineMessageRelay.COMMAND_CHANNEL, cmdBytes) {
            replyPayload = it
        }

        assertEquals(1, primary.received.size)
        assertEquals(EngineMessageRelay.COMMAND_CHANNEL, primary.received.single().first)
        assertArrayEquals(cmdBytes, primary.received.single().second)
        assertArrayEquals(ackBytes, replyPayload)
    }

    @Test
    fun `replies null immediately when peer is detached so senders never hang`() {
        val primary = FakeRelayMessenger()
        val secondary = FakeRelayMessenger()
        val relay = EngineMessageRelay()
        relay.attachPrimary(primary)

        var stateReplied = false
        var stateReply: ByteArray? = byteArrayOf(1)
        primary.dispatchFromDart(EngineMessageRelay.STATE_CHANNEL, byteArrayOf(9)) {
            stateReplied = true
            stateReply = it
        }
        assertTrue(stateReplied)
        assertNull(stateReply)

        relay.detachPrimary()
        relay.attachSecondary(secondary)
        var cmdReplied = false
        var cmdReply: ByteArray? = byteArrayOf(1)
        secondary.dispatchFromDart(EngineMessageRelay.COMMAND_CHANNEL, byteArrayOf(9)) {
            cmdReplied = true
            cmdReply = it
        }
        assertTrue(cmdReplied)
        assertNull(cmdReply)
    }

    @Test
    fun `copyToOutgoingDirectBuffer preserves payload in write-mode direct buffer`() {
        assertNull(copyToOutgoingDirectBuffer(null))

        val payload = byteArrayOf(0x01, 0x2A, -17, 0x00, 0x7E)

        // Heap ByteBuffer in read mode (position = 0, limit = len)
        val heapSource = ByteBuffer.wrap(payload)
        val heapCopy = copyToOutgoingDirectBuffer(heapSource)!!
        assertTrue(heapCopy.isDirect)
        assertEquals(payload.size, heapCopy.position())
        assertEquals(0, heapSource.position())
        assertEquals(payload.size, heapSource.limit())
        heapCopy.flip()
        val heapActual = ByteArray(heapCopy.remaining()).also { heapCopy.get(it) }
        assertArrayEquals(payload, heapActual)

        // Direct ByteBuffer in read mode with non-zero position/limit slice
        val directSource = ByteBuffer.allocateDirect(payload.size + 2)
        directSource.put(0x55)
        directSource.put(payload)
        directSource.put(0x66)
        directSource.position(1)
        directSource.limit(1 + payload.size)

        val directCopy = copyToOutgoingDirectBuffer(directSource)!!
        assertTrue(directCopy.isDirect)
        assertEquals(payload.size, directCopy.position())
        assertEquals(1, directSource.position())
        assertEquals(1 + payload.size, directSource.limit())
        directCopy.flip()
        val directActual = ByteArray(directCopy.remaining()).also { directCopy.get(it) }
        assertArrayEquals(payload, directActual)
    }
}
