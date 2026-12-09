/*
 * Copyright (c) 2024-2026 Fabian Freund.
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

import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:weblibre/core/design/display_features.dart';
import 'package:weblibre/core/logger.dart';
import 'package:weblibre/features/geckoview/domain/providers.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_detail_state.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_session.dart';
import 'package:weblibre/features/translation/domain/repositories/translation_settings.dart';
import 'package:weblibre/features/translation/presentation/controllers/deepl_translation_state.dart';
import 'package:weblibre/features/translation/presentation/utils/translation_sheet_l10n.dart';
import 'package:weblibre/features/user/data/providers.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/utils/ui_helper.dart' as ui_helper;

enum _TranslatePhase { idle, submitting, processing }

/// Engine language codes DeepL can translate *from* (its source set; note
/// generic EN and PT are valid sources), in DeepL's own casing.
const Map<String, String> _deeplSourceCodes = {
  'ar': 'AR', 'bg': 'BG', 'cs': 'CS', 'da': 'DA', 'de': 'DE', 'el': 'EL',
  'en': 'EN', 'es': 'ES', 'et': 'ET', 'fi': 'FI', 'fr': 'FR', 'hu': 'HU',
  'id': 'ID', 'it': 'IT', 'ja': 'JA', 'ko': 'KO', 'lt': 'LT', 'lv': 'LV',
  'nb': 'NB', 'nl': 'NL', 'pl': 'PL', 'pt': 'PT', 'ro': 'RO', 'ru': 'RU',
  'sk': 'SK', 'sl': 'SL', 'sv': 'SV', 'tr': 'TR', 'uk': 'UK', 'zh': 'ZH',
};

/// Engine language codes DeepL can translate *to* (its target set, where
/// English and Portuguese demand a variant).
const Map<String, String> _deeplTargetCodes = {
  'ar': 'AR', 'bg': 'BG', 'cs': 'CS', 'da': 'DA', 'de': 'DE', 'el': 'EL',
  'en': 'EN-US', 'es': 'ES', 'et': 'ET', 'fi': 'FI', 'fr': 'FR',
  'hu': 'HU', 'id': 'ID', 'it': 'IT', 'ja': 'JA', 'ko': 'KO', 'lt': 'LT',
  'lv': 'LV', 'nb': 'NB', 'nl': 'NL', 'pl': 'PL', 'pt': 'PT-BR',
  'ro': 'RO', 'ru': 'RU', 'sk': 'SK', 'sl': 'SL', 'sv': 'SV', 'tr': 'TR',
  'uk': 'UK', 'zh': 'ZH',
};

Future<void> showTranslationBottomSheet(
  BuildContext context, {
  required String selectedTabId,
}) {
  unawaited(
    GeckoTabService().syncEvents(onTranslationStateChange: true).catchError((
      Object e,
      StackTrace s,
    ) {
      logger.w(
        'Failed to refresh translation state before opening sheet',
        error: e,
        stackTrace: s,
      );
    }),
  );

  return showModalBottomSheet(
    context: context,
    anchorPoint: preferredAnchorPoint(MediaQuery.of(context)),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (context) => TranslationBottomSheet(selectedTabId: selectedTabId),
  );
}

class TranslationBottomSheet extends HookConsumerWidget {
  final String selectedTabId;

  const TranslationBottomSheet({super.key, required this.selectedTabId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final strings = translationSheetL10n(context);
    final colorScheme = Theme.of(context).colorScheme;

    final settings =
        ref.watch(translationSettingsProvider).value ??
        TranslationSettings.empty;
    final provider = settings.provider;

    final translationState = ref.watch(
      tabTranslationStateProvider(selectedTabId),
    );
    final engineState = ref.watch(translationEngineStateProvider);

    final fromLanguages = engineState?.fromLanguages?.nonNulls.toList() ?? [];
    final toLanguages = engineState?.toLanguages?.nonNulls.toList() ?? [];

    final deeplState =
        ref.watch(deeplTabTranslationProvider)[selectedTabId] ??
        const DeeplTabTranslationState();

    final suggestedFrom =
        translationState.detectedLanguageCode ??
        translationState.requestedFromLanguage;
    final suggestedTo =
        translationState.userPreferredLanguageCode ??
        translationState.requestedToLanguage;

    final selectedFrom = useState<String?>(suggestedFrom);
    final selectedTo = useState<String?>(suggestedTo);

    useEffect(() {
      if (selectedFrom.value == null && suggestedFrom != null) {
        selectedFrom.value = suggestedFrom;
      }
      if (selectedTo.value == null && suggestedTo != null) {
        selectedTo.value = suggestedTo;
      }
      return null;
    }, [suggestedFrom, suggestedTo]);

    final isTranslated = provider == TranslationProvider.deepl
        ? deeplState.translated
        : translationState.isTranslated;
    final isProcessing = provider == TranslationProvider.deepl
        ? deeplState.busy
        : translationState.isTranslateProcessing;
    final hasError = provider == TranslationProvider.deepl
        ? deeplState.error != null
        : translationState.hasError;
    final errorName = provider == TranslationProvider.deepl
        ? deeplState.error
        : translationState.translationErrorName;
    final translatePhase = useState(_TranslatePhase.idle);

    // The DeepL dispatch itself is awaited; the translation it starts is
    // reported by events, so a dispatch that never connects (no port) has
    // to land as an error without any event ever arriving.
    final deeplDispatchError = useState<String?>(null);

    // The sheet closes itself when a DeepL translation finishes, matching
    // the built-in engine's sheet; only on the *transition* into
    // translated, so opening the sheet on a page that is already
    // translated does not pop it straight away.
    final deeplWasTranslated = usePrevious(deeplState.translated);
    useEffect(() {
      if (provider == TranslationProvider.deepl &&
          deeplWasTranslated == false &&
          deeplState.translated &&
          !deeplState.busy) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) Navigator.pop(context);
        });
      }
      return null;
    }, [deeplState.translated, deeplState.busy, deeplWasTranslated]);

    final effectiveProcessing =
        isProcessing || translatePhase.value != _TranslatePhase.idle;

    useEffect(() {
      switch (translatePhase.value) {
        case _TranslatePhase.idle:
          return null;
        case _TranslatePhase.submitting:
          if (isProcessing) {
            translatePhase.value = _TranslatePhase.processing;
          } else if (hasError) {
            translatePhase.value = _TranslatePhase.idle;
          }
          return null;
        case _TranslatePhase.processing:
          if (!isProcessing && (isTranslated || hasError)) {
            translatePhase.value = _TranslatePhase.idle;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (context.mounted) Navigator.pop(context);
            });
          }
          // Otherwise stay in processing — transient stop during retranslate.
          return null;
      }
    }, [isProcessing, isTranslated, hasError, translatePhase.value]);

    // With DeepL, the target language must be one DeepL accepts: the sheet
    // may suggest a language the mapping does not cover (the engine's list
    // is larger), and sending it would only fail at the API - or worse,
    // null-crash on the lookup below.
    final canTranslate =
        selectedTo.value != null &&
        selectedFrom.value != selectedTo.value &&
        !effectiveProcessing &&
        (provider != TranslationProvider.deepl ||
            _deeplTargetCodes.containsKey(selectedTo.value));

    final shownFromLanguages =
        provider == TranslationProvider.deepl
            ? fromLanguages
                  .where((lang) => _deeplSourceCodes.containsKey(lang.code))
                  .toList()
            : fromLanguages;
    final shownToLanguages =
        provider == TranslationProvider.deepl
            ? toLanguages
                  .where((lang) => _deeplTargetCodes.containsKey(lang.code))
                  .toList()
            : toLanguages;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Row(
              children: [
                Icon(Icons.translate, color: colorScheme.primary),
                const SizedBox(width: 8),
                Text(
                  l10n.browser_menuTranslatePage,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const Spacer(),
                if (effectiveProcessing)
                  const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
              ],
            ),
            const SizedBox(height: 12),

            // Provider selector: the built-in engine (offline, whole page)
            // or the fork's DeepL extension (user's own key).
            Row(
              children: [
                Text(
                  strings.providerLabel,
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: SegmentedButton<TranslationProvider>(
                    segments: [
                      ButtonSegment(
                        value: TranslationProvider.builtin,
                        label: Text(strings.providerBuiltin),
                      ),
                      ButtonSegment(
                        value: TranslationProvider.deepl,
                        label: Text(strings.providerDeepl),
                      ),
                    ],
                    selected: {provider},
                    onSelectionChanged: (selection) {
                      unawaited(
                        setTranslationProvider(
                          ref.read(userDatabaseProvider),
                          selection.first,
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),

            // DeepL: key card + progress line
            if (provider == TranslationProvider.deepl) ...[
              const SizedBox(height: 12),
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => unawaited(
                  showDeeplKeyDialog(
                    context,
                    ref: ref,
                    initial: settings.deeplApiKey,
                  ),
                ),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: settings.hasDeeplApiKey
                        ? colorScheme.surfaceContainerHighest
                        : colorScheme.errorContainer.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        settings.hasDeeplApiKey ? Icons.key : Icons.key_off,
                        size: 20,
                        color: settings.hasDeeplApiKey
                            ? colorScheme.primary
                            : colorScheme.error,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          settings.hasDeeplApiKey
                              ? strings.keySaved
                              : strings.keyMissing,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      const SizedBox(width: 8),
                      TextButton(
                        onPressed: () => unawaited(
                          showDeeplKeyDialog(
                            context,
                            ref: ref,
                            initial: settings.deeplApiKey,
                          ),
                        ),
                        child: Text(
                          settings.hasDeeplApiKey
                              ? strings.changeKey
                              : strings.addKey,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 16),

            // From language dropdown
            _LanguageDropdown(
              label: l10n.browser_translateFromLabel,
              languages: shownFromLanguages,
              selectedCode: selectedFrom.value,
              onChanged: effectiveProcessing
                  ? null
                  : (code) => selectedFrom.value = code,
            ),
            const SizedBox(height: 12),

            // To language dropdown
            _LanguageDropdown(
              label: l10n.browser_translateToLabel,
              languages: shownToLanguages,
              selectedCode: selectedTo.value,
              onChanged: effectiveProcessing
                  ? null
                  : (code) => selectedTo.value = code,
            ),
            const SizedBox(height: 16),

            // Error display
            if (hasError && errorName != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    provider == TranslationProvider.deepl
                        ? strings.errorMessage(errorName)
                        : l10n.browser_translationError(errorName),
                    style: TextStyle(color: colorScheme.onErrorContainer),
                  ),
                ),
              ),

            // DeepL: dispatch error (no event ever arrives for these)
            if (provider == TranslationProvider.deepl &&
                deeplDispatchError.value != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    strings.errorMessage(deeplDispatchError.value!),
                    style: TextStyle(color: colorScheme.onErrorContainer),
                  ),
                ),
              ),

            // DeepL: progress / budget notice
            if (provider == TranslationProvider.deepl &&
                effectiveProcessing &&
                deeplState.progressTotal != null &&
                deeplState.progressTotal! > 0)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  '${deeplState.progressDone ?? 0}/${deeplState.progressTotal}',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            if (provider == TranslationProvider.deepl && deeplState.capped)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  strings.capped,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colorScheme.tertiary,
                  ),
                ),
              ),

            // Action buttons
            Row(
              children: [
                if (isTranslated)
                  Expanded(
                    child: OutlinedButton(
                      onPressed: effectiveProcessing
                          ? null
                          : () async {
                              if (provider == TranslationProvider.deepl) {
                                await ref
                                    .read(deeplTabTranslationProvider.notifier)
                                    .restore(tabId: selectedTabId);
                                if (context.mounted) Navigator.pop(context);
                                return;
                              }

                              try {
                                await ref
                                    .read(
                                      tabSessionProvider(
                                        tabId: selectedTabId,
                                      ).notifier,
                                    )
                                    .translateRestore();
                              } catch (e) {
                                if (context.mounted) {
                                  ui_helper.showErrorMessage(
                                    context,
                                    l10n.browser_failedToRestorePage,
                                  );
                                }
                              }
                              if (context.mounted) Navigator.pop(context);
                            },
                      child: Text(l10n.browser_showOriginal),
                    ),
                  ),
                if (isTranslated) const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: canTranslate
                        ? () async {
                            if (provider == TranslationProvider.deepl) {
                              if (!settings.hasDeeplApiKey) {
                                unawaited(
                                  showDeeplKeyDialog(
                                    context,
                                    ref: ref,
                                    initial: settings.deeplApiKey,
                                  ),
                                );
                                return;
                              }

                              deeplDispatchError.value = null;
                              translatePhase.value = _TranslatePhase.submitting;
                              final status = await ref
                                  .read(deeplTabTranslationProvider.notifier)
                                  .translate(
                                    tabId: selectedTabId,
                                    apiKey: settings.deeplApiKey,
                                    sourceLang: selectedFrom.value != null
                                        ? _deeplSourceCodes[selectedFrom.value]
                                        : null,
                                    targetLang:
                                        _deeplTargetCodes[selectedTo.value]!,
                                  );

                              if (status != 'ok') {
                                translatePhase.value = _TranslatePhase.idle;
                                deeplDispatchError.value = status;
                              } else {
                                // Dispatched: from here the content script's
                                // events drive `busy`/`translated`.
                                translatePhase.value = _TranslatePhase.idle;
                              }
                              return;
                            }

                            translatePhase.value = _TranslatePhase.submitting;
                            try {
                              await ref
                                  .read(
                                    tabSessionProvider(
                                      tabId: selectedTabId,
                                    ).notifier,
                                  )
                                  .translate(
                                    fromLanguage: selectedFrom.value!,
                                    toLanguage: selectedTo.value!,
                                  );
                            } catch (e) {
                              translatePhase.value = _TranslatePhase.idle;
                              if (context.mounted) {
                                ui_helper.showErrorMessage(
                                  context,
                                  l10n.browser_failedToTranslatePage,
                                );
                              }
                            }
                          }
                        : null,
                    child: Text(
                      isTranslated
                          ? l10n.browser_retranslate
                          : l10n.browser_translateAction,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The DeepL API key dialog: one field, saved straight into the settings
/// database. Free keys end with `:fx`; the hint says so because the
/// endpoint is chosen from that suffix.
Future<void> showDeeplKeyDialog(
  BuildContext context, {
  required WidgetRef ref,
  required String initial,
}) {
  final strings = translationSheetL10n(context);
  final materialL10n = MaterialLocalizations.of(context);
  final controller = TextEditingController(text: initial);

  return showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(strings.keyDialogLabel),
      content: TextField(
        controller: controller,
        obscureText: true,
        autocorrect: false,
        enableSuggestions: false,
        decoration: InputDecoration(
          labelText: strings.keyDialogLabel,
          helperText: strings.keyDialogHint,
          helperMaxLines: 3,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: Text(materialL10n.cancelButtonLabel),
        ),
        FilledButton(
          onPressed: () async {
            await setDeeplApiKey(
              ref.read(userDatabaseProvider),
              controller.text,
            );
            if (dialogContext.mounted) {
              Navigator.pop(dialogContext);
            }
          },
          child: Text(materialL10n.saveButtonLabel),
        ),
      ],
    ),
  );
}

class _LanguageDropdown extends StatelessWidget {
  final String label;
  final List<TranslationLanguage> languages;
  final String? selectedCode;
  final ValueChanged<String?>? onChanged;

  const _LanguageDropdown({
    required this.label,
    required this.languages,
    required this.selectedCode,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    // Ensure selectedCode exists in the list, otherwise use null
    final effectiveSelection = languages.any((l) => l.code == selectedCode)
        ? selectedCode
        : null;

    return DropdownButtonFormField<String>(
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      ),
      initialValue: effectiveSelection,
      isExpanded: true,
      items: languages
          .map(
            (lang) => DropdownMenuItem(
              value: lang.code,
              child: Text(lang.localizedDisplayName),
            ),
          )
          .toList(),
      onChanged: onChanged,
    );
  }
}
