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
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_material_design_icons/flutter_material_design_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:nullability/nullability.dart';
import 'package:skeletonizer/skeletonizer.dart';
import 'package:weblibre/core/logger.dart';
import 'package:weblibre/core/providers/persisted_bool.dart';
import 'package:weblibre/core/routing/routes.dart';
import 'package:weblibre/domain/services/generic_website.dart';
import 'package:weblibre/features/geckoview/domain/entities/browser_icon.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/widgets/container_menu.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/container_data.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/repositories/container.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/repositories/gecko_inference.dart';
import 'package:weblibre/features/geckoview/features/tabs/presentation/widgets/container_chip_content.dart';
import 'package:weblibre/features/geckoview/features/tabs/presentation/widgets/tab_drag_container_target.dart';
import 'package:weblibre/features/geckoview/features/tabs/utils/container_colors.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/presentation/widgets/inline_count_badge.dart';
import 'package:weblibre/presentation/widgets/reorderable_hold_drag.dart';
import 'package:weblibre/presentation/widgets/selectable_chips.dart';

ContainerColorPalette _palette(
  BuildContext context,
  Color color, {
  bool useCustomColor = false,
}) {
  return ContainerColors.palette(
    context,
    color,
    useCustomColor: useCustomColor,
  );
}

Color _chipColor(
  BuildContext context,
  Color color,
  bool isSelected, {
  bool useCustomColor = false,
}) {
  final palette = _palette(context, color, useCustomColor: useCustomColor);
  return isSelected ? palette.selectedBackgroundColor : palette.backgroundColor;
}

BorderSide _chipSide(
  BuildContext context,
  Color color,
  bool isSelected, {
  bool useCustomColor = false,
}) {
  final palette = _palette(context, color, useCustomColor: useCustomColor);
  return isSelected ? palette.selectedBorderSide : palette.borderSide;
}

InlineCountBadge _countBadge(
  BuildContext context,
  Color color,
  int count, {
  bool useCustomColor = false,
}) {
  final palette = _palette(context, color, useCustomColor: useCustomColor);
  return InlineCountBadge(
    count: count,
    backgroundColor: palette.badgeBackgroundColor,
    foregroundColor: palette.badgeForegroundColor,
  );
}

/// Wraps a container chip in its long-press [ContainerMenu].
///
/// [reorderable] must mirror whether the chip sits in a reorderable list: there
/// the drag recognizer claims the gesture arena, so the menu must detect the
/// press passively — see [HoldMenuListener].
class _ContainerChipMenu extends StatelessWidget {
  final ContainerData? container;
  final bool reorderable;
  final Widget child;

  const _ContainerChipMenu({
    required this.container,
    required this.reorderable,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final isRealContainer = container != null;

    return ContainerMenu(
      container: container,
      scopeContainerId: container?.id,
      enableNewTab: true,
      enablePin: isRealContainer,
      enableAssignedSites: isRealContainer,
      enableEdit: isRealContainer,
      enableDelete: isRealContainer,
      builder: (context, controller, _) => HoldMenuListener(
        controller: controller,
        claimGesture: !reorderable,
        borderRadius: BorderRadius.circular(8.0),
        child: child,
      ),
    );
  }
}

class _UnassignedContainerChip extends HookConsumerWidget {
  final int? Function()? containerBadgeCount;
  final bool selected;
  final void Function(ContainerDataWithCount?)? onSelected;

  const _UnassignedContainerChip({
    required this.containerBadgeCount,
    required this.selected,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final badgeCount = containerBadgeCount?.call();
    final unassignedTabCount = ref.watch(
      unassignedTabCountProvider(enabled: badgeCount == null),
    );
    final int tabCount = badgeCount ?? unassignedTabCount;
    final singleTabIcon = useSingleTabContainerIcon(
      ref,
      containerId: null,
      tabCount: tabCount,
    );
    final useFavicon = hasUsableSingleTabIcon(singleTabIcon);
    final chipColor = useFavicon
        ? singleTabIcon!.dominantColor!
        : Theme.of(context).colorScheme.primary;

    return FilterChip(
      avatar: useFavicon
          ? buildSingleTabFavicon(singleTabIcon!.image)
          : const Icon(MdiIcons.folderHidden),
      labelPadding: useFavicon
          ? EdgeInsets.zero
          : const EdgeInsets.only(left: 6),
      label: useFavicon
          ? const SizedBox.shrink()
          : SizedBox(
              height: 20,
              child: Center(
                child: _countBadge(context, chipColor, tabCount),
              ),
            ),
      color: WidgetStatePropertyAll(_chipColor(context, chipColor, selected)),
      selected: selected,
      side: _chipSide(context, chipColor, selected),
      showCheckmark: false,
      onSelected: (value) {
        if (value) {
          onSelected?.call(null);
        }
      },
    );
  }
}

class _SyncedTabsChip extends ConsumerWidget {
  final bool selected;
  final int count;
  final VoidCallback onSelected;

