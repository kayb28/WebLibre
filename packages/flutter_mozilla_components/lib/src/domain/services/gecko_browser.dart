/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

import 'dart:async';

import 'package:flutter_mozilla_components/src/pigeons/gecko.g.dart';

final _apiInstance = GeckoBrowserApi();

class GeckoBrowserService {
  /// Broadcast of every Android `onTrimMemory` level the host reports.
  ///
  /// Each GeckoView widget constructs its own service instance, but the
  /// signal is app-global, so the stream is static: [onTrimMemory] feeds
  /// it before forwarding the level to the engine (which dispatches the
  /// browser-state low-memory action and trims the icon cache). Consumers
  /// beyond the engine — the tab-hibernation pressure sweep is one — can
  /// subscribe without knowing which widget's channel handler fired.
  ///
  /// Never closed: it lives as long as the process, like the signal.
  static final StreamController<int> _trimMemoryEvents =
      StreamController<int>.broadcast();

  /// Levels as delivered by the host, straight from
  /// `ComponentCallbacks2` (`TRIM_MEMORY_*`).
  static Stream<int> get trimMemoryEvents => _trimMemoryEvents.stream;

  final GeckoBrowserApi _api;

  GeckoBrowserService({GeckoBrowserApi? api}) : _api = api ?? _apiInstance;

  Future<GeckoComponentVersions> getComponentVersions() {
    return _api.getComponentVersions();
  }

  Future<void> initialize(
    String profileFolder,
    LogLevel logLevel,
    ContentBlocking contentBlocking,
    AddonCollection? addonCollection,
    String? fxaServerOverride,
    String? syncTokenServerOverride, [
    GeckoEngineSettings? startupSettings,
    String? startupUBlockFilterListsPref,
    bool clearStartupUBlockFilterListsPref = false,
  ]) {
    return _api.initialize(
      profileFolder,
      logLevel,
      contentBlocking,
      addonCollection,
      fxaServerOverride,
      syncTokenServerOverride,
      startupSettings,
      startupUBlockFilterListsPref,
      clearStartupUBlockFilterListsPref,
    );
  }

  Future<bool> showNativeFragment() {
    return _api.showNativeFragment();
  }

  Future<void> onTrimMemory(int level) {
    _trimMemoryEvents.add(level);
    return _api.onTrimMemory(level);
  }

  Future<void> openInCustomTab({
    required Uri url,
    required bool private,
    String? contextId,
  }) {
    return _api.openInCustomTab(
      url: url.toString(),
      private: private,
      contextId: contextId,
    );
  }

  Future<bool> isDefaultBrowser() {
    return _api.isDefaultBrowser();
  }

  Future<void> requestDefaultBrowser() {
    return _api.requestDefaultBrowser();
  }

  Future<void> shutdown() {
    return _api.shutdown();
  }
}
