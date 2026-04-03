import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';

import 'dashboard_transport.dart';

class MqttDashboardTransport implements DashboardTransport {
  MqttDashboardTransport({
    required this.config,
  }) : _client = MqttServerClient.withPort(
          config.brokerHost,
          '',
          config.brokerPort,
        ) {
    _client.logging(on: false);
    _client.setProtocolV311();
    _client.keepAlivePeriod = 20;
    _client.connectTimeoutPeriod = 4000;
    _client.autoReconnect = true;
    _client.resubscribeOnAutoReconnect = true;
    _client.onConnected = _handleConnected;
    _client.onDisconnected = _handleDisconnected;
    _client.onAutoReconnect = _handleAutoReconnect;
    _client.onAutoReconnected = _handleAutoReconnected;
  }

  @override
  final DashboardTransportConfig config;

  final StreamController<DashboardTransportEvent> _events =
      StreamController<DashboardTransportEvent>.broadcast();
  final MqttServerClient _client;

  StreamSubscription<List<MqttReceivedMessage<MqttMessage>>>?
      _updatesSubscription;
  Stopwatch? _connectWatch;
  bool _connectInFlight = false;
  bool _disconnectRequested = false;

  @override
  Stream<DashboardTransportEvent> get events => _events.stream;

  @override
  Future<void> connect() async {
    if (_connectInFlight ||
        _client.connectionStatus?.state == MqttConnectionState.connected) {
      return;
    }

    _connectInFlight = true;
    _disconnectRequested = false;
    _connectWatch = Stopwatch()..start();
    _emitStatus(
      DashboardTransportStatus(
        mode: DashboardTransportMode.connecting,
        config: config,
        detail: 'Connecting to ${config.brokerHost}:${config.brokerPort}',
      ),
    );

    _client.connectionMessage = MqttConnectMessage()
        .withClientIdentifier(_buildClientId())
        .startClean()
        .withWillQos(MqttQos.atMostOnce);

    try {
      await _client.connect();
      final MqttConnectionState? state = _client.connectionStatus?.state;
      if (state != MqttConnectionState.connected) {
        _emitStatus(
          DashboardTransportStatus(
            mode: DashboardTransportMode.error,
            config: config,
            detail:
                'Broker rejected the connection (${_client.connectionStatus})',
          ),
        );
        _client.disconnect();
        return;
      }

      _updatesSubscription ??= _client.updates?.listen(_handleUpdates);
      _subscribeTopics();
    } on NoConnectionException catch (error) {
      _emitLog('MQTT connect failed: $error');
      _emitStatus(
        DashboardTransportStatus(
          mode: DashboardTransportMode.error,
          config: config,
          detail:
              'No TCP connection to ${config.brokerHost}:${config.brokerPort}',
        ),
      );
      _client.disconnect();
    } on SocketException catch (error) {
      _emitLog('Socket error while connecting to broker: $error');
      _emitStatus(
        DashboardTransportStatus(
          mode: DashboardTransportMode.error,
          config: config,
          detail:
              'Socket error while reaching ${config.brokerHost}:${config.brokerPort}',
        ),
      );
      _client.disconnect();
    } catch (error) {
      _emitLog('Unexpected MQTT setup failure: $error');
      _emitStatus(
        DashboardTransportStatus(
          mode: DashboardTransportMode.error,
          config: config,
          detail: 'Unexpected broker setup error: $error',
        ),
      );
      _client.disconnect();
    } finally {
      _connectWatch?.stop();
      _connectInFlight = false;
    }
  }

  @override
  Future<void> disconnect() async {
    _disconnectRequested = true;
    await _updatesSubscription?.cancel();
    _updatesSubscription = null;
    if (_client.connectionStatus?.state == MqttConnectionState.connected) {
      _client.disconnect();
    }
  }

  @override
  Future<bool> publishLedCommand({required bool ledOn}) async {
    if (_client.connectionStatus?.state != MqttConnectionState.connected) {
      return false;
    }

    final MqttClientPayloadBuilder builder = MqttClientPayloadBuilder()
      ..addString(
        jsonEncode(<String, Object>{
          'led_on': ledOn,
          'source': 'mobile-macos',
        }),
      );

    _client.publishMessage(
      config.ledCommandTopic,
      MqttQos.atLeastOnce,
      builder.payload!,
    );
    return true;
  }

  void _handleConnected() {
    _emitStatus(
      DashboardTransportStatus(
        mode: DashboardTransportMode.live,
        config: config,
        detail:
            'Subscribed to telemetry, LED state, online status, heartbeat, and command ack topics',
        connectLatencyMs: _connectWatch?.elapsedMilliseconds,
      ),
    );
  }

