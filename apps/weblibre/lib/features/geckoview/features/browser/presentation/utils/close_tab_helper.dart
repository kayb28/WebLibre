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
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU Affero General Public License for more details.
 *
 * You should have received a copy of the GNU Affero General Public License
 * along with this program. If not, see <http://www.gnu.org/licenses/>.
 */
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:weblibre/core/providers/provider_read.dart';
import 'package:weblibre/domain/entities/remembered_prompt.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_state.dart';
import 'package:weblibre/features/geckoview/domain/repositories/tab.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/tab_mode.dart';
import 'package:weblibre/features/keep_alive/domain/services/chat_session.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/widgets/remembered_prompt.dart';
import 'package:weblibre/utils/ui_helper.dart' as ui_helper;

/// Strings for the generating-tab close guard, resolved from the ambient
/// locale.
///
/// Kept beside the guard instead of the ARB pipeline for the same reason as
/// the tab-hibernation tile (see `tabHibernationL10n`): the merged l10n
/// template and the generated localizations cannot be regenerated remotely,
/// so this stays self-contained until the keys can be folded into
/// `settings_en.arb` with a local `melos run build-l10n`.
class GeneratingCloseStrings {
  final String title;
  final String body;

  const GeneratingCloseStrings({required this.title, required this.body});
}

GeneratingCloseStrings generatingCloseL10n(BuildContext context) {
  final language = Localizations.maybeLocaleOf(context)?.languageCode;

  return switch (language) {
    'de' => const GeneratingCloseStrings(
      title: 'Antwort wird noch geschrieben',
      body:
          'Der Chat dieses Tabs generiert noch eine Antwort. Diesen Tab '
          'trotzdem schließen?',
    ),
    'es' => const GeneratingCloseStrings(
      title: 'Respuesta en curso',
      body:
          'El chat de esta pestaña está generando una respuesta. '
          '¿Cerrar la pestaña de todos modos?',
    ),
    'id' => const GeneratingCloseStrings(
      title: 'Jawaban sedang dibuat',
      body: 'Obrolan di tab ini masih membuat jawaban. Tutup tab ini juga?',
    ),
    'ru' => const GeneratingCloseStrings(
      title: 'Ответ ещё формируется',
      body:
          'Чат в этой вкладке всё ещё формирует ответ. Всё равно закрыть '
          'вкладку?',
    ),
    'zh' => const GeneratingCloseStrings(
      title: '回复仍在生成中',
      body: '此标签页中的聊天仍在生成回复。仍要关闭该标签页吗？',
    ),
    _ => const GeneratingCloseStrings(
      title: 'Answer still streaming',
      body:
          "This tab's chat is still generating a response. Close the tab "
          'anyway?',
    ),
  };
}

/// Whether this tab's chat has a generation in progress: the same condition
/// the keep-alive service protects (see `isActiveGeneration`) - stabilizing
/// inside its trust window counts, completed does not.
bool isTabGenerating(ProviderRead read, String tabId) {
  final session = read(chatSessionsProvider)[tabId];
  return session != null && isActiveGeneration(session);
}

/// Asks before a tab whose chat is mid-generation is closed. Closing the tab
/// ends the stream mid-answer - the very stream the keep-alive service
/// exists to protect - and undo cannot bring back what was never sent.
///
/// The answer is never remembered on purpose: the question is only worth
/// asking while an answer is on the line, and the guard exists precisely so
/// closing stays a deliberate act.
Future<bool> confirmCloseWhileGenerating(BuildContext context) async {
  final strings = generatingCloseL10n(context);
  final l10n = AppLocalizations.of(context);

  final result = await showRememberablePromptDialog<PromptConfirmation>(
    context,
    builder: (dialogContext) => RememberablePromptDialog<PromptConfirmation>(
      icon: const Icon(Icons.auto_awesome_outlined),
      title: Text(strings.title),
      content: Text(strings.body),
      answers: [
        PromptAnswerAction(
          answer: PromptConfirmation.confirmed,
          label: l10n.common_close,
          primary: true,
        ),
      ],
      offerRemember: false,
    ),
  );

  return result?.answer == PromptConfirmation.confirmed;
}

/// The generating guard alone, for close paths that do not run the full
/// contract (the tab grid closes the tab directly, after its own subtree
/// confirm): asks only when this tab is generating, and never blocks
/// otherwise.
///
/// Returns whether to go ahead with the close.
Future<bool> confirmCloseWhileGeneratingIfNeeded(
  BuildContext context,
  ProviderRead read,
  String tabId,
) async {
  if (!isTabGenerating(read, tabId)) {
    return true;
  }
  if (!context.mounted) {
    return false;
  }
  return confirmCloseWhileGenerating(context);
}

/// Closes [tabId] with the shared UX contract: confirm before closing the
/// tab of a chat still generating an answer or the last tab of an isolation
/// group, then offer undo via snackbar.
Future<void> closeTabWithConfirmationAndUndo(
  BuildContext context,
  WidgetRef ref,
  String tabId,
) => closeTabWithConfirmationAndUndoUsing(context, ref.read, tabId);

/// [closeTabWithConfirmationAndUndo] for callers holding a provider [Ref]
/// rather than a widget, such as the browser action dispatcher.
Future<void> closeTabWithConfirmationAndUndoUsing(
  BuildContext context,
  ProviderRead read,
  String tabId,
) async {
  // Confirm before killing a generation in progress; a closed tab's state
  // lingers only seconds for the undo toast, so there is no coming back.
  if (!await confirmCloseWhileGeneratingIfNeeded(context, read, tabId)) {
    return;
  }

  // Confirm before closing the last tab in an isolation group
  final tabState = read(tabStateProvider(tabId));
  if (tabState != null && tabState.tabMode is IsolatedTabMode) {
    final allStates = read(tabStatesProvider);
    final groupCount = allStates.values
        .where((s) => s.isolationContextId == tabState.isolationContextId)
        .length;
    if (groupCount <= 1 && context.mounted) {
      final confirmed = await ui_helper.confirmIsolatedTabClose(context, read);
      if (!confirmed) return;
    }
  }

  await read(tabRepositoryProvider.notifier).closeTab(tabId);

  if (context.mounted) {
    ui_helper.showTabUndoClose(
      context,
      read(tabRepositoryProvider.notifier).undoClose,
    );
  }
}
