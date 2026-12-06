import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum MapEnginePreference {
  /// Automatically uses Google Maps when API key + internet are active,
  /// falls back to Offline-Cached OSM or Pure GPS Radar when offline.
  autoHybrid,
  googleMaps,
  offlineStreetMap,
  pureGpsRadar,
}

class AppSettings extends Equatable {
  const AppSettings({
    this.mapEngine = MapEnginePreference.autoHybrid,
    this.googleMapsApiKey = '',
    this.voiceGuidanceEnabled = true,
    this.offRouteThresholdMeters = 25.0,
    this.autoCacheRouteTiles = true,
    this.defaultCloudSync = false,
  });

  final MapEnginePreference mapEngine;
  final String googleMapsApiKey;
  final bool voiceGuidanceEnabled;
  final double offRouteThresholdMeters;
  final bool autoCacheRouteTiles;
  final bool defaultCloudSync;

  bool get hasGoogleMapsKey => googleMapsApiKey.trim().isNotEmpty;

  AppSettings copyWith({
    MapEnginePreference? mapEngine,
    String? googleMapsApiKey,
    bool? voiceGuidanceEnabled,
    double? offRouteThresholdMeters,
    bool? autoCacheRouteTiles,
    bool? defaultCloudSync,
  }) {
    return AppSettings(
      mapEngine: mapEngine ?? this.mapEngine,
      googleMapsApiKey: googleMapsApiKey ?? this.googleMapsApiKey,
      voiceGuidanceEnabled: voiceGuidanceEnabled ?? this.voiceGuidanceEnabled,
      offRouteThresholdMeters:
          offRouteThresholdMeters ?? this.offRouteThresholdMeters,
      autoCacheRouteTiles: autoCacheRouteTiles ?? this.autoCacheRouteTiles,
      defaultCloudSync: defaultCloudSync ?? this.defaultCloudSync,
    );
  }

  @override
  List<Object?> get props => [
        mapEngine,
        googleMapsApiKey,
        voiceGuidanceEnabled,
        offRouteThresholdMeters,
        autoCacheRouteTiles,
        defaultCloudSync,
      ];
}

class AppSettingsNotifier extends StateNotifier<AppSettings> {
  AppSettingsNotifier() : super(const AppSettings()) {
    _load();
  }

  static const _kMapEngine = 'rm_map_engine';
  static const _kGoogleKey = 'rm_google_maps_key';
  static const _kVoice = 'rm_voice_enabled';
  static const _kOffRoute = 'rm_off_route_meters';
  static const _kAutoCache = 'rm_auto_cache_tiles';
  static const _kDefaultCloud = 'rm_default_cloud_sync';

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    const envKey = String.fromEnvironment('GOOGLE_MAPS_API_KEY');
    final savedKey = prefs.getString(_kGoogleKey) ?? '';
    final engineName = prefs.getString(_kMapEngine);
    final engine = MapEnginePreference.values.firstWhere(
      (e) => e.name == engineName,
      orElse: () => MapEnginePreference.autoHybrid,
    );

    state = AppSettings(
      mapEngine: engine,
      googleMapsApiKey: savedKey.isNotEmpty ? savedKey : envKey,
      voiceGuidanceEnabled: prefs.getBool(_kVoice) ?? true,
      offRouteThresholdMeters: prefs.getDouble(_kOffRoute) ?? 25.0,
      autoCacheRouteTiles: prefs.getBool(_kAutoCache) ?? true,
      defaultCloudSync: prefs.getBool(_kDefaultCloud) ?? false,
    );
  }

  Future<void> update(AppSettings next) async {
    state = next;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kMapEngine, next.mapEngine.name);
    await prefs.setString(_kGoogleKey, next.googleMapsApiKey.trim());
    await prefs.setBool(_kVoice, next.voiceGuidanceEnabled);
    await prefs.setDouble(_kOffRoute, next.offRouteThresholdMeters);
    await prefs.setBool(_kAutoCache, next.autoCacheRouteTiles);
    await prefs.setBool(_kDefaultCloud, next.defaultCloudSync);
  }
}