  void _handleDisconnected() {
    if (_disconnectRequested) {
      return;
    }

    _emitStatus(
      DashboardTransportStatus(
        mode: DashboardTransportMode.error,
        config: config,
        detail:
            'Broker disconnected unexpectedly. Values stay Unknown until reconnect succeeds.',
      ),
    );
  }

  void _handleAutoReconnect() {
    _emitStatus(
      DashboardTransportStatus(
        mode: DashboardTransportMode.connecting,
        config: config,
        detail:
            'Auto reconnect in progress for ${config.brokerHost}:${config.brokerPort}',
      ),
    );
  }

  void _handleAutoReconnected() {
    _emitLog('Broker connection restored automatically.');
  }

  void _subscribeTopics() {
    _client.subscribe(config.telemetryTopic, MqttQos.atMostOnce);
    _client.subscribe(config.ledStateTopic, MqttQos.atMostOnce);
    _client.subscribe(config.onlineTopic, MqttQos.atMostOnce);
    _client.subscribe(config.heartbeatTopic, MqttQos.atMostOnce);
    _client.subscribe(config.commandAckTopic, MqttQos.atMostOnce);
    _emitLog('Subscribed to live topics for ${config.deviceId}.');
  }

  void _handleUpdates(List<MqttReceivedMessage<MqttMessage>> messages) {
    for (final MqttReceivedMessage<MqttMessage> message in messages) {
      final MqttPublishMessage publishMessage =
          message.payload as MqttPublishMessage;
      final String payloadText = MqttPublishPayload.bytesToStringAsString(
        publishMessage.payload.message,
      );

      final Map<String, dynamic>? payload = _decodeJsonMap(payloadText);
      if (payload == null) {
        _emitLog('Ignored non-JSON MQTT payload on ${message.topic}.');
        continue;
      }

      if (message.topic == config.telemetryTopic) {
        final DashboardEnvironmentTelemetry? telemetry =
            dashboardEnvironmentFromPayload(payload);
        if (telemetry == null) {
          _emitLog(
              'Ignored malformed environment payload on ${message.topic}.');
          continue;
        }

        _events.add(DashboardEnvironmentEvent(telemetry));
        continue;
      }

      if (message.topic == config.ledStateTopic) {
        final DashboardLedState? ledState =
            dashboardLedStateFromPayload(payload);
        if (ledState == null) {
          _emitLog('Ignored malformed LED state payload on ${message.topic}.');
          continue;
        }

        _events.add(DashboardLedStateEvent(ledState));
        continue;
      }

      if (message.topic == config.onlineTopic) {
        final DashboardOnlineStatus? onlineStatus =
            dashboardOnlineStatusFromPayload(payload);
        if (onlineStatus == null) {
          _emitLog('Ignored malformed online status payload on ${message.topic}.');
          continue;
        }

        _events.add(DashboardOnlineStatusEvent(onlineStatus));
        continue;
      }

      if (message.topic == config.heartbeatTopic) {
        final DashboardDeviceDiagnostics? diagnostics =
            dashboardDiagnosticsFromPayload(payload);
        if (diagnostics == null) {
          _emitLog('Ignored malformed diagnostics payload on ${message.topic}.');
          continue;
        }

        _events.add(DashboardDiagnosticsEvent(diagnostics));
        if (diagnostics.temperatureC != null && diagnostics.humidityPct != null) {
          _events.add(
            DashboardEnvironmentEvent(
              DashboardEnvironmentTelemetry(
                temperatureC: diagnostics.temperatureC!,
                humidityPct: diagnostics.humidityPct!,
                source: diagnostics.environmentSource ?? diagnostics.sensorMode,
                simulated: diagnostics.simulated ?? false,
                uptimeMs: diagnostics.uptimeMs,
                receivedAt: diagnostics.receivedAt,
              ),
            ),
          );
        }
        continue;
      }

      if (message.topic == config.commandAckTopic) {
        final DashboardCommandAck? ack =
            dashboardCommandAckFromPayload(payload);
        if (ack == null) {
          _emitLog('Ignored malformed command ack payload on ${message.topic}.');
          continue;
        }

        _events.add(DashboardCommandAckEvent(ack));
      }
    }
  }

  Map<String, dynamic>? _decodeJsonMap(String payloadText) {
    return dashboardDecodeJsonMap(payloadText);
  }

  String _buildClientId() {
    final String suffix =
        DateTime.now().millisecondsSinceEpoch.toRadixString(16);
    return 'dash-$suffix';
  }

  void _emitStatus(DashboardTransportStatus status) {
    _events.add(DashboardStatusEvent(status));
  }

  void _emitLog(String label) {
    _events.add(DashboardLogEvent(label));
  }
}
