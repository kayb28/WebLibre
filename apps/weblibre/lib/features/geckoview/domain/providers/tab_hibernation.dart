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

import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:weblibre/core/logger.dart';
import 'package:weblibre/core/providers/persisted_bool.dart';
import 'package:weblibre/features/geckoview/domain/providers.dart';
import 'package:weblibre/features/geckoview/domain/providers/selected_tab.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_list.dart';
import 'package:weblibre/features/keep_alive/domain/repositories/hibernation_settings.dart';
import 'package:weblibre/features/keep_alive/domain/services/chat_session.dart';

/// How often idle background tabs are considered for suspension. The sweep
/// is cheap (a map walk and one native call when candidates exist), so a
/// short interval only makes hibernation kick in closer to the deadline.
const _sweepInterval = Duration(minutes: 1);

/// Tab ids whose engine sessions the hibernation policy has suspended.
///
/// The policy is native; this provider only drives it and mirrors its
/// result. [TabHibernation._sweep] sends the idle background tab ids over
/// [GeckoTabHibernationService.suspendTabs]; the store suspends the ones
/// that may be suspended (never the selected tab, tabs without a live
/// engine session, crashed or initializing tabs, or tabs playing media)
/// and returns the ids it actually suspended - exactly what lands in the
/// state here. Selecting one of them wakes it natively, in the same
/// container and with its back/forward history; the badge is dropped from
/// the state the moment the selection changes.
///
/// Beyond the clock, the sweep also runs on Android memory pressure
/// (`onTrimMemory`): when the OS says it is about to reclaim processes,
/// hibernating the idle background tabs first turns an abrupt
/// content-process kill (a crash-reload for every tab that process held)
/// into a clean suspend-and-wake, and lowers the pressure the next trim
/// level would act on. See [_pressureThresholds].
///
/// Written in manual Riverpod syntax on purpose: everything around here is
/// generated, and adding an annotated provider would need codegen for a
/// provider whose only public surface is a Set.
///
/// The provider is created once, early - `TabStates.build` reads it, so the
/// sweep timer runs from startup; nothing renders the state until the tab
/// views do.
final tabHibernationProvider =
    NotifierProvider<TabHibernation, Set<String>>(TabHibernation.new);

class TabHibernation extends Notifier<Set<String>> {
  final GeckoTabHibernationService _service = GeckoTabHibernationService();

  /// The idle clock of each background tab: when it last moved to the
  /// background, or last reported content activity from there (a load, a
  /// redirect, a scripted navigation). Tabs with no entry yet start their
  /// clock at the first sweep that sees them, so a tab the engine
  /// restored from disk is never suspended the moment it loads.
  final _lastActive = <String, DateTime>{};

  StreamSubscription<TabContentState>? _contentSub;
  StreamSubscription<int>? _trimSub;
  Timer? _sweepTimer;
  bool _sweeping = false;

  @override
  Set<String> build() {
    // Toggling the setting rebuilds the notifier: the timer re-arms and the
    // badges clear (native still knows which sessions it suspended, and
    // still wakes them on selection), while the clocks survive.
    ref.watch(persistedBoolProvider(PersistedBoolKey.tabHibernation));

    // A build re-execution stops the previous timer and subscription first.
    _sweepTimer?.cancel();
    unawaited(_contentSub?.cancel());

    final eventService = ref.watch(eventServiceProvider);
    _contentSub = eventService.tabContentEvents.listen(
      (event) => _lastActive[event.id] = DateTime.now(),
      onError: (Object error, StackTrace stackTrace) {
        logger.e(
          'Error in tab content events',
          error: error,
          stackTrace: stackTrace,
        );
      },
    );

    // A selection change does two things: the tab left in the background
    // starts its idle clock now, and the tab brought forward (woken
    // natively, engine session recreated) loses its badge. No
    // fireImmediately: the state cannot be touched during the first build,
    // and a tab that is already selected needs no clock entry - it stops
    // being a suspension candidate the moment it is selected again.
    ref.listen(selectedTabProvider, (previous, next) {
      if (previous == next) return;

      if (previous != null) {
        _lastActive[previous] = DateTime.now();
      }

      if (next != null && state.contains(next)) {
        state = state.difference({next});
      }
    });

    // Closed tabs take their clocks and badges with them.
    ref.listen(tabListProvider, (_, next) {
      final open = next.value.toSet();
      _lastActive.removeWhere((id, _) => !open.contains(id));

      if (state.isNotEmpty) {
        final pruned = state.intersection(open);
        if (pruned.length != state.length) {
          state = pruned;
        }
      }
    });

    _sweepTimer = Timer.periodic(_sweepInterval, (_) {
      unawaited(_sweep());
    });

    // Memory pressure is not on a clock; see [_pressureThresholds]. The
    // stream is static on the service because each GeckoView widget owns
    // its own service instance while the signal is app-global.
    unawaited(_trimSub?.cancel());
    _trimSub = GeckoBrowserService.trimMemoryEvents.listen(_onMemoryPressure);

    ref.onDispose(() {
      _sweepTimer?.cancel();
      _sweepTimer = null;
      unawaited(_contentSub?.cancel());
      _contentSub = null;
      unawaited(_trimSub?.cancel());
      _trimSub = null;
    });

    return const {};
  }

