import 'package:flutter/material.dart';
import '../services/local_relay_service.dart';

class LightSettingsScreen extends StatefulWidget {
  final List<dynamic> tables;
  const LightSettingsScreen({super.key, required this.tables});

  @override
  State<LightSettingsScreen> createState() => _LightSettingsScreenState();
}

class _LightSettingsScreenState extends State<LightSettingsScreen> {
  Map<String, LocalRelayConfig> _configs = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final all = await LocalRelayService.instance.loadAll();
    if (mounted) {
      setState(() {
        _configs = all;
        _loading = false;
      });
    }
  }

  Future<void> _editTableDialog(String tableId, String tableName) async {
    final existing = _configs[tableId] ?? LocalRelayConfig(tableId: tableId, tableName: tableName);
    final ipCtrl = TextEditingController(text: existing.localIp);
    final devCtrl = TextEditingController(text: existing.deviceId);
    final keyCtrl = TextEditingController(text: existing.localKey);
    final swCtrl = TextEditingController(text: existing.switchCode);
    final urlCtrl = TextEditingController(text: existing.relayUrl);

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0F1814),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: Color(0xFF1D2C25)),
        ),
        title: Row(
          children: [
            const Icon(Icons.lightbulb_outline, color: Color(0xFF22C55E), size: 22),
            const SizedBox(width: 8),
            Text('$tableName — Chiroq ulash', style: const TextStyle(color: Colors.white, fontSize: 17)),
          ],
        ),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Tuya / Smart Life LAN (internetsiz)',
                  style: TextStyle(color: Color(0xFF22C55E), fontWeight: FontWeight.bold, fontSize: 12.5),
                ),
                const SizedBox(height: 8),
                _field(ipCtrl, 'Lokal IP manzil (masalan: 192.168.1.50)'),
                _field(devCtrl, 'Tuya Device ID'),
                _field(keyCtrl, 'Tuya Local Key'),
                _field(swCtrl, 'Kanal kodi (odatda: switch_1)'),
                const Divider(height: 20, color: Color(0xFF1D2C25)),
                const Text(
                  'Yoki HTTP Relay URL (ixtiyoriy)',
                  style: TextStyle(color: Color(0xFF9EB3A8), fontWeight: FontWeight.bold, fontSize: 12.5),
                ),
                const SizedBox(height: 8),
                _field(urlCtrl, 'Relay URL (masalan: http://192.168.1.60/relay)'),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Bekor')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF22C55E), foregroundColor: Colors.black),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Saqlash', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
    if (saved == true) {
      final cfg = LocalRelayConfig(
        tableId: tableId,
        tableName: tableName,
        localIp: ipCtrl.text.trim(),
        deviceId: devCtrl.text.trim(),
        localKey: keyCtrl.text.trim(),
        switchCode: swCtrl.text.trim().isEmpty ? 'switch_1' : swCtrl.text.trim(),
        relayUrl: urlCtrl.text.trim(),
      );
      await LocalRelayService.instance.saveConfig(cfg);
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$tableName chiroq sozlamasi saqlandi')),
        );
      }
    }
  }

  Widget _field(TextEditingController c, String label) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: c,
        style: const TextStyle(color: Colors.white, fontSize: 13),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: const TextStyle(color: Color(0xFF9EB3A8), fontSize: 12),
          filled: true,
          fillColor: const Color(0xFF0A110E),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: Color(0xFF1D2C25)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: Color(0xFF22C55E)),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator(color: Color(0xFF22C55E)));

    final configuredCount = widget.tables.where((t) {
      final id = t is Map ? t['id'].toString() : t.id.toString();
      final cfg = _configs[id];
      return cfg != null && (cfg.localIp.isNotEmpty || cfg.relayUrl.isNotEmpty);
    }).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
          child: Row(
            children: [
              Text(
                'Stollar chiroqlari ($configuredCount / ${widget.tables.length} ta ulangan)',
                style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold),
              ),
              const SizedBox(width: 12),
              const Text(
                '•  O‘yin boshlanganda chiroq yonadi, yopilganda o‘chadi',
                style: TextStyle(color: Color(0xFF7E9489), fontSize: 12.5),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: widget.tables.isEmpty
              ? const Center(child: Text('Stollar topilmadi', style: TextStyle(color: Color(0xFF7E9489))))
              : GridView.builder(
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 340,
                    mainAxisExtent: 152,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                  ),
                  itemCount: widget.tables.length,
                  itemBuilder: (ctx, i) {
                    final t = widget.tables[i];
                    final String id = t is Map ? t['id'].toString() : t.id.toString();
                    final String name = t is Map ? ((t['name'] as String?) ?? 'Stol #$id') : ((t.name as String?) ?? 'Stol #$id');
                    final cfg = _configs[id];
                    final isConfigured = cfg != null && (cfg.localIp.isNotEmpty || cfg.relayUrl.isNotEmpty);
                    final subtitle = isConfigured
                        ? (cfg.relayUrl.isNotEmpty ? cfg.relayUrl : '${cfg.localIp} (${cfg.switchCode})')
                        : 'Rele ulanmagan';

                    return Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0F1814),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: isConfigured ? const Color(0xFF22C55E).withValues(alpha: 0.4) : const Color(0xFF1D2C25),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  name,
                                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: (isConfigured ? const Color(0xFF22C55E) : const Color(0xFF7E9489)).withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.circle,
                                      size: 7,
                                      color: isConfigured ? const Color(0xFF22C55E) : const Color(0xFF7E9489),
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      isConfigured ? 'Ulangan' : 'Bo‘sh',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: isConfigured ? const Color(0xFF22C55E) : const Color(0xFF7E9489),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            subtitle,
                            style: const TextStyle(color: Color(0xFF7E9489), fontSize: 12),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const Spacer(),
                          if (!isConfigured)
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFF22C55E),
                                  side: const BorderSide(color: Color(0xFF1D2C25)),
                                  padding: const EdgeInsets.symmetric(vertical: 9),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                                ),
                                icon: const Icon(Icons.add_link, size: 16),
                                label: const Text('Chiroqni ulash', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                                onPressed: () => _editTableDialog(id, name),
                              ),
                            )
                          else
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: const Color(0xFF22C55E),
                                      side: const BorderSide(color: Color(0xFF22C55E)),
                                      padding: const EdgeInsets.symmetric(vertical: 8),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                    ),
                                    onPressed: () async {
                                      final (_, msg) = await LocalRelayService.instance.setTableLight(id, true);
                                      if (mounted) {
                                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
                                      }
                                    },
                                    child: const Text('Yoqish', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: OutlinedButton(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: const Color(0xFFEF4444),
                                      side: const BorderSide(color: Color(0xFFEF4444)),
                                      padding: const EdgeInsets.symmetric(vertical: 8),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                    ),
                                    onPressed: () async {
                                      final (_, msg) = await LocalRelayService.instance.setTableLight(id, false);
                                      if (mounted) {
                                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
                                      }
                                    },
                                    child: const Text("O'chirish", style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                IconButton(
                                  tooltip: 'Sozlash',
                                  style: IconButton.styleFrom(
                                    backgroundColor: const Color(0xFF182620),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                  ),
                                  icon: const Icon(Icons.tune, size: 17, color: Colors.white70),
                                  onPressed: () => _editTableDialog(id, name),
                                ),
                              ],
                            ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
