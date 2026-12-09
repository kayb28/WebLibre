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
import 'package:flutter/material.dart';

/// Strings for the translation sheet's DeepL provider half, resolved from
/// the ambient locale.
///
/// Kept beside the sheet instead of the ARB pipeline on purpose: the merged
/// template (`lib/l10n/app_en.arb`) and the generated localizations are
/// build outputs this branch cannot regenerate remotely, so this stays
/// self-contained until the keys can be folded into the template (and its
/// five translations) with a local `melos run build-l10n` run.
TranslationSheetStrings translationSheetL10n(BuildContext context) {
  final language = Localizations.maybeLocaleOf(context)?.languageCode;

  return switch (language) {
    'de' => const TranslationSheetStrings(
      providerLabel: 'Übersetzer',
      providerBuiltin: 'Integriert (offline)',
      providerDeepl: 'DeepL',
      keyMissing:
          'DeepL benötigt einen eigenen API-Schlüssel. Das kostenlose '
          'Konto bietet 500.000 Zeichen pro Monat',
      keySaved: 'API-Schlüssel gespeichert',
      addKey: 'Schlüssel hinzufügen',
      changeKey: 'Schlüssel ändern',
      keyDialogLabel: 'DeepL-API-Schlüssel',
      keyDialogHint:
          'Kostenlose Schlüssel enden auf „:fx“ und nutzen '
          'api-free.deepl.com',
      capped:
          'Die Seite übersteigt das Limit von 60.000 Zeichen pro '
          'Übersetzung; nur der Anfang wurde übersetzt',
      errorNoPort:
          'Die Seite ist noch nicht bereit; lade sie neu und versuche '
          'es erneut',
      errorAuth:
          'DeepL hat den Schlüssel abgelehnt; prüfe ihn im '
          'Schlüssel-Dialog',
      errorQuota:
          'Das DeepL-Kontingent ist aufgebraucht (500.000 Zeichen pro '
          'Monat im kostenlosen Tarif)',
      errorApi: 'DeepL-API-Fehler',
      errorNetwork: 'Netzwerkfehler beim Kontaktieren von DeepL',
      errorGeneric: 'Übersetzen mit DeepL fehlgeschlagen',
    ),
    'es' => const TranslationSheetStrings(
      providerLabel: 'Traductor',
      providerBuiltin: 'Integrado (sin conexión)',
      providerDeepl: 'DeepL',
      keyMissing:
          'DeepL necesita una clave de API propia. La cuenta gratuita '
          'da 500.000 caracteres al mes',
      keySaved: 'Clave de API guardada',
      addKey: 'Añadir clave',
      changeKey: 'Cambiar clave',
      keyDialogLabel: 'Clave de la API de DeepL',
      keyDialogHint:
          'Las claves gratuitas terminan en ":fx" y usan '
          'api-free.deepl.com',
      capped:
          'La página supera el límite de 60.000 caracteres por '
          'traducción; solo se tradujo el principio',
      errorNoPort:
          'La página aún no está lista; recárgala e inténtalo de nuevo',
      errorAuth:
          'DeepL rechazó la clave; revísala en el diálogo de la clave',
      errorQuota:
          'La cuota de DeepL se agotó (500.000 caracteres al mes en el '
          'plan gratuito)',
      errorApi: 'Error de la API de DeepL',
      errorNetwork: 'Error de red al contactar con DeepL',
      errorGeneric: 'No se pudo traducir con DeepL',
    ),
    'id' => const TranslationSheetStrings(
      providerLabel: 'Penerjemah',
      providerBuiltin: 'Bawaan (offline)',
      providerDeepl: 'DeepL',
      keyMissing:
          'DeepL memerlukan kunci API milik sendiri. Akun gratis '
          'memberi 500.000 karakter per bulan',
      keySaved: 'Kunci API tersimpan',
      addKey: 'Tambahkan kunci',
      changeKey: 'Ubah kunci',
      keyDialogLabel: 'Kunci API DeepL',
      keyDialogHint:
          'Kunci gratis berakhiran ":fx" dan memakai api-free.deepl.com',
      capped:
          'Halaman melebihi batas 60.000 karakter per terjemahan; hanya '
          'bagian awal yang diterjemahkan',
      errorNoPort:
          'Halaman belum siap; muat ulang halaman lalu coba lagi',
      errorAuth:
          'DeepL menolak kunci; periksa kembali di dialog kunci',
      errorQuota:
          'Kuota DeepL habis (500.000 karakter per bulan pada paket '
          'gratis)',
      errorApi: 'Galat API DeepL',
      errorNetwork: 'Galat jaringan saat menghubungi DeepL',
      errorGeneric: 'Gagal menerjemahkan dengan DeepL',
    ),
    'ru' => const TranslationSheetStrings(
      providerLabel: 'Переводчик',
      providerBuiltin: 'Встроенный (офлайн)',
      providerDeepl: 'DeepL',
      keyMissing:
          'Для DeepL нужен собственный API-ключ. Бесплатный аккаунт даёт '
          '500.000 знаков в месяц',
      keySaved: 'API-ключ сохранён',
      addKey: 'Добавить ключ',
      changeKey: 'Изменить ключ',
      keyDialogLabel: 'API-ключ DeepL',
      keyDialogHint:
          'Бесплатные ключи заканчиваются на «:fx» и используют '
          'api-free.deepl.com',
      capped:
          'Страница превышает лимит 60.000 знаков на перевод; переведено '
          'только начало',
      errorNoPort:
          'Страница ещё не готова; перезагрузите её и попробуйте снова',
      errorAuth: 'DeepL отклонил ключ; проверьте его в диалоге ключа',
      errorQuota:
          'Квота DeepL исчерпана (500.000 знаков в месяц на бесплатном '
          'тарифе)',
      errorApi: 'Ошибка API DeepL',
      errorNetwork: 'Сетевая ошибка при обращении к DeepL',
      errorGeneric: 'Не удалось перевести с DeepL',
    ),
    'zh' => const TranslationSheetStrings(
      providerLabel: '翻译器',
      providerBuiltin: '内置（离线）',
      providerDeepl: 'DeepL',
      keyMissing: 'DeepL 需要自己的 API 密钥。免费账户每月提供 50 万字符',
      keySaved: '已保存 API 密钥',
      addKey: '添加密钥',
      changeKey: '更改密钥',
      keyDialogLabel: 'DeepL API 密钥',
      keyDialogHint: '免费密钥以「:fx」结尾，使用 api-free.deepl.com',
      capped: '页面超过单次 60,000 字符的翻译上限；仅翻译了开头部分',
      errorNoPort: '页面尚未就绪；请重新加载后再试',
      errorAuth: 'DeepL 拒绝了该密钥；请在密钥对话框中检查',
      errorQuota: 'DeepL 配额已用尽（免费版每月 50 万字符）',
      errorApi: 'DeepL API 错误',
      errorNetwork: '连接 DeepL 时出现网络错误',
      errorGeneric: 'DeepL 翻译失败',
    ),
    _ => const TranslationSheetStrings(
      providerLabel: 'Translator',
      providerBuiltin: 'Built-in (offline)',
      providerDeepl: 'DeepL',
      keyMissing:
          'DeepL needs an API key of your own. The free account gives '
          'you 500,000 characters a month',
      keySaved: 'API key saved',
      addKey: 'Add key',
      changeKey: 'Change key',
      keyDialogLabel: 'DeepL API key',
      keyDialogHint: 'Free keys end with ":fx" and use api-free.deepl.com',
      capped:
          'The page is over the 60,000-character budget per translation; '
          'only the beginning was translated',
      errorNoPort: 'The page is not ready yet; reload it and try again',
      errorAuth: 'DeepL rejected the key; check it in the key dialog',
      errorQuota:
          'The DeepL quota is used up (500,000 characters a month on '
          'the free plan)',
      errorApi: 'DeepL API error',
      errorNetwork: 'Network error contacting DeepL',
      errorGeneric: 'Failed to translate with DeepL',
    ),
  };
}

