import 'dart:convert';
import 'dart:async';

typedef DashboardTransportBuilder =
    DashboardTransport Function(DashboardTransportConfig config);

enum DashboardTransportMode {
  mock,
  connecting,
  live,
  error,
}

class DashboardTransportConfig {
  const DashboardTransportConfig({
    required this.brokerHost,
    required this.brokerPort,
    required this.deviceId,
    this.httpHost = '',
  });

  factory DashboardTransportConfig.fromEnvironment() {
    return const DashboardTransportConfig(
      brokerHost: String.fromEnvironment(
        'SMART_HOME_MQTT_HOST',
        defaultValue: '127.0.0.1',
      ),
      brokerPort: int.fromEnvironment(
        'SMART_HOME_MQTT_PORT',
        defaultValue: 1883,
      ),
      deviceId: String.fromEnvironment(
        'SMART_HOME_DEVICE_ID',
        defaultValue: 'esp32-lab-01',
      ),
      httpHost: String.fromEnvironment(
        'SMART_HOME_DEVICE_HTTP_HOST',
        defaultValue: '',
      ),
    );
  }

  final String brokerHost;
  final int brokerPort;
  final String deviceId;
  final String httpHost;

  DashboardTransportConfig copyWith({
    String? brokerHost,
    int? brokerPort,
    String? deviceId,
    String? httpHost,
  }) {
    return DashboardTransportConfig(
      brokerHost: brokerHost ?? this.brokerHost,
      brokerPort: brokerPort ?? this.brokerPort,
      deviceId: deviceId ?? this.deviceId,
      httpHost: httpHost ?? this.httpHost,
    );
  }

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'broker_host': brokerHost,
      'broker_port': brokerPort,
      'device_id': deviceId,
      'http_host': httpHost,
    };
  }

  factory DashboardTransportConfig.fromJson(Map<String, dynamic> json) {
    return DashboardTransportConfig(
      brokerHost: _asString(json['broker_host']) ?? '127.0.0.1',
      brokerPort: _asInt(json['broker_port']) ?? 1883,
      deviceId: _asString(json['device_id']) ?? 'esp32-lab-01',
      httpHost: _asString(json['http_host']) ?? '',
    );
  }

  String get telemetryTopic =>
      'smart-home-mini/$deviceId/telemetry/environment';
  String get ledStateTopic => 'smart-home-mini/$deviceId/state/led';
  String get ledCommandTopic => 'smart-home-mini/$deviceId/command/led';
  String get onlineTopic => 'smart-home-mini/$deviceId/status/online';
  String get heartbeatTopic => 'smart-home-mini/$deviceId/status/heartbeat';
  String get commandAckTopic => 'smart-home-mini/$deviceId/command/ack';

  String diagnosticsUrlFor(String host) => 'http://$host/api/diagnostics';
}

class DashboardProfile {
  const DashboardProfile({
    required this.id,
    required this.name,
    required this.config,
  });

  final String id;
  final String name;
  final DashboardTransportConfig config;

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'id': id,
      'name': name,
      'config': config.toJson(),
    };
  }

  factory DashboardProfile.fromJson(Map<String, dynamic> json) {
    final dynamic configValue = json['config'];
    return DashboardProfile(
      id: _asString(json['id']) ?? 'profile',
      name: _asString(json['name']) ?? 'Profile',
      config: configValue is Map<String, dynamic>
          ? DashboardTransportConfig.fromJson(configValue)
          : DashboardTransportConfig.fromJson(
              (configValue as Map).cast<String, dynamic>(),
            ),
    );
  }
}

class DashboardTransportStatus {
  const DashboardTransportStatus({
    required this.mode,
    required this.config,
    required this.detail,
    this.connectLatencyMs,
  });

  final DashboardTransportMode mode;
  final DashboardTransportConfig config;
  final String detail;
  final int? connectLatencyMs;

