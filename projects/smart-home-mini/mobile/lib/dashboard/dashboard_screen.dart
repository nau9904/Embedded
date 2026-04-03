import 'dart:async';

import 'package:flutter/material.dart';

import 'dashboard_ble_service.dart';
import 'dashboard_history_chart.dart';
import 'dashboard_http_client.dart';
import 'dashboard_transport.dart';
import 'dashboard_transport_preferences.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({
    super.key,
    this.transport,
    this.initialTransportConfig,
    this.transportBuilder,
    this.configStore,
  });

  final DashboardTransport? transport;
  final DashboardTransportConfig? initialTransportConfig;
  final DashboardTransportBuilder? transportBuilder;
  final DashboardTransportPreferences? configStore;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final DashboardHttpClient _httpClient = DashboardHttpClient();
  final DashboardBleService _bleService = DashboardBleService();
  final List<_EventEntry> _events = <_EventEntry>[];
  final List<DashboardHistoryPoint> _history = <DashboardHistoryPoint>[];

  final TextEditingController _brokerHostController = TextEditingController();
  final TextEditingController _brokerPortController = TextEditingController();
  final TextEditingController _deviceIdController = TextEditingController();
  final TextEditingController _httpHostController = TextEditingController();
  final TextEditingController _profileNameController = TextEditingController();
  final TextEditingController _wifiSsidController = TextEditingController();
  final TextEditingController _wifiPasswordController = TextEditingController();
  final TextEditingController _mqttUsernameController = TextEditingController();
  final TextEditingController _mqttPasswordController = TextEditingController();

  DashboardTransport? _transport;
  DashboardTransportConfig? _transportConfig;
  StreamSubscription<DashboardTransportEvent>? _transportSubscription;

  DashboardTransportMode? _transportMode;
  String _transportModeLabel = 'No broker';
  String _transportDetail =
      'No live MQTT transport is configured for this app instance.';

  DashboardDeviceDiagnostics? _diagnostics;
  DashboardCommandAck? _lastAck;
  DashboardOnlineStatus? _onlineStatus;
  DashboardEnvironmentTelemetry? _lastTelemetry;
  bool? _ledOn;
  int _sampleCount = 0;
  int? _brokerLatencyMs;
  DateTime? _lastUpdate;
  String? _telemetrySource;
  bool? _simulated;
  bool _booting = true;
  bool _applyingTransportConfig = false;
  bool _fetchingHttpDiagnostics = false;
  bool _scanningBle = false;
  bool _runningBleAction = false;
  String? _selectedProfileId;
  String? _selectedBleTargetId;
  String? _transportErrorText;
  String? _bleStatusMessage;
  String? _lastBleDiagnostics;
  String? _lastHttpDiagnosticsHost;
  List<DashboardProfile> _profiles = <DashboardProfile>[];
  List<DashboardBleTarget> _bleTargets = <DashboardBleTarget>[];

  @override
  void initState() {
    super.initState();
    _transport = widget.transport;
    _transportConfig = widget.transport?.config ?? widget.initialTransportConfig;
    if (_transport == null &&
        _transportConfig != null &&
        widget.transportBuilder != null) {
      _transport = widget.transportBuilder!(_transportConfig!);
    }

    _syncControllersFromConfig(_transportConfig);
    unawaited(_loadPreferenceState());

    if (_transport == null) {
      _pushEvent(
        label: 'Dashboard started without a live MQTT transport.',
        icon: Icons.portable_wifi_off_outlined,
      );
    } else {
      _pushEvent(
        label:
            'MQTT transport prepared for ${_transport!.config.brokerHost}:${_transport!.config.brokerPort}.',
        icon: Icons.hub_outlined,
      );
      unawaited(_connectTransport());
    }

    Future<void>.delayed(const Duration(milliseconds: 800), () {
      if (!mounted) {
        return;
      }
      setState(() {
        _booting = false;
      });
    });
  }

  @override
  void dispose() {
    _transportSubscription?.cancel();
    _transport?.disconnect();
    _brokerHostController.dispose();
    _brokerPortController.dispose();
    _deviceIdController.dispose();
    _httpHostController.dispose();
    _profileNameController.dispose();
    _wifiSsidController.dispose();
    _wifiPasswordController.dispose();
    _mqttUsernameController.dispose();
    _mqttPasswordController.dispose();
    super.dispose();
  }

  bool get _hasLiveTransport => _transport != null;
  bool get _mqttConnected => _transportMode == DashboardTransportMode.live;
  bool get _deviceOnline => _onlineStatus?.online ?? false;

  String get _deviceIdLabel =>
      _transportConfig?.deviceId ?? widget.initialTransportConfig?.deviceId ?? 'esp32-lab-01';

  DashboardBleTarget? get _selectedBleTarget {
    final String? selectedId = _selectedBleTargetId;
    if (selectedId == null) {
      return null;
    }
    for (final DashboardBleTarget target in _bleTargets) {
      if (target.device.remoteId.str == selectedId) {
        return target;
      }
    }
    return null;
  }

  Future<void> _loadPreferenceState() async {
    final DashboardTransportConfig? config = _transportConfig;
    final DashboardTransportPreferences? store = widget.configStore;
    if (config == null || store == null) {
      return;
    }

    final DashboardPreferenceState state = await store.loadState(config);
    if (!mounted) {
      return;
    }

    setState(() {
      _profiles = state.profiles;
      _selectedProfileId = state.selectedProfileId;
      if (_profileNameController.text.isEmpty && state.profiles.isNotEmpty) {
        final DashboardProfile? profile = _profileForId(state.selectedProfileId);
        if (profile != null) {
          _profileNameController.text = profile.name;
        }
      }
    });
  }

  DashboardProfile? _profileForId(String? profileId) {
    if (profileId == null) {
      return null;
    }
    for (final DashboardProfile profile in _profiles) {
      if (profile.id == profileId) {
        return profile;
      }
    }
    return null;
  }

  void _syncControllersFromConfig(DashboardTransportConfig? config) {
    if (config == null) {
      return;
    }
    _brokerHostController.text = config.brokerHost;
    _brokerPortController.text = '${config.brokerPort}';
    _deviceIdController.text = config.deviceId;
    _httpHostController.text = config.httpHost;
  }

  Future<void> _connectTransport() async {
    final DashboardTransport? transport = _transport;
    if (transport == null) {
      return;
    }

    await _transportSubscription?.cancel();
    _transportSubscription = transport.events.listen(_handleTransportEvent);
    await transport.connect();
  }

  void _handleTransportEvent(DashboardTransportEvent event) {
    if (!mounted) {
      return;
    }

    switch (event) {
      case DashboardStatusEvent():
        _applyTransportStatus(event.status);
      case DashboardEnvironmentEvent():
        _applyEnvironment(event.telemetry);
      case DashboardLedStateEvent():
        _applyLedState(event.ledState);
      case DashboardOnlineStatusEvent():
        _applyOnlineStatus(event.status);
      case DashboardDiagnosticsEvent():
        _applyDiagnostics(event.diagnostics);
      case DashboardCommandAckEvent():
        _applyCommandAck(event.ack);
      case DashboardLogEvent():
        setState(() {
          _pushEvent(label: event.label, icon: Icons.info_outline);
        });
    }
  }

  void _applyTransportStatus(DashboardTransportStatus status) {
    setState(() {
      _transportMode = status.mode;
      _transportModeLabel = status.label;
      _transportDetail = status.detail;
      _brokerLatencyMs = status.connectLatencyMs ?? _brokerLatencyMs;
      _transportConfig = status.config;
      _pushEvent(
        label: '${status.label}: ${status.detail}',
        icon: switch (status.mode) {
          DashboardTransportMode.mock => Icons.portable_wifi_off_outlined,
          DashboardTransportMode.connecting => Icons.cable_outlined,
          DashboardTransportMode.live => Icons.hub_outlined,
          DashboardTransportMode.error => Icons.error_outline,
        },
      );
    });
  }

  void _applyEnvironment(DashboardEnvironmentTelemetry telemetry) {
    setState(() {
      _lastTelemetry = telemetry;
      _lastUpdate = telemetry.receivedAt;
      _telemetrySource = telemetry.source;
      _simulated = telemetry.simulated;
      _sampleCount += 1;
      _history.add(
        DashboardHistoryPoint(
          timestamp: telemetry.receivedAt,
          temperatureC: telemetry.temperatureC,
          humidityPct: telemetry.humidityPct,
        ),
      );
      if (_history.length > 32) {
        _history.removeAt(0);
      }
      _pushEvent(
        label:
            'Telemetry ${telemetry.temperatureC.toStringAsFixed(1)} C / ${telemetry.humidityPct.toStringAsFixed(1)}% from ${telemetry.source}.',
        icon: Icons.sensors_outlined,
      );
    });
  }

  void _applyLedState(DashboardLedState ledState) {
    setState(() {
      _ledOn = ledState.ledOn;
      _pushEvent(
        label: 'LED state echoed as ${ledState.ledOn ? 'ON' : 'OFF'} via ${ledState.source}.',
        icon:
            ledState.ledOn ? Icons.flash_on_outlined : Icons.flash_off_outlined,
      );
    });
  }

  void _applyOnlineStatus(DashboardOnlineStatus status) {
    setState(() {
      _onlineStatus = status;
      _pushEvent(
        label: status.online
            ? 'Device came online on the retained MQTT status topic.'
            : 'Device went offline according to retained MQTT status.',
        icon: status.online ? Icons.wifi_tethering : Icons.portable_wifi_off,
      );
    });
  }

  void _applyDiagnostics(DashboardDeviceDiagnostics diagnostics) {
    setState(() {
      _diagnostics = diagnostics;
      _lastHttpDiagnosticsHost ??= diagnostics.ip;
      _lastUpdate = diagnostics.receivedAt;
      if (diagnostics.temperatureC != null && diagnostics.humidityPct != null) {
        _telemetrySource = diagnostics.environmentSource ?? diagnostics.sensorMode;
        _simulated = diagnostics.simulated;
      }
      _pushEvent(
        label:
            'Heartbeat: Wi-Fi ${diagnostics.wifiConnected ? 'up' : 'down'}, sensor ${diagnostics.sensorStatus}, heap ${diagnostics.freeHeap}.',
        icon: Icons.monitor_heart_outlined,
      );
    });
  }

  void _applyCommandAck(DashboardCommandAck ack) {
    setState(() {
      _lastAck = ack;
      _pushEvent(
        label: 'Ack ${ack.command}: ${ack.ok ? 'ok' : 'failed'} (${ack.detail})',
        icon: ack.ok ? Icons.task_alt : Icons.error_outline,
      );
    });
  }

  Future<void> _refreshTransport() async {
    if (!_hasLiveTransport) {
      setState(() {
        _pushEvent(
          label: 'No broker is configured for this app instance.',
          icon: Icons.portable_wifi_off_outlined,
        );
      });
      return;
    }

    setState(() {
      _transportMode = DashboardTransportMode.connecting;
      _transportModeLabel = 'MQTT connecting';
      _transportDetail =
          'Reconnecting to ${_transportConfig?.brokerHost}:${_transportConfig?.brokerPort}';
      _pushEvent(
        label: 'Manual broker reconnect requested from the dashboard.',
        icon: Icons.refresh,
      );
    });

    await _transport!.disconnect();
    if (!mounted) {
      return;
    }
    await _connectTransport();
  }

  Future<void> _publishLedCommand(bool on) async {
    if (!_hasLiveTransport || !_mqttConnected) {
      setState(() {
        _pushEvent(
          label: 'LED command skipped because MQTT is not connected.',
          icon: Icons.portable_wifi_off_outlined,
        );
      });
      return;
    }

    final bool published = await _transport!.publishLedCommand(ledOn: on);
    if (!mounted) {
      return;
    }
    setState(() {
      _pushEvent(
        label: published
            ? 'Published MQTT LED ${on ? 'ON' : 'OFF'} command.'
            : 'MQTT command was rejected before publish completed.',
        icon: published ? Icons.send_outlined : Icons.error_outline,
      );
    });
  }

  Future<void> _applyRuntimeTransportConfig() async {
    final DashboardTransportConfig? currentConfig = _transportConfig;
    if (currentConfig == null || widget.transportBuilder == null) {
      setState(() {
        _pushEvent(
          label: 'Runtime transport editing is unavailable for this app instance.',
          icon: Icons.portable_wifi_off_outlined,
        );
      });
      return;
    }

    final String brokerHost = _brokerHostController.text.trim();
    final String brokerPortText = _brokerPortController.text.trim();
    final String deviceId = _deviceIdController.text.trim();
    final String httpHost = _httpHostController.text.trim();
    final int? brokerPort = int.tryParse(brokerPortText);

    if (brokerHost.isEmpty || deviceId.isEmpty || brokerPort == null) {
      setState(() {
        _transportErrorText =
            'Broker host, broker port, and device id are required.';
      });
      return;
    }

    setState(() {
      _transportErrorText = null;
      _applyingTransportConfig = true;
    });

    final DashboardTransportConfig nextConfig = currentConfig.copyWith(
      brokerHost: brokerHost,
      brokerPort: brokerPort,
      deviceId: deviceId,
      httpHost: httpHost,
    );

    try {
      await widget.configStore?.saveCurrentConfig(
        nextConfig,
        selectedProfileId: _selectedProfileId ?? '',
      );
      if (!mounted) {
        return;
      }
      await _replaceTransport(
        nextConfig,
        logLabel:
            'Runtime transport config updated to ${nextConfig.brokerHost}:${nextConfig.brokerPort} for ${nextConfig.deviceId}.',
      );
    } finally {
      if (mounted) {
        setState(() {
          _applyingTransportConfig = false;
        });
      }
    }
  }

  Future<void> _replaceTransport(
    DashboardTransportConfig nextConfig, {
    required String logLabel,
  }) async {
    final DashboardTransportBuilder? transportBuilder = widget.transportBuilder;
    if (transportBuilder == null) {
      return;
    }

    await _transportSubscription?.cancel();
    _transportSubscription = null;
    await _transport?.disconnect();

    final DashboardTransport nextTransport = transportBuilder(nextConfig);
    if (!mounted) {
      await nextTransport.disconnect();
      return;
    }

    setState(() {
      _transport = nextTransport;
      _transportConfig = nextConfig;
      _transportMode = DashboardTransportMode.connecting;
      _transportModeLabel = 'MQTT connecting';
      _transportDetail =
          'Connecting to ${nextConfig.brokerHost}:${nextConfig.brokerPort}';
      _history.clear();
      _sampleCount = 0;
      _lastAck = null;
      _lastTelemetry = null;
      _diagnostics = null;
      _onlineStatus = null;
      _lastHttpDiagnosticsHost = nextConfig.httpHost.isEmpty ? null : nextConfig.httpHost;
      _ledOn = null;
      _pushEvent(
        label: logLabel,
        icon: Icons.settings_ethernet_outlined,
      );
    });

    await _connectTransport();
  }

  Future<void> _saveCurrentProfile() async {
    final DashboardTransportConfig? config = _transportConfig;
    final DashboardTransportPreferences? store = widget.configStore;
    if (config == null || store == null) {
      return;
    }

    final String name = _profileNameController.text.trim();
    if (name.isEmpty) {
      setState(() {
        _pushEvent(
          label: 'Profile name is required before saving a preset.',
          icon: Icons.info_outline,
        );
      });
      return;
    }

    final String profileId = _selectedProfileId ??
        'profile-${DateTime.now().millisecondsSinceEpoch}';
    final DashboardProfile profile = DashboardProfile(
      id: profileId,
      name: name,
      config: config,
    );

    final List<DashboardProfile> nextProfiles = <DashboardProfile>[
      for (final DashboardProfile current in _profiles)
        if (current.id != profile.id) current,
      profile,
    ]..sort((DashboardProfile left, DashboardProfile right) {
        return left.name.toLowerCase().compareTo(right.name.toLowerCase());
      });

    await store.saveProfiles(nextProfiles, selectedProfileId: profile.id);
    if (!mounted) {
      return;
    }
    setState(() {
      _profiles = nextProfiles;
      _selectedProfileId = profile.id;
      _pushEvent(
        label: 'Saved profile ${profile.name} for ${profile.config.deviceId}.',
        icon: Icons.bookmark_added_outlined,
      );
    });
  }

  Future<void> _activateProfile(String? profileId) async {
    final DashboardProfile? profile = _profileForId(profileId);
    if (profile == null) {
      return;
    }

    _profileNameController.text = profile.name;
    _selectedProfileId = profile.id;
    _syncControllersFromConfig(profile.config);
    await widget.configStore?.saveCurrentConfig(
      profile.config,
      selectedProfileId: profile.id,
    );
    if (!mounted) {
      return;
    }
    await _replaceTransport(
      profile.config,
      logLabel: 'Activated profile ${profile.name}.',
    );
  }

  Future<void> _deleteSelectedProfile() async {
    final DashboardProfile? profile = _profileForId(_selectedProfileId);
    final DashboardTransportPreferences? store = widget.configStore;
    if (profile == null || store == null) {
      return;
    }

    final List<DashboardProfile> nextProfiles = _profiles
        .where((DashboardProfile item) => item.id != profile.id)
        .toList(growable: false);
    await store.saveProfiles(nextProfiles, selectedProfileId: '');
    if (!mounted) {
      return;
    }
    setState(() {
      _profiles = nextProfiles;
      _selectedProfileId = null;
      _profileNameController.clear();
      _pushEvent(
        label: 'Removed profile ${profile.name}.',
        icon: Icons.delete_outline,
      );
    });
  }

  Future<void> _fetchHttpDiagnostics() async {
    final DashboardTransportConfig? config = _transportConfig;
    if (config == null) {
      return;
    }

    final String host = _httpHostController.text.trim().isNotEmpty
        ? _httpHostController.text.trim()
        : (_diagnostics?.ip ?? '');
    if (host.isEmpty) {
      setState(() {
        _pushEvent(
          label: 'HTTP diagnostics need a device IP or runtime HTTP host.',
          icon: Icons.http_outlined,
        );
      });
      return;
    }

    setState(() {
      _fetchingHttpDiagnostics = true;
    });

    try {
      final DashboardDeviceDiagnostics? diagnostics =
          await _httpClient.fetchDiagnostics(config: config, host: host);
      if (!mounted) {
        return;
      }
      if (diagnostics == null) {
        setState(() {
          _pushEvent(
            label: 'HTTP diagnostics fetch returned no usable JSON from $host.',
            icon: Icons.http_outlined,
          );
        });
        return;
      }
      setState(() {
        _diagnostics = diagnostics;
        _lastHttpDiagnosticsHost = host;
        _pushEvent(
          label: 'Fetched HTTP diagnostics from $host.',
          icon: Icons.http_outlined,
        );
      });
    } finally {
      if (mounted) {
        setState(() {
          _fetchingHttpDiagnostics = false;
        });
      }
    }
  }

  Future<void> _scanBleTargets() async {
    setState(() {
      _scanningBle = true;
      _bleStatusMessage = 'Scanning for BLE lab bridges...';
    });

    try {
      final List<DashboardBleTarget> targets = await _bleService.scan();
      if (!mounted) {
        return;
      }
      setState(() {
        _bleTargets = targets;
        _selectedBleTargetId =
            targets.isEmpty ? null : targets.first.device.remoteId.str;
        _bleStatusMessage = targets.isEmpty
            ? 'No BLE lab bridge found.'
            : 'Found ${targets.length} BLE lab bridge node(s).';
      });
    } finally {
      if (mounted) {
        setState(() {
          _scanningBle = false;
        });
      }
    }
  }

  Future<void> _runBleAction(
    Future<void> Function(DashboardBleTarget target) action, {
    required String busyLabel,
  }) async {
    final DashboardBleTarget? target = _selectedBleTarget;
    if (target == null) {
      setState(() {
        _bleStatusMessage = 'Select a BLE target first.';
      });
      return;
    }

    setState(() {
      _runningBleAction = true;
      _bleStatusMessage = busyLabel;
    });

    try {
      await action(target);
      if (!mounted) {
        return;
      }
      setState(() {
        _pushEvent(
          label: _bleStatusMessage ?? busyLabel,
          icon: Icons.bluetooth_connected_outlined,
        );
      });
    } finally {
      if (mounted) {
        setState(() {
          _runningBleAction = false;
        });
      }
    }
  }

  Future<void> _pushBleProvisioning() async {
    final DashboardBleTarget? target = _selectedBleTarget;
    final DashboardTransportConfig? config = _transportConfig;
    if (target == null || config == null) {
      return;
    }

    final DashboardBleProvisioningConfig provisioningConfig =
        DashboardBleProvisioningConfig(
      wifiSsid: _wifiSsidController.text.trim(),
      wifiPassword: _wifiPasswordController.text.trim(),
      mqttHost: _brokerHostController.text.trim(),
      mqttPort: int.tryParse(_brokerPortController.text.trim()) ?? 1883,
      mqttUsername: _mqttUsernameController.text.trim(),
      mqttPassword: _mqttPasswordController.text.trim(),
      deviceId: _deviceIdController.text.trim().isEmpty
          ? config.deviceId
          : _deviceIdController.text.trim(),
    );

    await _runBleAction(
      (DashboardBleTarget selectedTarget) async {
        await _bleService.provision(selectedTarget, provisioningConfig);
        _bleStatusMessage =
            'Pushed Wi-Fi and MQTT config to ${selectedTarget.name}.';
      },
      busyLabel: 'Provisioning ${target.name} over BLE...',
    );
  }

  Future<void> _readBleDiagnostics() async {
    final DashboardBleTarget? target = _selectedBleTarget;
    if (target == null) {
      return;
    }

    setState(() {
      _runningBleAction = true;
      _bleStatusMessage = 'Reading BLE diagnostics from ${target.name}...';
    });

    try {
      final String? diagnostics = await _bleService.readDiagnostics(target);
      if (!mounted) {
        return;
      }
      setState(() {
        _lastBleDiagnostics = diagnostics;
        _bleStatusMessage = diagnostics == null
            ? 'BLE diagnostics characteristic returned no payload.'
            : 'BLE diagnostics captured from ${target.name}.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _runningBleAction = false;
        });
      }
    }
  }

  Future<void> _setBleLed(bool on) async {
    final DashboardBleTarget? target = _selectedBleTarget;
    if (target == null) {
      return;
    }

    await _runBleAction(
      (DashboardBleTarget selectedTarget) async {
        await _bleService.setLed(selectedTarget, ledOn: on);
        _bleStatusMessage =
            'Applied BLE LED ${on ? 'ON' : 'OFF'} to ${selectedTarget.name}.';
      },
      busyLabel: 'Sending BLE LED ${on ? 'ON' : 'OFF'}...',
    );
  }

  Future<void> _requestBleReboot() async {
    final DashboardBleTarget? target = _selectedBleTarget;
    if (target == null) {
      return;
    }

    await _runBleAction(
      (DashboardBleTarget selectedTarget) async {
        await _bleService.requestReboot(selectedTarget);
        _bleStatusMessage = 'Requested BLE reboot for ${selectedTarget.name}.';
      },
      busyLabel: 'Requesting BLE reboot...',
    );
  }

  Future<void> _requestBleFactoryReset() async {
    final DashboardBleTarget? target = _selectedBleTarget;
    if (target == null) {
      return;
    }

    await _runBleAction(
      (DashboardBleTarget selectedTarget) async {
        await _bleService.requestFactoryReset(selectedTarget);
        _bleStatusMessage =
            'Requested BLE factory reset for ${selectedTarget.name}.';
      },
      busyLabel: 'Requesting BLE factory reset...',
    );
  }

  void _pushEvent({
    required String label,
    required IconData icon,
  }) {
    _events.insert(
      0,
      _EventEntry(
        label: label,
        icon: icon,
        timestamp: DateTime.now(),
      ),
    );
    if (_events.length > 10) {
      _events.removeLast();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[
              Color(0xFFF3ECE1),
              Color(0xFFEADCC8),
              Color(0xFFD6E0DE),
            ],
          ),
        ),
        child: SafeArea(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 350),
            child: _booting ? _buildBootingState() : _buildDashboard(),
          ),
        ),
      ),
    );
  }

  Widget _buildBootingState() {
    return Center(
      key: const ValueKey<String>('booting'),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: _Panel(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const _SectionEyebrow(
                label: 'Booting Dashboard',
                color: Color(0xFFC86B32),
              ),
              const SizedBox(height: 16),
              Text(
                'Preparing Smart Home Mini transport, diagnostics, and Bluetooth lab tooling.',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      height: 1.1,
                    ),
              ),
              const SizedBox(height: 14),
              const LinearProgressIndicator(
                minHeight: 10,
                borderRadius: BorderRadius.all(Radius.circular(999)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDashboard() {
    return LayoutBuilder(
      key: const ValueKey<String>('dashboard'),
      builder: (BuildContext context, BoxConstraints constraints) {
        final bool wide = constraints.maxWidth >= 1180;
        final bool compact = constraints.maxWidth < 720;
        final EdgeInsets padding = EdgeInsets.fromLTRB(
          compact ? 16 : 28,
          compact ? 16 : 24,
          compact ? 16 : 28,
          compact ? 20 : 28,
        );

        final Widget leftColumn = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _buildHeader(compact: compact),
            const SizedBox(height: 18),
            _buildEnvironmentCard(),
            const SizedBox(height: 18),
            _buildDiagnosticsCard(),
            const SizedBox(height: 18),
            _buildEventLogCard(),
          ],
        );

        final Widget rightColumn = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _buildControlCard(),
            const SizedBox(height: 18),
            _buildTransportCard(),
            const SizedBox(height: 18),
            _buildBleCard(),
          ],
        );

        return SingleChildScrollView(
          padding: padding,
          child: wide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(flex: 7, child: leftColumn),
                    const SizedBox(width: 18),
                    Expanded(flex: 5, child: rightColumn),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    leftColumn,
                    const SizedBox(height: 18),
                    rightColumn,
                  ],
                ),
        );
      },
    );
  }

  Widget _buildHeader({required bool compact}) {
    final String mqttLabel = _mqttConnected ? 'MQTT live' : _transportModeLabel;
    final String deviceLabel = _deviceOnline ? 'Device online' : 'Device waiting';
    final String wifiLabel = (_diagnostics?.wifiConnected ?? false)
        ? 'Wi-Fi live'
        : (_diagnostics == null ? 'Wi-Fi unknown' : 'Wi-Fi offline');

    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const _SectionEyebrow(
            label: 'Phase 1 / Smart Home Mini',
            color: Color(0xFF2D6770),
          ),
          const SizedBox(height: 12),
          if (compact)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _buildHeaderCopy(),
                const SizedBox(height: 16),
                _buildReconnectButton(fullWidth: true),
              ],
            )
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(child: _buildHeaderCopy()),
                const SizedBox(width: 18),
                _buildReconnectButton(fullWidth: false),
              ],
            ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: <Widget>[
              _StatusChip(
                label: mqttLabel,
                color: _mqttConnected
                    ? const Color(0xFF2D6770)
                    : const Color(0xFF7A5D6A),
              ),
              _StatusChip(
                label: deviceLabel,
                color: _deviceOnline
                    ? const Color(0xFF3F8A5D)
                    : const Color(0xFF7D6A57),
              ),
              _StatusChip(
                label: wifiLabel,
                color: (_diagnostics?.wifiConnected ?? false)
                    ? const Color(0xFF4E7A50)
                    : const Color(0xFF7D6A57),
              ),
              _StatusChip(
                label: 'Device $_deviceIdLabel',
                color: const Color(0xFF56483F),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildHeaderCopy() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          'Smart Home Mini',
          style: Theme.of(context).textTheme.displaySmall?.copyWith(
                fontWeight: FontWeight.w800,
                letterSpacing: -1.2,
                height: 0.95,
              ),
        ),
        const SizedBox(height: 12),
        Text(
          'Single-screen lab dashboard with runtime MQTT profiles, HTTP diagnostics fallback, BLE provisioning, heartbeat telemetry, and output control.',
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: const Color(0xFF49595E),
                height: 1.35,
              ),
        ),
      ],
    );
  }

  Widget _buildReconnectButton({required bool fullWidth}) {
    return SizedBox(
      width: fullWidth ? double.infinity : null,
      child: FilledButton.icon(
        onPressed: _refreshTransport,
        style: FilledButton.styleFrom(
          backgroundColor: const Color(0xFF182126),
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        ),
        icon: const Icon(Icons.refresh),
        label: const Text('Reconnect Broker'),
      ),
    );
  }

  Widget _buildEnvironmentCard() {
    final String temperatureLabel = _lastTelemetry == null
        ? 'Unknown'
        : '${_lastTelemetry!.temperatureC.toStringAsFixed(1)} C';
    final String humidityLabel = _lastTelemetry == null
        ? 'Unknown'
        : '${_lastTelemetry!.humidityPct.toStringAsFixed(1)} %';

    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const _CardHeading(
            title: 'Environment',
            subtitle: 'Live telemetry, retained history, and current sensing mode',
          ),
          const SizedBox(height: 18),
          Row(
            children: <Widget>[
              Expanded(
                child: _MetricTile(
                  label: 'Temperature',
                  value: temperatureLabel,
                  color: const Color(0xFFC86B32),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _MetricTile(
                  label: 'Humidity',
                  value: humidityLabel,
                  color: const Color(0xFF2D6770),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: <Widget>[
              _MiniFact(label: 'Source', value: _telemetrySource ?? 'Unknown'),
              _MiniFact(
                label: 'Mode',
                value: _simulated == null
                    ? 'Unknown'
                    : (_simulated! ? 'Simulator' : 'Hardware'),
              ),
              _MiniFact(label: 'Frames', value: '$_sampleCount'),
              _MiniFact(
                label: 'Updated',
                value: _lastUpdate == null ? 'Unknown' : _formatClock(_lastUpdate!),
              ),
            ],
          ),
          const SizedBox(height: 18),
          DashboardHistoryChart(points: _history),
        ],
      ),
    );
  }

  Widget _buildControlCard() {
    final bool ledOn = _ledOn ?? false;
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const _CardHeading(
            title: 'Output Control',
            subtitle: 'MQTT control path with device echo, retained state, and ack tracking',
          ),
          const SizedBox(height: 18),
          DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0xFF172126),
              borderRadius: BorderRadius.circular(24),
            ),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const Text(
                          'Vehicle-side lab bridge',
                          style: TextStyle(
                            color: Colors.white70,
                            letterSpacing: 1.2,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          _ledOn == null
                              ? 'Waiting for the first retained LED state from the device.'
                              : 'LED output is ${ledOn ? 'ON' : 'OFF'} on the latest device echo.',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            height: 1.15,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _lastAck == null
                              ? 'No command acknowledgement received yet.'
                              : 'Last ack: ${_lastAck!.command} ${_lastAck!.ok ? 'ok' : 'failed'} via ${_lastAck!.source}.',
                          style: const TextStyle(
                            color: Colors.white70,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 20),
                  _LedOrb(
                    active: _ledOn == true,
                    unknown: _ledOn == null,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: <Widget>[
              Expanded(
                child: FilledButton(
                  onPressed: !_mqttConnected || _ledOn == true
                      ? null
                      : () => _publishLedCommand(true),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFC86B32),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 18),
                  ),
                  child: const Text('Turn LED On'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton(
                  onPressed: !_mqttConnected || _ledOn == false
                      ? null
                      : () => _publishLedCommand(false),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF182126),
                    side: const BorderSide(color: Color(0xFF182126)),
                    padding: const EdgeInsets.symmetric(vertical: 18),
                  ),
                  child: const Text('Turn LED Off'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDiagnosticsCard() {
    final DashboardDeviceDiagnostics? diagnostics = _diagnostics;
    final String httpHostHint = _httpHostController.text.trim().isNotEmpty
        ? _httpHostController.text.trim()
        : (_diagnostics?.ip ?? 'none');
    final String subtitle = diagnostics == null
        ? 'Waiting for MQTT heartbeat or manual HTTP diagnostics fetch.'
        : 'Firmware ${diagnostics.firmwareVersion} built ${diagnostics.buildTime}.';

    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _CardHeading(
            title: 'Diagnostics',
            subtitle: subtitle,
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: <Widget>[
              _MiniFact(
                label: 'Config mode',
                value: diagnostics == null
                    ? 'Unknown'
                    : (diagnostics.configModeActive ? 'Active' : 'Normal'),
              ),
              _MiniFact(
                label: 'Sensor',
                value: diagnostics?.sensorStatus ?? 'Unknown',
              ),
              _MiniFact(
                label: 'RSSI',
                value: diagnostics?.wifiRssi == null
                    ? 'Unknown'
                    : '${diagnostics!.wifiRssi} dBm',
              ),
              _MiniFact(
                label: 'Heap',
                value: diagnostics == null ? 'Unknown' : '${diagnostics.freeHeap}',
              ),
              _MiniFact(
                label: 'IP',
                value: diagnostics?.ip ?? 'Unknown',
              ),
              _MiniFact(
                label: 'HTTP source',
                value: _lastHttpDiagnosticsHost ?? 'Not fetched',
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            diagnostics == null
                ? 'Use the HTTP fallback when MQTT is down but the ESP32 still has a LAN address. The dashboard also tracks sensor error count and config mode state from heartbeat payloads.'
                : 'Sensor mode ${diagnostics.sensorMode}, errors ${diagnostics.sensorErrorCount}, samples ${diagnostics.sampleCount}, broker ${diagnostics.brokerHost}:${diagnostics.brokerPort}.',
            style: const TextStyle(
              color: Color(0xFF516166),
              height: 1.45,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: <Widget>[
              Expanded(
                child: FilledButton.icon(
                  onPressed: _fetchingHttpDiagnostics ? null : _fetchHttpDiagnostics,
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF182126),
                    foregroundColor: Colors.white,
                  ),
                  icon: Icon(
                    _fetchingHttpDiagnostics ? Icons.sync : Icons.http_outlined,
                  ),
                  label: Text(
                    _fetchingHttpDiagnostics
                        ? 'Fetching HTTP'
                        : 'Fetch HTTP Diagnostics',
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'HTTP target: $httpHostHint',
            style: const TextStyle(
              color: Color(0xFF68777D),
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTransportCard() {
    final String selectedProfileName =
        _profileForId(_selectedProfileId)?.name ?? 'No saved profile';

    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const _CardHeading(
            title: 'Transport & Profiles',
            subtitle: 'Runtime MQTT/HTTP config, saved presets, and active topic contract',
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: <Widget>[
              _MiniFact(
                label: 'Broker',
                value:
                    '${_transportConfig?.brokerHost ?? '127.0.0.1'}:${_transportConfig?.brokerPort ?? 1883}',
              ),
              _MiniFact(label: 'Device', value: _deviceIdLabel),
              _MiniFact(
                label: 'Profile',
                value: selectedProfileName,
              ),
            ],
          ),
          const SizedBox(height: 18),
          _TopicRow(
            label: 'Subscribe',
            topic: _transportConfig?.telemetryTopic ?? 'smart-home-mini/.../telemetry/environment',
            color: const Color(0xFF2D6770),
          ),
          const SizedBox(height: 10),
          _TopicRow(
            label: 'Heartbeat',
            topic: _transportConfig?.heartbeatTopic ?? 'smart-home-mini/.../status/heartbeat',
            color: const Color(0xFF4E7A50),
          ),
          const SizedBox(height: 10),
          _TopicRow(
            label: 'Ack',
            topic: _transportConfig?.commandAckTopic ?? 'smart-home-mini/.../command/ack',
            color: const Color(0xFF905B6A),
          ),
          const SizedBox(height: 16),
          Text(
            _transportDetail,
            style: const TextStyle(
              color: Color(0xFF516166),
              height: 1.4,
            ),
          ),
          const SizedBox(height: 18),
          TextField(
            key: const Key('runtime-broker-host-field'),
            controller: _brokerHostController,
            enabled: !_applyingTransportConfig,
            decoration: _fieldDecoration(
              label: 'Runtime broker host',
              hint: '127.0.0.1 or 192.168.x.x',
              errorText: _transportErrorText,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  controller: _brokerPortController,
                  enabled: !_applyingTransportConfig,
                  keyboardType: TextInputType.number,
                  decoration: _fieldDecoration(
                    label: 'MQTT port',
                    hint: '1883',
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _deviceIdController,
                  enabled: !_applyingTransportConfig,
                  decoration: _fieldDecoration(
                    label: 'Device ID',
                    hint: 'esp32-lab-01',
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _httpHostController,
            enabled: !_applyingTransportConfig,
            decoration: _fieldDecoration(
              label: 'Runtime HTTP host',
              hint: 'ESP32 LAN IP for /api/diagnostics',
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            key: const Key('apply-runtime-broker-host-button'),
            onPressed: _applyingTransportConfig ? null : _applyRuntimeTransportConfig,
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF182126),
              foregroundColor: Colors.white,
            ),
            icon: Icon(
              _applyingTransportConfig ? Icons.sync : Icons.settings_ethernet,
            ),
            label: Text(
              _applyingTransportConfig
                  ? 'Applying Transport'
                  : 'Apply Runtime Transport',
            ),
          ),
          const SizedBox(height: 18),
          TextField(
            controller: _profileNameController,
            decoration: _fieldDecoration(
              label: 'Profile name',
              hint: 'Phone broker / Mac broker / Lab bench',
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Expanded(
                child: FilledButton.icon(
                  onPressed: _saveCurrentProfile,
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFC86B32),
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.bookmark_add_outlined),
                  label: const Text('Save Profile'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _selectedProfileId == null
                      ? null
                      : _deleteSelectedProfile,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF182126),
                  ),
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Delete Profile'),
                ),
              ),
            ],
          ),
          if (_profiles.isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              key: ValueKey<String?>('profile-dropdown-$_selectedProfileId'),
              initialValue: _selectedProfileId,
              items: _profiles.map((DashboardProfile profile) {
                return DropdownMenuItem<String>(
                  value: profile.id,
                  child: Text(profile.name),
                );
              }).toList(growable: false),
              decoration: _fieldDecoration(
                label: 'Saved profiles',
                hint: 'Choose a saved preset',
              ),
              onChanged: _activateProfile,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBleCard() {
    final DashboardBleTarget? selectedTarget = _selectedBleTarget;
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const _CardHeading(
            title: 'Bluetooth Bridge',
            subtitle: 'BLE provisioning, diagnostics readback, and direct LED fallback',
          ),
          const SizedBox(height: 18),
          Row(
            children: <Widget>[
              Expanded(
                child: FilledButton.icon(
                  onPressed: _scanningBle ? null : _scanBleTargets,
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF182126),
                    foregroundColor: Colors.white,
                  ),
                  icon: Icon(_scanningBle ? Icons.sync : Icons.bluetooth_searching),
                  label: Text(_scanningBle ? 'Scanning BLE' : 'Scan BLE Devices'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            _bleStatusMessage ?? 'Scan for ESP32 nodes advertising the lab bridge service.',
            style: const TextStyle(
              color: Color(0xFF516166),
              height: 1.4,
            ),
          ),
          if (_bleTargets.isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              key: ValueKey<String?>('ble-dropdown-$_selectedBleTargetId'),
              initialValue: _selectedBleTargetId,
              items: _bleTargets.map((DashboardBleTarget target) {
                return DropdownMenuItem<String>(
                  value: target.device.remoteId.str,
                  child: Text('${target.name} (${target.rssi} dBm)'),
                );
              }).toList(growable: false),
              decoration: _fieldDecoration(
                label: 'BLE target',
                hint: 'Choose a discovered node',
              ),
              onChanged: (String? value) {
                setState(() {
                  _selectedBleTargetId = value;
                });
              },
            ),
          ],
          const SizedBox(height: 12),
          TextField(
            controller: _wifiSsidController,
            decoration: _fieldDecoration(
              label: 'Provision Wi-Fi SSID',
              hint: 'Wi-Fi name for ESP32',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _wifiPasswordController,
            obscureText: true,
            decoration: _fieldDecoration(
              label: 'Provision Wi-Fi password',
              hint: 'Wi-Fi password for ESP32',
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  controller: _mqttUsernameController,
                  decoration: _fieldDecoration(
                    label: 'MQTT username',
                    hint: 'Optional',
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _mqttPasswordController,
                  obscureText: true,
                  decoration: _fieldDecoration(
                    label: 'MQTT password',
                    hint: 'Optional',
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Expanded(
                child: FilledButton.icon(
                  onPressed: _runningBleAction ? null : _pushBleProvisioning,
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFC86B32),
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.bluetooth_connected_outlined),
                  label: const Text('Push Config'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _runningBleAction ? null : _readBleDiagnostics,
                  icon: const Icon(Icons.analytics_outlined),
                  label: const Text('Read BLE Diag'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton(
                  onPressed: _runningBleAction ? null : () => _setBleLed(true),
                  child: const Text('BLE LED On'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton(
                  onPressed: _runningBleAction ? null : () => _setBleLed(false),
                  child: const Text('BLE LED Off'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _runningBleAction ? null : _requestBleReboot,
                  icon: const Icon(Icons.restart_alt),
                  label: const Text('BLE Reboot'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _runningBleAction ? null : _requestBleFactoryReset,
                  icon: const Icon(Icons.settings_backup_restore),
                  label: const Text('Factory Reset'),
                ),
              ),
            ],
          ),
          if (selectedTarget != null) ...<Widget>[
            const SizedBox(height: 12),
            Text(
              'Selected target: ${selectedTarget.name} (${selectedTarget.device.remoteId.str})',
              style: const TextStyle(
                color: Color(0xFF68777D),
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (_lastBleDiagnostics != null) ...<Widget>[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFF6F0E5),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFDDCFBC)),
              ),
              child: Text(
                _lastBleDiagnostics!,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  color: Color(0xFF293338),
                  height: 1.4,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildEventLogCard() {
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const _CardHeading(
            title: 'Event Log',
            subtitle: 'Compact audit trail for transport, diagnostics, BLE, and control actions',
          ),
          const SizedBox(height: 12),
          for (final _EventEntry entry in _events)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Container(
                    width: 34,
                    height: 34,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: Color(0xFFEFE4D5),
                    ),
                    child: Icon(
                      entry.icon,
                      size: 18,
                      color: const Color(0xFF182126),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          entry.label,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            height: 1.3,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _formatClock(entry.timestamp),
                          style: const TextStyle(
                            color: Color(0xFF68777D),
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  InputDecoration _fieldDecoration({
    required String label,
    required String hint,
    String? errorText,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      errorText: errorText,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: const BorderSide(color: Color(0xFFD7CAB8)),
      ),
      filled: true,
      fillColor: const Color(0xFFF8F3EA),
    );
  }

  String _formatClock(DateTime value) {
    final String hour = value.hour.toString().padLeft(2, '0');
    final String minute = value.minute.toString().padLeft(2, '0');
    final String second = value.second.toString().padLeft(2, '0');
    return '$hour:$minute:$second';
  }
}

class _EventEntry {
  const _EventEntry({
    required this.label,
    required this.icon,
    required this.timestamp,
  });

  final String label;
  final IconData icon;
  final DateTime timestamp;
}

class _Panel extends StatelessWidget {
  const _Panel({
    required this.child,
  });

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: const Color(0xFFDDCFBC)),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 24,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _SectionEyebrow extends StatelessWidget {
  const _SectionEyebrow({
    required this.label,
    required this.color,
  });

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
        ),
      ),
    );
  }
}

class _CardHeading extends StatelessWidget {
  const _CardHeading({
    required this.title,
    required this.subtitle,
  });

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          title,
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
                letterSpacing: -0.7,
              ),
        ),
        const SizedBox(height: 6),
        Text(
          subtitle,
          style: const TextStyle(
            color: Color(0xFF516166),
            height: 1.4,
          ),
        ),
      ],
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({
    required this.label,
    required this.color,
  });

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Text(
          label,
          style: TextStyle(
            color: color,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: color.withValues(alpha: 0.22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            value,
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.8,
                ),
          ),
        ],
      ),
    );
  }
}

class _MiniFact extends StatelessWidget {
  const _MiniFact({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF6F0E5),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFDDCFBC)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            label,
            style: const TextStyle(
              color: Color(0xFF68777D),
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: const TextStyle(
              color: Color(0xFF182126),
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _TopicRow extends StatelessWidget {
  const _TopicRow({
    required this.label,
    required this.topic,
    required this.color,
  });

  final String label;
  final String topic;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: color.withValues(alpha: 0.20)),
      ),
      child: Row(
        children: <Widget>[
          Text(
            label,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              topic,
              style: const TextStyle(
                color: Color(0xFF425158),
                fontFamily: 'monospace',
                height: 1.25,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LedOrb extends StatelessWidget {
  const _LedOrb({
    required this.active,
    required this.unknown,
  });

  final bool active;
  final bool unknown;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      width: 90,
      height: 90,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: unknown
            ? const Color(0xFF5F6A70)
            : (active ? const Color(0xFFFFC165) : const Color(0xFF394247)),
        boxShadow: active
            ? const <BoxShadow>[
                BoxShadow(
                  blurRadius: 42,
                  spreadRadius: 6,
                  color: Color(0x55FFC165),
                ),
              ]
            : null,
      ),
      child: Icon(
        unknown
            ? Icons.question_mark_rounded
            : (active ? Icons.flash_on_rounded : Icons.flash_off_rounded),
        color: active ? const Color(0xFF482B0A) : Colors.white70,
        size: 42,
      ),
    );
  }
}
