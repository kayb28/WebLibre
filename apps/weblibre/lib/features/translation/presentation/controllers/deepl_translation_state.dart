/*
 * Copyright (c) 2026 kayb28 and contributors.
 *
 * This file is part of WebLibre
 * (see https://weblibre.eu).
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU Affero General Public License as
 * published by the Free Software Foundation, either version 3 of the
 * License, or (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
 * GNU Affero General Public License for more details.
 *
 * You should have received a copy of the GNU Affero General Public License
 * along with this program. If not, see <http://www.gnu.org/licenses/>.
 */
import 'dart:async';

import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:weblibre/core/logger.dart';
import 'package:weblibre/features/user/data/providers.dart';

import '../../domain/repositories/translation_settings.dart';

/// The DeepL translation state of one tab, as reported by its content
/// script.
class DeeplTabTranslationState {
  /// A translation is running (commands are rejected while true).
  final bool busy;

  /// The page currently shows translated text.
  final bool translated;

  /// Batch progress: text nodes done / total, while busy.
  final int? progressDone;
  final int? progressTotal;

  /// The last translation hit the extension's character budget and only
  /// covered the page up to it.
  final bool capped;

  /// The last error name: a content-script error (`auth`, `quota`, `api`,
  /// `network`, ...) or a dispatch status (`no_port`, `no_engine`,
  /// `port_closed`).
  final String? error;

  const DeeplTabTranslationState({
    this.busy = false,
    this.translated = false,
    this.progressDone,
    this.progressTotal,
    this.capped = false,
    this.error,
  });

  DeeplTabTranslationState copyWith({
    bool? busy,
    bool? translated,
    int? progressDone,
    int? progressTotal,
    bool? capped,
    String? error,
  }) {
    return DeeplTabTranslationState(
      busy: busy ?? this.busy,
      translated: translated ?? this.translated,
      progressDone: progressDone ?? this.progressDone,
      progressTotal: progressTotal ?? this.progressTotal,
      capped: capped ?? this.capped,
      error: error,
    );
  }
}

/// Per-tab DeepL translation state, driven by the content scripts' events.
///
/// Written in manual Riverpod syntax for the same reason as the tab
/// hibernation notifier: everything around here is generated, and this
/// provider's shape (a map updated by a service stream) does not need
/// codegen. The provider is created once, early - the translation sheet
/// reads it; nothing renders the state until the sheet does.
final deeplTabTranslationProvider =
    NotifierProvider<DeeplTabTranslationNotifier, Map<String, DeeplTabTranslationState>>(
      DeeplTabTranslationNotifier.new,
    );

class DeeplTabTranslationNotifier
    extends Notifier<Map<String, DeeplTabTranslationState>> {
  StreamSubscription<DeeplTranslatorEvent>? _sub;

  @override
  Map<String, DeeplTabTranslationState> build() {
    _sub?.cancel();
    _sub = DeeplTranslatorService.events.listen(
      _onEvent,
      onError: (Object error, StackTrace stackTrace) {
        logger.e(
          'Error in DeepL translator events',
          error: error,
          stackTrace: stackTrace,
        );
      },
    );

    ref.onDispose(() {
      _sub?.cancel();
      _sub = null;
    });

    return const {};
  }

  void _onEvent(DeeplTranslatorEvent event) {
    if (event.tabId.isEmpty) return;

    final current = state[event.tabId] ?? const DeeplTabTranslationState();

    switch (event.type) {
      case 'ready':
        // A fresh content script means a fresh page: whatever translation
        // state the old page left behind is gone with it.
        _set(event.tabId, const DeeplTabTranslationState());
      case 'start':
        _set(
          event.tabId,
          current.copyWith(busy: true, error: null, capped: false),
        );
      case 'progress':
        _set(
          event.tabId,
          current.copyWith(
            busy: true,
            progressDone: event.done,
            progressTotal: event.total,
          ),
        );
      case 'done':
        _set(
          event.tabId,
          DeeplTabTranslationState(
            busy: false,
            translated: (event.translated ?? 0) > 0,
            progressDone: event.translated,
            progressTotal: event.translated,
            capped: event.capped ?? false,
          ),
        );
      case 'restored':
        _set(
          event.tabId,
          current.copyWith(busy: false, translated: false, capped: false),
        );
      case 'busy':
        _set(event.tabId, current.copyWith(busy: true));
      case 'error':
        _set(
          event.tabId,
          current.copyWith(busy: false, error: event.error ?? 'api'),
        );
    }
  }

  void _set(String tabId, DeeplTabTranslationState value) {
    state = {...state, tabId: value};
  }

  /// Sends a translate command for [tabId] with the persisted settings.
  ///
  /// Returns the dispatch status (`ok`, `no_port`, ...) so the sheet can
  /// turn it into an actionable message; anything after dispatch arrives
  /// as events and lands in the state.
  Future<String> translate({
    required String tabId,
    required String apiKey,
    String? sourceLang,
    required String targetLang,
  }) {
    return DeeplTranslatorService.translate(
      tabId: tabId,
      apiKey: apiKey,
      sourceLang: sourceLang,
      targetLang: targetLang,
    );
  }

  /// Sends a restore command for [tabId].
  Future<String> restore({required String tabId}) {
    return DeeplTranslatorService.restore(tabId: tabId);
  }
}

/// Reads the current translation provider, falling back to the built-in
/// engine while the settings stream is still loading.
TranslationProvider currentTranslationProvider(Ref ref) {
  final settings = ref.read(translationSettingsProvider).value;
  return settings?.provider ?? TranslationProvider.builtin;
}

/// Saves the provider and returns after the settings stream has seen it.
Future<void> saveTranslationProvider(Ref ref, TranslationProvider provider) {
  final db = ref.read(userDatabaseProvider);
  return setTranslationProvider(db, provider);
}