/// The translation-sheet strings for one locale; see [translationSheetL10n].
class TranslationSheetStrings {
  final String providerLabel;
  final String providerBuiltin;
  final String providerDeepl;
  final String keyMissing;
  final String keySaved;
  final String addKey;
  final String changeKey;
  final String keyDialogLabel;
  final String keyDialogHint;
  final String capped;
  final String errorNoPort;
  final String errorAuth;
  final String errorQuota;
  final String errorApi;
  final String errorNetwork;
  final String errorGeneric;

  const TranslationSheetStrings({
    required this.providerLabel,
    required this.providerBuiltin,
    required this.providerDeepl,
    required this.keyMissing,
    required this.keySaved,
    required this.addKey,
    required this.changeKey,
    required this.keyDialogLabel,
    required this.keyDialogHint,
    required this.capped,
    required this.errorNoPort,
    required this.errorAuth,
    required this.errorQuota,
    required this.errorApi,
    required this.errorNetwork,
    required this.errorGeneric,
  });

  /// Localizes one dispatch status or content-script error name.
  String errorMessage(String error) {
    return switch (error) {
      'no_port' || 'port_closed' => errorNoPort,
      'no_engine' => errorNoPort,
      'auth' || 'no_key' => errorAuth,
      'quota' => errorQuota,
      'api' || 'js' => errorApi,
      'network' => errorNetwork,
      _ => errorGeneric,
    };
  }
}
