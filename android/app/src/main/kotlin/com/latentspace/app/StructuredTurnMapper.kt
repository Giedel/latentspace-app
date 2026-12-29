package com.latentspace.app

import com.google.ai.edge.litertlm.Content
import com.google.ai.edge.litertlm.Contents
import com.google.ai.edge.litertlm.ConversationConfig
import com.google.ai.edge.litertlm.Message
import com.google.ai.edge.litertlm.OpenApiTool
import com.google.ai.edge.litertlm.ToolCall
import com.google.ai.edge.litertlm.tool

/**
 * One structured turn, ready for LiteRT-LM.
 *
 * [continues] is the open conversation that already holds this turn's history, if any.
 * [message] is null when the conversation is only being prepared.
 */
class StructuredTurn(
    val id: Int,
    val continues: Int?,
    val config: ConversationConfig,
    val message: Message?,
    val hasTools: Boolean
)

/**
 * Converts structured turns between the Flutter channel format and LiteRT-LM.
 *
 * Dart counterpart: `litert_turn_codec.dart`.
 */
object StructuredTurnMapper {

    /** Throws [IllegalArgumentException] when the arguments are malformed. */
    fun parse(arguments: Any?): StructuredTurn {
        val request = arguments.asMap("turn")
        val message = request["message"]?.let(::message)
        val tools = request["tools"].asList("tools").map { tool(DeclaredTool(it as String)) }
        return StructuredTurn(
            id = (request["turnId"] as Number).toInt(),
            continues = (request["continues"] as Number?)?.toInt(),
            config = ConversationConfig(
                systemInstruction = Contents.of(request["systemInstruction"] as String),
                initialMessages = request["history"].asList("history").map(::message),
                tools = tools,
                // Dart validates, authorizes, and runs every call.
                automaticToolCalling = false,
                // Reading ahead only helps when no message is waiting.
                prefillPrefaceOnInit = message == null
            ),
            message = message,
            hasTools = tools.isNotEmpty()
        )
    }

    fun encodeToolCalls(calls: List<ToolCall>): List<Map<String, Any?>> =
        calls.map { mapOf("name" to it.name, "arguments" to channelValue(it.arguments)) }

    private fun message(raw: Any?): Message {
        val message = raw.asMap("message")
        return when (val role = message["role"]) {
            "user" -> Message.user(message["text"] as String)
            "model" -> {
                val text = message["text"] as String
                Message.model(
                    if (text.isEmpty()) Contents.of(emptyList()) else Contents.of(text),
                    message["toolCalls"].asList("toolCalls").map(::toolCall),
                    emptyMap()
                )
            }
            "tool" -> Message.tool(
                Contents.of(
                    message["results"].asList("results").map {
                        val result = it.asMap("result")
                        Content.ToolResponse(result["name"] as String, result["response"] as String)
                    }
                )
            )
            else -> throw IllegalArgumentException("Unknown message role: $role")
        }
    }

    private fun toolCall(raw: Any?): ToolCall {
        val call = raw.asMap("tool call")
        val arguments = call["arguments"].asMap("arguments")
        return ToolCall(
            call["name"] as String,
            arguments.entries.filter { it.value != null }.associate { it.key.toString() to it.value as Any }
        )
    }

    /**
     * Makes a parsed JSON value safe for the Flutter codec. Numbers arrive as Gson's
     * LazilyParsedNumber, which the codec rejects, so whole numbers become Long.
     */
    private fun channelValue(value: Any?): Any? = when (value) {
        is Map<*, *> -> value.entries.associate { it.key.toString() to channelValue(it.value) }
        is List<*> -> value.map(::channelValue)
        is Number -> value.toString().let { it.toLongOrNull() ?: it.toDouble() }
        null, is String, is Boolean -> value
        else -> value.toString()
    }

    private fun Any?.asMap(name: String): Map<*, *> =
        this as? Map<*, *> ?: throw IllegalArgumentException("$name must be a map.")

    private fun Any?.asList(name: String): List<*> =
        this as? List<*> ?: throw IllegalArgumentException("$name must be a list.")

    private class DeclaredTool(private val declaration: String) : OpenApiTool {
        override fun getToolDescriptionJsonString(): String = declaration

        override fun execute(paramsJsonString: String): String =
            throw IllegalStateException("Automatic tool execution is disabled.")
    }
}
