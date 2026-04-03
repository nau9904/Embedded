import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'dashboard_transport.dart';

class DashboardPreferenceState {
  const DashboardPreferenceState({
    required this.activeConfig,
    required this.profiles,
    this.selectedProfileId,
  });

  final DashboardTransportConfig activeConfig;
  final List<DashboardProfile> profiles;
  final String? selectedProfileId;
}

class DashboardTransportPreferences {
  static const String brokerHostKey = 'dashboard.transport.broker_host';
  static const String brokerPortKey = 'dashboard.transport.broker_port';
  static const String deviceIdKey = 'dashboard.transport.device_id';
  static const String httpHostKey = 'dashboard.transport.http_host';
  static const String profilesKey = 'dashboard.transport.profiles';
  static const String selectedProfileIdKey =
      'dashboard.transport.selected_profile_id';

  Future<DashboardPreferenceState> loadState(
    DashboardTransportConfig defaults,
  ) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final DashboardTransportConfig activeConfig = defaults.copyWith(
      brokerHost: _readTrimmedString(prefs, brokerHostKey) ?? defaults.brokerHost,
      brokerPort: prefs.getInt(brokerPortKey) ?? defaults.brokerPort,
      deviceId: _readTrimmedString(prefs, deviceIdKey) ?? defaults.deviceId,
      httpHost: _readTrimmedString(prefs, httpHostKey) ?? defaults.httpHost,
    );

    final List<String> rawProfiles = prefs.getStringList(profilesKey) ?? <String>[];
    final List<DashboardProfile> profiles = rawProfiles
        .map(_decodeProfile)
        .whereType<DashboardProfile>()
        .toList(growable: false);

    return DashboardPreferenceState(
      activeConfig: activeConfig,
      profiles: profiles,
      selectedProfileId: _readTrimmedString(prefs, selectedProfileIdKey),
    );
  }

  Future<DashboardTransportConfig> load(
    DashboardTransportConfig defaults,
  ) async {
    final DashboardPreferenceState state = await loadState(defaults);
    return state.activeConfig;
  }

  Future<void> saveCurrentConfig(
    DashboardTransportConfig config, {
    String? selectedProfileId,
  }) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(brokerHostKey, config.brokerHost.trim());
    await prefs.setInt(brokerPortKey, config.brokerPort);
    await prefs.setString(deviceIdKey, config.deviceId.trim());
    await prefs.setString(httpHostKey, config.httpHost.trim());
    if (selectedProfileId != null) {
      await prefs.setString(selectedProfileIdKey, selectedProfileId);
    }
  }

  Future<void> saveBrokerHost(String brokerHost) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(brokerHostKey, brokerHost.trim());
  }

  Future<void> saveProfiles(
    List<DashboardProfile> profiles, {
    String? selectedProfileId,
  }) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      profilesKey,
      profiles.map((DashboardProfile profile) {
        return jsonEncode(profile.toJson());
      }).toList(growable: false),
    );
    if (selectedProfileId != null) {
      await prefs.setString(selectedProfileIdKey, selectedProfileId);
    }
  }

  DashboardProfile? _decodeProfile(String raw) {
    try {
      final dynamic decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return DashboardProfile.fromJson(decoded);
      }
      if (decoded is Map) {
        return DashboardProfile.fromJson(decoded.cast<String, dynamic>());
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  String? _readTrimmedString(SharedPreferences prefs, String key) {
    final String? value = prefs.getString(key)?.trim();
    if (value == null || value.isEmpty) {
      return null;
    }
    return value;
  }
}
