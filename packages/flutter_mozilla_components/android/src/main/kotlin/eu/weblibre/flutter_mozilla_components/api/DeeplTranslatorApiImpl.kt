/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.api

import eu.weblibre.flutter_mozilla_components.feature.DeeplTranslatorFeature
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject

/**
 * Dart's side of the DeepL translator: a plain method channel (not Pigeon,
 * to keep this out of the generated API surface), mirroring the hibernation
 * channel's shape.
 *
 * - `translate(tabId, apiKey, sourceLang, targetLang)` asks the page's
 *   content script to translate its visible text nodes through the DeepL
 *   API. An empty [sourceLang] means auto-detect.
 * - `restore(tabId)` puts the original text back.
 *
 * The answer is a status string only (`ok`, `no_port`, ...): the
 * interesting feedback - progress, completion, API errors - arrives later,
 * from the content script, as `onDeeplEvent` messages on the events
 * channel [DeeplTranslatorFeature] owns.
 *
 * Handlers run on the platform main thread, like the port dispatches they
 * cause.
 */
class DeeplTranslatorApiImpl {
    private var channel: MethodChannel? = null

    fun register(messenger: BinaryMessenger) {
        val channel = MethodChannel(messenger, CHANNEL_NAME)
        channel.setMethodCallHandler(::onMethodCall)
        this.channel = channel

        // The events half of the bridge is registered here too: it needs the
        // same messenger and must exist before any engine does.
        DeeplTranslatorFeature.attachChannel(messenger)
    }

    fun unregister() {
        channel?.setMethodCallHandler(null)
        channel = null
        DeeplTranslatorFeature.detachChannel()
    }

    private fun onMethodCall(
        call: MethodCall,
        result: MethodChannel.Result,
    ) {
        when (call.method) {
            METHOD_TRANSLATE -> {
                val arguments = call.arguments as? Map<*, *>
                if (arguments == null) {
                    result.error("bad_args", "translate expects a map of arguments", null)
                    return
                }

                val tabId = arguments["tabId"] as? String
                val apiKey = arguments["apiKey"] as? String
                val sourceLang = arguments["sourceLang"] as? String
                val targetLang = arguments["targetLang"] as? String
                if (tabId.isNullOrEmpty() || apiKey.isNullOrEmpty() || targetLang.isNullOrEmpty()) {
                    result.error("bad_args", "translate requires tabId, apiKey and targetLang", null)
                    return
                }

                val command = JSONObject()
                    .put("type", "translate")
                    .put("apiKey", apiKey)
                    .put("targetLang", targetLang)
                // Absent means auto-detect: the script lets DeepL work out
                // the source language on its own.
                if (!sourceLang.isNullOrEmpty()) {
                    command.put("sourceLang", sourceLang)
                }

                result.success(DeeplTranslatorFeature.dispatch(tabId, command))
            }
            METHOD_RESTORE -> {
                val arguments = call.arguments as? Map<*, *>
                if (arguments == null) {
                    result.error("bad_args", "restore expects a map of arguments", null)
                    return
                }

                val tabId = arguments["tabId"] as? String
                if (tabId.isNullOrEmpty()) {
                    result.error("bad_args", "restore requires tabId", null)
                    return
                }

                val command = JSONObject().put("type", "restore")
                result.success(DeeplTranslatorFeature.dispatch(tabId, command))
            }
            else -> result.notImplemented()
        }
    }

    companion object {
        private const val CHANNEL_NAME =
            "eu.weblibre.flutter_mozilla_components/deepl_translator"
        private const val METHOD_TRANSLATE = "translate"
        private const val METHOD_RESTORE = "restore"
    }
}
