package app.yahagi.kancollebrowser.dualscreen

import io.flutter.plugin.common.BinaryMessenger
import java.nio.ByteBuffer

internal fun interface RelayReply {
    fun reply(bytes: ByteBuffer?)
}

internal fun interface RelayMessageHandler {
    fun onMessage(message: ByteBuffer?, reply: RelayReply)
}

internal interface RelayMessenger {
    fun setMessageHandler(channel: String, handler: RelayMessageHandler?)
    fun send(channel: String, message: ByteBuffer?, callback: RelayReply?)
}

internal fun copyToOutgoingDirectBuffer(source: ByteBuffer?): ByteBuffer? {
    if (source == null) return null
    val slice = source.slice()
    val direct = ByteBuffer.allocateDirect(slice.remaining())
    direct.put(slice)
    // Keep write mode (position == byte length): Flutter's DartMessenger.send
    // and DartMessenger.Reply.reply pass buffer.position() to FlutterJNI.
    return direct
}

internal class FlutterRelayMessenger(
    private val messenger: BinaryMessenger,
) : RelayMessenger {
    override fun setMessageHandler(channel: String, handler: RelayMessageHandler?) {
        if (handler == null) {
            messenger.setMessageHandler(channel, null)
            return
        }
        messenger.setMessageHandler(channel) { message, reply ->
            handler.onMessage(message) { response ->
                reply.reply(copyToOutgoingDirectBuffer(response))
            }
        }
    }

    override fun send(channel: String, message: ByteBuffer?, callback: RelayReply?) {
        val outgoing = copyToOutgoingDirectBuffer(message)
        if (callback == null) {
            messenger.send(channel, outgoing)
        } else {
            messenger.send(channel, outgoing) { response ->
                callback.reply(response)
            }
        }
    }
}

/**
 * Pure byte-forwarding relay between the primary and secondary FlutterEngines.
 * Never parses or modifies payload bytes (v1.3 §4.2, §5.3, §5.4).
 */
internal class EngineMessageRelay {
    companion object {
        const val STATE_CHANNEL = "app.yahagi.kancollebrowser/dualscreen_state"
        const val COMMAND_CHANNEL = "app.yahagi.kancollebrowser/dualscreen_command"
    }

    private var primary: RelayMessenger? = null
    private var secondary: RelayMessenger? = null

    fun attachPrimary(messenger: RelayMessenger) {
        if (primary === messenger) return
        detachPrimary()
        primary = messenger
        messenger.setMessageHandler(STATE_CHANNEL) { bytes, reply ->
            val target = secondary
            if (target == null) {
                reply.reply(null)
            } else {
                target.send(STATE_CHANNEL, bytes) { response ->
                    reply.reply(response)
                }
            }
        }
    }

    fun detachPrimary() {
        primary?.setMessageHandler(STATE_CHANNEL, null)
        primary = null
    }

    fun attachSecondary(messenger: RelayMessenger) {
        if (secondary === messenger) return
        detachSecondary()
        secondary = messenger
        messenger.setMessageHandler(COMMAND_CHANNEL) { bytes, reply ->
            val target = primary
            if (target == null) {
                reply.reply(null)
            } else {
                target.send(COMMAND_CHANNEL, bytes) { response ->
                    reply.reply(response)
                }
            }
        }
    }

    fun detachSecondary() {
        secondary?.setMessageHandler(COMMAND_CHANNEL, null)
        secondary = null
    }

    fun detachAll() {
        detachSecondary()
        detachPrimary()
    }
}
