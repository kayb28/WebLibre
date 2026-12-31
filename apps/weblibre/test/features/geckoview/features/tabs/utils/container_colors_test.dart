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
import 'package:flutter_test/flutter_test.dart';
import 'package:weblibre/features/geckoview/features/tabs/utils/container_colors.dart';

void main() {
  Future<BuildContext> pumpTheme(WidgetTester tester, ThemeData theme) async {
    late BuildContext captured;
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Builder(
          builder: (context) {
            captured = context;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    return captured;
  }

  testWidgets('palette is memoized per colour, mode and scheme', (
    tester,
  ) async {
    final context = await pumpTheme(tester, ThemeData.light());

    final first = ContainerColors.palette(context, Colors.blue);
    final second = ContainerColors.palette(context, Colors.blue);
    expect(identical(first, second), isTrue);

    final custom = ContainerColors.palette(
      context,
      Colors.blue,
      useCustomColor: true,
    );
    expect(identical(first, custom), isFalse);

    final other = ContainerColors.palette(context, Colors.red);
    expect(identical(first, other), isFalse);
  });

  testWidgets('palette cache does not serve stale scheme colours', (
    tester,
  ) async {
    final light = await pumpTheme(tester, ThemeData.light());
    final lightPalette = ContainerColors.palette(light, Colors.blue);

    final dark = await pumpTheme(tester, ThemeData.dark());
    final darkPalette = ContainerColors.palette(dark, Colors.blue);

    expect(identical(lightPalette, darkPalette), isFalse);
    expect(
      darkPalette.backgroundColor,
      isNot(lightPalette.backgroundColor),
    );
  });
}