  const _SyncedTabsChip({
    required this.selected,
    required this.count,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return FilterChip(
      avatar: const Icon(Icons.devices_other),
      label: count > 0
          ? _countBadge(context, Theme.of(context).colorScheme.primary, count)
          : const SizedBox.shrink(),
      color: WidgetStatePropertyAll(
        _chipColor(context, Theme.of(context).colorScheme.primary, selected),
      ),
      selected: selected,
      side: _chipSide(context, Theme.of(context).colorScheme.primary, selected),
      showCheckmark: false,
      onSelected: (value) {
        if (value) {
          onSelected();
        }
      },
    );
  }
}

class _ContainerSuggestionsChip extends ConsumerWidget {
  const _ContainerSuggestionsChip();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tabSuggestionsEnabled = ref.watch(
      persistedBoolProvider(PersistedBoolKey.tabSuggestions),
    );
    final enableAiFeatures = ref.watch(
      generalSettingsWithDefaultsProvider.select(
        (settings) => settings.containerSuggestionsActive,
      ),
    );

    if (!enableAiFeatures || !tabSuggestionsEnabled) {
      return const SizedBox.shrink();
    }

    // Clustering runs the on-device model: only built while suggestions are
    // on.
    return const _ContainerSuggestionsCountChip();
  }
}

class _ContainerSuggestionsCountChip extends ConsumerWidget {
  const _ContainerSuggestionsCountChip();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final suggestions = ref.watch(suggestClustersProvider);

    return suggestions.when(
      skipLoadingOnReload: true,
      data: (data) {
        if (data.isEmpty) {
          return const SizedBox.shrink();
        }

        return FilterChip(
          avatar: const Icon(MdiIcons.autoFix),
          label: Text(data!.length.toString()),
          color: WidgetStatePropertyAll(
            _chipColor(context, Theme.of(context).colorScheme.primary, false),
          ),
          side: _chipSide(
            context,
            Theme.of(context).colorScheme.primary,
            false,
          ),
          showCheckmark: false,
          onSelected: (_) async {
            await const ContainerDraftRoute().push(context);
          },
        );
      },
      error: (error, stackTrace) {
        logger.e(
          'Error suggesting containers',
          error: error,
          stackTrace: stackTrace,
        );
        return const SizedBox.shrink();
      },
      loading: () {
        return FilterChip(
          avatar: const Icon(MdiIcons.autoFix),
          label: const Skeletonizer(child: Text('0')),
          color: WidgetStatePropertyAll(
            _chipColor(context, Theme.of(context).colorScheme.primary, false),
          ),
          side: _chipSide(
            context,
            Theme.of(context).colorScheme.primary,
            false,
          ),
          showCheckmark: false,
          onSelected: null,
        );
      },
    );
  }
}

class ContainerChips extends HookConsumerWidget {
  final bool displayMenu;
  final bool showUnassignedChip;
  final bool showGroupSuggestions;
  final bool enableDragAndDrop;
  final bool showSyncedChip;
  final bool syncedChipSelected;
  final bool? unassignedChipSelected;
  final int syncedTabCount;
  final VoidCallback? onSyncedChipSelected;

  final ContainerData? selectedContainer;
  final bool Function(ContainerDataWithCount)? containerFilter;
  final int Function(ContainerDataWithCount?)? containerBadgeCount;
  final void Function(ContainerDataWithCount?)? onSelected;
  final void Function(ContainerDataWithCount)? onDeleted;

  /// Long-press a chip to open its [ContainerMenu]. Off by default: pickers and
  /// filter rows show the same chips but must not offer destructive container
  /// actions.
  final bool enableContextMenu;

  final ValueListenable<TextEditingValue>? searchTextListenable;