  /// Android trim levels that trigger a pressure sweep, mapped to the idle
  /// threshold they impose. `RUNNING_MODERATE` (5) and `RUNNING_LOW` (10)
  /// relax the deadline; `RUNNING_CRITICAL` (15) and the backgrounded
  /// levels (40/60/80) suspend every eligible background tab at once.
  ///
  /// `UI_HIDDEN` (20) is deliberately absent: it reports the app going to
  /// the background, not memory pressure, and hibernating there would
  /// reload exactly the pages the user expects to find warm on return. The
  /// sweep's own guards still apply on every path: the selected tab, tabs
  /// generating, crashed, initializing, playing media, and everything
  /// native cannot suspend is never touched - and a user who turned
  /// hibernation off keeps every tab live, even under pressure.
  static const Map<int, Duration> _pressureThresholds = {
    5: Duration(minutes: 5), // TRIM_MEMORY_RUNNING_MODERATE
    10: Duration(minutes: 2), // TRIM_MEMORY_RUNNING_LOW
    15: Duration.zero, // TRIM_MEMORY_RUNNING_CRITICAL
    40: Duration.zero, // TRIM_MEMORY_BACKGROUND
    60: Duration.zero, // TRIM_MEMORY_MODERATE
    80: Duration.zero, // TRIM_MEMORY_COMPLETE
  };

  /// Reacts to an Android memory trim level with a sweep at the matching
  /// pressure threshold.
  void _onMemoryPressure(int level) {
    final override = _pressureThresholds[level];
    if (override == null) return;

    unawaited(_sweep(thresholdOverride: override));
  }

  /// Suspends the engine sessions of the background tabs idle past the
  /// configured threshold (see `tabHibernationThresholdProvider`) and adds
  /// the ones native actually suspended to the state.
  ///
  /// A [thresholdOverride] from [_onMemoryPressure] replaces the configured
  /// threshold instead of tightening it: pressure sweeps exist to act
  /// before the OS kills content processes outright, so they carry their
  /// own deadline - including zero, which suspends every eligible
  /// background tab at once.
  Future<void> _sweep({Duration? thresholdOverride}) async {
    // The method channel call is awaited; overlapping sweeps would only
    // re-send ids the guards would drop anyway.
    if (_sweeping) return;
    _sweeping = true;

    try {
      if (!ref.read(persistedBoolProvider(PersistedBoolKey.tabHibernation))) {
        return;
      }

      final tabIds = ref.read(tabListProvider).value;
      final selected = ref.read(selectedTabProvider);

      // The user-configurable idle threshold (10/30/60 minutes), read per
      // sweep so a change in settings applies on the next tick - within a
      // minute. The default while the settings stream is still loading.
      final hibernationAfter =
          thresholdOverride ??
          Duration(
            minutes:
                ref.read(tabHibernationThresholdProvider).value ??
                defaultHibernationThresholdMinutes,
          );
      final pressureImmediate = hibernationAfter == Duration.zero;

      final now = DateTime.now();
      final candidates = <String>{};

      for (final tabId in tabIds) {
        if (tabId == selected) continue;
        if (state.contains(tabId)) continue;

        // A tab streaming a chat answer must never be suspended: killing its
        // engine session would kill the stream the keep-alive service runs
        // to protect. Content events only refresh the idle clock while they
        // arrive, and a generation can outlast the idle threshold while its
        // page sits quiet waiting for the answer.
        final session = ref.read(chatSessionsProvider)[tabId];
        if (session != null && isActiveGeneration(session)) continue;
        final lastActive = _lastActive[tabId];
        if (lastActive == null) {
          _lastActive[tabId] = now;
          // Under immediate pressure a tab with no clock yet is still a
          // candidate; the native guards drop anything without a live
          // engine session, so this can only free real processes.
          if (pressureImmediate) {
            candidates.add(tabId);
          }
        } else if (pressureImmediate ||
            now.difference(lastActive) >= hibernationAfter) {
          candidates.add(tabId);
        }
      }

      if (candidates.isEmpty) return;

      final suspended = await _service.suspendTabs(tabIds: candidates);
      if (!ref.mounted) return;

      if (suspended.isNotEmpty) {
        state = state.union(suspended.toSet());
      }
    } catch (error, stackTrace) {
      logger.e(
        'Tab hibernation sweep failed',
        error: error,
        stackTrace: stackTrace,
      );
    } finally {
      _sweeping = false;
    }
  }
}