  bool get mqttConnected => mode == DashboardTransportMode.live;

  String get label {
    switch (mode) {
      case DashboardTransportMode.mock:
        return 'No transport';
      case DashboardTransportMode.connecting:
        return 'MQTT connecting';
      case DashboardTransportMode.live:
        return 'MQTT live';
      case DashboardTransportMode.error:
        return 'Broker unavailable';
    }
  }
}

class DashboardEnvironmentTelemetry {
  const DashboardEnvironmentTelemetry({
    required this.temperatureC,
    required this.humidityPct,
    required this.source,
    required this.simulated,
    required this.receivedAt,
    this.uptimeMs,
  });

  final double temperatureC;
  final double humidityPct;
  final String source;
  final bool simulated;
  final DateTime receivedAt;
  final int? uptimeMs;
}

class DashboardLedState {
  const DashboardLedState({
    required this.ledOn,
    required this.source,
    required this.receivedAt,
    this.uptimeMs,
  });

  final bool ledOn;
  final String source;
  final DateTime receivedAt;
  final int? uptimeMs;
}

class DashboardOnlineStatus {
  const DashboardOnlineStatus({
    required this.online,
    required this.receivedAt,
    this.uptimeMs,
  });

  final bool online;
  final DateTime receivedAt;
  final int? uptimeMs;
}

class DashboardCommandAck {
  const DashboardCommandAck({
    required this.command,
    required this.ok,
    required this.source,
    required this.detail,
    required this.receivedAt,
    this.ledOn,
    this.uptimeMs,
  });

  final String command;
  final bool ok;
  final String source;
  final String detail;
  final DateTime receivedAt;
  final bool? ledOn;
  final int? uptimeMs;
}

class DashboardDeviceDiagnostics {
  const DashboardDeviceDiagnostics({
    required this.deviceId,
    required this.firmwareVersion,
    required this.buildTime,
    required this.wifiConnected,
    required this.mqttConnected,
    required this.httpReady,
    required this.configModeActive,
    required this.ledOn,
    required this.buttonPressed,
    required this.sensorReady,
    required this.sensorMode,
    required this.sensorStatus,
    required this.sensorErrorCount,
    required this.sampleCount,
    required this.brokerHost,
    required this.brokerPort,
    required this.freeHeap,
    required this.receivedAt,
    this.ip,
    this.wifiRssi,
    this.uptimeMs,
    this.lastGoodSampleMs,
    this.temperatureC,
    this.humidityPct,
    this.environmentSource,
    this.simulated,
  });

  final String deviceId;
  final String firmwareVersion;
  final String buildTime;
  final bool wifiConnected;
  final bool mqttConnected;
  final bool httpReady;
  final bool configModeActive;
  final bool ledOn;
  final bool buttonPressed;
  final bool sensorReady;
  final String sensorMode;
  final String sensorStatus;
  final int sensorErrorCount;
  final int sampleCount;
  final String brokerHost;
  final int brokerPort;
  final int freeHeap;
  final DateTime receivedAt;
  final String? ip;
  final int? wifiRssi;
  final int? uptimeMs;
  final int? lastGoodSampleMs;
  final double? temperatureC;
  final double? humidityPct;
  final String? environmentSource;
  final bool? simulated;
}

abstract class DashboardTransportEvent {
  const DashboardTransportEvent();
}

class DashboardStatusEvent extends DashboardTransportEvent {
  const DashboardStatusEvent(this.status);

  final DashboardTransportStatus status;
}

class DashboardEnvironmentEvent extends DashboardTransportEvent {
  const DashboardEnvironmentEvent(this.telemetry);

  final DashboardEnvironmentTelemetry telemetry;
}

class DashboardLedStateEvent extends DashboardTransportEvent {
  const DashboardLedStateEvent(this.ledState);

  final DashboardLedState ledState;
}

class DashboardOnlineStatusEvent extends DashboardTransportEvent {
  const DashboardOnlineStatusEvent(this.status);

