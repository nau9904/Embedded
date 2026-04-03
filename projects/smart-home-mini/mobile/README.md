# Smart Home Dashboard

This is the Flutter dashboard for `Smart Home Mini`.

## Current Scope
- desktop-first dashboard for MacBook and Android
- live MQTT transport for local broker or broker running on the phone
- runtime transport editing for broker, port, device id, and HTTP host
- saved connection profiles
- environment history chart
- diagnostics card fed by MQTT heartbeat or HTTP fallback
- BLE setup card for provisioning Wi-Fi and MQTT settings to the ESP32
- LED control over MQTT plus BLE fallback
- event log for demo and validation

## Current Mode
The app now starts with a `local MQTT first` flow.
That means:
- by default it connects to `127.0.0.1:1883`
- the startup transport can be overridden later at runtime from the `Transport & Profiles` card
- it subscribes to firmware telemetry, retained online state, heartbeat diagnostics, LED state, and command ack topics
- it publishes LED commands to the firmware command topic
- it can fetch `/api/diagnostics` from the ESP32 when MQTT is down but LAN HTTP is still reachable
- it can scan and provision the ESP32 over BLE using the same runtime broker/device settings
- if the broker or device is offline, the UI stays actionable and the diagnostics cards explain what is missing

## Run On macOS
Prerequisite:
- full Xcode installation with `xcodebuild` available in PATH
- local Mosquitto broker if you want live transport

From this folder:

```bash
flutter run -d macos
```

Useful verification commands:

```bash
flutter analyze
flutter test
flutter build macos
```

## Run On Android
Prerequisite:
- Android phone with `Developer options` and `USB debugging` enabled
- Android SDK accepted by Flutter on this Mac
- phone and ESP32 on the same Wi-Fi network as the MacBook

From this folder, first check the device id:

```bash
flutter devices
```

Then run the app on the phone and point MQTT to your Mac LAN IP:

```bash
flutter run -d <android-device-id> \
  --dart-define=SMART_HOME_MQTT_HOST=192.168.45.186 \
  --dart-define=SMART_HOME_MQTT_PORT=1883 \
  --dart-define=SMART_HOME_DEVICE_ID=esp32-lab-01
```

Important:
- on Android, do not use `127.0.0.1` for MQTT unless the broker is running on the phone itself
- for this local lab setup, the phone should use the Mac LAN IP `192.168.45.186`
- if you switch between Mac broker and phone broker often, rebuild is no longer required; update the runtime transport card in the app and reconnect
- BLE provisioning now requires Android Bluetooth permissions on first scan
- if you only want an installable package, build one with:

```bash
flutter build apk --debug
```

## MQTT Defaults
The app uses these defaults when launched from `main.dart`:
- host: `127.0.0.1`
- port: `1883`
- device id: `esp32-lab-01`

These values are only the startup defaults. The app now persists runtime transport state locally, so you can change host, port, device id, HTTP host, and saved profiles later without rebuilding.

To change the startup defaults for another broker or device, use `--dart-define`:

```bash
flutter run -d macos \
  --dart-define=SMART_HOME_MQTT_HOST=192.168.45.186 \
  --dart-define=SMART_HOME_MQTT_PORT=1883 \
  --dart-define=SMART_HOME_DEVICE_ID=esp32-lab-01
```

For the current local lab setup:
- the Flutter app on your MacBook should keep using `127.0.0.1`
- the ESP32 firmware should point to your Mac LAN IP, currently `192.168.45.186`

For Android with a broker running on the phone itself:
- build with `SMART_HOME_MQTT_HOST=127.0.0.1`
- if you later move the broker to another device on the LAN, open `Transport & Profiles`, change the runtime transport, and tap `Apply Runtime Transport`

If `flutter build macos` fails with `xcrun: unable to find utility "xcodebuild"`,
install Xcode and then run:

```bash
sudo xcode-select --switch /Applications/Xcode.app/Contents/Developer
sudo xcodebuild -runFirstLaunch
```

## Runtime Cards
- `Environment`: current values plus history chart
- `Diagnostics`: heartbeat, firmware version, sensor status, heap, IP, HTTP fallback
- `Transport & Profiles`: runtime MQTT/HTTP config and saved presets
- `Bluetooth Bridge`: BLE scan, provisioning, diagnostics readback, direct LED fallback

## MQTT Contract
The app expects these firmware topics:
- `smart-home-mini/<device-id>/telemetry/environment`
- `smart-home-mini/<device-id>/state/led`
- `smart-home-mini/<device-id>/command/led`
- `smart-home-mini/<device-id>/status/online`
- `smart-home-mini/<device-id>/status/heartbeat`
- `smart-home-mini/<device-id>/command/ack`