  const ContainerChips({
    super.key,
    required this.selectedContainer,
    required this.onSelected,
    required this.onDeleted,
    this.enableContextMenu = false,
    this.containerFilter,
    this.containerBadgeCount,
    this.searchTextListenable,
    this.displayMenu = true,
    this.showUnassignedChip = true,
    this.showGroupSuggestions = false,
    this.enableDragAndDrop = true,
    this.showSyncedChip = false,
    this.syncedChipSelected = false,
    this.unassignedChipSelected,
    this.syncedTabCount = 0,
    this.onSyncedChipSelected,
  });

  /// The unassigned pseudo-chip lives in the non-draggable prefix region, so it
  /// gets the same drop target and context menu as the real chips, but always
  /// in the arena-claiming variant — there is no reorder drag to defer to.
  Widget _buildUnassignedChip({
    required Widget child,
    required bool enableContextMenu,
    required bool enableDragAndDrop,
  }) {
    var wrapped = child;

    if (enableContextMenu) {
      wrapped = _ContainerChipMenu(
        container: null,
        reorderable: false,
        child: wrapped,
      );
    }

    if (enableDragAndDrop) {
      wrapped = TabDragContainerTarget(container: null, child: wrapped);
    }

    return wrapped;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final containerUiEnabled = ref.watch(
      generalSettingsWithDefaultsProvider.select(
        (settings) => settings.containerEntryPointsShown,
      ),
    );
    // While containers are hidden the chips only navigate (P5): existing
    // container tabs stay reachable and a selected container keeps its way
    // out, but nothing creates, edits, reorders or moves tabs into one. Only
    // containers that still hold tabs, or the selected one, are listed.
    final navigationOnly = !containerUiEnabled;
    final enableContextMenu = this.enableContextMenu && !navigationOnly;
    final enableDragAndDrop = this.enableDragAndDrop && !navigationOnly;
    final showGroupSuggestions = this.showGroupSuggestions && !navigationOnly;
    final displayMenu = this.displayMenu && !navigationOnly;
    final containerFilter = navigationOnly
        ? (ContainerDataWithCount container) =>
              (this.containerFilter?.call(container) ?? true) &&
              ((container.tabCount ?? 0) > 0 ||
                  container.id == selectedContainer?.id)
        : this.containerFilter;

    final searchText = useListenableSelector(
      searchTextListenable,
      () => searchTextListenable?.value.text,
    );
    final chipScrollController = useScrollController();
    final activeItemKey = useRef(GlobalKey());
    final isUserScrolling = useRef(false);
    final userScrollTimer = useRef<Timer?>(null);

    useEffect(() {
      return userScrollTimer.value?.cancel;
    }, []);

    final containersAsync = ref.watch(
      matchSortedContainersWithCountProvider(searchText),
    );

    final singleTabUrls = <String, Uri>{};
    final containersList = containersAsync.value;
    if (containersList != null) {
      for (final container in containersList) {
        final effectiveCount =
            containerBadgeCount?.call(container) ?? container.tabCount;
        if (effectiveCount != 1) continue;
        final singleUrl = ref.watch(
          watchContainerTabsDataProvider(container.id).select((tabsAsync) {
            final tabs = tabsAsync.value;
            if (tabs == null || tabs.length != 1) return null;
            return tabs.first.url;
          }),
        );
        if (singleUrl != null) {
          singleTabUrls[container.id] = singleUrl;
        }
      }
    }

    final singleTabIconsState = useState<Map<String, BrowserIcon?>>(const {});
    final singleTabResolvedUrlsRef = useRef<Map<String, Uri>>({});
    final singleTabUrlEntries = singleTabUrls.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    final singleTabUrlsKey = singleTabUrlEntries
        .map((e) => '${e.key}=${e.value}')
        .join('|');

    useEffect(() {
      var cancelled = false;
      final prevUrls = singleTabResolvedUrlsRef.value;
      final prevIcons = singleTabIconsState.value;
      final nextIcons = <String, BrowserIcon?>{};
      final toFetch = <String, Uri>{};

      for (final entry in singleTabUrlEntries) {
        if (prevUrls[entry.key] == entry.value &&
            prevIcons.containsKey(entry.key)) {
          nextIcons[entry.key] = prevIcons[entry.key];
        } else {
          toFetch[entry.key] = entry.value;
        }
      }

      if (toFetch.isEmpty) {
        if (nextIcons.length != prevIcons.length ||
            !mapEquals(nextIcons, prevIcons)) {
          singleTabResolvedUrlsRef.value = Map.of(singleTabUrls);
          singleTabIconsState.value = nextIcons;
        }
        return null;
      }

      () async {
        final service = ref.read(genericWebsiteServiceProvider.notifier);
        final fetched = <String, BrowserIcon?>{};
        for (final entry in toFetch.entries) {
          final icon = await service.getCachedIcon(entry.value);
          if (cancelled) return;
          fetched[entry.key] = hasUsableSingleTabIcon(icon) ? icon : null;
        }
        if (cancelled) return;
        singleTabResolvedUrlsRef.value = Map.of(singleTabUrls);
        singleTabIconsState.value = {...nextIcons, ...fetched};
      }();

      return () {
        cancelled = true;
      };
    }, [singleTabUrlsKey]);

    final singleTabIcons = singleTabIconsState.value;

    useEffect(() {
      final selectedId = selectedContainer?.id;
      if (selectedId == null || isUserScrolling.value) {
        return null;
      }

      final renderedContainers =
          containerFilter.mapNotNull(
            (filter) => containersAsync.value?.where(filter).toList(),
          ) ??
          containersAsync.value;

      WidgetsBinding.instance.addPostFrameCallback((_) {
        final activeContext = activeItemKey.value.currentContext;
        if (activeContext != null) {
          Scrollable.ensureVisible(
            activeContext,
            alignment: 0.5,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeInOut,
          );
          return;
        }

        if (!chipScrollController.hasClients || renderedContainers == null) {
          return;
        }

        final activeIndex = renderedContainers.indexWhere(
          (container) => container.id == selectedId,
        );
        if (activeIndex < 0) {
          return;
        }

        final totalItems = renderedContainers.length;
        final maxExtent = chipScrollController.position.maxScrollExtent;
        if (totalItems <= 0 || maxExtent <= 0) {
          return;
        }

        chipScrollController.jumpTo(
          (activeIndex / totalItems * maxExtent).clamp(0.0, maxExtent),
        );

        WidgetsBinding.instance.addPostFrameCallback((_) {
          final retryContext = activeItemKey.value.currentContext;
          if (retryContext != null) {
            Scrollable.ensureVisible(
              retryContext,
              alignment: 0.5,
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeInOut,
            );
          }
        });
      });

      return null;
    }, [selectedContainer?.id, containersAsync.value]);

    return containersAsync.when(
      skipLoadingOnReload: true,
      data: (containers) {
        final availableContainers =
            containerFilter.mapNotNull(
              (filter) => containers.where(filter).toList(),
            ) ??
            containers;
        final enableContainerReorder =
            enableDragAndDrop &&
            containerFilter == null &&
            searchTextListenable == null;

        if (selectedContainer == null &&
            availableContainers.isEmpty &&
            !displayMenu &&
            (!navigationOnly || !showSyncedChip)) {
          return const SizedBox.shrink();
        }

        return NotificationListener<UserScrollNotification>(
          onNotification: (notification) {
            userScrollTimer.value?.cancel();
            if (notification.direction != ScrollDirection.idle) {
              isUserScrolling.value = true;
            }
            userScrollTimer.value = Timer(
              const Duration(milliseconds: 1500),
              () {
                isUserScrolling.value = false;
              },
            );
            return false;
          },
          child: SizedBox(
            height: 48,
            child: Row(
              children: [
                Expanded(
                  child:
                      SelectableChips<
                        ContainerDataWithCount,
                        ContainerData,
                        String
                      >(
                        enableDelete: false,
                        maxCount: null,
                        scrollController: chipScrollController,
                        activeItemKey: activeItemKey.value,
                        cacheExtent: 500,
                        itemId: (container) => container.id,
                        decoration: SelectableChipDecoration(
                          color: (container, isSelected) {
                            final singleTabIcon = singleTabUrls.containsKey(
                              container.id,
                            )
                                ? singleTabIcons[container.id]
                                : null;
                            final useFavicon = hasUsableSingleTabIcon(
                              singleTabIcon,
                            );
                            return _chipColor(
                              context,
                              useFavicon
                                  ? singleTabIcon!.dominantColor!
                                  : container.color,
                              isSelected,
                              useCustomColor: useFavicon
                                  ? false
                                  : container.metadata.useCustomColor,
                            );
                          },
                          side: (container, isSelected) {
                            final singleTabIcon = singleTabUrls.containsKey(
                              container.id,
                            )
                                ? singleTabIcons[container.id]
                                : null;
                            final useFavicon = hasUsableSingleTabIcon(
                              singleTabIcon,
                            );
                            return _chipSide(
                              context,
                              useFavicon
                                  ? singleTabIcon!.dominantColor!
                                  : container.color,
                              isSelected,
                              useCustomColor: useFavicon
                                  ? false
                                  : container.metadata.useCustomColor,
                            );
                          },
                        ),
                        itemAvatar: (container) {
                          final isSelected =
                              selectedContainer?.id == container.id;
                          final singleTabIcon = singleTabUrls.containsKey(
                            container.id,
                          )
                              ? singleTabIcons[container.id]
                              : null;
                          return buildContainerChipAvatar(
                            context,
                            container,
                            isSelected,
                            singleTabIcon: singleTabIcon,
                          );
                        },
                        selectedBorderColor: Theme.of(
                          context,
                        ).colorScheme.primary,
                        itemLabel: (container) {
                          final isSelected =
                              selectedContainer?.id == container.id;
                          final count =
                              containerBadgeCount?.call(container) ??
                              container.tabCount;
                          final singleTabIcon = singleTabUrls.containsKey(
                            container.id,
                          )
                              ? singleTabIcons[container.id]
                              : null;
                          final useFavicon = hasUsableSingleTabIcon(
                            singleTabIcon,
                          );
                          return buildContainerChipLabel(
                            context,
                            container,
                            isSelected,
                            overrideColor: useFavicon
                                ? singleTabIcon!.dominantColor
                                : null,
                            overrideUseCustomColor: false,
                            trailing:
                                (!useFavicon && count != null && count > 0)
                                ? _countBadge(
                                    context,
                                    container.color,
                                    count,
                                    useCustomColor:
                                        container.metadata.useCustomColor,
                                  )
                                : null,
                          );
                        },
                        itemWrap: (enableDragAndDrop || enableContextMenu)
                            ? (child, container) {
                                var wrapped = child;

                                if (enableContextMenu) {
                                  wrapped = _ContainerChipMenu(
                                    container: container,
                                    reorderable: enableContainerReorder,
                                    child: wrapped,
                                  );
                                }

                                if (enableDragAndDrop) {
                                  wrapped = TabDragContainerTarget(
                                    container: container,
                                    child: wrapped,
                                  );
                                }

                                return wrapped;
                              }
                            : null,
                        prefixListItems: [
                          if (showSyncedChip)
                            _SyncedTabsChip(
                              selected: syncedChipSelected,
                              count: syncedTabCount,
                              onSelected: onSyncedChipSelected ?? () {},
                            ),
                          if (showUnassignedChip)
                            _buildUnassignedChip(
                              enableContextMenu: enableContextMenu,
                              enableDragAndDrop: enableDragAndDrop,
                              child: _UnassignedContainerChip(
                                containerBadgeCount: () =>
                                    containerBadgeCount?.call(null),
                                selected:
                                    unassignedChipSelected ??
                                    (selectedContainer == null &&
                                        !syncedChipSelected),
                                onSelected: onSelected,
                              ),
                            ),
                          if (showGroupSuggestions)
                            const _ContainerSuggestionsChip(),
                        ],
                        availableItems: availableContainers,
                        selectedItem: selectedContainer,
                        onSelected: onSelected,
                        onDeleted: onDeleted,
                        onReorder: enableContainerReorder
                            ? (oldIndex, newIndex) {
                                unawaited(
                                  ref
                                      .read(
                                        containerRepositoryProvider.notifier,
                                      )
                                      .reorderContainer(
                                        availableContainers,
                                        oldIndex,
                                        newIndex,
                                      ),
                                );
                              }
                            : null,
                      ),
                ),
                if (displayMenu)
                  IconButton(
                    // visualDensity: VisualDensity.compact,
                    onPressed: () async {
                      await const ContainerListRoute().push(context);
                    },
                    icon: const Icon(Icons.chevron_right),
                  ),
              ],
            ),
          ),
        );
      },
      error: (error, stackTrace) => SizedBox(
        height: 48,
        width: double.infinity,
        child: Center(
          child: Icon(
            Icons.error_outline,
            size: 20,
            color: Theme.of(context).colorScheme.error,
          ),
        ),
      ),
      loading: () => const SizedBox(height: 48, width: double.infinity),
    );
  }
}