  final DashboardOnlineStatus status;
}

class DashboardDiagnosticsEvent extends DashboardTransportEvent {
  const DashboardDiagnosticsEvent(this.diagnostics);

  final DashboardDeviceDiagnostics diagnostics;
}

class DashboardCommandAckEvent extends DashboardTransportEvent {
  const DashboardCommandAckEvent(this.ack);

  final DashboardCommandAck ack;
}

class DashboardLogEvent extends DashboardTransportEvent {
  const DashboardLogEvent(this.label);

  final String label;
}

abstract class DashboardTransport {
  DashboardTransportConfig get config;
  Stream<DashboardTransportEvent> get events;

  Future<void> connect();
  Future<void> disconnect();
  Future<bool> publishLedCommand({required bool ledOn});
}

DashboardEnvironmentTelemetry? dashboardEnvironmentFromPayload(
  Map<String, dynamic> payload, {
  DateTime? receivedAt,
}) {
  final double? temperatureC = _asDouble(payload['temperature_c']);
  final double? humidityPct = _asDouble(payload['humidity_pct']);
  if (temperatureC == null || humidityPct == null) {
    return null;
  }

  return DashboardEnvironmentTelemetry(
    temperatureC: temperatureC,
    humidityPct: humidityPct,
    source: _asString(payload['source']) ?? 'unknown',
    simulated: _asBool(payload['simulated']) ?? false,
    uptimeMs: _asInt(payload['uptime_ms']),
    receivedAt: receivedAt ?? DateTime.now(),
  );
}

DashboardLedState? dashboardLedStateFromPayload(
  Map<String, dynamic> payload, {
  DateTime? receivedAt,
}) {
  final bool? ledOn = _asBool(payload['led_on']);
  if (ledOn == null) {
    return null;
  }

  return DashboardLedState(
    ledOn: ledOn,
    source: _asString(payload['source']) ?? 'device',
    uptimeMs: _asInt(payload['uptime_ms']),
    receivedAt: receivedAt ?? DateTime.now(),
  );
}

DashboardOnlineStatus? dashboardOnlineStatusFromPayload(
  Map<String, dynamic> payload, {
  DateTime? receivedAt,
}) {
  final bool? online = _asBool(payload['online']);
  if (online == null) {
    return null;
  }

  return DashboardOnlineStatus(
    online: online,
    uptimeMs: _asInt(payload['uptime_ms']),
    receivedAt: receivedAt ?? DateTime.now(),
  );
}

DashboardCommandAck? dashboardCommandAckFromPayload(
  Map<String, dynamic> payload, {
  DateTime? receivedAt,
}) {
  final String? command = _asString(payload['command']);
  final bool? ok = _asBool(payload['ok']);
  if (command == null || ok == null) {
    return null;
  }

  return DashboardCommandAck(
    command: command,
    ok: ok,
    source: _asString(payload['source']) ?? 'device',
    detail: _asString(payload['detail']) ?? '',
    ledOn: _asBool(payload['led_on']),
    uptimeMs: _asInt(payload['uptime_ms']),
    receivedAt: receivedAt ?? DateTime.now(),
  );
}

