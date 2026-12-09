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
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:weblibre/features/user/data/database/database.dart';
import 'package:weblibre/features/user/data/providers.dart';

const _partitionKey = 'translation';
const _providerKey = 'provider';
const _deeplApiKey = 'deeplApiKey';

/// Which engine the browser's translate page action uses.
enum TranslationProvider {
  /// GeckoView's built-in Mozilla translations: offline, whole-page,
  /// no account.
  builtin,

  /// The fork's deepl_translator extension: the page's visible text nodes
  /// translated through the DeepL API with the user's own key.
  deepl,
}

/// The persisted translation settings.
class TranslationSettings {
  final TranslationProvider provider;
  final String deeplApiKey;

  const TranslationSettings({
    required this.provider,
    required this.deeplApiKey,
  });

  static const empty = TranslationSettings(
    provider: TranslationProvider.builtin,
    deeplApiKey: '',
  );

  bool get hasDeeplApiKey => deeplApiKey.trim().isNotEmpty;
}

/// The persisted translation settings, stored in the user settings database
/// the same way the hibernation threshold is (see `hibernation_settings
/// .dart`), so nothing here needs code generation.
///
/// Emits [TranslationSettings.empty] until the first row arrives.
final translationSettingsProvider = StreamProvider<TranslationSettings>((
  ref,
) {
  final db = ref.watch(userDatabaseProvider);

  return db.settingDao
      .getAllSettingsOfPartitionKey(_partitionKey)
      .watch()
      .map((entries) => _readSettings(entries, db));
});

TranslationSettings _readSettings(
  List<MapEntry<String, DriftAny?>> entries,
  UserDatabase db,
) {
  final settings = Map.fromEntries(entries);
  final providerRaw = settings[_providerKey]?.readAs<String>(
    DriftSqlType.string,
    db.typeMapping,
  );
  final apiKey = settings[_deeplApiKey]?.readAs<String>(
    DriftSqlType.string,
    db.typeMapping,
  );

  final provider = TranslationProvider.values.firstWhere(
    (value) => value.name == providerRaw,
    orElse: () => TranslationProvider.builtin,
  );

  return TranslationSettings(
    provider: provider,
    deeplApiKey: apiKey?.trim() ?? '',
  );
}

/// Persists the active translation provider.
Future<void> setTranslationProvider(
  UserDatabase db,
  TranslationProvider provider,
) async {
  await db.settingDao.updateSetting(_providerKey, _partitionKey, provider.name);
}

/// Persists the DeepL API key. An empty string clears it.
Future<void> setDeeplApiKey(UserDatabase db, String key) async {
  await db.settingDao.updateSetting(_deeplApiKey, _partitionKey, key.trim());
}
