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
import 'package:flutter_material_design_icons/flutter_material_design_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:nullability/nullability.dart';
import 'package:weblibre/domain/entities/equatable_image.dart';
import 'package:weblibre/domain/services/generic_website.dart';
import 'package:weblibre/features/geckoview/domain/entities/browser_icon.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/container_data.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers.dart';
import 'package:weblibre/features/geckoview/features/tabs/presentation/widgets/container_title.dart';
import 'package:weblibre/features/geckoview/features/tabs/utils/container_colors.dart';
import 'package:weblibre/features/geckoview/features/tabs/utils/container_icons.dart';
import 'package:weblibre/presentation/hooks/cached_future.dart';
import 'package:weblibre/presentation/widgets/safe_raw_image.dart';

/// Whether [icon] can drive a single-tab container chip: it must still hold a
/// live decoded image and carry a dominant color from the engine icon service.
bool hasUsableSingleTabIcon(BrowserIcon? icon) =>
    icon != null && icon.dominantColor != null && !icon.image.isDisposed;

/// Mirrors `TabIcon` image painting: rounded [SafeRawImage] with a web icon
/// fallback, isolated in a [RepaintBoundary].
Widget buildSingleTabFavicon(EquatableImage image, {double size = 18}) {
  return RepaintBoundary(
    child: SafeRawImage(
      image: image,
      width: size,
      height: size,
      fallback: Icon(MdiIcons.web, size: size),
      borderRadius: faviconBorderRadius(size),
    ),
  );
}

/// Resolves the cached [BrowserIcon] for a container (or unassigned group when
/// [containerId] is `null`) that holds exactly one tab.
///
/// Uses only the in-memory/disk icon cache via [GenericWebsiteService.getCachedIcon]
/// (never triggers network downloads) and caches the lookup with [useCachedFuture].
/// Returns `null` when [tabCount] != 1, no URL is available, no cached favicon
/// exists, or the cached favicon has no dominant color.
BrowserIcon? useSingleTabContainerIcon(
  WidgetRef ref, {
  required String? containerId,
  required int tabCount,
}) {
  final singleTabUrl = tabCount == 1
      ? ref.watch(
          watchContainerTabsDataProvider(containerId).select((tabsAsync) {
            final tabs = tabsAsync.value;
            if (tabs == null || tabs.length != 1) return null;
            return tabs.first.url;
          }),
        )
      : null;

  final iconSnapshot = useCachedFuture<BrowserIcon?>(() async {
    if (singleTabUrl == null) return null;
    final icon = await ref
        .read(genericWebsiteServiceProvider.notifier)
        .getCachedIcon(singleTabUrl);
    return hasUsableSingleTabIcon(icon) ? icon : null;
  }, [singleTabUrl]);

  if (singleTabUrl == null) {
    return null;
  }

  final icon = iconSnapshot.data;
  return hasUsableSingleTabIcon(icon) ? icon : null;
}

Widget? buildContainerChipAvatar(
  BuildContext context,
  ContainerData container,
  bool isSelected, {
  double size = 18,
  BrowserIcon? singleTabIcon,
}) {
  if (hasUsableSingleTabIcon(singleTabIcon)) {
    return buildSingleTabFavicon(singleTabIcon!.image, size: size);
  }

  final palette = ContainerColors.palette(
    context,
    container.color,
    useCustomColor: container.metadata.useCustomColor,
  );

  return chipContainerIcon(container.metadata.iconData).mapNotNull(
    (iconData) => Icon(
      iconData,
      size: size,
      color: isSelected ? palette.selectedAvatarColor : palette.avatarColor,
    ),
  );
}

Widget buildContainerChipLabel(
  BuildContext context,
  ContainerData container,
  bool isSelected, {
  Widget? trailing,
  Color? overrideColor,
  bool overrideUseCustomColor = false,
}) {
  final palette = ContainerColors.palette(
    context,
    overrideColor ?? container.color,
    useCustomColor: overrideColor != null
        ? overrideUseCustomColor
        : container.metadata.useCustomColor,
  );
  final foregroundColor = isSelected
      ? palette.selectedForegroundColor
      : palette.foregroundColor;

  return DefaultTextStyle.merge(
    style: TextStyle(
      color: foregroundColor,
      fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
    ),
    child: IconTheme.merge(
      data: IconThemeData(color: foregroundColor),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (container.isPinned) ...[
            Icon(MdiIcons.pin, size: 14, color: foregroundColor),
            const SizedBox(width: 4),
          ],
          Flexible(child: ContainerTitle(container: container)),
          if (trailing != null) ...[const SizedBox(width: 6), trailing],
        ],
      ),
    ),
  );
}
