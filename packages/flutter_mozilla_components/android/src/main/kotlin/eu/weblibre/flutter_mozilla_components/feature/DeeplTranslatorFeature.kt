/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.feature

import android.os.Handler
import android.os.Looper
import eu.weblibre.flutter_mozilla_components.GlobalComponents
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.map
import mozilla.components.browser.state.store.BrowserStore
import mozilla.components.concept.engine.Engine
import mozilla.components.concept.engine.webextension.MessageHandler
import mozilla.components.concept.engine.webextension.Port
import mozilla.components.lib.state.ext.flowScoped
import mozilla.components.support.base.log.logger.Logger
import mozilla.components.support.ktx.kotlinx.coroutines.flow.filterChanged
import mozilla.components.support.webextensions.BuiltInWebExtensionController
import org.json.JSONObject

/**
 * Installs the deepl_translator built-in web extension and bridges it to
 * Dart in both directions.
 *
 * The extension's content script (one per top-level page) connects a native
 * port at document_idle — the same attribution trick chat_detector and
 * readability-extract use, the port is registered here per engine session —
 * and this feature keeps the port of every tab in a registry. Dart's
 * translate/restore commands (see [DeeplTranslatorApiImpl]) look the port
 * up by tab id and travel down it; the script's progress and result events
 * travel back up the same port and are forwarded to Dart on the events
 * channel as `onDeeplEvent` messages.
 *
 * The channel and the port registry live in the companion on purpose: the
 * channel is registered at plugin-attach time, long before any engine
 * exists, while the registry belongs to sessions whose content scripts
 * outlive any single install of the extension.
 *
 * Like the other extension features, this one has no view and runs for the
 * lifetime of the component set (see [WebExtensionActionsHost]).
 */
class DeeplTranslatorFeature(
    private var engine: Engine,
    private var store: BrowserStore,
) {
    companion object {
        private val logger = Logger("DeeplTranslator")

        internal const val DEEPL_TRANSLATOR_EXTENSION_ID = "deepl-translator@weblibre.eu"
        internal const val DEEPL_TRANSLATOR_CONTENT_PORT = "weblibreDeeplTranslator"
        internal const val DEEPL_TRANSLATOR_EXTENSION_URL =
            "resource://android/assets/extensions/deepl_translator/"

        internal const val EVENTS_CHANNEL_NAME =
            "eu.weblibre.flutter_mozilla_components/deepl_translator_events"

        private val mainHandler = Handler(Looper.getMainLooper())
        private var eventChannel: MethodChannel? = null
        private val ports = mutableMapOf<String, Port>()

        /** Called from [eu.weblibre.flutter_mozilla_components.api.DeeplTranslatorApiImpl]. */
        internal fun attachChannel(messenger: BinaryMessenger) {
            eventChannel = MethodChannel(messenger, EVENTS_CHANNEL_NAME)
        }

        /** Called from [eu.weblibre.flutter_mozilla_components.api.DeeplTranslatorApiImpl]. */
        internal fun detachChannel() {
            eventChannel = null
        }

        internal fun sendEvent(tabId: String, message: JSONObject) {
            val payload = mutableMapOf<String, Any?>("tabId" to tabId)
            for (key in message.keys()) {
                payload[key] = message.opt(key)
            }

            mainHandler.post {
                eventChannel?.invokeMethod("onDeeplEvent", payload)
            }
        }

        /**
         * Sends [command] down the content-script port of [tabId].
         *
         * Returns a status for Dart: `ok`, `no_engine` (no components yet),
         * `no_port` (the page's content script has not connected - a page
         * still loading, or one loaded before the extension installed; a
         * reload connects it), or `port_closed` (the port was dead).
         *
         * Ports of tabs that no longer exist are pruned on the way, so a
         * long session of opening and closing tabs cannot grow the registry
         * without bound.
         */
        internal fun dispatch(tabId: String, command: JSONObject): String {
            val components = GlobalComponents.components ?: return "no_engine"

            val openTabs = components.core.store.state.tabs.map { it.id }.toSet()
            ports.keys.retainAll(openTabs)

            val port = ports[tabId] ?: return "no_port"

            return try {
                port.postMessage(command)
                "ok"
            } catch (e: Exception) {
                ports.remove(tabId)
                logger.warn("Failed to send DeepL command to tab $tabId", e)
                "port_closed"
            }
        }
    }

    private class ContentMessageHandler(
        private var tabId: String,
    ) : MessageHandler {
        override fun onPortConnected(port: Port) {
            ports[tabId] = port
            logger.debug("Port connected for tab $tabId")
        }

        override fun onPortMessage(message: Any, port: Port) {
            if (message is JSONObject) {
                sendEvent(tabId, message)
            }
        }
    }

    private var sessionScope: CoroutineScope? = null

    private var extensionController = BuiltInWebExtensionController(
        DEEPL_TRANSLATOR_EXTENSION_ID,
        DEEPL_TRANSLATOR_EXTENSION_URL,
        DEEPL_TRANSLATOR_CONTENT_PORT,
    )

    fun start() {
        extensionController.install(
            engine,
            onSuccess = { extension ->
                sessionScope = store.flowScoped(dispatcher = Dispatchers.Main) { flow ->
                    flow.map { it.tabs }
                        .filterChanged { it.engineState.engineSession }
                        .collect { state ->
                            val engineSession = state.engineState.engineSession ?: return@collect

                            if (extension.hasContentMessageHandler(
                                    engineSession,
                                    DEEPL_TRANSLATOR_CONTENT_PORT,
                                )
                            ) {
                                return@collect
                            }

                            extension.registerContentMessageHandler(
                                engineSession,
                                DEEPL_TRANSLATOR_CONTENT_PORT,
                                ContentMessageHandler(state.id),
                            )
                        }
                }
            },
            onError = { throwable ->
                logger.error("Failed to install DeepL translator extension: ", throwable)
            },
        )
    }

    fun stop() {
        sessionScope?.cancel()
        sessionScope = null
        ports.clear()
    }
}
