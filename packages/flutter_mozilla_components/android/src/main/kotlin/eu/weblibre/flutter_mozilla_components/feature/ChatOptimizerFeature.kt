/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.feature

import mozilla.components.concept.engine.Engine
import mozilla.components.support.base.log.logger.Logger
import mozilla.components.support.webextensions.BuiltInWebExtensionController

/**
 * Installs the chat_optimizer built-in web extension: a content script on the
 * big chat sites that collapses turns far above the recent window once a
 * conversation grows long, keeping layout and paint cheap while the answer
 * streams at the bottom. One tap on the reveal button brings the hidden turns
 * back; the optimization is entirely in-page, so the site's data model never
 * sees it.
 *
 * Unlike [ChatDetectorFeature] there is no port traffic and no Dart event to
 * relay, so this feature only owns the install and runs for the lifetime of
 * the component set (see [WebExtensionActionsHost]): the content script must
 * already be at work in a backgrounded tab, which is exactly when a heavy
 * chat keeps the whole process sluggish.
 *
 * The controller is constructed in the same shape as ChatDetectorFeature's on
 * purpose - one install path for every built-in, and a port name registered
 * but never connected here costs nothing (this extension's content script
 * never calls connectNative, so no nativeMessaging permission is declared).
 */
class ChatOptimizerFeature(
    private var engine: Engine,
) {
    companion object {
        internal const val CHAT_OPTIMIZER_EXTENSION_ID = "chat-optimizer@weblibre.eu"
        internal const val CHAT_OPTIMIZER_CONTENT_PORT = "weblibreChatOptimizer"
        internal const val CHAT_OPTIMIZER_EXTENSION_URL =
            "resource://android/assets/extensions/chat_optimizer/"
    }

    private val logger = Logger("ChatOptimizer")

    private var extensionController = BuiltInWebExtensionController(
        CHAT_OPTIMIZER_EXTENSION_ID,
        CHAT_OPTIMIZER_EXTENSION_URL,
        CHAT_OPTIMIZER_CONTENT_PORT,
    )

    fun start() {
        extensionController.install(
            engine,
            onSuccess = {
                logger.debug("chat optimizer extension installed")
            },
            onError = { throwable ->
                logger.error("Failed to install chat optimizer extension: ", throwable)
            },
        )
    }

    fun stop() {
        // Nothing to stop: no background script, no port, no observer into
        // the store. The extension's lifetime is the engine's own.
    }
}
