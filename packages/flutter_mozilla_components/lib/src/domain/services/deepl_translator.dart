/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

import 'dart:async';

import 'package:flutter/services.dart';

/// One report from a tab's `deepl_translator` content script.
class DeeplTranslatorEvent {
  /// The tab whose page reported it.
  final String tabId;

  /// `ready` (script connected), `start`, `progress`, `done`, `restored`,
  /// `busy` (a command arrived while one was running), `error`.
  final String type;

  /// Progress: items translated so far / total items.
  final int? done;
  final int? total;

  /// Completion: how many text nodes were translated.
  final int? translated;

  /// Whether the character budget cut the translation short.
  final bool? capped;

  /// Error name: `auth`, `quota`, `api`, `network`, `no_key`, `no_target`,
  /// `js`, or anything the script could not classify.
  final String? error;

  /// Human-readable detail (API message, HTTP status...).
  final String? message;

  const DeeplTranslatorEvent({
    required this.tabId,
    required this.type,
    this.done,
    this.total,
    this.translated,
    this.capped,
    this.error,
    this.message,
  });
}

/// Dart's side of the `deepl_translator` built-in extension.
///
/// Two plain method channels, no Pigeon (so the generated API surface is
/// untouched, exactly like the hibernation service):
///
/// - the command channel sends `translate` / `restore` for one tab and
///   answers a status string: `ok`, `no_engine`, `no_port` (the page's
///   content script has not connected - still loading, or loaded before the
///   extension installed; a reload connects it), or `port_closed`;
/// - the events channel receives `onDeeplEvent` messages with the content
///   script's progress and results.
///
/// Static on purpose: the service is stateless besides the shared stream,
/// and the events are app-global.
class DeeplTranslatorService {
  static const _commandChannel = MethodChannel(
    'eu.weblibre.flutter_mozilla_components/deepl_translator',
  );
  static const _eventsChannel = MethodChannel(
    'eu.weblibre.flutter_mozilla_components/deepl_translator_events',
  );

  static final _eventsController =
      StreamController<DeeplTranslatorEvent>.broadcast();
  static bool _handlerInstalled = false;

  /// Broadcast stream of the content scripts' reports, for all tabs.
  static Stream<DeeplTranslatorEvent> get events {
    _installHandler();
    return _eventsController.stream;
  }

  static void _installHandler() {
    if (_handlerInstalled) {
      return;
    }
    _handlerInstalled = true;

    _eventsChannel.setMethodCallHandler((call) async {
      if (call.method == 'onDeeplEvent') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        _eventsController.add(
          DeeplTranslatorEvent(
            tabId: args['tabId'] as String? ?? '',
            type: args['type'] as String? ?? '',
            done: args['done'] as int?,
            total: args['total'] as int?,
            translated: args['translated'] as int?,
            capped: args['capped'] as bool?,
            error: args['error'] as String?,
            message: args['message'] as String?,
          ),
        );
      }
    });
  }

  /// Asks the page in [tabId] to translate its visible text nodes.
  ///
  /// [sourceLang] may be null or empty for auto-detect. Returns the
  /// dispatch status; the translation itself is reported on [events].
  static Future<String> translate({
    required String tabId,
    required String apiKey,
    String? sourceLang,
    required String targetLang,
  }) async {
    final status = await _commandChannel.invokeMethod<String>('translate', {
      'tabId': tabId,
      'apiKey': apiKey,
      'sourceLang': sourceLang,
      'targetLang': targetLang,
    });

    return status ?? 'error';
  }

  /// Asks the page in [tabId] to put its original text back.
  static Future<String> restore({required String tabId}) async {
    final status = await _commandChannel.invokeMethod<String>('restore', {
      'tabId': tabId,
    });

    return status ?? 'error';
  }
}