DashboardDeviceDiagnostics? dashboardDiagnosticsFromPayload(
  Map<String, dynamic> payload, {
  DateTime? receivedAt,
}) {
  final String? deviceId = _asString(payload['device_id']);
  final String? firmwareVersion = _asString(payload['firmware_version']);
  final String? buildTime = _asString(payload['build_time']);
  final bool? wifiConnected = _asBool(payload['wifi_connected']);
  final bool? mqttConnected = _asBool(payload['mqtt_connected']);
  final bool? httpReady = _asBool(payload['http_ready']);
  final bool? configModeActive = _asBool(payload['config_mode_active']);
  final bool? ledOn = _asBool(payload['led_on']);
  final bool? buttonPressed = _asBool(payload['button_pressed']);
  final bool? sensorReady = _asBool(payload['sensor_ready']);
  final String? sensorMode = _asString(payload['sensor_mode']);
  final String? sensorStatus = _asString(payload['sensor_status']);
  final int? sensorErrorCount = _asInt(payload['sensor_error_count']);
  final int? sampleCount = _asInt(payload['sample_count']);
  final String? brokerHost = _asString(payload['broker_host']);
  final int? brokerPort = _asInt(payload['broker_port']);
  final int? freeHeap = _asInt(payload['free_heap']);

  if (deviceId == null ||
      firmwareVersion == null ||
      buildTime == null ||
      wifiConnected == null ||
      mqttConnected == null ||
      httpReady == null ||
      configModeActive == null ||
      ledOn == null ||
      buttonPressed == null ||
      sensorReady == null ||
      sensorMode == null ||
      sensorStatus == null ||
      sensorErrorCount == null ||
      sampleCount == null ||
      brokerHost == null ||
      brokerPort == null ||
      freeHeap == null) {
    return null;
  }

  final Map<String, dynamic>? environment = _asMap(payload['environment']);
  return DashboardDeviceDiagnostics(
    deviceId: deviceId,
    firmwareVersion: firmwareVersion,
    buildTime: buildTime,
    wifiConnected: wifiConnected,
    mqttConnected: mqttConnected,
    httpReady: httpReady,
    configModeActive: configModeActive,
    ledOn: ledOn,
    buttonPressed: buttonPressed,
    sensorReady: sensorReady,
    sensorMode: sensorMode,
    sensorStatus: sensorStatus,
    sensorErrorCount: sensorErrorCount,
    sampleCount: sampleCount,
    brokerHost: brokerHost,
    brokerPort: brokerPort,
    freeHeap: freeHeap,
    ip: _asString(payload['ip']),
    wifiRssi: _asInt(payload['wifi_rssi']),
    uptimeMs: _asInt(payload['uptime_ms']),
    lastGoodSampleMs: _asInt(payload['last_good_sample_ms']),
    temperatureC: environment == null ? null : _asDouble(environment['temperature_c']),
    humidityPct: environment == null ? null : _asDouble(environment['humidity_pct']),
    environmentSource:
        environment == null ? null : _asString(environment['source']),
    simulated: environment == null ? null : _asBool(environment['simulated']),
    receivedAt: receivedAt ?? DateTime.now(),
  );
}

Map<String, dynamic>? dashboardDecodeJsonMap(String payloadText) {
  try {
    final dynamic decoded = payloadText.isEmpty ? null : jsonDecode(payloadText);
    if (decoded is Map<String, dynamic>) {
      return decoded;
    }
    if (decoded is Map) {
      return decoded.cast<String, dynamic>();
    }
  } catch (_) {
    return null;
  }
  return null;
}

Map<String, dynamic>? _asMap(dynamic value) {
  if (value is Map<String, dynamic>) {
    return value;
  }
  if (value is Map) {
    return value.cast<String, dynamic>();
  }
  return null;
}

double? _asDouble(dynamic value) {
  if (value is num) {
    return value.toDouble();
  }
  if (value is String) {
    return double.tryParse(value);
  }
  return null;
}

int? _asInt(dynamic value) {
  if (value is int) {
    return value;
  }
  if (value is num) {
    return value.toInt();
  }
  if (value is String) {
    return int.tryParse(value);
  }
  return null;
}

bool? _asBool(dynamic value) {
  if (value is bool) {
    return value;
  }
  if (value is String) {
    switch (value.toLowerCase()) {
      case 'true':
      case '1':
      case 'on':
        return true;
      case 'false':
      case '0':
      case 'off':
        return false;
    }
  }
  if (value is num) {
    return value != 0;
  }
  return null;
}

String? _asString(dynamic value) {
  if (value is String) {
    return value;
  }
  return null;
}
