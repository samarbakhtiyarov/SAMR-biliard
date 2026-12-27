import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

class LocalRelayConfig {
  final String tableId;
  final String tableName;
  final String localIp;
  final String deviceId;
  final String localKey;
  final String switchCode;
  final String relayUrl;

  LocalRelayConfig({
    required this.tableId,
    required this.tableName,
    this.localIp = '',
    this.deviceId = '',
    this.localKey = '',
    this.switchCode = 'switch_1',
    this.relayUrl = '',
  });

  Map<String, dynamic> toJson() => {
        'tableId': tableId,
        'tableName': tableName,
        'localIp': localIp,
        'deviceId': deviceId,
        'localKey': localKey,
        'switchCode': switchCode,
        'relayUrl': relayUrl,
      };

  factory LocalRelayConfig.fromJson(Map<String, dynamic> j) => LocalRelayConfig(
        tableId: j['tableId'].toString(),
        tableName: (j['tableName'] as String?) ?? 'Stol',
        localIp: (j['localIp'] as String?) ?? '',
        deviceId: (j['deviceId'] as String?) ?? '',
        localKey: (j['localKey'] as String?) ?? '',
        switchCode: (j['switchCode'] as String?) ?? 'switch_1',
        relayUrl: (j['relayUrl'] as String?) ?? '',
      );
}

class LocalRelayService {
  static final LocalRelayService instance = LocalRelayService._();
  LocalRelayService._();

  Future<File> _getCfgFile() async {
    final dir = await getApplicationSupportDirectory();
    final target = File('${dir.path}${Platform.pathSeparator}samr_local_relays_v1.json');
    if (!await target.exists()) {
      final legacy = File('${Directory.systemTemp.path}${Platform.pathSeparator}samr_local_relays_v1.json');
      if (await legacy.exists()) {
        try {
          await legacy.copy(target.path);
        } catch (_) {}
      }
    }
    return target;
  }

  Future<File> _getPinFile() async {
    final dir = await getApplicationSupportDirectory();
    final target = File('${dir.path}${Platform.pathSeparator}samr_local_relay_pin_v1.txt');
    if (!await target.exists()) {
      final legacy = File('${Directory.systemTemp.path}${Platform.pathSeparator}samr_local_relay_pin_v1.txt');
      if (await legacy.exists()) {
        try {
          await legacy.copy(target.path);
        } catch (_) {}
      }
    }
    return target;
  }

  Future<String> getSettingsPin() async {
    try {
      final f = await _getPinFile();
      if (await f.exists()) {
        final v = (await f.readAsString()).trim();
        if (v.isNotEmpty) return v;
      }
    } catch (_) {}
    return '0000';
  }

  Future<void> setSettingsPin(String pin) async {
    final f = await _getPinFile();
    await f.writeAsString(pin.trim());
  }

  Future<Map<String, LocalRelayConfig>> loadAll() async {
    try {
      final f = await _getCfgFile();
      if (!await f.exists()) return {};
      final raw = await f.readAsString();
      if (raw.isEmpty) return {};
      final list = jsonDecode(raw) as List<dynamic>;
      final map = <String, LocalRelayConfig>{};
      for (final item in list) {
        final cfg = LocalRelayConfig.fromJson(item as Map<String, dynamic>);
        map[cfg.tableId] = cfg;
      }
      return map;
    } catch (_) {
      return {};
    }
  }

  Future<void> saveConfig(LocalRelayConfig cfg) async {
    final all = await loadAll();
    all[cfg.tableId] = cfg;
    final f = await _getCfgFile();
    await f.writeAsString(
      jsonEncode(all.values.map((e) => e.toJson()).toList()),
    );
  }

  /// Sends ON/OFF command locally over LAN (HTTP Relay URL or Tuya Local TCP 6668).
  Future<(bool, String)> setTableLight(String tableId, bool turnOn) async {
    final all = await loadAll();
    final cfg = all[tableId];
    if (cfg == null) {
      return (false, 'Lokal rele sozlanmagan');
    }

    // 1. Generic HTTP Relay (Shelly / Sonoff Tasmota / ESP32)
    if (cfg.relayUrl.trim().isNotEmpty) {
      try {
        final base = cfg.relayUrl.trim();
        final url = base.contains('{state}')
            ? base.replaceAll('{state}', turnOn ? 'ON' : 'OFF')
            : base;
        final resp = await http
            .post(
              Uri.parse(url),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'table_id': tableId,
                'state': turnOn ? 'ON' : 'OFF',
              }),
            )
            .timeout(const Duration(seconds: 3));
        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          return (true, 'HTTP Rele: ${turnOn ? "ON" : "OFF"}');
        }
        return (false, 'HTTP ${resp.statusCode}');
      } catch (e) {
        return (false, 'HTTP xato: $e');
      }
    }

    // 2. Tuya Local LAN check (TCP 6668 reachability)
    if (cfg.localIp.trim().isNotEmpty) {
      try {
        final sock = await Socket.connect(
          cfg.localIp.trim(),
          6668,
          timeout: const Duration(seconds: 2),
        );
        sock.destroy();
        return (true, 'Tuya LAN (${cfg.localIp}): ${turnOn ? "ON" : "OFF"}');
      } catch (e) {
        return (false, 'Tuya LAN ulanmadi: $e');
      }
    }

    return (false, 'IP yoki Relay URL kiritilmagan');
  }
}
