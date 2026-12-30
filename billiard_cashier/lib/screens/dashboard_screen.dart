import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'light_settings_screen.dart';
import '../services/local_relay_service.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../services/app_updater_service.dart';
import '../services/database_service.dart';
import '../services/sync_service.dart';
import 'pin_login_screen.dart';

class DashboardScreen extends StatefulWidget {
  final Cashier cashier;
  final String lang;

  const DashboardScreen({super.key, required this.cashier, this.lang = 'UZ'});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final _numFormat = NumberFormat('#,###', 'uz');
  List<BilliardTable> _tables = [];
  List<MenuItem> _menu = [];
  Map<String, TableSession> _activeSessions = {};
  List<TableSession> _closedSessions = [];
  List<TableSession> _standaloneBarSales = [];
  final Map<String, List<OrderItem>> _barSaleOrdersById = {};
  List<TableSession> _debtPaymentRecords = [];
  final Map<String, int> _barCart = {};
  String _barPaymentMethod = 'Naqd';
  String? _selectedBarCategory;
  String _barSearch = '';
  final TextEditingController _barSearchCtrl = TextEditingController();
  final FocusNode _barSearchFocus = FocusNode();
  String _debtorSearch = '';
  int _archiveTab = 0;
  String _archiveSearch = '';
  String _archivePayFilter = '';
  DateTime? _subscriptionUntil;
  DateTime? _lastOnlineSyncAt;
  String? _lastTableDebtorName;
  String? _lastTableDebtorPhone;
  static const String _appVersion = '1.1.0';
  String? _updateVersion;
  Map<String, dynamic>? _updateInfo;
  int _openingCash = 0;
  bool _isShiftOpen = false;
  DateTime? _shiftOpenedAt;
  List<Map<String, dynamic>> _shiftExpenses = [];
  final Set<String> _expiredAlertedSessions = {};
  final Set<String> _recentlyClosedTableIds = {};
  final Map<String, int?> _tableTargetMinutes = {};
  final Map<String, List<Map<String, dynamic>>> _tableLosses = {};
  final Map<String, List<Map<String, dynamic>>> _sessionLossesById = {};
  final List<Map<String, String>> _barCategories = [];
  final List<Map<String, String>> _reservations = [];
  final List<Map<String, dynamic>> _debtors = [];
  int _todayRevenue = 0;
  DateTime _now = DateTime.now();
  final ValueNotifier<DateTime> _nowNotifier = ValueNotifier<DateTime>(DateTime.now());
  Timer? _ticker;
  Timer? _refreshTimer;
  int _selectedNav = 0;
  int _settingsTab = 0;
  bool _isLoading = false;
  late String _lang = widget.lang;
  String _receiptPaperWidth = '80mm';
  bool _receiptAutoOpen = true;
  bool _receiptDirectPrint = true;
  String _receiptPrinterName = 'Xprinter XP-80';
  List<Printer> _availablePrinters = [];
  String _receiptClubName = 'SAMR BILIARD';
  String _receiptSubtitle = 'samr.uz · Kassa cheki';
  String _receiptHeader = '';
  String _receiptFooter = 'Tashrifingiz uchun rahmat!';
  String _receiptQrData = 'https://samr.uz';
  String _receiptFontSize = 'medium'; // 'small' | 'medium' | 'large'
  String _receiptTotalStyle = 'dark'; // 'dark' | 'outline' | 'plain'
  bool _receiptShowId = true;
  bool _receiptShowCashier = true;
  bool _receiptShowTimeRange = true;
  bool _receiptShowBarDetails = true;
  bool _receiptShowPayment = true;
  bool _receiptShowQr = true;
  int _debtLimit = 200000;
  late final TextEditingController _receiptClubCtrl = TextEditingController(text: _receiptClubName);
  late final TextEditingController _receiptSubtitleCtrl = TextEditingController(text: _receiptSubtitle);
  late final TextEditingController _receiptHeaderCtrl = TextEditingController();
  late final TextEditingController _receiptFooterCtrl = TextEditingController(text: _receiptFooter);
  late final TextEditingController _receiptQrCtrl = TextEditingController(text: _receiptQrData);

  String _t(String uz, String ru) => _lang == 'RU' ? ru : uz;

  String _formatTableType(String raw) {
    return switch (raw.toLowerCase()) {
      'russian' => _t('Rus biliardi', 'Русский бильярд'),
      'pool' => _t('Pul', 'Пул'),
      'snooker' => _t('Snuker', 'Снукер'),
      'vip' => 'VIP',
      _ => raw,
    };
  }

  @override
  void initState() {
    super.initState();
    _loadReceiptSettings();
    _loadCachedBarCategories();
    _loadCachedSessionLosses();
    _loadPrinters();
    _loadData();
    _checkAppUpdate();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        _now = DateTime.now();
        _nowNotifier.value = _now;
        for (final s in _activeSessions.values) {
          final secs = _now.difference(s.startedAt).inSeconds;
          if (secs == 3600) {
            SystemSound.play(SystemSoundType.alert);
          }
        }
      }
    });
    _refreshTimer = Timer.periodic(const Duration(seconds: 25), (_) {
      if (mounted && _selectedNav == 0 && SyncService.instance.isOnline.value) {
        _loadData(tablesOnly: true);
      }
    });
    SyncService.instance.isOnline.addListener(_onOnlineChanged);
  }

  void _onOnlineChanged() {
    if (mounted && SyncService.instance.isOnline.value) {
      _loadData();
    }
  }

  @override
  void dispose() {
    SyncService.instance.isOnline.removeListener(_onOnlineChanged);
    _ticker?.cancel();
    _refreshTimer?.cancel();
    _nowNotifier.dispose();
    _receiptClubCtrl.dispose();
    _receiptSubtitleCtrl.dispose();
    _receiptHeaderCtrl.dispose();
    _receiptFooterCtrl.dispose();
    _receiptQrCtrl.dispose();
    _barSearchCtrl.dispose();
    _barSearchFocus.dispose();
    super.dispose();
  }

  Future<void> _loadData({bool tablesOnly = false}) async {
    if (_isLoading) return;
    _isLoading = true;
    try {
      final subStr = await DatabaseService.instance.getMeta('subscription_until');
    final syncStr = await DatabaseService.instance.getMeta('last_online_sync_at');
    if (subStr != null) _subscriptionUntil = DateTime.tryParse(subStr);
    if (syncStr != null) _lastOnlineSyncAt = DateTime.tryParse(syncStr);

    final tables = await DatabaseService.instance.getTables();
    final menu = tablesOnly ? _menu : await DatabaseService.instance.getMenuItems();
    final sessions = await DatabaseService.instance.getActiveSessionsByTable();
    final closed = tablesOnly ? _closedSessions : await DatabaseService.instance.getClosedSessions();
    final revenue = await DatabaseService.instance.getTodayRevenue();
    if (_tables.isEmpty && tables.isNotEmpty && mounted) {
      setState(() {
        _tables = tables;
        _menu = menu;
        _activeSessions = sessions;
        _closedSessions = closed;
        _todayRevenue = revenue;
      });
    }
    if (SyncService.instance.isOnline.value && !ApiService.instance.isAuthenticated) {
      await ApiService.instance.ensureAuthenticated();
    }
    if (SyncService.instance.isOnline.value && ApiService.instance.isAuthenticated) {
      if (!tablesOnly) {
        final me = await ApiService.instance.fetchMe();
        if (me != null && me['_rejected'] == true) {
          await DatabaseService.instance.deleteCashierById(widget.cashier.id);
          ApiService.instance.setToken(null);
          if (mounted) {
            Navigator.of(context).pushAndRemoveUntil(
              MaterialPageRoute(builder: (_) => const PinLoginScreen()),
              (_) => false,
            );
          }
          return;
        }
        if (me != null) {
          final isAct = (me['is_active'] as bool?) ?? true;
          if (!isAct) {
            await DatabaseService.instance.deleteCashierById(widget.cashier.id);
            ApiService.instance.setToken(null);
            if (mounted) {
              Navigator.of(context).pushAndRemoveUntil(
                MaterialPageRoute(builder: (_) => const PinLoginScreen()),
                (_) => false,
              );
            }
            return;
          }
          final subRaw = me['subscription_until'] as String?;
          if (subRaw != null && subRaw.isNotEmpty) {
            final parsedSub = DateTime.tryParse(subRaw);
            if (parsedSub != null) {
              _subscriptionUntil = parsedSub;
              await DatabaseService.instance.setMeta('subscription_until', parsedSub.toIso8601String());
            }
          }
          final nowSync = DateTime.now();
          _lastOnlineSyncAt = nowSync;
          await DatabaseService.instance.setMeta('last_online_sync_at', nowSync.toIso8601String());
        }
      }
      try {
        await SyncService.instance.syncNow();
        final results = await Future.wait([
          ApiService.instance.fetchTables().catchError((_) => <dynamic>[]),
          if (!tablesOnly) ApiService.instance.fetchBarCategories().catchError((_) => <dynamic>[]) else Future.value(<dynamic>[]),
          if (!tablesOnly && _selectedNav == 2) ApiService.instance.fetchReservations().catchError((_) => <dynamic>[]) else Future.value(<dynamic>[]),
          if (!tablesOnly) ApiService.instance.fetchDebtors().catchError((_) => <dynamic>[]) else Future.value(<dynamic>[]),
          if (!tablesOnly) ApiService.instance.fetchArchiveSessions().catchError((_) => <dynamic>[]) else Future.value(<dynamic>[]),
          if (!tablesOnly) ApiService.instance.fetchArchiveDebtPayments().catchError((_) => <dynamic>[]) else Future.value(<dynamic>[]),
        ]);
        final tablesJson = results[0];
        final closedIds = await DatabaseService.instance.getClosedSessionIds();
        for (final t in tablesJson) {
          final m = t as Map<String, dynamic>;
          final tId = m['id'].toString();
          final active = m['active_session'] as Map<String, dynamic>?;
          if (active != null && !closedIds.contains(active['id'].toString()) && !_recentlyClosedTableIds.contains(tId)) {
            sessions[tId] = TableSession(
              id: active['id'].toString(),
              tableId: tId,
              cashierId: widget.cashier.id,
              startedAt: DateTime.parse(active['started_at'] as String),
              hourlyRate: ((m['tariff']?['day_rate'] as num?) ?? 50000).round(),
              nightRate: ((m['tariff']?['night_rate'] as num?) ?? (m['tariff']?['day_rate'] as num?) ?? 50000).round(),
              targetMinutes: active['target_minutes'] as int?,
              barTotal: ((active['bar_amount'] as num?) ?? 0).round(),
              status: 'active',
            );
            final rawLosses = (active['losses'] as List<dynamic>?) ?? [];
            _tableLosses[tId] = rawLosses.map((e) => Map<String, dynamic>.from(e as Map)).toList();
            final rawBarOrders = (active['bar_orders'] as List<dynamic>?) ?? [];
            if (rawBarOrders.isNotEmpty) {
              await DatabaseService.instance.syncSessionOrdersFromServer(
                active['id'].toString(),
                rawBarOrders,
              );
            }
          } else if (int.tryParse(sessions[tId]?.id ?? '') != null) {
            sessions.remove(tId);
            _tableLosses.remove(tId);
          }
        }
        if (results[1].isNotEmpty) {
          _barCategories
            ..clear()
            ..addAll(results[1].map((c) {
              final m = c as Map<String, dynamic>;
              return {
                'name': (m['name'] as String?) ?? 'Kategoriya',
                'image_url': (m['image_url'] as String?) ?? '',
              };
            }));
          unawaited(_saveCachedBarCategories());
        }
        if (_selectedNav == 2) {
          await DatabaseService.instance.syncReservationsFromServer(results[2]);
          _reservations
            ..clear()
            ..addAll(results[2].map((r) {
              final m = r as Map<String, dynamic>;
              return {
                'id': m['id']?.toString() ?? '',
                'table_id': m['table_id']?.toString() ?? '',
                'table_name': (m['table_name'] as String?) ?? '',
                'status': (m['status'] as String?) ?? 'pending',
                'name': '${m['customer_name'] ?? ''} (${m['phone'] ?? m['customer_phone'] ?? ''})',
                'time': (m['reserved_for'] as String?) ?? '',
              };
            }));
        }
        if (!tablesOnly) {
          await DatabaseService.instance.syncDebtorsFromServer(results[3]);
          _debtors
            ..clear()
            ..addAll(results[3].map((d) {
              final m = d as Map<String, dynamic>;
              return {
                'id': m['id']?.toString() ?? '',
                'name': (m['full_name'] as String?) ?? (m['customer_name'] as String?) ?? 'Qarzdor',
                'phone': (m['phone'] as String?) ?? (m['customer_phone'] as String?) ?? '',
                'notes': (m['notes'] as String?) ?? '',
                'amount': ((m['total_debt'] as num?) ?? (m['remaining_amount'] as num?) ?? (m['amount'] as num?) ?? 0).round(),
              };
            }));
          final orderTotalsBySession = await DatabaseService.instance.getAllSessionOrderTotals();
          closed.clear();
          for (final a in results[4]) {
            final m = a as Map<String, dynamic>;
            final sid = m['id'].toString();
            var barAmt = ((m['bar_amount'] as num?) ?? 0).round();
            if (barAmt == 0) {
              barAmt = orderTotalsBySession[sid] ?? 0;
            }
            final matchedTable = tables
                .where((t) => t.id == m['table_id']?.toString() || t.name == m['table_name']?.toString())
                .firstOrNull;
            closed.add(TableSession(
              id: sid,
              tableId: (m['table_name'] as String?) ?? m['table_id'].toString(),
              cashierId: (m['cashier_name'] as String?) ?? (m['started_by'] as String?) ?? '',
              startedAt: DateTime.parse(m['started_at'] as String),
              endedAt: m['ended_at'] != null ? DateTime.parse(m['ended_at'] as String) : null,
              hourlyRate: ((m['hourly_rate'] as num?) ?? matchedTable?.hourlyRate ?? 0).round(),
              tableTotal: ((m['table_amount'] as num?) ?? 0).round(),
              barTotal: barAmt,
              paymentMethod: m['payment_method'] as String?,
              status: 'closed',
            ));
          }
          if (results.length > 5 && results[5].isNotEmpty) {
            _debtPaymentRecords = results[5].map((p) {
              final m = p as Map<String, dynamic>;
              final dt = DateTime.tryParse((m['created_at'] as String?) ?? '') ?? DateTime.now();
              return TableSession(
                id: 'D-${m['id']}',
                tableId: 'Qarz to\'lovi · ${(m['debtor_name'] ?? '').toString()}',
                cashierId: widget.cashier.name,
                startedAt: dt,
                endedAt: dt,
                hourlyRate: 0,
                tableTotal: ((m['amount'] as num?) ?? 0).round(),
                barTotal: 0,
                paymentMethod: (m['payment_method'] as String?) ?? 'cash',
                status: 'closed',
              );
            }).toList();
          }
        }
      } catch (_) {}
    } else {
      if (_selectedNav == 2) {
        final localRes = await DatabaseService.instance.getReservationsLocal();
        _reservations
          ..clear()
          ..addAll(localRes.map((m) => {
                'id': m['id']?.toString() ?? '',
                'name': '${m['customer_name'] ?? ''} (${m['customer_phone'] ?? ''})',
                'time': (m['reserved_for'] as String?) ?? '',
              }));
      }
      if (_selectedNav == 3) {
        final localDeb = await DatabaseService.instance.getDebtorsLocal();
        _debtors
          ..clear()
          ..addAll(localDeb.map((m) {
            final total = (m['amount'] as int?) ?? 0;
            final paid = (m['paid_amount'] as int?) ?? 0;
            return {
              'id': m['id']?.toString() ?? '',
              'name': (m['customer_name'] as String?) ?? 'Qarzdor',
              'amount': (total - paid).clamp(0, total),
            };
          }));
      }
    }
    final localExpenses = await DatabaseService.instance.getShiftExpensesLocal();
    final localBarSales = await DatabaseService.instance.getBarSalesLocal();
    final standaloneBar = localBarSales.map((m) {
      final dt = DateTime.tryParse((m['created_at'] as String?) ?? '') ?? DateTime.now();
      final idStr = (m['id'] ?? '').toString();
      var summary = (m['items_summary'] as String?) ?? '';
      try {
        final rawItems = jsonDecode((m['items_json'] as String?) ?? '[]') as List<dynamic>;
        final parsedOrders = rawItems.map((e) => OrderItem.fromMap(e as Map<String, dynamic>)).toList();
        if (parsedOrders.isNotEmpty) {
          _barSaleOrdersById[idStr] = parsedOrders;
          if (summary.isEmpty) {
            summary = parsedOrders.map((o) => '${o.name} ×${o.quantity}').join(', ');
          }
        }
      } catch (_) {}
      return TableSession(
        id: idStr,
        tableId: summary.isNotEmpty ? 'Bar: $summary' : 'Bar savdosi',
        cashierId: widget.cashier.name,
        startedAt: dt,
        endedAt: dt,
        hourlyRate: 0,
        tableTotal: 0,
        barTotal: ((m['total_amount'] as num?) ?? 0).round(),
        paymentMethod: (m['payment_method'] as String?) ?? 'cash',
        status: 'closed',
      );
    }).toList();
    await SyncService.instance.refreshPendingCount();
    if (!mounted) return;
    setState(() {
      _tables = tables;
      _menu = menu;
      _activeSessions = sessions;
      _closedSessions = closed;
      _standaloneBarSales = standaloneBar;
      _shiftExpenses = localExpenses;
      _todayRevenue = revenue;
    });
    } finally {
      _isLoading = false;
    }
  }

  String _formatMoney(int amount) => '${_numFormat.format(amount)} so\'m';

  String _formatDuration(Duration d) {
    final h = d.inHours.toString().padLeft(2, '0');
    final m = (d.inMinutes % 60).toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  String _formatReadableDuration(int totalMinutes) {
    final safe = totalMinutes < 0 ? 0 : totalMinutes;
    final h = safe ~/ 60;
    final m = safe % 60;
    if (h == 0) return _t('$m daq', '$m мин');
    if (m == 0) return _t('$h soat', '$h ч');
    return _t('$h soat $m daq', '$h ч $m мин');
  }

  List<OrderItem> _groupReceiptOrders(List<OrderItem> orders) {
    final map = <String, OrderItem>{};
    for (final o in orders) {
      final key = '${o.name}::${o.price}';
      final existing = map[key];
      if (existing == null) {
        map[key] = o;
      } else {
        map[key] = OrderItem(
          id: existing.id,
          sessionId: existing.sessionId,
          menuItemId: existing.menuItemId,
          name: existing.name,
          price: existing.price,
          quantity: existing.quantity + o.quantity,
        );
      }
    }
    return map.values.toList();
  }

  Future<void> _checkAppUpdate({bool manual = false}) async {
    if (!SyncService.instance.isOnline.value) {
      if (manual && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_t('Internet aloqasi yo‘q', 'Нет подключения к интернету'))),
        );
      }
      return;
    }
    final info = await ApiService.instance.fetchAppVersion();
    if (info == null || !mounted) {
      if (manual && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_t('Serverdan versiya ma’lumoti olinmadi', 'Не удалось проверить обновления'))),
        );
      }
      return;
    }
    final ver = (info['version'] as String?) ?? '';
    if (ver.isNotEmpty && AppUpdaterService.isNewerVersion(ver, _appVersion)) {
      setState(() {
        _updateVersion = ver;
        _updateInfo = info;
      });
    }
    if (manual && mounted) {
      await AppUpdaterService.showUpdateDialog(
        context,
        currentVersion: _appVersion,
        info: info,
      );
    }
  }

  Future<void> _showZReportDialog({
    required int cashTotal,
    required int cardTotal,
    required int debtTotal,
    required int expensesTotal,
  }) async {
    final expectedCash = _openingCash + cashTotal - expensesTotal;
    final nowStr = DateFormat('dd.MM.yyyy HH:mm').format(DateTime.now());
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0F1814),
        title: Text(_t('Z-Hisobot (Smena yopildi)', 'Z-Отчёт (Смена закрыта)'), style: const TextStyle(color: Colors.white)),
        content: Container(
          width: 320,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(_receiptClubName.toUpperCase(), textAlign: TextAlign.center, style: const TextStyle(color: Colors.black, fontSize: 16, fontWeight: FontWeight.w900)),
              const Text('Z-HISOBOT · SMENA YAKUNI', textAlign: TextAlign.center, style: TextStyle(color: Colors.black54, fontSize: 10.5, fontWeight: FontWeight.bold)),
              const Divider(color: Colors.black45, height: 14),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('Kassir:', style: TextStyle(color: Colors.black54, fontSize: 11.5)), Text(widget.cashier.name, style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold, fontSize: 11.5))]),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('Yopilgan vaqt:', style: TextStyle(color: Colors.black54, fontSize: 11.5)), Text(nowStr, style: const TextStyle(color: Colors.black, fontSize: 11.5))]),
              const Divider(color: Colors.black45, height: 14),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text("Boshlang'ich kassa:", style: TextStyle(color: Colors.black54, fontSize: 11.5)), Text(_formatMoney(_openingCash), style: const TextStyle(color: Colors.black, fontSize: 11.5))]),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('Naqd savdo:', style: TextStyle(color: Colors.black54, fontSize: 11.5)), Text(_formatMoney(cashTotal), style: const TextStyle(color: Colors.black, fontSize: 11.5))]),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('Karta / Click:', style: TextStyle(color: Colors.black54, fontSize: 11.5)), Text(_formatMoney(cardTotal), style: const TextStyle(color: Colors.black, fontSize: 11.5))]),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('Qarzga yozilgan:', style: TextStyle(color: Colors.black54, fontSize: 11.5)), Text(_formatMoney(debtTotal), style: const TextStyle(color: Colors.black, fontSize: 11.5))]),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('Xarajatlar:', style: TextStyle(color: Colors.black54, fontSize: 11.5)), Text('-${_formatMoney(expensesTotal)}', style: const TextStyle(color: Colors.black, fontSize: 11.5))]),
              const Divider(color: Colors.black45, height: 14),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(color: const Color(0xFF111827), borderRadius: BorderRadius.circular(6)),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('KASSADA NAQD:', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12.5)),
                    Text(_formatMoney(expectedCash), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12.5)),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('Jami tushum:', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold, fontSize: 12)), Text(_formatMoney(cashTotal + cardTotal), style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold, fontSize: 12))]),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(_t('Yopish', 'Закрыть'))),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF22C55E), foregroundColor: Colors.black),
            icon: const Icon(Icons.print, size: 16),
            label: Text(_t('Chop etish', 'Печать'), style: const TextStyle(fontWeight: FontWeight.bold)),
            onPressed: () async {
              Navigator.pop(ctx);
              final preferredWidth = _receiptPaperWidth == '58mm' ? 48 * PdfPageFormat.mm : 72 * PdfPageFormat.mm;
              final preferredFormat = PdfPageFormat(preferredWidth, 297 * PdfPageFormat.mm, marginLeft: 2 * PdfPageFormat.mm, marginRight: 2 * PdfPageFormat.mm, marginTop: 2 * PdfPageFormat.mm, marginBottom: 4 * PdfPageFormat.mm);
              Future<Uint8List> buildZ(PdfPageFormat fmt) async {
                final doc = pw.Document();
                doc.addPage(
                  pw.Page(
                    pageFormat: fmt,
                    margin: const pw.EdgeInsets.symmetric(horizontal: 2 * PdfPageFormat.mm, vertical: 2 * PdfPageFormat.mm),
                    build: (_) => pw.SizedBox(
                      width: fmt.availableWidth,
                      child: pw.Column(
                        mainAxisSize: pw.MainAxisSize.min,
                        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                        children: [
                          pw.Center(child: pw.Text(_receiptClubName.toUpperCase(), style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold))),
                          pw.Center(child: pw.Text('Z-HISOBOT · SMENA YAKUNI', style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold))),
                          pw.Divider(),
                          pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [pw.Text('Kassir:', style: const pw.TextStyle(fontSize: 9)), pw.Text(widget.cashier.name, style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold))]),
                          pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [pw.Text('Sana:', style: const pw.TextStyle(fontSize: 9)), pw.Text(nowStr, style: const pw.TextStyle(fontSize: 9))]),
                          pw.Divider(),
                          pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [pw.Text("Boshlang'ich kassa:", style: const pw.TextStyle(fontSize: 9)), pw.Text(_formatMoney(_openingCash), style: const pw.TextStyle(fontSize: 9))]),
                          pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [pw.Text('Naqd savdo:', style: const pw.TextStyle(fontSize: 9)), pw.Text(_formatMoney(cashTotal), style: const pw.TextStyle(fontSize: 9))]),
                          pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [pw.Text('Karta / Click:', style: const pw.TextStyle(fontSize: 9)), pw.Text(_formatMoney(cardTotal), style: const pw.TextStyle(fontSize: 9))]),
                          pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [pw.Text('Qarzga:', style: const pw.TextStyle(fontSize: 9)), pw.Text(_formatMoney(debtTotal), style: const pw.TextStyle(fontSize: 9))]),
                          pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [pw.Text('Xarajatlar:', style: const pw.TextStyle(fontSize: 9)), pw.Text('-${_formatMoney(expensesTotal)}', style: const pw.TextStyle(fontSize: 9))]),
                          pw.Divider(),
                          pw.Container(
                            padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                            color: PdfColors.black,
                            child: pw.Row(
                              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                              children: [
                                pw.Text('KASSADA NAQD:', style: pw.TextStyle(color: PdfColors.white, fontSize: 10, fontWeight: pw.FontWeight.bold)),
                                pw.Text(_formatMoney(expectedCash), style: pw.TextStyle(color: PdfColors.white, fontSize: 10, fontWeight: pw.FontWeight.bold)),
                              ],
                            ),
                          ),
                          pw.SizedBox(height: 4),
                          pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [pw.Text('Jami tushum:', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)), pw.Text(_formatMoney(cashTotal + cardTotal), style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold))]),
                        ],
                      ),
                    ),
                  ),
                );
                return doc.save();
              }
              if (_receiptDirectPrint && Platform.isWindows) {
                if (_availablePrinters.isEmpty) await _loadPrinters();
                final target = _availablePrinters.where((p) => p.name == _receiptPrinterName).firstOrNull ?? _availablePrinters.where((p) => p.isDefault).firstOrNull;
                if (target != null) {
                  await Printing.directPrintPdf(printer: target, format: preferredFormat, onLayout: buildZ);
                  return;
                }
              }
              await Printing.layoutPdf(format: preferredFormat, onLayout: buildZ);
            },
          ),
        ],
      ),
    );
  }

  Future<void> _loadCachedBarCategories() async {
    try {
      final dir = await getApplicationSupportDirectory();
      final f = File('${dir.path}${Platform.pathSeparator}bar_categories_cache.json');
      if (!await f.exists()) return;
      final list = jsonDecode(await f.readAsString()) as List<dynamic>;
      if (!mounted || _barCategories.isNotEmpty) return;
      setState(() {
        _barCategories
          ..clear()
          ..addAll(list.map((e) {
            final m = e as Map<String, dynamic>;
            return {
              'name': (m['name'] as String?) ?? '',
              'image_url': (m['image_url'] as String?) ?? '',
            };
          }));
      });
    } catch (_) {}
  }

  Future<void> _saveCachedBarCategories() async {
    try {
      final dir = await getApplicationSupportDirectory();
      final f = File('${dir.path}${Platform.pathSeparator}bar_categories_cache.json');
      await f.writeAsString(jsonEncode(_barCategories));
    } catch (_) {}
  }

  Future<void> _loadCachedSessionLosses() async {
    try {
      final dir = await getApplicationSupportDirectory();
      final f = File('${dir.path}${Platform.pathSeparator}session_losses_cache.json');
      if (!await f.exists()) return;
      final raw = jsonDecode(await f.readAsString());
      if (raw is! Map) return;
      if (!mounted) return;
      setState(() {
        raw.forEach((k, v) {
          if (v is List) {
            _sessionLossesById[k.toString()] = v
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
          }
        });
      });
    } catch (_) {}
  }

  Future<void> _saveCachedSessionLosses() async {
    try {
      final dir = await getApplicationSupportDirectory();
      final f = File('${dir.path}${Platform.pathSeparator}session_losses_cache.json');
      // Keep most recent 200 sessions so file stays compact.
      if (_sessionLossesById.length > 200) {
        final keys = _sessionLossesById.keys.toList();
        for (final k in keys.take(_sessionLossesById.length - 200)) {
          _sessionLossesById.remove(k);
        }
      }
      await f.writeAsString(jsonEncode(_sessionLossesById));
    } catch (_) {}
  }

  List<Map<String, dynamic>> _lossesForSession(TableSession s) {
    final saved = _sessionLossesById[s.id];
    if (saved != null && saved.isNotEmpty) return saved;
    if (s.endedAt == null || s.status == 'active') {
      return _tableLosses[s.tableId] ?? const [];
    }
    return const [];
  }

  ({List<String> lines, Map<String, int> totals, Map<String, int> counts}) _summarizeLosses(
    List<Map<String, dynamic>> losses,
  ) {
    final lines = <String>[];
    final totals = <String, int>{};
    final counts = <String, int>{};
    for (var i = 0; i < losses.length; i++) {
      final l = losses[i];
      final player = (l['player'] ?? '').toString().trim();
      if (player.isEmpty) continue;
      final mins = (l['minutes'] as num?)?.toInt() ?? 0;
      final amt = (l['amount'] as num?)?.toInt() ?? 0;
      final from = (l['from'] ?? '').toString();
      final at = (l['at'] ?? '').toString();
      final timeInfo = (from.isNotEmpty && at.isNotEmpty) ? '$from-$at, ' : '';
      lines.add('${i + 1}. $player ($timeInfo$mins daq) — ${_numFormat.format(amt)}');
      totals[player] = (totals[player] ?? 0) + amt;
      counts[player] = (counts[player] ?? 0) + 1;
    }
    return (lines: lines, totals: totals, counts: counts);
  }

  Future<File> _receiptSettingsFile() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}${Platform.pathSeparator}receipt_settings.json');
  }

  Future<void> _loadPrinters() async {
    try {
      final list = await Printing.listPrinters();
      if (!mounted) return;
      setState(() {
        _availablePrinters = list;
        if (_receiptPrinterName.isEmpty && list.isNotEmpty) {
          final def = list.firstWhere((p) => p.isDefault, orElse: () => list.first);
          _receiptPrinterName = def.name;
        }
      });
    } catch (_) {}
  }

  Future<void> _loadReceiptSettings() async {
    try {
      final f = await _receiptSettingsFile();
      if (!await f.exists()) return;
      final data = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _receiptPrinterName = (data['printer_name'] as String?) ?? 'Xprinter XP-80';
        final savedWidth = (data['paper_width'] as String?) ?? '80mm';
        _receiptPaperWidth = _receiptPrinterName.contains('80') ? '80mm' : savedWidth;
        _receiptAutoOpen = (data['auto_open'] as bool?) ?? true;
        _receiptDirectPrint = (data['direct_print'] as bool?) ?? true;
        _receiptPrinterName = (data['printer_name'] as String?) ?? 'Xprinter XP-80';
        _receiptClubName = (data['club_name'] as String?) ?? 'SAMR BILIARD';
        _receiptSubtitle = (data['subtitle'] as String?) ?? 'samr.uz · Kassa cheki';
        _receiptHeader = (data['header_text'] as String?) ?? '';
        _receiptFooter = (data['footer_text'] as String?) ?? 'Tashrifingiz uchun rahmat!';
        _receiptQrData = (data['qr_data'] as String?) ?? 'https://samr.uz';
        _receiptFontSize = (data['font_size'] as String?) ?? 'medium';
        _receiptTotalStyle = (data['total_style'] as String?) ?? 'dark';
        _receiptShowId = (data['show_id'] as bool?) ?? true;
        _receiptShowCashier = (data['show_cashier'] as bool?) ?? true;
        _receiptShowTimeRange = (data['show_time_range'] as bool?) ?? true;
        _receiptShowBarDetails = (data['show_bar_details'] as bool?) ?? true;
        _receiptShowPayment = (data['show_payment'] as bool?) ?? true;
        _receiptShowQr = (data['show_qr'] as bool?) ?? true;
        _debtLimit = (data['debt_limit'] as int?) ?? 200000;
        _receiptClubCtrl.text = _receiptClubName;
        _receiptSubtitleCtrl.text = _receiptSubtitle;
        _receiptHeaderCtrl.text = _receiptHeader;
        _receiptFooterCtrl.text = _receiptFooter;
        _receiptQrCtrl.text = _receiptQrData;
      });
    } catch (_) {}
  }

  Future<void> _saveReceiptSettings() async {
    _receiptClubName = _receiptClubCtrl.text.trim().isEmpty
        ? 'SAMR BILIARD'
        : _receiptClubCtrl.text.trim();
    _receiptSubtitle = _receiptSubtitleCtrl.text.trim();
    _receiptHeader = _receiptHeaderCtrl.text.trim();
    _receiptFooter = _receiptFooterCtrl.text.trim().isEmpty
        ? 'Tashrifingiz uchun rahmat!'
        : _receiptFooterCtrl.text.trim();
    _receiptQrData = _receiptQrCtrl.text.trim().isEmpty
        ? 'https://samr.uz'
        : _receiptQrCtrl.text.trim();
    try {
      final f = await _receiptSettingsFile();
      await f.writeAsString(jsonEncode({
        'paper_width': _receiptPaperWidth,
        'auto_open': _receiptAutoOpen,
        'direct_print': _receiptDirectPrint,
        'printer_name': _receiptPrinterName,
        'club_name': _receiptClubName,
        'subtitle': _receiptSubtitle,
        'header_text': _receiptHeader,
        'footer_text': _receiptFooter,
        'qr_data': _receiptQrData,
        'font_size': _receiptFontSize,
        'total_style': _receiptTotalStyle,
        'show_id': _receiptShowId,
        'show_cashier': _receiptShowCashier,
        'show_time_range': _receiptShowTimeRange,
        'show_bar_details': _receiptShowBarDetails,
        'show_payment': _receiptShowPayment,
        'show_qr': _receiptShowQr,
        'debt_limit': _debtLimit,
      }));
    } catch (_) {}
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(_t('Chek va printer sozlamalari saqlandi', 'Настройки чека и принтера сохранены'))),
    );
  }

  Future<Uint8List> _buildReceiptPdfBytes(
    PdfPageFormat format,
    TableSession s,
    List<OrderItem> orders, {
    List<Map<String, dynamic>> losses = const [],
  }) async {
    final isStandaloneBar = s.tableId == 'Bar savdosi' || (s.tableTotal == 0 && s.hourlyRate == 0 && s.barTotal > 0);
    final tableName = isStandaloneBar
        ? 'Bar savdosi'
        : (_tables.where((t) => t.id == s.tableId).firstOrNull?.name ?? s.tableId);
    final endDt = s.endedAt ?? DateTime.now();
    final durationSeconds = endDt.difference(s.startedAt).inSeconds;
    final durationMinutes = durationSeconds ~/ 60;
    final durationLabel = durationMinutes == 0 && durationSeconds > 0
        ? _t('$durationSeconds son', '$durationSeconds сек')
        : _formatReadableDuration(durationMinutes);
    final payLabel = s.paymentMethod == 'card'
        ? _t('Plastik karta', 'Банковская карта')
        : s.paymentMethod == 'debt'
            ? _t('Qarzga', 'В долг')
            : _t('Naqd pul', 'Наличные');
    final cashierName = (s.cashierId.isEmpty || s.cashierId == widget.cashier.id || s.cashierId.startsWith('c-'))
        ? widget.cashier.name
        : s.cashierId;
    final timeRange = '${s.startedAt.toString().substring(11, 16)} → ${endDt.toString().substring(11, 16)}';

    final fontDelta = switch (_receiptFontSize) {
      'small' => -1.0,
      'large' => 1.5,
      _ => 0.0,
    };
    final clubTitle = _receiptClubCtrl.text.trim().isEmpty ? _receiptClubName : _receiptClubCtrl.text.trim();
    final subTitle = _receiptSubtitleCtrl.text.trim();
    final headerText = _receiptHeaderCtrl.text.trim();
    final footerText = _receiptFooterCtrl.text.trim().isEmpty ? _receiptFooter : _receiptFooterCtrl.text.trim();
    final qrTarget = _receiptQrCtrl.text.trim().isEmpty ? _receiptQrData : _receiptQrCtrl.text.trim();

    final contentWidth = format.availableWidth;
    final effectiveBarTotal = orders.isNotEmpty
        ? orders.fold<int>(0, (sum, o) => sum + o.total)
        : s.barTotal;
    final lossSummary = _summarizeLosses(losses);
    final effectiveGrandTotal = s.tableTotal + effectiveBarTotal;

    const eightBallSvg = '''
<svg viewBox="0 0 64 64" xmlns="http://www.w3.org/2000/svg">
  <circle cx="32" cy="32" r="29" fill="#000000"/>
  <circle cx="21" cy="20" r="6" fill="#FFFFFF" opacity="0.35"/>
  <circle cx="32" cy="30" r="13" fill="#FFFFFF"/>
  <text x="32" y="36" text-anchor="middle" font-family="Helvetica" font-size="18" font-weight="bold" fill="#000000">8</text>
</svg>''';

    const crossedCuesSvg = '''
<svg viewBox="0 0 64 64" xmlns="http://www.w3.org/2000/svg">
  <line x1="10" y1="54" x2="54" y2="10" stroke="#000000" stroke-width="3.2" stroke-linecap="round"/>
  <line x1="54" y1="54" x2="10" y2="10" stroke="#000000" stroke-width="3.2" stroke-linecap="round"/>
  <circle cx="32" cy="32" r="14" fill="#000000"/>
  <circle cx="32" cy="32" r="7" fill="#FFFFFF"/>
  <text x="32" y="35.5" text-anchor="middle" font-family="Helvetica" font-size="10.5" font-weight="bold" fill="#000000">8</text>
</svg>''';

    pw.Widget dashedLine() => pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 4),
          child: pw.Row(
            children: List.generate(
              38,
              (_) => pw.Expanded(
                child: pw.Container(
                  margin: const pw.EdgeInsets.symmetric(horizontal: 1),
                  height: 0.7,
                  color: PdfColors.grey700,
                ),
              ),
            ),
          ),
        );

    final dateFormatted = DateFormat('dd.MM.yyyy HH:mm').format(endDt);
    final rows = <List<String>>[];
    var idx = 1;
    if (!isStandaloneBar) {
      rows.add([
        '${idx++}',
        tableName,
        durationLabel,
        _numFormat.format(s.hourlyRate),
        _numFormat.format(s.tableTotal),
      ]);
    }
    if (s.barTotal > 0 || orders.isNotEmpty) {
      if (_receiptShowBarDetails && orders.isNotEmpty) {
        for (final o in orders) {
          rows.add([
            '${idx++}',
            o.name,
            '${o.quantity}',
            _numFormat.format(o.price),
            _numFormat.format(o.total),
          ]);
        }
      } else {
        rows.add([
          '${idx++}',
          'Bar',
          '1',
          _numFormat.format(s.barTotal),
          _numFormat.format(s.barTotal),
        ]);
      }
    }

    final doc = pw.Document();
    doc.addPage(
      pw.Page(
        pageFormat: format,
        margin: const pw.EdgeInsets.symmetric(
          horizontal: 2 * PdfPageFormat.mm,
          vertical: 2 * PdfPageFormat.mm,
        ),
        build: (_) => pw.SizedBox(
          width: contentWidth,
            child: pw.Column(
              mainAxisSize: pw.MainAxisSize.min,
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.center,
                  children: [
                    pw.Expanded(child: pw.Container(height: 0.9, color: PdfColors.black)),
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(horizontal: 6),
                      child: pw.SvgImage(svg: eightBallSvg, width: 26, height: 26),
                    ),
                    pw.Expanded(child: pw.Container(height: 0.9, color: PdfColors.black)),
                  ],
                ),
                pw.SizedBox(height: 2),
                pw.Center(
                  child: pw.Text(
                    clubTitle.toUpperCase(),
                    textAlign: pw.TextAlign.center,
                    style: pw.TextStyle(fontSize: 18 + fontDelta, fontWeight: pw.FontWeight.bold, letterSpacing: 1.2),
                  ),
                ),
                if (subTitle.isNotEmpty)
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(top: 2),
                    child: pw.Row(
                      children: [
                        pw.Expanded(child: pw.Container(height: 0.7, color: PdfColors.black)),
                        pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(horizontal: 5),
                          child: pw.Text(subTitle.toUpperCase(), style: pw.TextStyle(fontSize: 7.5 + fontDelta, fontWeight: pw.FontWeight.bold)),
                        ),
                        pw.Expanded(child: pw.Container(height: 0.7, color: PdfColors.black)),
                      ],
                    ),
                  ),
                if (headerText.isNotEmpty)
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(top: 2),
                    child: pw.Center(child: pw.Text(headerText, textAlign: pw.TextAlign.center, style: pw.TextStyle(fontSize: 7.5 + fontDelta))),
                  ),
                pw.SizedBox(height: 5),
                pw.Center(
                  child: pw.Text(
                    'Rahmat!',
                    style: pw.TextStyle(fontSize: 14 + fontDelta, fontWeight: pw.FontWeight.bold, fontStyle: pw.FontStyle.italic),
                  ),
                ),
                pw.Center(
                  child: pw.Text(
                    "O'yin uchun tashakkur!",
                    style: pw.TextStyle(fontSize: 8.5 + fontDelta, fontWeight: pw.FontWeight.bold),
                  ),
                ),
                dashedLine(),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text('Sotuv: $dateFormatted', style: pw.TextStyle(fontSize: 7.5 + fontDelta)),
                    pw.Text('Stol: $tableName', style: pw.TextStyle(fontSize: 7.5 + fontDelta, fontWeight: pw.FontWeight.bold)),
                  ],
                ),
                pw.SizedBox(height: 1.5),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    if (_receiptShowId)
                      pw.Text('Chek №: ${s.id.length > 6 ? s.id.substring(0, 6) : s.id}', style: pw.TextStyle(fontSize: 7.5 + fontDelta))
                    else
                      pw.SizedBox(),
                    if (_receiptShowCashier)
                      pw.Text('Kassir: $cashierName', style: pw.TextStyle(fontSize: 7.5 + fontDelta)),
                  ],
                ),
                if (_receiptShowTimeRange && !isStandaloneBar) ...[
                  pw.SizedBox(height: 1.5),
                  pw.Text("O'yin vaqti: $timeRange", style: pw.TextStyle(fontSize: 7.5 + fontDelta)),
                ],
                dashedLine(),
                pw.Row(
                  children: [
                    pw.SizedBox(width: 12, child: pw.Text('№', style: pw.TextStyle(fontSize: 7.5 + fontDelta, fontWeight: pw.FontWeight.bold))),
                    pw.Expanded(flex: 4, child: pw.Text('Xizmat / Nomi', style: pw.TextStyle(fontSize: 7.5 + fontDelta, fontWeight: pw.FontWeight.bold))),
                    pw.Expanded(flex: 2, child: pw.Text('Soni', textAlign: pw.TextAlign.center, style: pw.TextStyle(fontSize: 7.5 + fontDelta, fontWeight: pw.FontWeight.bold))),
                    pw.Expanded(flex: 2, child: pw.Text('Narxi', textAlign: pw.TextAlign.right, style: pw.TextStyle(fontSize: 7.5 + fontDelta, fontWeight: pw.FontWeight.bold))),
                    pw.Expanded(flex: 2, child: pw.Text('Jami', textAlign: pw.TextAlign.right, style: pw.TextStyle(fontSize: 7.5 + fontDelta, fontWeight: pw.FontWeight.bold))),
                  ],
                ),
                dashedLine(),
                for (final r in rows)
                  pw.Padding(
                    padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
                    child: pw.Row(
                      children: [
                        pw.SizedBox(width: 12, child: pw.Text(r[0], style: pw.TextStyle(fontSize: 7.5 + fontDelta))),
                        pw.Expanded(flex: 4, child: pw.Text(r[1], style: pw.TextStyle(fontSize: 7.5 + fontDelta))),
                        pw.Expanded(flex: 2, child: pw.Text(r[2], textAlign: pw.TextAlign.center, style: pw.TextStyle(fontSize: 7 + fontDelta))),
                        pw.Expanded(flex: 2, child: pw.Text(r[3], textAlign: pw.TextAlign.right, style: pw.TextStyle(fontSize: 7.5 + fontDelta))),
                        pw.Expanded(flex: 2, child: pw.Text(r[4], textAlign: pw.TextAlign.right, style: pw.TextStyle(fontSize: 7.5 + fontDelta, fontWeight: pw.FontWeight.bold))),
                      ],
                    ),
                  ),
                if (lossSummary.lines.isNotEmpty) ...[
                  dashedLine(),
                  pw.Text('Partiyalar (${lossSummary.lines.length} ta):', style: pw.TextStyle(fontSize: 7.5 + fontDelta, fontWeight: pw.FontWeight.bold)),
                  pw.SizedBox(height: 2),
                  for (final line in lossSummary.lines)
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(vertical: 0.8),
                      child: pw.Text(line, style: pw.TextStyle(fontSize: 7 + fontDelta)),
                    ),
                  if (lossSummary.totals.isNotEmpty) ...[
                    pw.SizedBox(height: 2),
                    for (final e in lossSummary.totals.entries)
                      pw.Row(
                        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                        children: [
                          pw.Text('${e.key} (${lossSummary.counts[e.key] ?? 1} ta):', style: pw.TextStyle(fontSize: 7.2 + fontDelta, fontWeight: pw.FontWeight.bold)),
                          pw.Text(_formatMoney(e.value), style: pw.TextStyle(fontSize: 7.2 + fontDelta, fontWeight: pw.FontWeight.bold)),
                        ],
                      ),
                  ],
                ],
                dashedLine(),
                if (_receiptTotalStyle == 'dark')
                  pw.Container(
                    padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                    color: PdfColors.black,
                    child: pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Text('Jami:', style: pw.TextStyle(color: PdfColors.white, fontSize: 12 + fontDelta, fontWeight: pw.FontWeight.bold)),
                        pw.Text(_formatMoney(effectiveGrandTotal), style: pw.TextStyle(color: PdfColors.white, fontSize: 12 + fontDelta, fontWeight: pw.FontWeight.bold)),
                      ],
                    ),
                  )
                else if (_receiptTotalStyle == 'outline')
                  pw.Container(
                    padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                    decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.black, width: 1.0)),
                    child: pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Text('Jami:', style: pw.TextStyle(fontSize: 12 + fontDelta, fontWeight: pw.FontWeight.bold)),
                        pw.Text(_formatMoney(effectiveGrandTotal), style: pw.TextStyle(fontSize: 12 + fontDelta, fontWeight: pw.FontWeight.bold)),
                      ],
                    ),
                  )
                else
                  pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Text('Jami:', style: pw.TextStyle(fontSize: 13 + fontDelta, fontWeight: pw.FontWeight.bold)),
                      pw.Text(_formatMoney(effectiveGrandTotal), style: pw.TextStyle(fontSize: 13 + fontDelta, fontWeight: pw.FontWeight.bold)),
                    ],
                  ),
                if (_receiptShowPayment) ...[
                  pw.SizedBox(height: 3),
                  pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Text("To'lov turi:", style: pw.TextStyle(fontSize: 7.5 + fontDelta)),
                      pw.Text(payLabel, style: pw.TextStyle(fontSize: 7.5 + fontDelta, fontWeight: pw.FontWeight.bold)),
                    ],
                  ),
                ],
                dashedLine(),
                pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.center,
                  children: [
                    if (_receiptShowQr) ...[
                      pw.BarcodeWidget(
                        barcode: pw.Barcode.qrCode(),
                        data: qrTarget,
                        width: 38,
                        height: 38,
                      ),
                      pw.Container(
                        margin: const pw.EdgeInsets.symmetric(horizontal: 5),
                        width: 0.7,
                        height: 36,
                        color: PdfColors.black,
                      ),
                    ],
                    pw.Expanded(
                      child: pw.Text(
                        footerText,
                        textAlign: pw.TextAlign.center,
                        style: pw.TextStyle(fontSize: 8 + fontDelta, fontStyle: pw.FontStyle.italic, fontWeight: pw.FontWeight.bold),
                      ),
                    ),
                    pw.SizedBox(width: 4),
                    pw.SvgImage(svg: crossedCuesSvg, width: 32, height: 32),
                  ],
                ),
                pw.SizedBox(height: 5),
                pw.Row(
                  children: [
                    pw.Expanded(child: pw.Container(height: 0.7, color: PdfColors.black)),
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(horizontal: 5),
                      child: pw.Text('${clubTitle.toUpperCase()} BILLIARD CLUB', style: pw.TextStyle(fontSize: 7 + fontDelta, fontWeight: pw.FontWeight.bold)),
                    ),
                    pw.Expanded(child: pw.Container(height: 0.7, color: PdfColors.black)),
                  ],
                ),
              ],
            ),
          ),
      ),
    );
    return doc.save();
  }

  Future<void> _printSessionReceipt(
    TableSession s,
    List<OrderItem> orders, {
    List<Map<String, dynamic>> losses = const [],
  }) async {
    final preferredWidth = _receiptPaperWidth == '58mm'
        ? 48 * PdfPageFormat.mm
        : 72 * PdfPageFormat.mm;
    final preferredFormat = PdfPageFormat(
      preferredWidth,
      297 * PdfPageFormat.mm,
      marginLeft: 2 * PdfPageFormat.mm,
      marginRight: 2 * PdfPageFormat.mm,
      marginTop: 2 * PdfPageFormat.mm,
      marginBottom: 4 * PdfPageFormat.mm,
    );

    if (_receiptDirectPrint && Platform.isWindows) {
      if (_availablePrinters.isEmpty) {
        await _loadPrinters();
      }
      final target = _availablePrinters.where((p) => p.name == _receiptPrinterName).firstOrNull ??
          _availablePrinters.where((p) => p.isDefault).firstOrNull;
      if (target != null) {
        final ok = await Printing.directPrintPdf(
          printer: target,
          format: preferredFormat,
          onLayout: (fmt) => _buildReceiptPdfBytes(fmt, s, orders, losses: losses),
        );
        if (ok && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(_t('Chek chop etildi: ${target.name}', 'Чек отправлен: ${target.name}'))),
          );
          return;
        }
      }
    }

    await Printing.layoutPdf(
      format: preferredFormat,
      onLayout: (fmt) => _buildReceiptPdfBytes(fmt, s, orders, losses: losses),
    );
  }

  Widget _buildReceiptPaperWidget(
    TableSession s,
    List<OrderItem> orders, {
    List<Map<String, dynamic>> losses = const [],
    double width = 330,
  }) {
    final isStandaloneBar = s.tableId == 'Bar savdosi' || (s.tableTotal == 0 && s.hourlyRate == 0 && s.barTotal > 0);
    final tableName = isStandaloneBar
        ? 'Bar savdosi'
        : (_tables.where((t) => t.id == s.tableId).firstOrNull?.name ?? s.tableId);
    final endDt = s.endedAt ?? DateTime.now();
    final durationSeconds = endDt.difference(s.startedAt).inSeconds;
    final durationMinutes = durationSeconds ~/ 60;
    final durationLabel = durationMinutes == 0 && durationSeconds > 0
        ? _t('$durationSeconds son', '$durationSeconds сек')
        : _formatReadableDuration(durationMinutes);
    final payLabel = s.paymentMethod == 'card'
        ? _t('Plastik karta', 'Банковская карта')
        : s.paymentMethod == 'debt'
            ? _t('Qarzga', 'В долг')
            : _t('Naqd pul', 'Наличные');
    final cashierName = (s.cashierId.isEmpty || s.cashierId == widget.cashier.id || s.cashierId.startsWith('c-'))
        ? widget.cashier.name
        : s.cashierId;
    final timeRange = '${s.startedAt.toString().substring(11, 16)} → ${endDt.toString().substring(11, 16)}';

    final clubTitle = _receiptClubCtrl.text.trim().isEmpty ? _receiptClubName : _receiptClubCtrl.text.trim();
    final subTitle = _receiptSubtitleCtrl.text.trim();
    final headerText = _receiptHeaderCtrl.text.trim();
    final footerText = _receiptFooterCtrl.text.trim().isEmpty ? _receiptFooter : _receiptFooterCtrl.text.trim();
    final qrTarget = _receiptQrCtrl.text.trim().isEmpty ? _receiptQrData : _receiptQrCtrl.text.trim();
    final fontDelta = switch (_receiptFontSize) {
      'small' => -1.5,
      'large' => 1.5,
      _ => 0.0,
    };

    final effectiveBarTotal = orders.isNotEmpty
        ? orders.fold<int>(0, (sum, o) => sum + o.total)
        : s.barTotal;
    final lossSummary = _summarizeLosses(losses);
    final effectiveGrandTotal = s.tableTotal + effectiveBarTotal;

    final dateFormatted = DateFormat('dd.MM.yyyy HH:mm').format(endDt);
    final tableRows = <List<String>>[];
    var idx = 1;
    if (!isStandaloneBar) {
      tableRows.add([
        '${idx++}',
        tableName,
        durationLabel,
        _numFormat.format(s.hourlyRate),
        _numFormat.format(s.tableTotal),
      ]);
    }
    if (s.barTotal > 0 || orders.isNotEmpty) {
      if (_receiptShowBarDetails && orders.isNotEmpty) {
        for (final o in orders) {
          tableRows.add([
            '${idx++}',
            o.name,
            '${o.quantity}',
            _numFormat.format(o.price),
            _numFormat.format(o.total),
          ]);
        }
      } else {
        tableRows.add([
          '${idx++}',
          'Bar',
          '1',
          _numFormat.format(s.barTotal),
          _numFormat.format(s.barTotal),
        ]);
      }
    }

    return Container(
      width: width,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(child: Divider(color: Colors.black, thickness: 1)),
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 8),
                width: 26,
                height: 26,
                decoration: const BoxDecoration(color: Colors.black, shape: BoxShape.circle),
                alignment: Alignment.center,
                child: Container(
                  width: 13,
                  height: 13,
                  decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                  alignment: Alignment.center,
                  child: const Text('8', style: TextStyle(color: Colors.black, fontSize: 9.5, fontWeight: FontWeight.w900)),
                ),
              ),
              const Expanded(child: Divider(color: Colors.black, thickness: 1)),
            ],
          ),
          const SizedBox(height: 4),
          Text(clubTitle.toUpperCase(), textAlign: TextAlign.center, style: TextStyle(color: Colors.black, fontSize: 19 + fontDelta, fontWeight: FontWeight.w900, letterSpacing: 1.2)),
          if (subTitle.isNotEmpty)
            Row(
              children: [
                const Expanded(child: Divider(color: Colors.black, thickness: 0.8)),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(subTitle.toUpperCase(), style: TextStyle(color: Colors.black, fontSize: 9 + fontDelta, fontWeight: FontWeight.w700)),
                ),
                const Expanded(child: Divider(color: Colors.black, thickness: 0.8)),
              ],
            ),
          if (headerText.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(headerText, textAlign: TextAlign.center, style: TextStyle(color: Colors.black87, fontSize: 9.5 + fontDelta)),
            ),
          const SizedBox(height: 6),
          Text('Rahmat!', textAlign: TextAlign.center, style: TextStyle(color: Colors.black, fontSize: 17 + fontDelta, fontWeight: FontWeight.w800, fontStyle: FontStyle.italic)),
          Text("O'yin uchun tashakkur!", textAlign: TextAlign.center, style: TextStyle(color: Colors.black, fontSize: 10.5 + fontDelta, fontWeight: FontWeight.w600)),
          const Divider(color: Colors.black45, height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Sotuv: $dateFormatted', style: TextStyle(color: Colors.black87, fontSize: 10 + fontDelta)),
              Text('Stol: $tableName', style: TextStyle(color: Colors.black, fontSize: 10 + fontDelta, fontWeight: FontWeight.bold)),
            ],
          ),
          const SizedBox(height: 2),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              if (_receiptShowId)
                Text('Chek №: ${s.id.length > 6 ? s.id.substring(0, 6) : s.id}', style: TextStyle(color: Colors.black87, fontSize: 10 + fontDelta))
              else
                const SizedBox.shrink(),
              if (_receiptShowCashier)
                Text('Kassir: $cashierName', style: TextStyle(color: Colors.black87, fontSize: 10 + fontDelta)),
            ],
          ),
          if (_receiptShowTimeRange && !isStandaloneBar) ...[
            const SizedBox(height: 2),
            Text("O'yin vaqti: $timeRange", style: TextStyle(color: Colors.black87, fontSize: 10 + fontDelta)),
          ],
          const Divider(color: Colors.black45, height: 14),
          Row(
            children: [
              SizedBox(width: 16, child: Text('№', style: TextStyle(color: Colors.black, fontSize: 10 + fontDelta, fontWeight: FontWeight.bold))),
              Expanded(flex: 4, child: Text('Xizmat / Nomi', style: TextStyle(color: Colors.black, fontSize: 10 + fontDelta, fontWeight: FontWeight.bold))),
              Expanded(flex: 2, child: Text('Soni', textAlign: TextAlign.center, style: TextStyle(color: Colors.black, fontSize: 10 + fontDelta, fontWeight: FontWeight.bold))),
              Expanded(flex: 2, child: Text('Narxi', textAlign: TextAlign.right, style: TextStyle(color: Colors.black, fontSize: 10 + fontDelta, fontWeight: FontWeight.bold))),
              Expanded(flex: 2, child: Text('Jami', textAlign: TextAlign.right, style: TextStyle(color: Colors.black, fontSize: 10 + fontDelta, fontWeight: FontWeight.bold))),
            ],
          ),
          const Divider(color: Colors.black45, height: 10),
          for (final r in tableRows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  SizedBox(width: 16, child: Text(r[0], style: TextStyle(color: Colors.black87, fontSize: 10 + fontDelta))),
                  Expanded(flex: 4, child: Text(r[1], style: TextStyle(color: Colors.black, fontSize: 10 + fontDelta))),
                  Expanded(flex: 2, child: Text(r[2], textAlign: TextAlign.center, style: TextStyle(color: Colors.black87, fontSize: 9.5 + fontDelta))),
                  Expanded(flex: 2, child: Text(r[3], textAlign: TextAlign.right, style: TextStyle(color: Colors.black87, fontSize: 10 + fontDelta))),
                  Expanded(flex: 2, child: Text(r[4], textAlign: TextAlign.right, style: TextStyle(color: Colors.black, fontSize: 10 + fontDelta, fontWeight: FontWeight.bold))),
                ],
              ),
            ),
          if (lossSummary.lines.isNotEmpty) ...[
            const Divider(color: Colors.black45, height: 14),
            Text('Partiyalar (${lossSummary.lines.length} ta):', style: TextStyle(color: Colors.black, fontSize: 10 + fontDelta, fontWeight: FontWeight.bold)),
            const SizedBox(height: 3),
            for (final line in lossSummary.lines)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 1.5),
                child: Text(line, style: TextStyle(color: Colors.black87, fontSize: 9.5 + fontDelta)),
              ),
            if (lossSummary.totals.isNotEmpty) ...[
              const SizedBox(height: 4),
              for (final e in lossSummary.totals.entries)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('${e.key} (${lossSummary.counts[e.key] ?? 1} ta):', style: TextStyle(color: Colors.black, fontSize: 10 + fontDelta, fontWeight: FontWeight.bold)),
                    Text(_formatMoney(e.value), style: TextStyle(color: Colors.black, fontSize: 10 + fontDelta, fontWeight: FontWeight.bold)),
                  ],
                ),
            ],
          ],
          const Divider(color: Colors.black45, height: 14),
          Container(
            padding: EdgeInsets.symmetric(horizontal: _receiptTotalStyle == 'plain' ? 0 : 10, vertical: _receiptTotalStyle == 'plain' ? 2 : 7),
            decoration: BoxDecoration(
              color: _receiptTotalStyle == 'dark' ? const Color(0xFF111827) : Colors.transparent,
              border: _receiptTotalStyle == 'outline' ? Border.all(color: Colors.black, width: 1.5) : null,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Jami:', style: TextStyle(color: _receiptTotalStyle == 'dark' ? Colors.white : Colors.black, fontWeight: FontWeight.bold, fontSize: 14 + fontDelta)),
                Text(_formatMoney(effectiveGrandTotal), style: TextStyle(color: _receiptTotalStyle == 'dark' ? Colors.white : Colors.black, fontWeight: FontWeight.bold, fontSize: 14 + fontDelta)),
              ],
            ),
          ),
          if (_receiptShowPayment) ...[
            const SizedBox(height: 5),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text("To'lov turi:", style: TextStyle(color: Colors.black54, fontSize: 10 + fontDelta)), Text(payLabel, style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold, fontSize: 10 + fontDelta))]),
          ],
          const Divider(color: Colors.black45, height: 14),
          Row(
            children: [
              if (_receiptShowQr) ...[
                Image.network(
                  'https://api.qrserver.com/v1/create-qr-code/?size=84x84&data=${Uri.encodeComponent(qrTarget)}',
                  width: 44,
                  height: 44,
                  errorBuilder: (_, __, ___) => const Icon(Icons.qr_code_2, size: 42, color: Colors.black),
                ),
                Container(margin: const EdgeInsets.symmetric(horizontal: 8), width: 1, height: 38, color: Colors.black),
              ],
              Expanded(
                child: Text(footerText, textAlign: TextAlign.center, style: TextStyle(color: Colors.black, fontSize: 10 + fontDelta, fontStyle: FontStyle.italic, fontWeight: FontWeight.w600)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              const Expanded(child: Divider(color: Colors.black, thickness: 0.8)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text('${clubTitle.toUpperCase()} BILLIARD CLUB', style: TextStyle(color: Colors.black, fontSize: 9 + fontDelta, fontWeight: FontWeight.bold)),
              ),
              const Expanded(child: Divider(color: Colors.black, thickness: 0.8)),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _recordDebtEntry({
    required String name,
    required String phone,
    required int amount,
    String? notes,
  }) async {
    final cleanName = name.trim();
    final cleanPhone = phone.trim();
    if (cleanName.isEmpty || amount <= 0) return;

    final debId = await DatabaseService.instance.saveDebtorLocal(
      customerName: cleanName,
      customerPhone: cleanPhone,
      amount: amount,
    );
    if (SyncService.instance.isOnline.value && !ApiService.instance.isAuthenticated) {
      await ApiService.instance.ensureAuthenticated();
    }
    if (SyncService.instance.isOnline.value && ApiService.instance.isAuthenticated) {
      try {
        await ApiService.instance.createDebtor(
          customerName: cleanName,
          customerPhone: cleanPhone,
          amount: amount,
          notes: notes,
        );
      } catch (_) {}
    } else {
      await DatabaseService.instance.enqueueAction(
        entityType: 'debtor',
        entityId: 'deb-${DateTime.now().millisecondsSinceEpoch}',
        action: 'create',
        payload: {
          'customer_name': cleanName,
          'customer_phone': cleanPhone,
          'amount': amount,
          if (notes != null && notes.isNotEmpty) 'notes': notes,
        },
      );
    }
    if (!mounted) return;
    setState(() {
      final idx = _debtors.indexWhere((d) {
        final dName = ((d['name'] ?? '') as String).toLowerCase();
        final dPhone = ((d['phone'] ?? '') as String).trim();
        return (cleanPhone.isNotEmpty && dPhone == cleanPhone) || dName == cleanName.toLowerCase();
      });
      if (idx != -1) {
        final cur = (_debtors[idx]['amount'] as int?) ?? 0;
        _debtors[idx] = {
          ..._debtors[idx],
          'amount': cur + amount,
          if (cleanPhone.isNotEmpty) 'phone': cleanPhone,
          if (notes != null && notes.isNotEmpty) 'notes': notes,
        };
      } else {
        _debtors.insert(0, {
          'id': debId,
          'name': cleanName,
          'phone': cleanPhone,
          'notes': notes ?? '',
          'amount': amount,
        });
      }
    });
  }

  Future<void> _showSessionReceiptDialog(TableSession s, {List<OrderItem>? overrideOrders}) async {
    final rawOrders = overrideOrders ?? _barSaleOrdersById[s.id] ?? await DatabaseService.instance.getSessionOrders(s.id);
    final orders = _groupReceiptOrders(rawOrders);
    final losses = _lossesForSession(s);
    if (!mounted) return;
    final isStandaloneBar = s.tableId == 'Bar savdosi' || s.tableId.startsWith('Bar: ') || (s.tableTotal == 0 && s.hourlyRate == 0 && s.barTotal > 0);
    final tableName = isStandaloneBar
        ? 'Bar savdosi'
        : (_tables.where((t) => t.id == s.tableId).firstOrNull?.name ?? s.tableId);

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0F1814),
        title: Text('Chek — $tableName', style: const TextStyle(color: Colors.white)),
        content: SingleChildScrollView(
          child: _buildReceiptPaperWidget(s, orders, losses: losses, width: 330),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(_t('Yopish', 'Закрыть'))),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF22C55E),
              foregroundColor: Colors.black,
            ),
            icon: const Icon(Icons.print, size: 16),
            label: Text(_t('Chop etish', 'Печать'), style: const TextStyle(fontWeight: FontWeight.bold)),
            onPressed: () async {
              Navigator.pop(ctx);
              await _printSessionReceipt(s, orders, losses: losses);
            },
          ),
        ],
      ),
    );
  }

  bool get _isClockTampered =>
      _lastOnlineSyncAt != null &&
      DateTime.now().isBefore(_lastOnlineSyncAt!.subtract(const Duration(minutes: 10)));

  bool get _isSubscriptionLocked {
    if (_isClockTampered) return true;
    if (_subscriptionUntil == null) return false;
    return DateTime.now().isAfter(_subscriptionUntil!.add(const Duration(days: 3)));
  }

  Future<void> _showSubscriptionLockedDialog() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0F1814),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: Color(0xFFEF4444)),
        ),
        title: Row(
          children: [
            const Icon(Icons.lock_clock, color: Color(0xFFEF4444)),
            const SizedBox(width: 8),
            Text(_t('Obuna muddati tugagan', 'Срок подписки истек'), style: const TextStyle(color: Colors.white, fontSize: 17)),
          ],
        ),
        content: Text(
          _isClockTampered
              ? _t("Kompyuter soati noto'g'ri ko'rinmoqda. Iltimos, soatni to'g'rilab internetga ulaning.", 'Неверное время компьютера. Исправьте время и подключитесь к интернету.')
              : _t("Obuna va 3 kunlik imtiyozli davr tugagan. Yangi o'yin boshlash va bar savdosi vaqtincha bloklandi. Ochiq stollarni yopishingiz mumkin.", 'Подписка и 3-дневный льготный период истекли. Новые игры и бар временно заблокированы. Открытые столы можно закрыть.'),
          style: const TextStyle(color: Color(0xFF9EB3A8), fontSize: 13.5, height: 1.4),
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF22C55E), foregroundColor: Colors.black),
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Widget _buildSubscriptionBanner() {
    if (_subscriptionUntil == null && !_isClockTampered) return const SizedBox.shrink();
    final now = DateTime.now();
    if (_isSubscriptionLocked) {
      return Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFFEF4444).withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFEF4444).withValues(alpha: 0.5)),
        ),
        child: Row(
          children: [
            const Icon(Icons.error_outline, color: Color(0xFFEF4444), size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                _isClockTampered
                    ? _t("Kompyuter soati noto'g'ri! Iltimos internetga ulanib sinxronlang.", 'Неверное время ПК! Подключитесь к интернету.')
                    : _t("Obuna tugagan! Yangi stol ochish va bar bloklangan (ochiq stollarni yopish mumkin). Administrator to'lov qilishi kerak.", 'Подписка истекла! Новые столы и бар заблокированы (открытые столы можно закрыть).'),
                style: const TextStyle(color: Color(0xFFFCA5A5), fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      );
    }
    if (_subscriptionUntil != null && now.isAfter(_subscriptionUntil!)) {
      final graceEnd = _subscriptionUntil!.add(const Duration(days: 3));
      final hoursLeft = graceEnd.difference(now).inHours.clamp(1, 72);
      return Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFFEF4444).withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFEF4444).withValues(alpha: 0.45)),
        ),
        child: Row(
          children: [
            const Icon(Icons.warning_amber_rounded, color: Color(0xFFEF4444), size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                _t("Obuna muddati tugagan! Imtiyozli davr: $hoursLeft soat qoldi. Iltimos to'lov qiling.", 'Подписка истекла! Льготный период: осталось $hoursLeft ч. Пожалуйста, оплатите.'),
                style: const TextStyle(color: Color(0xFFFCA5A5), fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      );
    }
    if (_subscriptionUntil != null) {
      final daysLeft = _subscriptionUntil!.difference(now).inDays;
      if (daysLeft <= 3) {
        return Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            color: const Color(0xFFF59E0B).withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.45)),
          ),
          child: Row(
            children: [
              const Icon(Icons.notifications_active_outlined, color: Color(0xFFF59E0B), size: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _t("Eslatma: Obuna muddati tugashiga $daysLeft kun qoldi.", 'Напоминание: до окончания подписки осталось $daysLeft дн.'),
                  style: const TextStyle(color: Color(0xFFFCD34D), fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        );
      }
    }
    return const SizedBox.shrink();
  }

  Future<void> _onTableTap(BilliardTable table) async {
    final active = _activeSessions[table.id];
    if (active == null) {
      if (_isSubscriptionLocked) {
        await _showSubscriptionLockedDialog();
        return;
      }
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: const Color(0xFF0F1814),
          title: Text(table.name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          content: Text(
            _t("O'yinni rostdan ham boshlamoqchimisiz?", "Вы действительно хотите начать игру?"),
            style: const TextStyle(color: Color(0xFF9EB3A8)),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(_t("Yo'q", "Нет")),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF22C55E),
                foregroundColor: Colors.black,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(_t('Ha, boshlash', 'Да, начать'), style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      );
      if (confirm != true || !mounted) return;

      final targetMinutes = _tableTargetMinutes[table.id];
      final tempSession = TableSession(
        id: 'temp-${DateTime.now().millisecondsSinceEpoch}',
        tableId: table.id,
        cashierId: widget.cashier.id,
        startedAt: DateTime.now(),
        hourlyRate: table.hourlyRate,
        nightRate: table.nightRate,
        status: 'active',
      );
      setState(() => _activeSessions[table.id] = tempSession);
      unawaited(LocalRelayService.instance.setTableLight(table.id, true));
      unawaited(
        DatabaseService.instance
            .startSession(table: table, cashier: widget.cashier, targetMinutes: targetMinutes)
            .then((saved) {
          if (mounted) setState(() => _activeSessions[table.id] = saved);
          SyncService.instance.syncNow();
        }),
      );
      return;
    }

    final orders = await DatabaseService.instance.getSessionOrders(active.id);
    if (!mounted) return;

    await showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: const Color(0xFF0F1814),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: Color(0xFF1D2C25)),
        ),
        child: SizedBox(
          width: (MediaQuery.of(context).size.width - 48).clamp(260.0, 480.0),
          child: _TableActionSheet(
            table: table,
            session: active,
            orders: orders,
            menu: _menu,
            debtors: _debtors,
            debtLimit: _debtLimit,
            formatMoney: _formatMoney,
            onRecordDebt: (name, phone, amount, notes) {
              _lastTableDebtorName = name;
              _lastTableDebtorPhone = phone.isEmpty ? '-' : phone;
              return _recordDebtEntry(
                name: name,
                phone: phone,
                amount: amount,
                notes: notes,
              );
            },
            onAddOrder: (item) async {
              await DatabaseService.instance.addOrderItem(
                sessionId: active.id,
                item: item,
              );
              await _loadData();
            },
            onCloseSession: (method, discountPercent, closedAt) async {
              final closedLosses = List<Map<String, dynamic>>.from(_tableLosses[table.id] ?? []);
              _recentlyClosedTableIds.add(table.id);
              Future.delayed(const Duration(seconds: 25), () => _recentlyClosedTableIds.remove(table.id));
              setState(() {
                _activeSessions.remove(table.id);
                _tableLosses.remove(table.id);
              });
              unawaited(LocalRelayService.instance.setTableLight(table.id, false));
              final closed = await DatabaseService.instance.closeSession(
                session: active,
                paymentMethod: method,
                discountPercent: discountPercent,
                debtorName: method == 'debt' ? _lastTableDebtorName : null,
                debtorPhone: method == 'debt' ? _lastTableDebtorPhone : null,
                endedAt: closedAt,
              );
              if (closedLosses.isNotEmpty) {
                _sessionLossesById[closed.id] = closedLosses;
                unawaited(_saveCachedSessionLosses());
              }
              unawaited(
                SyncService.instance.syncNow().then((_) {
                  if (mounted) return _loadData(tablesOnly: true);
                }),
              );
              if (_receiptAutoOpen && method != 'cancel' && mounted) {
                unawaited(_showSessionReceiptDialog(closed));
              }
            },
            onOpenPartiya: () => _openPartiyaDialog(table, active),
            onPreviewReceipt: (preview, previewOrders) =>
                _showSessionReceiptDialog(preview, overrideOrders: previewOrders),
            onTransferTable: () => _transferTableSession(table, active),
          ),
        ),
      ),
    );
  }

  Widget _buildSidebar() {
    final navItems = [
      (Icons.grid_view_rounded, _t('Stollar', 'Столы')),
      (Icons.local_bar_outlined, _t('Bar', 'Бар')),
      (Icons.calendar_today_outlined, _t('Bronlar', 'Брони')),
      (Icons.receipt_long_outlined, _t('Qarzdorlar', 'Должники')),
      (Icons.inventory_2_outlined, _t('Arxiv', 'Архив')),
      (Icons.access_time, _t('Kassa smenasi', 'Смена кассы')),
    ];

    return Container(
      width: 225,
      color: const Color(0xFF0A110E),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: const Color(0xFF22C55E).withValues(alpha: 0.45)),
                ),
                clipBehavior: Clip.antiAlias,
                child: Image.asset('assets/images/logo.jpg', fit: BoxFit.cover),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'SAMR Biliard',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                    ),
                    ValueListenableBuilder<bool>(
                      valueListenable: SyncService.instance.isOnline,
                      builder: (_, online, __) => Text(
                        online ? 'Online Kassir' : 'Offline Kassir',
                        style: TextStyle(
                          color: online ? const Color(0xFF22C55E) : const Color(0xFFF59E0B),
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
          Expanded(
            child: ListView.separated(
              itemCount: navItems.length,
              separatorBuilder: (_, __) => const SizedBox(height: 4),
              itemBuilder: (_, i) {
                final (icon, label) = navItems[i];
                final active = _selectedNav == i;
                return InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () {
                    setState(() => _selectedNav = i);
                    _loadData();
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: active ? const Color(0xFF15211C) : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: active ? const Color(0xFF22C55E).withValues(alpha: 0.4) : Colors.transparent,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          icon,
                          size: 18,
                          color: active ? const Color(0xFF22C55E) : const Color(0xFF7E9489),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          label,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                            color: active ? const Color(0xFFEEF4F1) : const Color(0xFF7E9489),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFF0F1814),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFF1D2C25)),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 16,
                  backgroundColor: const Color(0xFFF59E0B),
                  child: Text(
                    widget.cashier.name[0].toUpperCase(),
                    style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    widget.cashier.name,
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: TextButton.icon(
              onPressed: () {
                Navigator.of(context).pushReplacement(
                  MaterialPageRoute(builder: (_) => const PinLoginScreen()),
                );
              },
              icon: const Icon(Icons.lock_outline, size: 16, color: Color(0xFFF59E0B)),
              label: Text(
                _t('Qulflash', 'Блокировка'),
                style: const TextStyle(color: Color(0xFF7E9489), fontSize: 13),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final busyCount = _tables.where((t) => _activeSessions.containsKey(t.id)).length;
    final totalCount = _tables.length;
    final isWide = MediaQuery.of(context).size.width > 800;

    return Scaffold(
      backgroundColor: const Color(0xFF06090C),
      drawer: isWide ? null : Drawer(child: _buildSidebar()),
      bottomNavigationBar: isWide
          ? null
          : SafeArea(
              top: false,
              child: Container(
                margin: const EdgeInsets.fromLTRB(10, 4, 10, 8),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                decoration: BoxDecoration(
                  color: const Color(0xEB0E151B),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: const Color(0xFF22303C)),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.45),
                      blurRadius: 18,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    for (final tab in [
                      (0, Icons.grid_view_rounded, _t('Stollar', 'Столы')),
                      (1, Icons.local_bar_outlined, _t('Bar', 'Бар')),
                      (2, Icons.calendar_today_outlined, _t('Bron', 'Брони')),
                      (3, Icons.receipt_long_outlined, _t('Qarz', 'Долги')),
                      (5, Icons.account_balance_wallet_outlined, _t('Kassa', 'Касса')),
                    ])
                      Expanded(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () => setState(() => _selectedNav = tab.$1),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            decoration: BoxDecoration(
                              color: (_selectedNav == tab.$1 || (_selectedNav > 5 && tab.$1 == 0))
                                  ? const Color(0xFF10B981).withValues(alpha: 0.18)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(16),
                              border: (_selectedNav == tab.$1 || (_selectedNav > 5 && tab.$1 == 0))
                                  ? Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.45))
                                  : null,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  tab.$2,
                                  size: 19,
                                  color: (_selectedNav == tab.$1 || (_selectedNav > 5 && tab.$1 == 0))
                                      ? const Color(0xFF22C55E)
                                      : const Color(0xFF7E9489),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  tab.$3,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: (_selectedNav == tab.$1 || (_selectedNav > 5 && tab.$1 == 0))
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: (_selectedNav == tab.$1 || (_selectedNav > 5 && tab.$1 == 0))
                                        ? const Color(0xFF22C55E)
                                        : const Color(0xFF7E9489),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
      body: SafeArea(
        child: Container(
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(-0.5, -0.8),
              radius: 1.5,
              colors: [
                Color(0xFF0C181C),
                Color(0xFF06090C),
              ],
            ),
          ),
          child: Row(
          children: [
            if (isWide) _buildSidebar(),
            Expanded(
              child: Padding(
                padding: EdgeInsets.all(isWide ? 20 : 12),
                child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Header
                  Row(
                    children: [
                      if (!isWide)
                        Builder(
                          builder: (ctx) => IconButton(
                            icon: const Icon(Icons.menu),
                            onPressed: () => Scaffold.of(ctx).openDrawer(),
                          ),
                        ),
                      Expanded(
                        child: Text(
                          switch (_selectedNav) {
                            1 => isWide ? _t('Bar (Alohida savdo)', 'Бар (Отдельная продажа)') : _t('Bar', 'Бар'),
                            2 => _t('Bronlar', 'Брони'),
                            3 => _t('Qarzdorlar', 'Долги'),
                            4 => _t('Arxiv', 'Архив'),
                            5 => _t('Kassa smenasi', 'Смена кассы'),
                            6 => _t('Sozlamalar', 'Настройки'),
                            _ => _t('Stollar', 'Столы'),
                          },
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: isWide ? 22 : 18, fontWeight: FontWeight.bold),
                        ),
                      ),
                      if (_updateVersion != null && _updateInfo != null) ...[
                        InkWell(
                          onTap: () => AppUpdaterService.showUpdateDialog(
                            context,
                            currentVersion: _appVersion,
                            info: _updateInfo!,
                          ),
                          child: Container(
                            margin: const EdgeInsets.only(right: 8),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: const Color(0xFF22C55E).withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: const Color(0xFF22C55E)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.system_update_alt, size: 13, color: Color(0xFF22C55E)),
                                const SizedBox(width: 5),
                                Text('v$_updateVersion', style: const TextStyle(color: Color(0xFF22C55E), fontWeight: FontWeight.bold, fontSize: 11.5)),
                              ],
                            ),
                          ),
                        ),
                      ],
                      IconButton(
                        tooltip: _t('Sozlamalar (Chiroq & Printer)', 'Настройки (Свет и Принтер)'),
                        onPressed: _openProtectedSettings,
                        icon: Icon(
                          Icons.settings_outlined,
                          color: _selectedNav == 6 ? const Color(0xFF22C55E) : const Color(0xFF9EB3A8),
                          size: 21,
                        ),
                      ),
                      const SizedBox(width: 4),
                      TextButton(
                        onPressed: () => setState(() => _lang = _lang == 'UZ' ? 'RU' : 'UZ'),
                        child: Text(
                          _lang == 'UZ' ? "O'Z" : 'РУ',
                          style: const TextStyle(color: Color(0xFF22C55E), fontWeight: FontWeight.bold),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ValueListenableBuilder<bool>(
                        valueListenable: SyncService.instance.isOnline,
                        builder: (_, online, __) {
                          return ValueListenableBuilder<int>(
                            valueListenable: SyncService.instance.pendingCount,
                            builder: (_, pending, __) {
                              return Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                decoration: BoxDecoration(
                                  color: online
                                      ? const Color(0xFF22C55E).withValues(alpha: 0.15)
                                      : const Color(0xFFF59E0B).withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: online ? const Color(0xFF22C55E) : const Color(0xFFF59E0B),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.circle,
                                      size: 8,
                                      color: online ? const Color(0xFF22C55E) : const Color(0xFFF59E0B),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      online
                                          ? (pending > 0 ? 'Online ($pending navbatda)' : 'Online')
                                          : 'Offline ($pending saqlangan)',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: online ? const Color(0xFF34D375) : const Color(0xFFF59E0B),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          );
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _buildSubscriptionBanner(),
                  if (_selectedNav == 1)
                    Expanded(child: _buildBarPosView())
                  else if (_selectedNav == 2)
                    Expanded(child: _buildReservationsView())
                  else if (_selectedNav == 3)
                    Expanded(child: _buildDebtorsView())
                  else if (_selectedNav == 4)
                    Expanded(child: _buildArchiveView())
                  else if (_selectedNav == 5)
                    Expanded(child: _buildShiftView())
                  else if (_selectedNav == 6)
                    Expanded(child: _buildUnifiedSettingsView())
                  else ...[
                    // 4 Stats Cards
                  Builder(
                    builder: (_) {
                      final allSales = [..._closedSessions, ..._standaloneBarSales];
                      final cashTotal = allSales
                          .where((s) => (s.paymentMethod ?? 'cash') == 'cash')
                          .fold<int>(0, (sum, s) => sum + s.grandTotal);
                      final cardTotal = allSales
                          .where((s) => s.paymentMethod == 'card' || s.paymentMethod == 'transfer')
                          .fold<int>(0, (sum, s) => sum + s.grandTotal);
                      final debtTotal = _debtors.fold<int>(
                        0,
                        (sum, d) => sum + (d['amount'] as int),
                      );
                      final c1 = _StatCard(
                        icon: Icons.table_restaurant_outlined,
                        iconColor: const Color(0xFF10B981),
                        title: _t('Band stollar', 'Занятые столы'),
                        value: '$busyCount / $totalCount',
                        subtitle: _t('${totalCount - busyCount} ta bo\'sh', '${totalCount - busyCount} свободно'),
                      );
                      final c2 = _StatCard(
                        icon: Icons.account_balance_wallet_outlined,
                        iconColor: const Color(0xFFF59E0B),
                        title: _t('Smena tushumi', 'Выручка смены'),
                        value: '${_numFormat.format(_todayRevenue)} so\'m',
                        subtitle: _t('Bugungi tushum', 'За сегодня'),
                      );
                      final c3 = _StatCard(
                        icon: Icons.pie_chart_outline,
                        iconColor: const Color(0xFF38BDF8),
                        title: _t('Naqd / Karta', 'Наличные / Карта'),
                        value: '${_numFormat.format(cashTotal)} / ${_numFormat.format(cardTotal)}',
                        subtitle: _t('To\'lovlar nisbati', 'Оплаты'),
                      );
                      final c4 = _StatCard(
                        icon: Icons.error_outline,
                        iconColor: const Color(0xFFEF4444),
                        title: _t('Qarzdorlik', 'Долги'),
                        value: _numFormat.format(debtTotal),
                        subtitle: _t('${_debtors.length} ta qarzdor', '${_debtors.length} должников'),
                      );
                      return LayoutBuilder(
                        builder: (_, cons) {
                          if (cons.maxWidth < 760) {
                            return const SizedBox.shrink();
                          }
                          return Row(
                            children: [
                              Expanded(child: c1),
                              const SizedBox(width: 12),
                              Expanded(child: c2),
                              const SizedBox(width: 12),
                              Expanded(child: c3),
                              const SizedBox(width: 12),
                              Expanded(child: c4),
                            ],
                          );
                        },
                      );
                    },
                  ),
                  if (isWide) const SizedBox(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        _t('Biliard stollari', 'Бильярдные столы'),
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                      ),
                      Text(
                        _t('$busyCount o\'yinda   ${totalCount - busyCount} bo\'sh', '$busyCount в игре   ${totalCount - busyCount} свободно'),
                        style: const TextStyle(color: Color(0xFF7E9489), fontSize: 12),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // Table Grid
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final crossAxisCount = constraints.maxWidth > 950
                            ? 3
                            : constraints.maxWidth >= 680
                                ? 2
                                : 1;
                        final isCompactMobile = false;
                        final isMobileSingle = crossAxisCount == 1;
                        return GridView.builder(
                          gridDelegate: isMobileSingle
                              ? const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 1,
                                  mainAxisSpacing: 12,
                                  mainAxisExtent: 268,
                                )
                              : SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: crossAxisCount,
                                  crossAxisSpacing: 14,
                                  mainAxisSpacing: 14,
                                  childAspectRatio: 1.15,
                                ),
                          itemCount: _tables.length,
                          itemBuilder: (_, i) {
                            final table = _tables[i];
                            final session = _activeSessions[table.id];
                            final isBusy = session != null;
                            final elapsed = isBusy ? _now.difference(session.startedAt) : Duration.zero;
                            final liveTableSum =
                                isBusy ? session.calculateLiveTableAmount(_now) : 0;
                            final totalSum = liveTableSum + (session?.barTotal ?? 0);
                            final isVip = table.type.toLowerCase().contains('vip') || table.name.toLowerCase().contains('vip');

                            return RepaintBoundary(
                              child: Container(
                              decoration: BoxDecoration(
                                color: const Color(0xFF0E1419),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: isBusy
                                      ? const Color(0xFF10B981).withValues(alpha: 0.75)
                                      : const Color(0xFF1E2A33),
                                  width: isBusy ? 1.5 : 1,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  // Top photo banner
                                  ClipRRect(
                                    borderRadius: const BorderRadius.vertical(top: Radius.circular(13)),
                                    child: SizedBox(
                                    height: isMobileSingle ? 94 : 112,
                                    width: double.infinity,
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        Image.asset(
                                          isBusy
                                              ? 'assets/images/table_on.jpg'
                                              : 'assets/images/table_off.jpg',
                                          fit: BoxFit.cover,
                                          cacheWidth: 520,
                                        ),
                                        Container(
                                          decoration: BoxDecoration(
                                            gradient: LinearGradient(
                                              begin: Alignment.topCenter,
                                              end: Alignment.bottomCenter,
                                              colors: [
                                                Colors.transparent,
                                                const Color(0xFF0E1419).withValues(alpha: isBusy ? 0.35 : 0.78),
                                              ],
                                            ),
                                          ),
                                        ),
                                        Positioned(
                                          top: 6,
                                          left: 8,
                                          right: 8,
                                          child: Row(
                                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                            children: [
                                              _PillBadge(
                                                label: isCompactMobile
                                                    ? (isBusy ? _t('Yoniq', 'Вкл') : _t('O\'chiq', 'Выкл'))
                                                    : (isBusy ? _t('Chiroq yoniq', 'Свет включен') : _t('Chiroq o\'chiq', 'Свет выключен')),
                                                dotColor: isBusy ? const Color(0xFF22C55E) : const Color(0xFF7E9489),
                                              ),
                                              _PillBadge(
                                                label: isBusy ? _t('Band', 'Занят') : _t('Bo\'sh', 'Свободен'),
                                                dotColor: isBusy ? const Color(0xFFF59E0B) : const Color(0xFF22C55E),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  ),
                                  Expanded(
                                    child: Padding(
                                      padding: EdgeInsets.fromLTRB(isCompactMobile ? 10 : 14, 4, isCompactMobile ? 10 : 14, isCompactMobile ? 8 : 12),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          Row(
                                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  table.name,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: isCompactMobile ? 13.5 : 16,
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 4),
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: isVip ? const Color(0xFFEAB308).withValues(alpha: 0.14) : const Color(0xFF152028),
                                                  borderRadius: BorderRadius.circular(6),
                                                  border: Border.all(color: isVip ? const Color(0xFFEAB308).withValues(alpha: 0.45) : const Color(0xFF1E2A33)),
                                                ),
                                                child: Text(
                                                  isVip ? 'VIP' : (isCompactMobile ? '' : _formatTableType(table.type)),
                                                  style: TextStyle(color: isVip ? const Color(0xFFFACC15) : const Color(0xFF7E9489), fontSize: 10, fontWeight: isVip ? FontWeight.bold : FontWeight.normal),
                                                ),
                                              ),
                                            ],
                                          ),
                                          // Timer box + live status (updates every second via _nowNotifier)
                                          RepaintBoundary(
                                            child: ValueListenableBuilder<DateTime>(
                                            valueListenable: _nowNotifier,
                                            builder: (_, now, __) {
                                              final liveElapsed = isBusy ? now.difference(session.startedAt) : Duration.zero;
                                              final liveSum = isBusy
                                                  ? (session.calculateLiveTableAmount(now) + session.barTotal)
                                                  : 0;
                                              return Column(
                                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                                children: [
                                                  Container(
                                                    padding: EdgeInsets.symmetric(horizontal: isCompactMobile ? 8 : 12, vertical: isCompactMobile ? 5 : 8),
                                                    decoration: BoxDecoration(
                                                      color: const Color(0xFF131B22),
                                                      borderRadius: BorderRadius.circular(10),
                                                      border: Border.all(color: const Color(0xFF1E2A33)),
                                                    ),
                                                    child: Row(
                                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                                      children: [
                                                        Text(
                                                          _formatDuration(liveElapsed),
                                                          style: TextStyle(
                                                            fontSize: isCompactMobile ? 13 : 20,
                                                            fontWeight: FontWeight.bold,
                                                            fontFeatures: const [FontFeature.tabularFigures()],
                                                          ),
                                                        ),
                                                        const SizedBox(width: 6),
                                                        Flexible(
                                                          child: Text(
                                                            isCompactMobile
                                                                ? (isBusy ? _numFormat.format(liveSum) : _numFormat.format(table.hourlyRate))
                                                                : _formatMoney(liveSum),
                                                            maxLines: 1,
                                                            overflow: TextOverflow.ellipsis,
                                                            style: TextStyle(
                                                              fontSize: isCompactMobile ? 11 : 13,
                                                              fontWeight: FontWeight.w600,
                                                              color: isBusy ? const Color(0xFFF59E0B) : const Color(0xFF7E9489),
                                                            ),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                  const SizedBox(height: 6),
                                                  Row(
                                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                                    children: [
                                                      Expanded(
                                                        child: Builder(builder: (_) {
                                                          final tMin = session?.targetMinutes;
                                                          if (isBusy && tMin != null && tMin > 0) {
                                                            final remMin = tMin - liveElapsed.inMinutes;
                                                            final expired = liveElapsed.inSeconds >= tMin * 60;
                                                            if (expired && !_expiredAlertedSessions.contains(session!.id)) {
                                                              _expiredAlertedSessions.add(session.id);
                                                              SystemSound.play(SystemSoundType.alert);
                                                            }
                                                            return Text(
                                                              expired ? _t('Vaqt tugadi!', 'Время вышло!') : _t('$remMin daq', '$remMin мин'),
                                                              maxLines: 1,
                                                              overflow: TextOverflow.ellipsis,
                                                              style: TextStyle(
                                                                color: expired ? const Color(0xFFEF4444) : const Color(0xFFF59E0B),
                                                                fontSize: 10.5,
                                                                fontWeight: FontWeight.bold,
                                                              ),
                                                            );
                                                          }
                                                          return Text(
                                                            isCompactMobile
                                                                ? (isBusy ? _t('O\'yinda', 'В игре') : _t('Tayyor', 'Готов'))
                                                                : (isBusy ? _t('O\'yin davom etmoqda', 'Идет игра') : _t('Boshlashga tayyor', 'Готов к игре')),
                                                            maxLines: 1,
                                                            overflow: TextOverflow.ellipsis,
                                                            style: const TextStyle(color: Color(0xFF7E9489), fontSize: 10.5),
                                                          );
                                                        }),
                                                      ),
                                                      const SizedBox(width: 4),
                                                      Text(
                                                        '${_numFormat.format(table.hourlyRate)}/s',
                                                        style: const TextStyle(color: Color(0xFF7E9489), fontSize: 10.5),
                                                      ),
                                                    ],
                                                  ),
                                                  if (isBusy && session.targetMinutes != null && session.targetMinutes! > 0) ...[
                                                    const SizedBox(height: 6),
                                                    ClipRRect(
                                                      borderRadius: BorderRadius.circular(4),
                                                      child: LinearProgressIndicator(
                                                        value: (liveElapsed.inSeconds / (session.targetMinutes! * 60)).clamp(0.0, 1.0),
                                                        minHeight: 4,
                                                        backgroundColor: const Color(0xFF1D2C25),
                                                        valueColor: AlwaysStoppedAnimation<Color>(
                                                          liveElapsed.inSeconds >= session.targetMinutes! * 60
                                                              ? const Color(0xFFEF4444)
                                                              : const Color(0xFF22C55E),
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ],
                                              );
                                            },
                                          ),
                                          ),
                                          if (isBusy && isMobileSingle)
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: OutlinedButton(
                                                    style: OutlinedButton.styleFrom(
                                                      padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 2),
                                                      side: const BorderSide(color: Color(0xFF1E2A33)),
                                                    ),
                                                    onPressed: () => _openTableBarDialog(table, session),
                                                    child: Text(_t('Bar', 'Бар'), maxLines: 1, style: const TextStyle(fontSize: 11.5, color: Color(0xFF10B981), fontWeight: FontWeight.w600)),
                                                  ),
                                                ),
                                                const SizedBox(width: 6),
                                                Expanded(
                                                  child: OutlinedButton(
                                                    style: OutlinedButton.styleFrom(
                                                      padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 2),
                                                      side: const BorderSide(color: Color(0xFF1E2A33)),
                                                    ),
                                                    onPressed: () => _openPartiyaDialog(table, session),
                                                    child: Text(_t('Partiya', 'Партии'), maxLines: 1, style: const TextStyle(fontSize: 11.5, color: Color(0xFFF59E0B), fontWeight: FontWeight.w600)),
                                                  ),
                                                ),
                                                const SizedBox(width: 6),
                                                Expanded(
                                                  child: OutlinedButton(
                                                    style: OutlinedButton.styleFrom(
                                                      padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 2),
                                                      side: const BorderSide(color: Color(0xFF1E2A33)),
                                                    ),
                                                    onPressed: () => _transferTableSession(table, session),
                                                    child: Text(_t('Ko\'chir', 'Перен.'), maxLines: 1, style: const TextStyle(fontSize: 11.5, color: Color(0xFFEEF4F1))),
                                                  ),
                                                ),
                                                const SizedBox(width: 6),
                                                Expanded(
                                                  child: ElevatedButton(
                                                    style: ElevatedButton.styleFrom(
                                                      backgroundColor: const Color(0xFFE53935),
                                                      foregroundColor: Colors.white,
                                                      padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 2),
                                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                                    ),
                                                    onPressed: () => _onTableTap(table),
                                                    child: Text(_t('Yopish', 'Закрыть'), maxLines: 1, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                                                  ),
                                                ),
                                              ],
                                            )
                                          else if (isBusy)
                                            Row(
                                              children: [
                                                Expanded(
                                                  flex: 4,
                                                  child: OutlinedButton.icon(
                                                    style: OutlinedButton.styleFrom(
                                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                                                      side: const BorderSide(color: Color(0xFF1D2C25)),
                                                    ),
                                                    onPressed: () => _openTableBarDialog(table, session),
                                                    icon: const Icon(Icons.local_bar_outlined, size: 14, color: Color(0xFF10B981)),
                                                    label: FittedBox(
                                                      fit: BoxFit.scaleDown,
                                                      child: Text(_t('Bar', 'Бар'), maxLines: 1, softWrap: false, style: const TextStyle(fontSize: 12, color: Color(0xFFEEF4F1))),
                                                    ),
                                                  ),
                                                ),
                                                if (!isCompactMobile) ...[
                                                  const SizedBox(width: 6),
                                                  Expanded(
                                                    flex: 5,
                                                    child: OutlinedButton.icon(
                                                      style: OutlinedButton.styleFrom(
                                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                                                        side: const BorderSide(color: Color(0xFF1D2C25)),
                                                      ),
                                                      onPressed: () => _openPartiyaDialog(table, session),
                                                      icon: const Icon(Icons.sports_baseball_outlined, size: 14, color: Color(0xFFF59E0B)),
                                                      label: FittedBox(
                                                        fit: BoxFit.scaleDown,
                                                        child: Text(_t('Partiya', 'Партии'), maxLines: 1, softWrap: false, style: const TextStyle(fontSize: 11.5, color: Color(0xFFEEF4F1))),
                                                      ),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 6),
                                                  Expanded(
                                                    flex: 6,
                                                    child: OutlinedButton.icon(
                                                      style: OutlinedButton.styleFrom(
                                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                                                        side: const BorderSide(color: Color(0xFF1D2C25)),
                                                      ),
                                                      onPressed: () => _transferTableSession(table, session),
                                                      icon: const Icon(Icons.swap_horiz, size: 14, color: Color(0xFFEEF4F1)),
                                                      label: FittedBox(
                                                        fit: BoxFit.scaleDown,
                                                        child: Text(_t('Ko\'chirish', 'Перенос'), maxLines: 1, softWrap: false, style: const TextStyle(fontSize: 11.5, color: Color(0xFFEEF4F1))),
                                                      ),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 6),
                                                ],
                                                Expanded(
                                                  flex: 5,
                                                  child: ElevatedButton.icon(
                                                    style: ElevatedButton.styleFrom(
                                                      backgroundColor: const Color(0xFFE53935),
                                                      foregroundColor: Colors.white,
                                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                                    ),
                                                    onPressed: () => _onTableTap(table),
                                                    icon: const Icon(Icons.stop_circle_outlined, size: 14),
                                                    label: FittedBox(
                                                      fit: BoxFit.scaleDown,
                                                      child: Text(_t('Yopish', 'Закрыть'), maxLines: 1, softWrap: false, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            )
                                          else
                                            Column(
                                              children: [
                                                Container(
                                                  padding: const EdgeInsets.all(3),
                                                  decoration: BoxDecoration(
                                                    color: const Color(0xFF070B09),
                                                    borderRadius: BorderRadius.circular(10),
                                                    border: Border.all(color: const Color(0xFF1D2C25)),
                                                  ),
                                                  child: Row(
                                                    children: [
                                                      Expanded(
                                                        child: InkWell(
                                                          onTap: () => setState(() => _tableTargetMinutes[table.id] = null),
                                                          child: Container(
                                                            padding: const EdgeInsets.symmetric(vertical: 5),
                                                            decoration: BoxDecoration(
                                                              color: _tableTargetMinutes[table.id] == null ? const Color(0xFF10B981) : Colors.transparent,
                                                              borderRadius: BorderRadius.circular(7),
                                                            ),
                                                            alignment: Alignment.center,
                                                            child: Text(
                                                              isCompactMobile ? _t('Ochiq', 'Откр.') : _t('Ochiq vaqt', 'Открытое'),
                                                              style: TextStyle(
                                                                fontSize: 11,
                                                                fontWeight: FontWeight.bold,
                                                                color: _tableTargetMinutes[table.id] == null ? Colors.black : const Color(0xFF7E9489),
                                                              ),
                                                            ),
                                                          ),
                                                        ),
                                                      ),
                                                      Expanded(
                                                        child: InkWell(
                                                          onTap: () => setState(() => _tableTargetMinutes[table.id] = 60),
                                                          child: Container(
                                                            padding: const EdgeInsets.symmetric(vertical: 5),
                                                            decoration: BoxDecoration(
                                                              color: _tableTargetMinutes[table.id] == 60 ? const Color(0xFF10B981) : Colors.transparent,
                                                              borderRadius: BorderRadius.circular(7),
                                                            ),
                                                            alignment: Alignment.center,
                                                            child: Text(
                                                              _t('60 daq', '60 мин'),
                                                              style: TextStyle(
                                                                fontSize: 11,
                                                                fontWeight: FontWeight.bold,
                                                                color: _tableTargetMinutes[table.id] == 60 ? Colors.black : const Color(0xFF7E9489),
                                                              ),
                                                            ),
                                                          ),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                                const SizedBox(height: 6),
                                                SizedBox(
                                                  width: double.infinity,
                                                  child: ElevatedButton.icon(
                                                    style: ElevatedButton.styleFrom(
                                                      backgroundColor: const Color(0xFF10B981),
                                                      foregroundColor: Colors.black,
                                                      padding: const EdgeInsets.symmetric(vertical: 9),
                                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                                    ),
                                                    icon: const Icon(Icons.play_arrow, size: 17),
                                                    label: Text(_t('Boshlash', 'Начать'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                                    onPressed: () => _onTableTap(table),
                                                  ),
                                                ),
                                              ],
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            );
                          },
                        );
                      },
                    ),
                  ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
      ),
    ),
    );
  }

  Future<void> _transferTableSession(BilliardTable table, TableSession session) async {
    final freeTables = _tables.where((t) => !_activeSessions.containsKey(t.id)).toList();
    if (freeTables.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_t("Bo'sh stollar yo'q", 'Нет свободных столов'))),
        );
      }
      return;
    }
    final target = await showDialog<BilliardTable>(
      context: context,
      builder: (ctx) => SimpleDialog(
        backgroundColor: const Color(0xFF0F1814),
        title: Text('${table.name} → ${_t("Ko'chirish", "Перенос")}'),
        children: freeTables
            .map((t) => SimpleDialogOption(
                  onPressed: () => Navigator.pop(ctx, t),
                  child: Text('${t.name} (${_numFormat.format(t.currentRate)}/soat)'),
                ))
            .toList(),
      ),
    );
    if (target == null) return;

    final movedLosses = _tableLosses.remove(table.id);
    _recentlyClosedTableIds.add(table.id);
    Future.delayed(const Duration(seconds: 15), () => _recentlyClosedTableIds.remove(table.id));
    setState(() {
      _activeSessions.remove(table.id);
      _activeSessions[target.id] = TableSession(
        id: session.id,
        tableId: target.id,
        cashierId: session.cashierId,
        startedAt: session.startedAt,
        endedAt: session.endedAt,
        hourlyRate: target.hourlyRate,
        nightRate: target.nightRate,
        targetMinutes: session.targetMinutes,
        tableTotal: session.tableTotal,
        barTotal: session.barTotal,
        paymentMethod: session.paymentMethod,
        status: session.status,
      );
      if (movedLosses != null && movedLosses.isNotEmpty) {
        _tableLosses[target.id] = movedLosses;
      }
    });
    unawaited(LocalRelayService.instance.setTableLight(table.id, false));
    unawaited(LocalRelayService.instance.setTableLight(target.id, true));

    await DatabaseService.instance.transferSession(
      session: session,
      targetTable: target,
    );
    await SyncService.instance.syncNow();
    await _loadData(tablesOnly: true);
  }

  Future<void> _openPartiyaDialog(BilliardTable table, TableSession session) async {
    final playerCtrl = TextEditingController();
    final tableIdInt = int.tryParse(table.id.replaceAll(RegExp(r'[^0-9]'), ''));
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final losses = List<Map<String, dynamic>>.from(_tableLosses[table.id] ?? []);
          final totalsByPlayer = <String, int>{};
          final countByPlayer = <String, int>{};
          for (final l in losses) {
            final p = (l['player'] ?? 'O\'yinchi').toString();
            final amt = ((l['amount'] as num?) ?? 0).round();
            totalsByPlayer[p] = (totalsByPlayer[p] ?? 0) + amt;
            countByPlayer[p] = (countByPlayer[p] ?? 0) + 1;
          }
          return AlertDialog(
            backgroundColor: const Color(0xFF0F1814),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: Color(0xFF1D2C25)),
            ),
            title: Row(
              children: [
                const Icon(Icons.sports_baseball_outlined, color: Color(0xFFF59E0B), size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${table.name} — ${_t("Partiyalar", "Партии")}',
                    style: const TextStyle(color: Colors.white, fontSize: 16.5),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: (MediaQuery.of(ctx).size.width - 48).clamp(260.0, 440.0),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: playerCtrl,
                            style: const TextStyle(color: Colors.white, fontSize: 13),
                            decoration: InputDecoration(
                              hintText: _t('Yutqazgan o\'yinchi ismi...', 'Имя проигравшего...'),
                              hintStyle: const TextStyle(color: Color(0xFF7E9489), fontSize: 12.5),
                              isDense: true,
                              filled: true,
                              fillColor: const Color(0xFF0A110E),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF22C55E),
                            foregroundColor: Colors.black,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          ),
                          onPressed: () async {
                            final name = playerCtrl.text.trim();
                            if (name.isEmpty) return;
                            playerCtrl.clear();
                            if (tableIdInt != null && SyncService.instance.isOnline.value && ApiService.instance.isAuthenticated) {
                              try {
                                final updated = await ApiService.instance.addTableLoss(tableId: tableIdInt, player: name);
                                setState(() => _tableLosses[table.id] = updated.map((e) => Map<String, dynamic>.from(e as Map)).toList());
                                setDlg(() {});
                                return;
                              } catch (_) {}
                            }
                            final now = DateTime.now();
                            var prevDt = session.startedAt;
                            if (losses.isNotEmpty && losses.last['ended_iso'] != null) {
                              prevDt = DateTime.tryParse(losses.last['ended_iso'].toString()) ?? session.startedAt;
                            }
                            final mins = now.difference(prevDt).inMinutes.clamp(0, 1440);
                            final partAmt = ((table.currentRate * mins / 60.0) / 100.0).round() * 100;
                            final entry = {
                              'player': name,
                              'from': DateFormat('HH:mm').format(prevDt),
                              'at': DateFormat('HH:mm').format(now),
                              'ended_iso': now.toIso8601String(),
                              'minutes': mins,
                              'amount': partAmt,
                            };
                            setState(() {
                              _tableLosses[table.id] = [...losses, entry];
                            });
                            setDlg(() {});
                          },
                          child: Text(_t('Yozish', 'Записать'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                        ),
                      ],
                    ),
                    if (totalsByPlayer.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: totalsByPlayer.entries.map((e) {
                          final cnt = countByPlayer[e.key] ?? 1;
                          return Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF59E0B).withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.4)),
                            ),
                            child: Text(
                              '${e.key}: $cnt ta · ${_formatMoney(e.value)}',
                              style: const TextStyle(color: Color(0xFFFCD34D), fontSize: 11.5, fontWeight: FontWeight.w600),
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                    const SizedBox(height: 12),
                    if (losses.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 20),
                        child: Center(
                          child: Text(_t('Hozircha partiya yozilmagan', 'Партий пока нет'), style: const TextStyle(color: Color(0xFF7E9489), fontSize: 12.5)),
                        ),
                      )
                    else
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 240),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: losses.length,
                          separatorBuilder: (_, __) => const Divider(color: Color(0xFF1D2C25), height: 8),
                          itemBuilder: (_, idx) {
                            final l = losses[idx];
                            final p = (l['player'] ?? '').toString();
                            final from = (l['from'] ?? '').toString();
                            final at = (l['at'] ?? '').toString();
                            final mins = ((l['minutes'] as num?) ?? 0).round();
                            final amt = ((l['amount'] as num?) ?? 0).round();
                            return ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text('${idx + 1}. $p', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13)),
                              subtitle: Text('$from → $at · $mins daq', style: const TextStyle(color: Color(0xFF7E9489), fontSize: 11.5)),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(_formatMoney(amt), style: const TextStyle(color: Color(0xFF22C55E), fontWeight: FontWeight.bold, fontSize: 12.5)),
                                  IconButton(
                                    icon: const Icon(Icons.close, size: 16, color: Color(0xFFEF4444)),
                                    onPressed: () async {
                                      if (tableIdInt != null && SyncService.instance.isOnline.value && ApiService.instance.isAuthenticated) {
                                        try {
                                          final updated = await ApiService.instance.removeTableLoss(tableId: tableIdInt, index: idx);
                                          setState(() => _tableLosses[table.id] = updated.map((e) => Map<String, dynamic>.from(e as Map)).toList());
                                          setDlg(() {});
                                          return;
                                        } catch (_) {}
                                      }
                                      setState(() {
                                        final list = List<Map<String, dynamic>>.from(_tableLosses[table.id] ?? []);
                                        if (idx < list.length) list.removeAt(idx);
                                        _tableLosses[table.id] = list;
                                      });
                                      setDlg(() {});
                                    },
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: Text(_t('Yopish', 'Закрыть'))),
            ],
          );
        },
      ),
    );
  }

  Future<void> _openTableBarDialog(BilliardTable table, TableSession session) async {
    final existingOrders = await DatabaseService.instance.getSessionOrders(session.id);
    if (!mounted) return;
    final Map<String, int> draftCart = {};
    String search = '';
    String selectedCat = 'Barchasi';
    final categories = ['Barchasi', ..._menu.map((m) => m.category).toSet()];

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final filtered = _menu.where((m) {
            final matchCat = selectedCat == 'Barchasi' || m.category == selectedCat;
            final matchSearch = search.isEmpty || m.name.toLowerCase().contains(search.toLowerCase());
            return matchCat && matchSearch;
          }).toList();

          final draftTotal = _menu.fold<int>(
            0,
            (sum, m) => sum + m.price * (draftCart[m.id] ?? 0),
          );

          Future<void> confirmOrder() async {
            if (draftCart.isEmpty) {
              Navigator.pop(ctx);
              return;
            }
            for (final entry in draftCart.entries) {
              final item = _menu.firstWhere((m) => m.id == entry.key);
              for (var q = 0; q < entry.value; q++) {
                await DatabaseService.instance.addOrderItem(
                  sessionId: session.id,
                  item: item,
                  enqueueSync: false,
                );
              }
              await DatabaseService.instance.decrementMenuItemStock(item.id, entry.value);
              final tId = int.tryParse(table.id);
              final itemId = int.tryParse(item.id);
              if (tId != null && itemId != null) {
                if (SyncService.instance.isOnline.value && !ApiService.instance.isAuthenticated) {
                  await ApiService.instance.ensureAuthenticated();
                }
                if (SyncService.instance.isOnline.value && ApiService.instance.isAuthenticated) {
                  try {
                    await ApiService.instance.addTableBarOrder(tableId: tId, barItemId: itemId, quantity: entry.value);
                  } catch (_) {
                    await DatabaseService.instance.enqueueAction(
                      entityType: 'table_bar',
                      entityId: 'tb-${DateTime.now().millisecondsSinceEpoch}-${item.id}',
                      action: 'create',
                      payload: {'table_id': tId, 'bar_item_id': itemId, 'quantity': entry.value},
                    );
                  }
                } else {
                  await DatabaseService.instance.enqueueAction(
                    entityType: 'table_bar',
                    entityId: 'tb-${DateTime.now().millisecondsSinceEpoch}-${item.id}',
                    action: 'create',
                    payload: {'table_id': tId, 'bar_item_id': itemId, 'quantity': entry.value},
                  );
                }
              }
            }
            _loadData();
            if (ctx.mounted) Navigator.pop(ctx);
          }

          Future<void> tryClose() async {
            if (draftCart.isEmpty) {
              Navigator.pop(ctx);
              return;
            }
            final leave = await showDialog<bool>(
              context: ctx,
              builder: (c2) => AlertDialog(
                backgroundColor: const Color(0xFF0F1814),
                title: Text(_t('O\'zgarishlar saqlanmadi', 'Изменения не сохранены')),
                content: Text(_t('Saqlamasdan chiqasizmi?', 'Выйти без сохранения?')),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(c2, false), child: Text(_t('Yo\'q', 'Нет'))),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFEF4444)),
                    onPressed: () => Navigator.pop(c2, true),
                    child: Text(_t('Ha, chiqish', 'Да, выйти')),
                  ),
                ],
              ),
            );
            if (leave == true && ctx.mounted) Navigator.pop(ctx);
          }

          final isNarrowDlg = MediaQuery.of(ctx).size.width < 700;
          return Dialog(
            insetPadding: EdgeInsets.all(isNarrowDlg ? 10 : 24),
            backgroundColor: const Color(0xFF0F1814),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: const BorderSide(color: Color(0xFF1D2C25)),
            ),
            child: SizedBox(
              width: isNarrowDlg ? double.infinity : 820,
              height: isNarrowDlg ? MediaQuery.of(ctx).size.height * 0.86 : 520,
              child: Padding(
                padding: EdgeInsets.all(isNarrowDlg ? 14 : 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            '${table.name} — ${_t('Bar buyurtmasi', 'Заказ бара')}',
                            style: TextStyle(fontSize: isNarrowDlg ? 16 : 18, fontWeight: FontWeight.bold),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close, size: 20),
                          onPressed: tryClose,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: Builder(
                        builder: (_) {
                          final catalogPane = Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                TextField(
                                  onChanged: (v) => setModalState(() => search = v.trim()),
                                  decoration: InputDecoration(
                                    hintText: _t('Mahsulot qidirish...', 'Поиск товара...'),
                                    prefixIcon: const Icon(Icons.search, color: Color(0xFF7E9489)),
                                    isDense: true,
                                    filled: true,
                                    fillColor: const Color(0xFF070B09),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(10),
                                      borderSide: const BorderSide(color: Color(0xFF1D2C25)),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: Row(
                                    children: categories.map((c) {
                                      final sel = selectedCat == c;
                                      return Padding(
                                        padding: const EdgeInsets.only(right: 6),
                                        child: ChoiceChip(
                                          label: Text(c, style: const TextStyle(fontSize: 11)),
                                          selected: sel,
                                          selectedColor: const Color(0xFF22C55E).withValues(alpha: 0.25),
                                          onSelected: (_) => setModalState(() => selectedCat = c),
                                        ),
                                      );
                                    }).toList(),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Expanded(
                                  child: GridView.builder(
                                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: isNarrowDlg ? 1 : 2,
                                      mainAxisSpacing: 8,
                                      crossAxisSpacing: 8,
                                      mainAxisExtent: isNarrowDlg ? 62 : 68,
                                    ),
                                    itemCount: filtered.length,
                                    itemBuilder: (_, i) {
                                      final item = filtered[i];
                                      final q = draftCart[item.id] ?? 0;
                                      final stock = item.stockQuantity;
                                      final outOfStock = stock != null && stock <= 0;
                                      return InkWell(
                                        borderRadius: BorderRadius.circular(12),
                                        onTap: () {
                                          if (stock != null && q >= stock) {
                                            ScaffoldMessenger.of(context).showSnackBar(
                                              SnackBar(
                                                content: Text(
                                                  stock <= 0
                                                      ? _t('${item.name} omborda tugagan', '${item.name} закончился на складе')
                                                      : _t('Omborda yetarli emas (qoldiq: $stock)', 'Недостаточно на складе (остаток: $stock)'),
                                                ),
                                              ),
                                            );
                                            return;
                                          }
                                          setModalState(() => draftCart[item.id] = q + 1);
                                        },
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF15211C),
                                            borderRadius: BorderRadius.circular(12),
                                            border: Border.all(
                                              color: q > 0 ? const Color(0xFF22C55E) : const Color(0xFF1D2C25),
                                            ),
                                          ),
                                          child: Row(
                                            children: [
                                              ClipRRect(
                                                borderRadius: BorderRadius.circular(8),
                                                child: item.imageUrl.isNotEmpty
                                                    ? Image.network(
                                                        item.imageUrl.startsWith('http')
                                                            ? item.imageUrl
                                                            : '${ApiService.baseUrl}${item.imageUrl}',
                                                        width: 40,
                                                        height: 40,
                                                        fit: BoxFit.cover,
                                                        errorBuilder: (_, __, ___) => const Icon(Icons.local_bar, color: Color(0xFF22C55E)),
                                                      )
                                                    : const Icon(Icons.local_bar, color: Color(0xFF22C55E)),
                                              ),
                                              const SizedBox(width: 10),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  mainAxisAlignment: MainAxisAlignment.center,
                                                  children: [
                                                    Text(item.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13), overflow: TextOverflow.ellipsis),
                                                    Row(
                                                      children: [
                                                        Text(_formatMoney(item.price), style: const TextStyle(color: Color(0xFF22C55E), fontSize: 12)),
                                                        if (stock != null) ...[
                                                          const SizedBox(width: 6),
                                                          Text(
                                                            outOfStock ? _t('• Tugagan', '• Нет') : _t('• $stock ta', '• $stock шт'),
                                                            style: TextStyle(
                                                              fontSize: 10.5,
                                                              fontWeight: FontWeight.w600,
                                                              color: outOfStock
                                                                  ? const Color(0xFFEF4444)
                                                                  : (stock <= 5 ? const Color(0xFFF59E0B) : const Color(0xFF7E9489)),
                                                            ),
                                                          ),
                                                        ],
                                                      ],
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              if (q > 0)
                                                CircleAvatar(
                                                  radius: 10,
                                                  backgroundColor: const Color(0xFF22C55E),
                                                  child: Text('$q', style: const TextStyle(fontSize: 10, color: Colors.black, fontWeight: FontWeight.bold)),
                                                ),
                                            ],
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ],
                            );
                          final cartSummaryPane = Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xFF070B09),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: const Color(0xFF1D2C25)),
                              ),
                              child: Column(
                                mainAxisSize: isNarrowDlg ? MainAxisSize.min : MainAxisSize.max,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (!isNarrowDlg && existingOrders.isNotEmpty) ...[
                                    Text(
                                      _t('Avvalgi buyurtmalar', 'Предыдущие заказы'),
                                      style: const TextStyle(color: Color(0xFF7E9489), fontSize: 11, fontWeight: FontWeight.bold),
                                    ),
                                    const SizedBox(height: 4),
                                    ...existingOrders.map(
                                      (o) => Text(
                                        '• ${o.name} x${o.quantity} (${_formatMoney(o.total)})',
                                        style: const TextStyle(color: Color(0xFF7E9489), fontSize: 12),
                                      ),
                                    ),
                                    const Divider(height: 16, color: Color(0xFF1D2C25)),
                                  ],
                                  if (!isNarrowDlg) ...[
                                    Text(
                                      _t('Tanlangan mahsulotlar', 'Выбранные товары'),
                                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                                    ),
                                    const Divider(height: 16, color: Color(0xFF1D2C25)),
                                  ],
                                  if (isNarrowDlg) ...[
                                    if (draftCart.isNotEmpty)
                                      ConstrainedBox(
                                        constraints: const BoxConstraints(maxHeight: 110),
                                        child: ListView(
                                          shrinkWrap: true,
                                          children: draftCart.entries.map((e) {
                                            final item = _menu.firstWhere((m) => m.id == e.key);
                                            return Row(
                                              children: [
                                                Expanded(child: Text('${item.name} ×${e.value}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis)),
                                                IconButton(
                                                  constraints: const BoxConstraints(),
                                                  padding: const EdgeInsets.all(4),
                                                  icon: const Icon(Icons.remove_circle_outline, size: 17),
                                                  onPressed: () => setModalState(() {
                                                    if (e.value <= 1) {
                                                      draftCart.remove(e.key);
                                                    } else {
                                                      draftCart[e.key] = e.value - 1;
                                                    }
                                                  }),
                                                ),
                                                IconButton(
                                                  constraints: const BoxConstraints(),
                                                  padding: const EdgeInsets.all(4),
                                                  icon: const Icon(Icons.add_circle_outline, size: 17, color: Color(0xFF22C55E)),
                                                  onPressed: () => setModalState(() => draftCart[e.key] = e.value + 1),
                                                ),
                                              ],
                                            );
                                          }).toList(),
                                        ),
                                      ),
                                  ] else
                                    Expanded(
                                      child: draftCart.isEmpty
                                          ? Center(
                                              child: Text(
                                                _t('Mahsulot tanlang', 'Выберите товар'),
                                                style: const TextStyle(color: Color(0xFF7E9489), fontSize: 12),
                                              ),
                                            )
                                          : ListView(
                                              children: draftCart.entries.map((e) {
                                                final item = _menu.firstWhere((m) => m.id == e.key);
                                                return Padding(
                                                  padding: const EdgeInsets.symmetric(vertical: 4),
                                                  child: Row(
                                                    children: [
                                                      Expanded(
                                                        child: Column(
                                                          crossAxisAlignment: CrossAxisAlignment.start,
                                                          children: [
                                                            Text(item.name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis),
                                                            Text(_formatMoney(item.price * e.value), style: const TextStyle(color: Color(0xFF22C55E), fontSize: 11)),
                                                          ],
                                                        ),
                                                      ),
                                                      IconButton(
                                                        icon: const Icon(Icons.remove_circle_outline, size: 18),
                                                        onPressed: () => setModalState(() {
                                                          if (e.value <= 1) {
                                                            draftCart.remove(e.key);
                                                          } else {
                                                            draftCart[e.key] = e.value - 1;
                                                          }
                                                        }),
                                                      ),
                                                      Text('${e.value}', style: const TextStyle(fontWeight: FontWeight.bold)),
                                                      IconButton(
                                                        icon: const Icon(Icons.add_circle_outline, size: 18, color: Color(0xFF22C55E)),
                                                        onPressed: () => setModalState(() => draftCart[e.key] = e.value + 1),
                                                      ),
                                                      IconButton(
                                                        icon: const Icon(Icons.delete_outline, size: 18, color: Color(0xFFEF4444)),
                                                        onPressed: () => setModalState(() => draftCart.remove(e.key)),
                                                      ),
                                                    ],
                                                  ),
                                                );
                                              }).toList(),
                                            ),
                                    ),
                                  const Divider(height: 12, color: Color(0xFF1D2C25)),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(_t('Jami bar:', 'Итого бар:'), style: const TextStyle(fontWeight: FontWeight.bold)),
                                      Text(
                                        _formatMoney(draftTotal),
                                        style: const TextStyle(color: Color(0xFF22C55E), fontWeight: FontWeight.bold, fontSize: 17),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  SizedBox(
                                    width: double.infinity,
                                    child: ElevatedButton(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: const Color(0xFF22C55E),
                                        foregroundColor: Colors.black,
                                        padding: const EdgeInsets.symmetric(vertical: 12),
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                      ),
                                      onPressed: confirmOrder,
                                      child: Text(
                                        _t('Buyurtmani tasdiqlash', 'Подтвердить заказ'),
                                        style: const TextStyle(fontWeight: FontWeight.bold),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          if (isNarrowDlg) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(child: catalogPane),
                                const SizedBox(height: 10),
                                cartSummaryPane,
                              ],
                            );
                          }
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(flex: 3, child: catalogPane),
                              const SizedBox(width: 16),
                              Expanded(flex: 2, child: cartSummaryPane),
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _miniTelemetryChip(String label, String value, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('$label: ', style: const TextStyle(color: Color(0xFF7E9489), fontSize: 11.5)),
        Text(value, style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 12.5, fontFeatures: const [FontFeature.tabularFigures()])),
      ],
    );
  }

  void _handleBarBarcodeScan(String raw) {
    final code = raw.trim();
    if (code.isEmpty) return;
    final q = code.toLowerCase();
    final exact = _menu.where((m) => m.barcode.trim().toLowerCase() == q).toList();
    MenuItem? item = exact.isNotEmpty ? exact.first : null;
    if (item == null) {
      final matches = _menu.where((m) => m.name.toLowerCase().contains(q)).toList();
      if (matches.length == 1) item = matches.first;
    }
    if (item != null) {
      final found = item;
      final qty = _barCart[found.id] ?? 0;
      final stock = found.stockQuantity;
      if (stock != null && qty >= stock) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              stock <= 0
                  ? _t('${found.name} omborda tugagan', '${found.name} закончился на складе')
                  : _t('Omborda yetarli emas (qoldiq: $stock)', 'Недостаточно на складе (остаток: $stock)'),
            ),
          ),
        );
      } else {
        setState(() {
          _barCart[found.id] = qty + 1;
          _barSearch = '';
          _barSearchCtrl.clear();
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${found.name} +1'),
            duration: const Duration(milliseconds: 900),
          ),
        );
      }
    } else {
      setState(() {
        _barSearch = '';
        _barSearchCtrl.clear();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_t('Shtrix-kod topilmadi: $code', 'Штрих-код не найден: $code')),
          duration: const Duration(seconds: 2),
        ),
      );
    }
    _barSearchFocus.requestFocus();
  }

  Future<void> _showEditBarcodeDialog(MenuItem item) async {
    final ctrl = TextEditingController(text: item.barcode);
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF111C17),
        title: Text(
          '${item.name} — ${_t("Shtrix-kod", "Штрих-код")}',
          style: const TextStyle(color: Colors.white, fontSize: 16),
        ),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          style: const TextStyle(color: Colors.white),
          decoration: InputDecoration(
            hintText: _t('Skanerlang yoki kodni kiriting...', 'Отсканируйте или введите код...'),
            hintStyle: const TextStyle(color: Color(0xFF8FA399), fontSize: 13),
            prefixIcon: const Icon(Icons.qr_code_scanner, color: Color(0xFF10B981)),
            filled: true,
            fillColor: const Color(0xFF0A120E),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: Color(0xFF1E2E26)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: Color(0xFF10B981)),
            ),
          ),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(_t('Bekor', 'Отмена'), style: const TextStyle(color: Color(0xFF8FA399))),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF10B981), foregroundColor: const Color(0xFF05140D)),
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: Text(_t('Saqlash', 'Сохранить')),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (saved == null) return;
    await DatabaseService.instance.updateMenuItemBarcode(item.id, saved);
    var syncedOnline = false;
    if (SyncService.instance.isOnline.value) {
      try {
        await ApiService.instance.updateBarItemBarcode(itemId: item.id, barcode: saved);
        syncedOnline = true;
      } catch (_) {}
    }
    if (!syncedOnline) {
      await DatabaseService.instance.enqueueAction(
        entityType: 'bar_barcode',
        entityId: item.id,
        action: 'update',
        payload: {'barcode': saved},
      );
    }
    await _loadData();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(_t('Shtrix-kod saqlandi', 'Штрих-код сохранён'))),
    );
  }

  Widget _buildBarPosView() {
    final cartTotal = _menu.fold<int>(
      0,
      (sum, item) => sum + item.price * (_barCart[item.id] ?? 0),
    );
    final categories = _barCategories.isNotEmpty
        ? _barCategories
        : _menu
            .map((m) => m.category)
            .toSet()
            .map((c) => {'name': c, 'image_url': ''})
            .toList();
    final activeCat = _selectedBarCategory ?? 'Barchasi';
    final filteredItems = _menu.where((m) {
      final matchCat = activeCat == 'Barchasi' || m.category == activeCat;
      final matchSearch = _barSearch.isEmpty ||
          m.name.toLowerCase().contains(_barSearch.toLowerCase()) ||
          m.barcode.toLowerCase().contains(_barSearch.toLowerCase());
      return matchCat && matchSearch;
    }).toList();

    return LayoutBuilder(
      builder: (_, cons) {
        final isNarrow = cons.maxWidth < 760;
        final productsPane = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 46,
                child: TextField(
                  controller: _barSearchCtrl,
                  focusNode: _barSearchFocus,
                  onChanged: (v) => setState(() => _barSearch = v.trim()),
                  onSubmitted: _handleBarBarcodeScan,
                  decoration: InputDecoration(
                    hintText: _t('Mahsulot qidirish yoki shtrix-kod skaner...', 'Поиск товара или сканер штрих-кода...'),
                    hintStyle: const TextStyle(color: Color(0xFF8FA399), fontSize: 13),
                    prefixIcon: const Icon(Icons.qr_code_scanner, color: Color(0xFF10B981), size: 20),
                    suffixIcon: _barSearch.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.close, color: Color(0xFF8FA399), size: 18),
                            onPressed: () {
                              setState(() {
                                _barSearch = '';
                                _barSearchCtrl.clear();
                              });
                              _barSearchFocus.requestFocus();
                            },
                          )
                        : null,
                    filled: true,
                    fillColor: const Color(0xFF111C17),
                    contentPadding: const EdgeInsets.symmetric(vertical: 0),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: Color(0xFF1E2E26)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: Color(0xFF10B981)),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: 115,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: categories.length + 1,
                  separatorBuilder: (_, __) => const SizedBox(width: 10),
                  itemBuilder: (_, idx) {
                    final isAll = idx == 0;
                    final cat = isAll ? 'Barchasi' : (categories[idx - 1]['name'] ?? '');
                    var imgUrl = isAll ? '' : (categories[idx - 1]['image_url'] ?? '');
                    if (!isAll && imgUrl.isEmpty) {
                      imgUrl = _menu
                              .where((m) => m.category == cat && m.imageUrl.isNotEmpty)
                              .firstOrNull
                              ?.imageUrl ??
                          '';
                    }
                    final count = isAll ? _menu.length : _menu.where((m) => m.category == cat).length;
                    final selected = activeCat == cat;

                    return InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => setState(() => _selectedBarCategory = isAll ? null : cat),
                      child: Container(
                        width: 145,
                        decoration: BoxDecoration(
                          color: selected ? const Color(0xFF11261D) : const Color(0xFF111C17),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: selected ? const Color(0xFF10B981) : const Color(0xFF1E2E26),
                            width: selected ? 1.5 : 1,
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (isAll)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                                child: Container(
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF10B981).withValues(alpha: 0.2),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: const Icon(Icons.list_alt, color: Color(0xFF10B981), size: 20),
                                ),
                              )
                            else
                              SizedBox(
                                height: 54,
                                width: double.infinity,
                                child: imgUrl.isNotEmpty
                                    ? _CachedPosImage(
                                        url: imgUrl.startsWith('http') ? imgUrl : '${ApiService.baseUrl}$imgUrl',
                                        fallback: Image.asset('assets/images/billiard-table.jpg', fit: BoxFit.cover),
                                      )
                                    : Image.asset('assets/images/billiard-table.jpg', fit: BoxFit.cover),
                              ),
                            const Spacer(),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    isAll ? _t('Barchasi', 'Все') : cat,
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.white),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  Text(
                                    _t('$count ta mahsulot', '$count товаров'),
                                    style: const TextStyle(color: Color(0xFF8FA399), fontSize: 11),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 16),
              Text(
                _t('Tezkor mahsulotlar', 'Быстрые товары'),
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Colors.white),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: GridView.builder(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: isNarrow ? 2 : 3,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: isNarrow ? 0.90 : 0.98,
                  ),
                  itemCount: filteredItems.length,
                  itemBuilder: (_, i) {
                    final item = filteredItems[i];
                    final qty = _barCart[item.id] ?? 0;
                    final stock = item.stockQuantity;
                    final outOfStock = stock != null && stock <= 0;
                    return InkWell(
                      borderRadius: BorderRadius.circular(14),
                    onTap: () {
                      if (stock != null && qty >= stock) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              stock <= 0
                                  ? _t('${item.name} omborda tugagan', '${item.name} закончился на складе')
                                  : _t('Omborda yetarli emas (qoldiq: $stock)', 'Недостаточно на складе (остаток: $stock)'),
                            ),
                          ),
                        );
                        return;
                      }
                      setState(() => _barCart[item.id] = qty + 1);
                    },
                      child: Container(
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(
                          color: const Color(0xFF111C17),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            width: qty > 0 ? 1.8 : 1.0,
                            color: qty > 0 ? const Color(0xFF10B981) : const Color(0xFF1E2E26),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  Container(
                                    color: const Color(0xFF0A120E),
                                    child: item.imageUrl.isNotEmpty
                                        ? _CachedPosImage(
                                            url: item.imageUrl.startsWith('http')
                                                ? item.imageUrl
                                                : '${ApiService.baseUrl}${item.imageUrl}',
                                            fallback: const Center(
                                              child: Icon(Icons.local_bar, color: Color(0xFF10B981), size: 42),
                                            ),
                                          )
                                        : const Center(
                                            child: Icon(Icons.local_bar, color: Color(0xFF10B981), size: 42),
                                          ),
                                  ),
                                  Positioned(
                                    left: 0,
                                    right: 0,
                                    bottom: 0,
                                    height: 28,
                                    child: Container(
                                      decoration: const BoxDecoration(
                                        gradient: LinearGradient(
                                          begin: Alignment.topCenter,
                                          end: Alignment.bottomCenter,
                                          colors: [Colors.transparent, Color(0xCC111C17)],
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (stock != null)
                                    Positioned(
                                      top: 8,
                                      left: 8,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: outOfStock
                                              ? const Color(0xDD991B1B)
                                              : (stock <= 5 ? const Color(0xDD92400E) : const Color(0xCC0A120E)),
                                          borderRadius: BorderRadius.circular(10),
                                          border: Border.all(
                                            color: outOfStock
                                                ? const Color(0xFFEF4444)
                                                : (stock <= 5 ? const Color(0xFFF59E0B) : const Color(0xFF263B32)),
                                          ),
                                        ),
                                        child: Text(
                                          outOfStock ? _t('Tugagan', 'Нет') : _t('$stock ta', '$stock шт'),
                                          style: TextStyle(
                                            color: outOfStock ? Colors.white : (stock <= 5 ? const Color(0xFFFDE68A) : const Color(0xFFCBD5E1)),
                                            fontWeight: FontWeight.w700,
                                            fontSize: 10.5,
                                          ),
                                        ),
                                      ),
                                    ),
                                  if (qty > 0)
                                    Positioned(
                                      top: 8,
                                      right: 8,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF22C55E),
                                          borderRadius: BorderRadius.circular(12),
                                        ),
                                        child: Text(
                                          '×$qty',
                                          style: const TextStyle(
                                            color: Color(0xFF05140D),
                                            fontWeight: FontWeight.w800,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5, color: Colors.white),
                                  ),
                                  const SizedBox(height: 6),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Expanded(
                                        child: Text(
                                          _formatMoney(item.price),
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(color: Color(0xFF22C55E), fontWeight: FontWeight.bold, fontSize: 14),
                                        ),
                                      ),
                                      InkWell(
                                        onTap: () => _showEditBarcodeDialog(item),
                                        borderRadius: BorderRadius.circular(8),
                                        child: Tooltip(
                                          message: item.barcode.isNotEmpty
                                              ? '${_t("Shtrix-kod", "Штрих-код")}: ${item.barcode}'
                                              : _t('Shtrix-kod biriktirish', 'Привязать штрих-код'),
                                          child: Container(
                                            width: 30,
                                            height: 30,
                                            margin: const EdgeInsets.only(right: 6),
                                            decoration: BoxDecoration(
                                              color: item.barcode.isNotEmpty ? const Color(0xFF0E2A1F) : const Color(0xFF17241D),
                                              borderRadius: BorderRadius.circular(8),
                                              border: Border.all(
                                                color: item.barcode.isNotEmpty ? const Color(0xFF10B981) : const Color(0xFF263B32),
                                              ),
                                            ),
                                            child: Icon(
                                              Icons.qr_code_2,
                                              color: item.barcode.isNotEmpty ? const Color(0xFF10B981) : const Color(0xFF8FA399),
                                              size: 17,
                                            ),
                                          ),
                                        ),
                                      ),
                                      Container(
                                        width: 30,
                                        height: 30,
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF10B981),
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: const Icon(Icons.add, color: Color(0xFF05140D), size: 18),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        Widget buildCartPane([VoidCallback? refreshSheet]) {
          final sheetTotal = _menu.fold<int>(0, (sum, item) => sum + item.price * (_barCart[item.id] ?? 0));
          void updateCart(VoidCallback fn) {
            setState(fn);
            refreshSheet?.call();
          }
          return Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFF0E1713),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFF1E2E26)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(_t('Savat', 'Корзина'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white)),
                    TextButton.icon(
                      onPressed: _barCart.isEmpty ? null : () => updateCart(() => _barCart.clear()),
                      icon: const Icon(Icons.delete_outline, size: 16, color: Color(0xFFEF4444)),
                      label: Text(_t('Tozalash', 'Очистить'), style: const TextStyle(color: Color(0xFFEF4444), fontSize: 13)),
                    ),
                  ],
                ),
                const Divider(height: 16, color: Color(0xFF1E2E26)),
                Expanded(
                  child: _barCart.isEmpty
                      ? Center(child: Text(_t('Mahsulot tanlang', 'Выберите товар'), style: const TextStyle(color: Color(0xFF8FA399))))
                      : ListView.separated(
                          itemCount: _barCart.length,
                          separatorBuilder: (_, __) => const Divider(height: 12, color: Color(0xFF1E2E26)),
                          itemBuilder: (_, idx) {
                            final key = _barCart.keys.elementAt(idx);
                            final q = _barCart[key]!;
                            final m = _menu.firstWhere((x) => x.id == key);
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(m.name, style: const TextStyle(fontSize: 14, color: Colors.white, fontWeight: FontWeight.w600)),
                                Text(_formatMoney(m.price), style: const TextStyle(fontSize: 12, color: Color(0xFF8FA399))),
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    _StepperBtn(
                                      icon: Icons.remove,
                                      onTap: () => updateCart(() {
                                        if (q <= 1) {
                                          _barCart.remove(m.id);
                                        } else {
                                          _barCart[m.id] = q - 1;
                                        }
                                      }),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 10),
                                      child: Text('$q', style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
                                    ),
                                    _StepperBtn(
                                      icon: Icons.add,
                                      onTap: () {
                                        final stock = m.stockQuantity;
                                        if (stock != null && q >= stock) {
                                          ScaffoldMessenger.of(context).showSnackBar(
                                            SnackBar(
                                              content: Text(
                                                stock <= 0
                                                    ? _t('${m.name} omborda tugagan', '${m.name} закончился на складе')
                                                    : _t('Omborda yetarli emas (qoldiq: $stock)', 'Недостаточно на складе (остаток: $stock)'),
                                              ),
                                            ),
                                          );
                                          return;
                                        }
                                        updateCart(() => _barCart[m.id] = q + 1);
                                      },
                                    ),
                                    const Spacer(),
                                    Text(_formatMoney(m.price * q), style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
                                    const SizedBox(width: 6),
                                    IconButton(
                                      icon: const Icon(Icons.delete_outline, size: 18, color: Color(0xFFEF4444)),
                                      onPressed: () => updateCart(() => _barCart.remove(m.id)),
                                    ),
                                  ],
                                ),
                              ],
                            );
                          },
                        ),
                ),
                const Divider(height: 16, color: Color(0xFF1E2E26)),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(_t('Jami:', 'Итого:'), style: const TextStyle(fontSize: 16, color: Color(0xFF8FA399))),
                    Text(_formatMoney(sheetTotal), style: const TextStyle(color: Color(0xFF22C55E), fontWeight: FontWeight.bold, fontSize: 20)),
                  ],
                ),
                const SizedBox(height: 12),
                GridView.count(
                  shrinkWrap: true,
                  crossAxisCount: 2,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 3.4,
                  children: ['Naqd', 'Karta', 'Click / Payme', 'Qarzga'].map((m) {
                    final selected = _barPaymentMethod == m;
                    return InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => updateCart(() => _barPaymentMethod = m),
                      child: Container(
                        decoration: BoxDecoration(
                          color: selected ? const Color(0xFF10B981) : const Color(0xFF111C17),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: selected ? const Color(0xFF10B981) : const Color(0xFF1E2E26),
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (selected) ...[
                              const Icon(Icons.check, size: 15, color: Color(0xFF05140D)),
                              const SizedBox(width: 4),
                            ],
                            Text(
                              m,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                                color: selected ? const Color(0xFF05140D) : Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: const Color(0xFF05140D),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    icon: const Icon(Icons.receipt_long, size: 18),
                    label: Text(
                      '${_t('Sotish', 'Продать')} — ${_formatMoney(sheetTotal)}',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                    ),
                    onPressed: sheetTotal == 0
                        ? null
                        : () async {
                            if (_isSubscriptionLocked) {
                              await _showSubscriptionLockedDialog();
                              return;
                            }
                            final items = _barCart.entries
                                .map((e) => {'bar_item_id': int.tryParse(e.key) ?? 0, 'quantity': e.value})
                                .where((e) => (e['bar_item_id'] as int) > 0)
                                .toList();
                            final method = switch (_barPaymentMethod) {
                              'Karta' => 'card',
                              'Click / Payme' => 'transfer',
                              'Qarzga' => 'debt',
                              _ => 'cash',
                            };
                            String? barDebtorName;
                            String? barDebtorPhone;
                            if (method == 'debt') {
                              final nCtrl = TextEditingController();
                              final pCtrl = TextEditingController();
                              String? selectedDebtorKey;
                              int existingDebt = 0;
                              final ok = await showDialog<bool>(
                                context: context,
                                builder: (c) => StatefulBuilder(
                                  builder: (c, setDlg) {
                                    final projected = existingDebt + cartTotal;
                                    final overLimit = _debtLimit > 0 && projected > _debtLimit;
                                    return AlertDialog(
                                      backgroundColor: const Color(0xFF0F1814),
                                      title: Text(_t('Qarzdorni tanlash', 'Выбор должника'), style: const TextStyle(color: Colors.white)),
                                      content: SizedBox(
                                        width: (MediaQuery.of(context).size.width - 48).clamp(260.0, 380.0),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          crossAxisAlignment: CrossAxisAlignment.stretch,
                                          children: [
                                            if (_debtors.isNotEmpty) ...[
                                              DropdownButtonFormField<String?>(
                                                value: selectedDebtorKey,
                                                dropdownColor: const Color(0xFF0A110E),
                                                style: const TextStyle(color: Colors.white),
                                                decoration: InputDecoration(
                                                  labelText: _t('Mavjud qarzdordan tanlash', 'Выбрать из списка'),
                                                  filled: true,
                                                  fillColor: const Color(0xFF0A110E),
                                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                                                ),
                                                items: [
                                                  DropdownMenuItem<String?>(value: null, child: Text(_t('+ Yangi qarzdor', '+ Новый должник'))),
                                                  for (final d in _debtors)
                                                    DropdownMenuItem<String?>(
                                                      value: d['id'].toString(),
                                                      child: Text('${d['name']} (${_formatMoney((d['amount'] as int?) ?? 0)})'),
                                                    ),
                                                ],
                                                onChanged: (val) {
                                                  setDlg(() {
                                                    selectedDebtorKey = val;
                                                    if (val == null) {
                                                      nCtrl.clear();
                                                      pCtrl.clear();
                                                      existingDebt = 0;
                                                    } else {
                                                      final found = _debtors.firstWhere((d) => d['id'].toString() == val);
                                                      nCtrl.text = (found['name'] ?? '').toString();
                                                      pCtrl.text = (found['phone'] ?? '').toString();
                                                      existingDebt = (found['amount'] as int?) ?? 0;
                                                    }
                                                  });
                                                },
                                              ),
                                              const SizedBox(height: 10),
                                            ],
                                            TextField(controller: nCtrl, style: const TextStyle(color: Colors.white), decoration: InputDecoration(labelText: _t('Ismi', 'Имя'))),
                                            const SizedBox(height: 8),
                                            TextField(controller: pCtrl, keyboardType: TextInputType.phone, style: const TextStyle(color: Colors.white), decoration: InputDecoration(labelText: _t('Telefon', 'Телефон'))),
                                            if (overLimit) ...[
                                              const SizedBox(height: 10),
                                              Container(
                                                padding: const EdgeInsets.all(10),
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFFEF4444).withValues(alpha: 0.15),
                                                  borderRadius: BorderRadius.circular(8),
                                                  border: Border.all(color: const Color(0xFFEF4444)),
                                                ),
                                                child: Text(
                                                  _t(
                                                    'Diqqat! Qarz limiti (${_formatMoney(_debtLimit)}) dan oshib ketdi. Jami qarz: ${_formatMoney(projected)}',
                                                    'Внимание! Превышен лимит (${_formatMoney(_debtLimit)}). Итого долг: ${_formatMoney(projected)}',
                                                  ),
                                                  style: const TextStyle(color: Color(0xFFFCA5A5), fontSize: 12, fontWeight: FontWeight.w600),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                      actions: [
                                        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(_t('Bekor', 'Отмена'))),
                                        ElevatedButton(
                                          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF22C55E), foregroundColor: Colors.black),
                                          onPressed: () => Navigator.pop(c, true),
                                          child: Text(_t('Tasdiqlash', 'Подтвердить'), style: const TextStyle(fontWeight: FontWeight.bold)),
                                        ),
                                      ],
                                    );
                                  },
                                ),
                              );
                              if (ok != true || nCtrl.text.trim().isEmpty) return;
                              barDebtorName = nCtrl.text.trim();
                              barDebtorPhone = pCtrl.text.trim().isEmpty ? '-' : pCtrl.text.trim();
                              await _recordDebtEntry(
                                name: barDebtorName,
                                phone: pCtrl.text.trim(),
                                amount: cartTotal,
                                notes: 'Bar savdosi',
                              );
                            }
                            if (SyncService.instance.isOnline.value && !ApiService.instance.isAuthenticated) {
      await ApiService.instance.ensureAuthenticated();
    }
    if (SyncService.instance.isOnline.value && ApiService.instance.isAuthenticated) {
                              try {
                                await ApiService.instance.sellBarItems(
                                  items: items,
                                  paymentMethod: method,
                                  debtorName: barDebtorName,
                                  debtorPhone: barDebtorPhone,
                                );
                              } catch (_) {}
                            } else {
                              await DatabaseService.instance.enqueueAction(
                                entityType: 'bar_sell',
                                entityId: 'bar-${DateTime.now().millisecondsSinceEpoch}',
                                action: 'sell',
                                payload: {
                                  'items': items,
                                  'payment_method': method,
                                  if (barDebtorName != null) 'debtor_name': barDebtorName,
                                  if (barDebtorPhone != null) 'debtor_phone': barDebtorPhone,
                                },
                              );
                            }
                            final soldOrders = _barCart.entries.map((e) {
                              final item = _menu.firstWhere(
                                (m) => m.id == e.key,
                                orElse: () => MenuItem(id: e.key, name: 'Tovar', category: 'Bar', price: 0),
                              );
                              return OrderItem(
                                id: e.key,
                                sessionId: 'bar-sale',
                                menuItemId: item.id,
                                name: item.name,
                                price: item.price,
                                quantity: e.value,
                              );
                            }).toList();
                            await DatabaseService.instance.saveBarSaleLocal(
                              items: soldOrders.map((o) => o.toMap()).toList(),
                              totalAmount: cartTotal,
                              paymentMethod: method,
                            );
                            for (final o in soldOrders) {
                              await DatabaseService.instance.decrementMenuItemStock(o.menuItemId, o.quantity);
                            }
                            final saleId = 'B-${DateTime.now().millisecondsSinceEpoch % 100000}';
                            if (!mounted) return;
                            setState(() => _barCart.clear());
                            unawaited(_loadData());
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('Bar savdosi ($_barPaymentMethod): ${_formatMoney(cartTotal)}')),
                            );
                            final barSaleSession = TableSession(
                              id: saleId,
                              tableId: 'Bar savdosi',
                              cashierId: widget.cashier.name,
                              startedAt: DateTime.now(),
                              endedAt: DateTime.now(),
                              hourlyRate: 0,
                              tableTotal: 0,
                              barTotal: cartTotal,
                              paymentMethod: method,
                              status: 'closed',
                            );
                            if (refreshSheet != null && mounted) {
                              Navigator.pop(context);
                            }
                            if (_receiptAutoOpen) {
                              unawaited(_showSessionReceiptDialog(barSaleSession, overrideOrders: soldOrders));
                            }
                          },
                  ),
                ),
              ],
            ),
          );
        }
        if (isNarrow) {
          final cartQty = _barCart.values.fold<int>(0, (s, q) => s + q);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: productsPane),
              if (cartQty > 0) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0E151B),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.5)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _t('Savat: $cartQty ta', 'Корзина: $cartQty шт'),
                              style: const TextStyle(color: Color(0xFF7E9489), fontSize: 11.5),
                            ),
                            Text(
                              _formatMoney(cartTotal),
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                            ),
                          ],
                        ),
                      ),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF22C55E),
                          foregroundColor: Colors.black,
                          shape: const StadiumBorder(),
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        ),
                        onPressed: () {
                          showModalBottomSheet<void>(
                            context: context,
                            isScrollControlled: true,
                            backgroundColor: const Color(0xFF0E1713),
                            shape: const RoundedRectangleBorder(
                              borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
                            ),
                            builder: (_) => StatefulBuilder(
                              builder: (_, setSheetState) => SizedBox(
                                height: MediaQuery.of(context).size.height * 0.72,
                                child: buildCartPane(() => setSheetState(() {})),
                              ),
                            ),
                          );
                        },
                        icon: const Icon(Icons.shopping_bag_outlined, size: 17),
                        label: Text(_t('Sotish', 'Продать'), style: const TextStyle(fontWeight: FontWeight.bold)),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(flex: 65, child: productsPane),
            const SizedBox(width: 16),
            Expanded(flex: 35, child: buildCartPane()),
          ],
        );
      },
    );
  }

  Widget _buildReservationsView() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF22C55E),
            foregroundColor: Colors.black,
          ),
          icon: const Icon(Icons.add),
          label: Text(_t('Yangi bron', 'Новая бронь'), style: const TextStyle(fontWeight: FontWeight.bold)),
          onPressed: () async {
            if (_tables.isEmpty) return;
            var selectedTable = _tables.first;
            final nameCtrl = TextEditingController();
            final phoneCtrl = TextEditingController();
            final durationCtrl = TextEditingController(text: '60');
            final prepayCtrl = TextEditingController(text: '0');
            var selectedDt = DateTime.now().add(const Duration(hours: 1));
            selectedDt = DateTime(selectedDt.year, selectedDt.month, selectedDt.day, selectedDt.hour, 0);

            final ok = await showDialog<bool>(
              context: context,
              builder: (ctx) => StatefulBuilder(
                builder: (ctx, setDlg) => AlertDialog(
                  backgroundColor: const Color(0xFF0F1814),
                  title: Text(_t('Yangi bron yaratish', 'Создать бронь'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                  content: SizedBox(
                    width: (MediaQuery.of(context).size.width - 48).clamp(260.0, 420.0),
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          DropdownButtonFormField<BilliardTable>(
                            value: selectedTable,
                            dropdownColor: const Color(0xFF0A110E),
                            style: const TextStyle(color: Colors.white),
                            decoration: InputDecoration(
                              labelText: _t('Stol', 'Стол'),
                              filled: true,
                              fillColor: const Color(0xFF0A110E),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                            items: _tables
                                .map((t) => DropdownMenuItem(value: t, child: Text(t.name)))
                                .toList(),
                            onChanged: (t) {
                              if (t != null) setDlg(() => selectedTable = t);
                            },
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: nameCtrl,
                            style: const TextStyle(color: Colors.white),
                            decoration: InputDecoration(
                              labelText: _t('Mijoz ismi', 'Имя клиента'),
                              filled: true,
                              fillColor: const Color(0xFF0A110E),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: phoneCtrl,
                            keyboardType: TextInputType.phone,
                            style: const TextStyle(color: Colors.white),
                            decoration: InputDecoration(
                              labelText: _t('Telefon', 'Телефон'),
                              hintText: '+998 90 123 45 67',
                              filled: true,
                              fillColor: const Color(0xFF0A110E),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                          const SizedBox(height: 10),
                          InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () async {
                              final date = await showDatePicker(
                                context: ctx,
                                initialDate: selectedDt,
                                firstDate: DateTime.now().subtract(const Duration(days: 1)),
                                lastDate: DateTime.now().add(const Duration(days: 365)),
                              );
                              if (date == null || !ctx.mounted) return;
                              final time = await showTimePicker(
                                context: ctx,
                                initialTime: TimeOfDay.fromDateTime(selectedDt),
                              );
                              if (time == null) return;
                              setDlg(() {
                                selectedDt = DateTime(date.year, date.month, date.day, time.hour, time.minute);
                              });
                            },
                            child: InputDecorator(
                              decoration: InputDecoration(
                                labelText: _t('Sana va vaqt', 'Дата и время'),
                                filled: true,
                                fillColor: const Color(0xFF0A110E),
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                                suffixIcon: const Icon(Icons.calendar_today, size: 18, color: Color(0xFF9EB3A8)),
                              ),
                              child: Text(
                                DateFormat('dd.MM.yyyy, HH:mm').format(selectedDt),
                                style: const TextStyle(color: Colors.white, fontSize: 14),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: durationCtrl,
                            keyboardType: TextInputType.number,
                            style: const TextStyle(color: Colors.white),
                            decoration: InputDecoration(
                              labelText: _t('Davomiyligi (daqiqa)', 'Длительность (мин)'),
                              filled: true,
                              fillColor: const Color(0xFF0A110E),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: prepayCtrl,
                            keyboardType: TextInputType.number,
                            style: const TextStyle(color: Colors.white),
                            decoration: InputDecoration(
                              labelText: _t("Oldindan to'lov (so'm)", 'Предоплата (сум)'),
                              filled: true,
                              fillColor: const Color(0xFF0A110E),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: Text(_t('Bekor qilish', 'Отмена')),
                    ),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF22C55E),
                        foregroundColor: Colors.black,
                      ),
                      onPressed: () => Navigator.pop(ctx, true),
                      child: Text(_t('Bron qilish', 'Забронировать'), style: const TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
              ),
            );
            if (ok == true && nameCtrl.text.trim().isNotEmpty) {
              final name = nameCtrl.text.trim();
              final phone = phoneCtrl.text.trim();
              final duration = int.tryParse(durationCtrl.text.trim()) ?? 60;
              final prepay = double.tryParse(prepayCtrl.text.trim()) ?? 0;
              final reservedIso = selectedDt.toIso8601String();
              final reservedDisplay = DateFormat('dd.MM.yyyy HH:mm').format(selectedDt);

              await DatabaseService.instance.saveReservationLocal(
                tableId: selectedTable.id,
                tableName: selectedTable.name,
                customerName: name,
                customerPhone: phone,
                reservedFor: reservedDisplay,
              );
              if (SyncService.instance.isOnline.value && !ApiService.instance.isAuthenticated) {
      await ApiService.instance.ensureAuthenticated();
    }
    if (SyncService.instance.isOnline.value && ApiService.instance.isAuthenticated) {
                try {
                  await ApiService.instance.createReservation(
                    tableId: int.tryParse(selectedTable.id) ?? 1,
                    customerName: name,
                    customerPhone: phone,
                    reservedFor: reservedIso,
                    durationMinutes: duration,
                    prepayment: prepay,
                  );
                } catch (_) {}
              } else {
                await DatabaseService.instance.enqueueAction(
                  entityType: 'reservation',
                  entityId: 'res-${DateTime.now().millisecondsSinceEpoch}',
                  action: 'create',
                  payload: {
                    'table_id': int.tryParse(selectedTable.id) ?? 1,
                    'customer_name': name,
                    'phone': phone,
                    'reserved_for': reservedIso,
                    'duration_minutes': duration,
                    'prepayment': prepay,
                  },
                );
              }
              if (!mounted) return;
              setState(() {
                _reservations.insert(0, {
                  'name': '${selectedTable.name} · $name${phone.isNotEmpty ? ' ($phone)' : ''}',
                  'time': '$reservedDisplay · $duration daq${prepay > 0 ? ' · ${_formatMoney(prepay.round())}' : ''}',
                });
              });
            }
          },
        ),
        const SizedBox(height: 14),
        Expanded(
          child: _isLoading && _reservations.isEmpty
              ? const Center(child: CircularProgressIndicator(color: Color(0xFF22C55E)))
              : _reservations.isEmpty
              ? Center(child: Text(_t('Hozircha bronlar yo\'q', 'Пока броней нет'), style: const TextStyle(color: Color(0xFF7E9489))))
              : ListView.separated(
                  itemCount: _reservations.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final r = _reservations[i];
                    return ListTile(
                      tileColor: const Color(0xFF0F1814),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: const BorderSide(color: Color(0xFF1D2C25)),
                      ),
                      leading: const Icon(Icons.calendar_today, color: Color(0xFF22C55E)),
                      title: Text(r['name'] ?? ''),
                      subtitle: Text('Vaqti: ${r['time']} · ${r['status'] ?? 'pending'}', style: const TextStyle(color: Color(0xFF7E9489))),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF22C55E),
                              foregroundColor: Colors.black,
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            ),
                            onPressed: () async {
                              if (_isSubscriptionLocked) {
                                await _showSubscriptionLockedDialog();
                                return;
                              }
                              final rId = int.tryParse((r['id'] ?? '').toString());
                              if (rId != null && SyncService.instance.isOnline.value && ApiService.instance.isAuthenticated) {
                                unawaited(ApiService.instance.updateReservationStatus(reservationId: rId, status: 'seated').catchError((_) {}));
                              }
                              final tId = (r['table_id'] ?? '').toString();
                              final targetTable = _tables.where((t) => t.id == tId || t.name == r['table_name']).firstOrNull;
                              setState(() => _reservations.removeAt(i));
                              if (targetTable != null && _activeSessions[targetTable.id] == null) {
                                final saved = await DatabaseService.instance.startSession(table: targetTable, cashier: widget.cashier);
                                unawaited(LocalRelayService.instance.setTableLight(targetTable.id, true));
                                if (mounted) setState(() => _activeSessions[targetTable.id] = saved);
                              }
                              if (!mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(_t('Mijoz keldi — stol ochildi', 'Клиент пришел — стол открыт'))),
                              );
                            },
                            child: Text(_t('Stolni ochish', 'Открыть стол'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                          ),
                          const SizedBox(width: 6),
                          IconButton(
                            tooltip: _t('Bekor qilish', 'Отменить'),
                            icon: const Icon(Icons.delete_outline, color: Color(0xFFEF4444)),
                            onPressed: () {
                              final rId = int.tryParse((r['id'] ?? '').toString());
                              if (rId != null && SyncService.instance.isOnline.value && ApiService.instance.isAuthenticated) {
                                unawaited(ApiService.instance.updateReservationStatus(reservationId: rId, status: 'cancelled').catchError((_) {}));
                              }
                              setState(() => _reservations.removeAt(i));
                            },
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

  Widget _buildDebtorsView() {
    final totalDebt = _debtors.fold<int>(0, (sum, d) => sum + ((d['amount'] as int?) ?? 0));
    final filteredDebtors = _debtors.where((d) {
      if (_debtorSearch.isEmpty) return true;
      final q = _debtorSearch.toLowerCase();
      final name = ((d['name'] ?? '') as String).toLowerCase();
      final phone = ((d['phone'] ?? '') as String).toLowerCase();
      return name.contains(q) || phone.contains(q);
    }).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (_, cons) {
            if (cons.maxWidth < 760) {
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: const Color(0xFF0E1419),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFF1E2A33)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_t('Jami qarzdorlik', 'Общий долг'), style: const TextStyle(color: Color(0xFF7E9489), fontSize: 11.5)),
                          const SizedBox(height: 2),
                          Text(_formatMoney(totalDebt), style: const TextStyle(color: Color(0xFFEF4444), fontWeight: FontWeight.bold, fontSize: 17)),
                          Text(_t('${_debtors.length} ta faol qarzdor', '${_debtors.length} активных должников'), style: const TextStyle(color: Color(0xFF7E9489), fontSize: 11)),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF59E0B).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.35)),
                      ),
                      child: Text(
                        _debtLimit > 0 ? _formatMoney(_debtLimit) : _t('Cheksiz', 'Без лимита'),
                        style: const TextStyle(color: Color(0xFFF59E0B), fontWeight: FontWeight.bold, fontSize: 11.5),
                      ),
                    ),
                  ],
                ),
              );
            }
            return Row(
          children: [
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: const Color(0xFF0F1814),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFF1D2C25)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(_t('Jami qarzdorlik:', 'Общий долг:'), style: const TextStyle(color: Color(0xFF9EB3A8), fontSize: 13)),
                    Text(_formatMoney(totalDebt), style: const TextStyle(color: Color(0xFFEF4444), fontWeight: FontWeight.bold, fontSize: 16)),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: const Color(0xFF0F1814),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFF1D2C25)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(_t('Qarzdorlar soni:', 'Должников:'), style: const TextStyle(color: Color(0xFF9EB3A8), fontSize: 13)),
                    Text('${_debtors.length} ta', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () async {
                  final limCtrl = TextEditingController(text: _debtLimit.toString());
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      backgroundColor: const Color(0xFF0F1814),
                      title: Text(_t('Qarz limiti (so\'m)', 'Лимит долга (сум)'), style: const TextStyle(color: Colors.white)),
                      content: TextField(
                        controller: limCtrl,
                        keyboardType: TextInputType.number,
                        style: const TextStyle(color: Colors.white),
                        decoration: InputDecoration(
                          labelText: _t('0 = cheklanmagan', '0 = без лимита'),
                        ),
                      ),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(_t('Bekor', 'Отмена'))),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF22C55E), foregroundColor: Colors.black),
                          onPressed: () => Navigator.pop(ctx, true),
                          child: Text(_t('Saqlash', 'Сохранить'), style: const TextStyle(fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ),
                  );
                  if (ok == true) {
                    setState(() => _debtLimit = int.tryParse(limCtrl.text.trim()) ?? 0);
                    unawaited(_saveReceiptSettings());
                  }
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0F1814),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.4)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(_t('Qarz limiti:', 'Лимит:'), style: const TextStyle(color: Color(0xFF9EB3A8), fontSize: 13)),
                      Row(
                        children: [
                          Text(
                            _debtLimit > 0 ? _formatMoney(_debtLimit) : _t('Cheklanmagan', 'Без лимита'),
                            style: const TextStyle(color: Color(0xFFF59E0B), fontWeight: FontWeight.bold, fontSize: 14),
                          ),
                          const SizedBox(width: 6),
                          const Icon(Icons.edit, size: 15, color: Color(0xFFF59E0B)),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
          },
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (_, cons) {
            final searchField = TextField(
              onChanged: (v) => setState(() => _debtorSearch = v.trim()),
              decoration: InputDecoration(
                hintText: _t('Qarzdor qidirish...', 'Поиск должника...'),
                prefixIcon: const Icon(Icons.search, color: Color(0xFF7E9489)),
                isDense: true,
                filled: true,
                fillColor: const Color(0xFF0E1419),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xFF1E2A33)),
                ),
              ),
            );
            final tgBtn = OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: Color(0xFF1E2A33)),
              ),
              icon: const Icon(Icons.send, size: 15, color: Color(0xFF22C55E)),
              label: Text(_t('Telegram', 'Telegram'), style: const TextStyle(fontSize: 12)),
              onPressed: () async {
                if (!SyncService.instance.isOnline.value || !ApiService.instance.isAuthenticated) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(_t('Telegram hisobot uchun internet kerak', 'Для отчёта нужен интернет'))),
                  );
                  return;
                }
                try {
                  await ApiService.instance.sendDebtorsTelegramSummary();
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(_t('Qarzdorlar hisoboti Telegramga yuborildi', 'Отчёт отправлен в Telegram'))),
                  );
                } catch (_) {}
              },
            );
            final csvBtn = OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: Color(0xFF1E2A33)),
              ),
              icon: const Icon(Icons.download, size: 16),
              label: const Text('Excel', style: TextStyle(fontSize: 12)),
              onPressed: () async {
                final String filePath;
                if (Platform.isWindows) {
                  final desktop = Platform.environment['USERPROFILE'] ?? '.';
                  filePath = '$desktop\\Desktop\\qarzdorlar.csv';
                } else {
                  final dir = await getApplicationDocumentsDirectory();
                  filePath = '${dir.path}/qarzdorlar.csv';
                }
                final file = File(filePath);
                final buf = StringBuffer('Ism,Telefon,Summa,Izoh\n');
                for (final d in _debtors) {
                  final name = (d['name'] ?? '').toString().replaceAll('"', '""');
                  final phone = (d['phone'] ?? '').toString().replaceAll('"', '""');
                  final notes = (d['notes'] ?? '').toString().replaceAll('"', '""');
                  buf.writeln('"$name","$phone",${d['amount']},"$notes"');
                }
                await file.writeAsString(buf.toString());
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(_t('Saqlandi: $filePath', 'Сохранено: $filePath'))),
                );
              },
            );
            final addDebtorBtn = ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFFF59E0B),
            foregroundColor: Colors.black,
          ),
          icon: const Icon(Icons.person_add_alt_1, size: 17),
          label: Text(_t('+ Qarz yozish', '+ Долг'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
          onPressed: () async {
            final nameCtrl = TextEditingController();
            final phoneCtrl = TextEditingController();
            final amountCtrl = TextEditingController();
            final notesCtrl = TextEditingController();
            final ok = await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                backgroundColor: const Color(0xFF0F1814),
                title: Text(_t('Yangi qarzdor', 'Новый должник'), style: const TextStyle(color: Colors.white)),
                content: SizedBox(
                  width: (MediaQuery.of(context).size.width - 48).clamp(260.0, 380.0),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextField(
                        controller: nameCtrl,
                        style: const TextStyle(color: Colors.white),
                        decoration: InputDecoration(labelText: _t('Mijoz ismi', 'Имя клиента')),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: phoneCtrl,
                        keyboardType: TextInputType.phone,
                        style: const TextStyle(color: Colors.white),
                        decoration: InputDecoration(labelText: _t('Telefon', 'Телефон'), hintText: '+998 90 123 45 67'),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: amountCtrl,
                        keyboardType: TextInputType.number,
                        style: const TextStyle(color: Colors.white),
                        decoration: InputDecoration(labelText: _t('Qarz summasi (so\'m)', 'Сумма долга (сум)')),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: notesCtrl,
                        style: const TextStyle(color: Colors.white),
                        decoration: InputDecoration(labelText: _t('Izoh (ixtiyoriy)', 'Примечание (необязательно)')),
                      ),
                    ],
                  ),
                ),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(_t('Bekor', 'Отмена'))),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFF59E0B), foregroundColor: Colors.black),
                    onPressed: () => Navigator.pop(ctx, true),
                    child: Text(_t('Saqlash', 'Сохранить'), style: const TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
            );
            final amount = int.tryParse(amountCtrl.text.trim()) ?? 0;
            if (ok == true && nameCtrl.text.trim().isNotEmpty && amount > 0) {
              final name = nameCtrl.text.trim();
              final phone = phoneCtrl.text.trim();
              final notes = notesCtrl.text.trim();
              final debId = await DatabaseService.instance.saveDebtorLocal(
                customerName: name,
                customerPhone: phone,
                amount: amount,
              );
              if (SyncService.instance.isOnline.value && !ApiService.instance.isAuthenticated) {
      await ApiService.instance.ensureAuthenticated();
    }
    if (SyncService.instance.isOnline.value && ApiService.instance.isAuthenticated) {
                try {
                  await ApiService.instance.createDebtor(
                    customerName: name,
                    customerPhone: phone,
                    amount: amount,
                    notes: notes.isEmpty ? null : notes,
                  );
                } catch (_) {}
              } else {
                await DatabaseService.instance.enqueueAction(
                  entityType: 'debtor',
                  entityId: 'deb-${DateTime.now().millisecondsSinceEpoch}',
                  action: 'create',
                  payload: {
                    'customer_name': name,
                    'customer_phone': phone,
                    'amount': amount,
                    if (notes.isNotEmpty) 'notes': notes,
                  },
                );
              }
              if (!mounted) return;
              setState(() {
                _debtors.insert(0, {'id': debId, 'name': name, 'phone': phone, 'notes': notes, 'amount': amount});
              });
            }
          },
          );
            if (cons.maxWidth < 760) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  searchField,
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [tgBtn, csvBtn, addDebtorBtn],
                  ),
                ],
              );
            }
            return Row(
              children: [
                Expanded(child: searchField),
                const SizedBox(width: 10),
                tgBtn,
                const SizedBox(width: 8),
                csvBtn,
                const SizedBox(width: 10),
                addDebtorBtn,
              ],
            );
          },
        ),
        const SizedBox(height: 14),
        Expanded(
          child: filteredDebtors.isEmpty
              ? Center(child: Text(_t('Qarzdorlar yo\'q', 'Должников нет'), style: const TextStyle(color: Color(0xFF7E9489))))
              : ListView.separated(
                  itemCount: filteredDebtors.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final d = filteredDebtors[i];
                    return ListTile(
                      onTap: () async {
                        final dId = int.tryParse((d['id'] ?? '').toString());
                        List<dynamic> txs = [];
                        if (dId != null && SyncService.instance.isOnline.value && ApiService.instance.isAuthenticated) {
                          txs = await ApiService.instance.fetchDebtorTransactions(dId).catchError((_) => <dynamic>[]);
                        }
                        if (!mounted) return;
                        await showDialog<void>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            backgroundColor: const Color(0xFF0F1814),
                            title: Text('${d['name']} — ${_t("Qarz tarixi", "История долга")}', style: const TextStyle(color: Colors.white)),
                            content: SizedBox(
                              width: (MediaQuery.of(context).size.width - 48).clamp(260.0, 420.0),
                              height: 300,
                              child: txs.isEmpty
                                  ? Center(child: Text(_t("Tarix topilmadi (yoki oflayn)", "История не найдена (или оффлайн)"), style: const TextStyle(color: Color(0xFF7E9489))))
                                  : ListView.separated(
                                      itemCount: txs.length,
                                      separatorBuilder: (_, __) => const Divider(color: Color(0xFF1D2C25), height: 8),
                                      itemBuilder: (_, idx) {
                                        final t = txs[idx] as Map<String, dynamic>;
                                        final isPay = t['tx_type'] == 'payment';
                                        final amt = ((t['amount'] as num?) ?? 0).round();
                                        return ListTile(
                                          dense: true,
                                          leading: Icon(isPay ? Icons.arrow_downward : Icons.arrow_upward, color: isPay ? const Color(0xFF22C55E) : const Color(0xFFEF4444), size: 18),
                                          title: Text('${isPay ? "-" : "+"}${_formatMoney(amt)}', style: TextStyle(color: isPay ? const Color(0xFF22C55E) : const Color(0xFFEF4444), fontWeight: FontWeight.bold)),
                                          subtitle: Text('${(t['notes'] ?? '').toString()} · ${(t['created_at'] ?? '').toString().substring(0, 16).replaceAll('T', ' ')}', style: const TextStyle(color: Color(0xFF7E9489), fontSize: 11.5)),
                                        );
                                      },
                                    ),
                            ),
                            actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(_t('Yopish', 'Закрыть')))],
                          ),
                        );
                      },
                      tileColor: const Color(0xFF0E1419),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: const BorderSide(color: Color(0xFF1E2A33)),
                      ),
                      leading: CircleAvatar(
                        radius: 20,
                        backgroundColor: const Color(0xFF152028),
                        child: Text(
                          ((d['name'] ?? 'Q') as String).trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).take(2).map((w) => w[0].toUpperCase()).join(),
                          style: const TextStyle(color: Color(0xFF22C55E), fontWeight: FontWeight.bold, fontSize: 13),
                        ),
                      ),
                      title: Text((d['name'] ?? 'Qarzdor') as String, style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _formatMoney(d['amount'] as int),
                            style: const TextStyle(color: Color(0xFFEF4444), fontWeight: FontWeight.bold),
                          ),
                          if (((d['phone'] ?? '') as String).isNotEmpty || ((d['notes'] ?? '') as String).isNotEmpty)
                            Text(
                              [
                                if (((d['phone'] ?? '') as String).isNotEmpty) d['phone'],
                                if (((d['notes'] ?? '') as String).isNotEmpty) d['notes'],
                              ].join(' • '),
                              style: const TextStyle(color: Color(0xFF7E9489), fontSize: 12),
                            ),
                        ],
                      ),
                      trailing: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF22C55E),
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        ),
                        onPressed: () async {
                          final fullAmount = d['amount'] as int;
                          final amtCtrl = TextEditingController(text: fullAmount.toString());
                          final payNotesCtrl = TextEditingController();
                          String payMethod = 'cash';
                          final ok = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => StatefulBuilder(
                              builder: (ctx, setDlg) => AlertDialog(
                                backgroundColor: const Color(0xFF0E1814),
                                title: Text('${d['name']} — Qarz to‘lovi', style: const TextStyle(color: Colors.white)),
                                content: SizedBox(
                                  width: 360,
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      TextField(
                                        controller: amtCtrl,
                                        keyboardType: TextInputType.number,
                                        style: const TextStyle(color: Colors.white),
                                        decoration: const InputDecoration(labelText: "To'lov summasi (so'm)"),
                                      ),
                                      const SizedBox(height: 12),
                                      DropdownButtonFormField<String>(
                                        value: payMethod,
                                        dropdownColor: const Color(0xFF0E1814),
                                        style: const TextStyle(color: Colors.white),
                                        decoration: const InputDecoration(labelText: "To'lov turi"),
                                        items: const [
                                          DropdownMenuItem(value: 'cash', child: Text('Naqd pul')),
                                          DropdownMenuItem(value: 'card', child: Text('Plastik karta')),
                                          DropdownMenuItem(value: 'transfer', child: Text('Click / Payme')),
                                        ],
                                        onChanged: (v) {
                                          if (v != null) setDlg(() => payMethod = v);
                                        },
                                      ),
                                      const SizedBox(height: 12),
                                      TextField(
                                        controller: payNotesCtrl,
                                        style: const TextStyle(color: Colors.white),
                                        decoration: const InputDecoration(labelText: "Izoh (ixtiyoriy)"),
                                      ),
                                    ],
                                  ),
                                ),
                                actions: [
                                  IconButton(
                        tooltip: _t('Sozlamalar (Chiroq & Printer)', 'Настройки (Свет и Принтер)'),
                        onPressed: _openProtectedSettings,
                        icon: Icon(
                          Icons.settings_outlined,
                          color: _selectedNav == 6 ? const Color(0xFF22C55E) : const Color(0xFF9EB3A8),
                          size: 21,
                        ),
                      ),
                      const SizedBox(width: 4),
                      TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Bekor qilish')),
                                  ElevatedButton(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFF22C55E),
                                      foregroundColor: Colors.black,
                                    ),
                                    onPressed: () => Navigator.pop(ctx, true),
                                    child: const Text("To'lovni qabul qilish", style: TextStyle(fontWeight: FontWeight.bold)),
                                  ),
                                ],
                              ),
                            ),
                          );
                          if (ok != true) return;
                          final paid = int.tryParse(amtCtrl.text.trim()) ?? 0;
                          if (paid <= 0) return;
                          final payAmt = paid > fullAmount ? fullAmount : paid;
                          final payNotes = payNotesCtrl.text.trim();
                          final paySession = TableSession(
                            id: 'D-${DateTime.now().millisecondsSinceEpoch % 100000}',
                            tableId: 'Qarz to\'lovi · ${d['name'] ?? ''}',
                            cashierId: widget.cashier.name,
                            startedAt: DateTime.now(),
                            endedAt: DateTime.now(),
                            hourlyRate: 0,
                            tableTotal: payAmt,
                            barTotal: 0,
                            paymentMethod: payMethod,
                            status: 'closed',
                          );
                          setState(() {
                            final rem = fullAmount - payAmt;
                            if (rem <= 0) {
                              _debtors.removeWhere((item) => item['id'] == d['id']);
                            } else {
                              final idx = _debtors.indexWhere((item) => item['id'] == d['id']);
                              if (idx != -1) _debtors[idx] = {...d, 'amount': rem};
                            }
                            _debtPaymentRecords.insert(0, paySession);
                          });
                          final rawId = (d['id'] ?? '').toString();
                          if (rawId.isNotEmpty) {
                            unawaited(DatabaseService.instance.payDebtorLocal(rawId, payAmt));
                          }
                          final dId = int.tryParse(rawId);
                          if (dId != null && SyncService.instance.isOnline.value && ApiService.instance.isAuthenticated) {
                            unawaited(ApiService.instance.payDebtor(
                              debtorId: dId,
                              amount: payAmt,
                              paymentMethod: payMethod,
                              notes: payNotes.isEmpty ? null : payNotes,
                            ).catchError((_) {}));
                          } else if (rawId.isNotEmpty) {
                            unawaited(DatabaseService.instance.enqueueAction(
                              entityType: 'debtor',
                              entityId: rawId,
                              action: 'pay',
                              payload: {
                                'debtor_id': dId ?? rawId,
                                'amount': payAmt,
                                'payment_method': payMethod,
                                if (payNotes.isNotEmpty) 'notes': payNotes,
                              },
                            ));
                          }
                          if (_receiptAutoOpen && mounted) {
                            unawaited(_showSessionReceiptDialog(paySession, overrideOrders: []));
                          }
                        },
                        child: Text(_t("To'lash", "Оплатить"), style: const TextStyle(fontWeight: FontWeight.bold)),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _openProtectedSettings() async {
    if (_selectedNav == 6) {
      setState(() => _selectedNav = 0);
      return;
    }
    final pwdCtrl = TextEditingController();
    String? errText;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          backgroundColor: const Color(0xFF0F1814),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: Color(0xFF1D2C25)),
          ),
          title: Row(
            children: [
              const Icon(Icons.lock_outline, color: Color(0xFF22C55E), size: 22),
              const SizedBox(width: 8),
              Text(_t('Sozlamalarga kirish', 'Доступ к настройкам'), style: const TextStyle(color: Colors.white, fontSize: 17)),
            ],
          ),
          content: SizedBox(
            width: 340,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _t('Chiroq va printer sozlamalari himoyalangan. Parolni kiriting:', 'Настройки света и принтера защищены. Введите пароль:'),
                  style: const TextStyle(color: Color(0xFF9EB3A8), fontSize: 12.5),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: pwdCtrl,
                  obscureText: true,
                  autofocus: true,
                  style: const TextStyle(color: Colors.white),
                  onSubmitted: (_) {
                    if (pwdCtrl.text.trim() == '@Samar18') {
                      Navigator.pop(ctx, true);
                    } else {
                      setDlgState(() => errText = _t("Parol noto'g'ri!", 'Неверный пароль!'));
                    }
                  },
                  decoration: InputDecoration(
                    labelText: _t('Parol', 'Пароль'),
                    errorText: errText,
                    filled: true,
                    fillColor: const Color(0xFF0A110E),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(_t('Bekor', 'Отмена'))),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF22C55E), foregroundColor: Colors.black),
              onPressed: () {
                if (pwdCtrl.text.trim() == '@Samar18') {
                  Navigator.pop(ctx, true);
                } else {
                  setDlgState(() => errText = _t("Parol noto'g'ri!", 'Неверный пароль!'));
                }
              },
              child: Text(_t('Kirish', 'Войти'), style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
    if (ok == true && mounted) {
      setState(() => _selectedNav = 6);
    }
  }

  Widget _buildUnifiedSettingsView() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xFF0F1814),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFF1D2C25)),
          ),
          child: Row(
            children: [
              Row(
                children: [
                  for (final tab in [
                    (0, Icons.lightbulb_outline, _t('Chiroq sozlamalari', 'Настройки света')),
                    (1, Icons.print_outlined, _t('Chek & Printer', 'Чек и принтер')),
                  ]) ...[
                    InkWell(
                      onTap: () => setState(() => _settingsTab = tab.$1),
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                        decoration: BoxDecoration(
                          color: _settingsTab == tab.$1 ? const Color(0xFF22C55E) : const Color(0xFF0A110E),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: _settingsTab == tab.$1 ? const Color(0xFF22C55E) : const Color(0xFF1D2C25),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              tab.$2,
                              size: 16,
                              color: _settingsTab == tab.$1 ? Colors.black : const Color(0xFF9EB3A8),
                            ),
                            const SizedBox(width: 7),
                            Text(
                              tab.$3,
                              style: TextStyle(
                                color: _settingsTab == tab.$1 ? Colors.black : Colors.white,
                                fontWeight: _settingsTab == tab.$1 ? FontWeight.bold : FontWeight.w500,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
              const Spacer(),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF22C55E),
                  side: const BorderSide(color: Color(0xFF1D2C25)),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                ),
                onPressed: () => _checkAppUpdate(manual: true),
                icon: const Icon(Icons.system_update_alt, size: 16),
                label: Text(_t('Yangilash (v$_appVersion)', 'Обновление (v$_appVersion)'), style: const TextStyle(fontSize: 12.5)),
              ),
              const SizedBox(width: 8),
              TextButton.icon(
                onPressed: () => setState(() => _selectedNav = 0),
                icon: const Icon(Icons.close, size: 17, color: Color(0xFF9EB3A8)),
                label: Text(_t('Yopish', 'Закрыть'), style: const TextStyle(color: Color(0xFF9EB3A8))),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Expanded(
          child: _settingsTab == 0
              ? LightSettingsScreen(tables: _tables)
              : _buildReceiptSettingsView(),
        ),
      ],
    );
  }

  Widget _buildReceiptSettingsView() {
    final previewWidth = _receiptPaperWidth == '58mm' ? 235.0 : 305.0;
    return LayoutBuilder(
      builder: (_, cons) {
        final isNarrow = cons.maxWidth < 760;
        final settingsCard = Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: const Color(0xFF0F1814),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFF1D2C25)),
            ),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _t('Chek va Printer sozlamalari', 'Настройки чека и принтера'),
                            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _t('Termal printer kengligi, avtomatik ochish va matnlar', 'Ширина термопринтера, автооткрытие и тексты'),
                            style: const TextStyle(fontSize: 12, color: Color(0xFF7E9489)),
                          ),
                        ],
                      ),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: Color(0xFF22C55E)),
                          foregroundColor: const Color(0xFF22C55E),
                        ),
                        icon: const Icon(Icons.print, size: 16),
                        label: Text(_t('Sinov cheki', 'Тестовый чек')),
                        onPressed: () {
                          final now = DateTime.now();
                          final testSession = TableSession(
                            id: 'TEST-01',
                            tableId: 'Stol #1',
                            cashierId: widget.cashier.name,
                            startedAt: now.subtract(const Duration(minutes: 85)),
                            endedAt: now,
                            hourlyRate: 50000,
                            tableTotal: 70800,
                            barTotal: 20000,
                            paymentMethod: 'cash',
                            status: 'closed',
                          );
                          final testOrders = [
                            OrderItem(
                              id: 't1',
                              sessionId: 'TEST-01',
                              menuItemId: 'm1',
                              name: 'Fanta',
                              price: 10000,
                              quantity: 2,
                            ),
                          ];
                          _showSessionReceiptDialog(testSession, overrideOrders: testOrders);
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  const Text('1. Printer va chop etish', style: TextStyle(color: Color(0xFF22C55E), fontWeight: FontWeight.bold, fontSize: 13)),
                  const SizedBox(height: 10),
                  Text(_t("Qog'oz kengligi", 'Ширина бумаги'), style: const TextStyle(color: Color(0xFF9EB3A8), fontSize: 13)),
                  const SizedBox(height: 8),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: '80mm', label: Text('80mm (Xprinter XP-80)')),
                      ButtonSegment(value: '58mm', label: Text('58mm (Kichik)')),
                    ],
                    selected: {_receiptPaperWidth},
                    onSelectionChanged: (s) => setState(() => _receiptPaperWidth = s.first),
                  ),
                  const SizedBox(height: 16),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    activeThumbColor: const Color(0xFF22C55E),
                    title: Text(_t('Stol/Bar yopilganda chek avtomatik ochilsin', 'Автооткрытие чека при закрытии'), style: const TextStyle(color: Colors.white, fontSize: 14)),
                    value: _receiptAutoOpen,
                    onChanged: (v) => setState(() => _receiptAutoOpen = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    activeThumbColor: const Color(0xFF22C55E),
                    title: Text(_t("Oynasiz to'g'ridan-to'g'ri chop etish (Direct Print)", 'Прямая печать без диалога'), style: const TextStyle(color: Colors.white, fontSize: 14)),
                    subtitle: Text(_t('Chop etish tugmasi bosilganda darhol tanlangan printerga yuboradi', 'Отправляет сразу на выбранный принтер'), style: const TextStyle(color: Color(0xFF7E9489), fontSize: 11.5)),
                    value: _receiptDirectPrint,
                    onChanged: (v) => setState(() => _receiptDirectPrint = v),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: _availablePrinters.any((p) => p.name == _receiptPrinterName)
                              ? _receiptPrinterName
                              : (_availablePrinters.isNotEmpty ? _availablePrinters.first.name : null),
                          dropdownColor: const Color(0xFF0A110E),
                          style: const TextStyle(color: Colors.white),
                          decoration: InputDecoration(
                            labelText: _t('Asosiy printer', 'Основной принтер'),
                            filled: true,
                            fillColor: const Color(0xFF0A110E),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          items: _availablePrinters
                              .map((p) => DropdownMenuItem(value: p.name, child: Text(p.name)))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) {
                              setState(() {
                                _receiptPrinterName = v;
                                if (v.contains('80')) _receiptPaperWidth = '80mm';
                              });
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        tooltip: _t('Printerlarni yangilash', 'Обновить принтеры'),
                        icon: const Icon(Icons.refresh, color: Color(0xFF22C55E)),
                        onPressed: _loadPrinters,
                      ),
                    ],
                  ),
                  const Divider(height: 28, color: Color(0xFF1D2C25)),
                  const Text('2. Chek matnlari', style: TextStyle(color: Color(0xFF22C55E), fontWeight: FontWeight.bold, fontSize: 13)),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _receiptClubCtrl,
                    onChanged: (_) => setState(() {}),
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      labelText: _t('Klub nomi (sarlavha)', 'Название клуба'),
                      filled: true,
                      fillColor: const Color(0xFF0A110E),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _receiptHeaderCtrl,
                    onChanged: (_) => setState(() {}),
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      labelText: _t('Chek tepasi (Manzil / Telefon)', 'Шапка чека (Адрес / Телефон)'),
                      hintText: 'Masalan: Yakkabog\' tumani · +998 90 123 45 67',
                      filled: true,
                      fillColor: const Color(0xFF0A110E),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _receiptFooterCtrl,
                    onChanged: (_) => setState(() {}),
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      labelText: _t('Chek pasti (Tilak / Wi-Fi)', 'Низ чека (Пожелание / Wi-Fi)'),
                      filled: true,
                      fillColor: const Color(0xFF0A110E),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                  const Divider(height: 28, color: Color(0xFF1D2C25)),
                  const Text('3. JAMI bloki dizayni', style: TextStyle(color: Color(0xFF22C55E), fontWeight: FontWeight.bold, fontSize: 13)),
                  const SizedBox(height: 10),
                  SegmentedButton<String>(
                    segments: [
                      ButtonSegment(value: 'dark', label: Text(_t('Qora fon', 'Тёмный фон'))),
                      ButtonSegment(value: 'outline', label: Text(_t('Ramkali', 'Рамка'))),
                      ButtonSegment(value: 'plain', label: Text(_t('Oddiy', 'Простой'))),
                    ],
                    selected: {_receiptTotalStyle},
                    onSelectionChanged: (s) => setState(() => _receiptTotalStyle = s.first),
                  ),
                  const SizedBox(height: 20),
                  Align(
                    alignment: Alignment.centerRight,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF22C55E),
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                      ),
                      icon: const Icon(Icons.save, size: 18),
                      label: Text(_t('Sozlamalarni saqlash', 'Сохранить настройки'), style: const TextStyle(fontWeight: FontWeight.bold)),
                      onPressed: _saveReceiptSettings,
                    ),
                  ),
                ],
              ),
            ),
          );
        final previewPaper = Center(
          child: _buildReceiptPaperWidget(
            TableSession(
              id: '000428',
              tableId: _tables.isNotEmpty ? _tables.first.name : 'Stol #1',
              cashierId: widget.cashier.name,
              startedAt: DateTime.now().subtract(const Duration(minutes: 85)),
              endedAt: DateTime.now(),
              hourlyRate: 50000,
              tableTotal: 70800,
              barTotal: 20000,
              paymentMethod: 'cash',
              status: 'closed',
            ),
            [
              OrderItem(
                id: 'p1',
                sessionId: '000428',
                menuItemId: 'm1',
                name: 'Fanta',
                price: 10000,
                quantity: 2,
              ),
            ],
            width: previewWidth,
          ),
        );
        final previewCard = Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: const Color(0xFF0F1814),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFF1D2C25)),
            ),
            child: Column(
              mainAxisSize: isNarrow ? MainAxisSize.min : MainAxisSize.max,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(_t("Jonli chek ko'rinishi", 'Предпросмотр чека'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white)),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFF22C55E).withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(_receiptPaperWidth, style: const TextStyle(color: Color(0xFF22C55E), fontWeight: FontWeight.bold, fontSize: 12)),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (isNarrow)
                  previewPaper
                else
                  Expanded(child: SingleChildScrollView(child: previewPaper)),
              ],
            ),
          );
        if (isNarrow) {
          return SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                settingsCard,
                const SizedBox(height: 16),
                previewCard,
              ],
            ),
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 3, child: settingsCard),
            const SizedBox(width: 18),
            Expanded(flex: 2, child: previewCard),
          ],
        );
      },
    );
  }

  Widget _buildShiftView() {
    final allSales = [..._closedSessions, ..._standaloneBarSales, ..._debtPaymentRecords];
    final cashSales = allSales.where((s) => (s.paymentMethod ?? 'cash') == 'cash').toList();
    final cardSales = allSales.where((s) => s.paymentMethod == 'card' || s.paymentMethod == 'transfer').toList();
    final debtSales = allSales.where((s) => s.paymentMethod == 'debt').toList();

    final cashTotal = cashSales.fold<int>(0, (sum, s) => sum + s.grandTotal);
    final cardTotal = cardSales.fold<int>(0, (sum, s) => sum + s.grandTotal);
    final debtTotal = debtSales.fold<int>(0, (sum, s) => sum + s.grandTotal);
    final expensesTotal = _shiftExpenses.fold<int>(0, (sum, e) => sum + ((e['amount'] as num?)?.toInt() ?? 0));

    final tableRevenue = _closedSessions.fold<int>(0, (sum, s) => sum + s.tableTotal);
    final barRevenue = _closedSessions.fold<int>(0, (sum, s) => sum + s.barTotal) +
        _standaloneBarSales.fold<int>(0, (sum, s) => sum + s.grandTotal);
    final expectedCashInDrawer = _openingCash + cashTotal - expensesTotal;
    final netRevenue = cashTotal + cardTotal;

    final openedAtStr = _shiftOpenedAt != null
        ? '${_shiftOpenedAt!.hour.toString().padLeft(2, '0')}:${_shiftOpenedAt!.minute.toString().padLeft(2, '0')}'
        : '--:--';

    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 760;
        final mainCanvas = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
                // Prominent Cash Register Balance Card
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 20),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0F1814),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFF1D2C25)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _t('Kassadagi naqd', 'Наличные в кассе'),
                              style: const TextStyle(color: Color(0xFF9FB2A8), fontSize: 13),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _formatMoney(expectedCashInDrawer),
                              style: const TextStyle(
                                fontSize: 28,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                      ),
                      Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        children: [
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF22C55E),
                              foregroundColor: Colors.black,
                              shape: const StadiumBorder(),
                              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
                            ),
                            icon: const Icon(Icons.play_circle_outline, size: 18),
                            label: Text(_t('Smenani ochish', 'Открыть смену'), style: const TextStyle(fontWeight: FontWeight.bold)),
                            onPressed: () async {
                              final openCtrl = TextEditingController(text: _openingCash.toString());
                              final ok = await showDialog<bool>(
                                context: context,
                                builder: (c) => AlertDialog(
                                  backgroundColor: const Color(0xFF0F1814),
                                  title: Text(_t('Smena ochish', 'Открыть смену'), style: const TextStyle(color: Colors.white)),
                                  content: TextField(
                                    controller: openCtrl,
                                    keyboardType: TextInputType.number,
                                    style: const TextStyle(color: Colors.white),
                                    decoration: InputDecoration(labelText: _t("Boshlang'ich naqd pul (so'm)", 'Начальная касса (сум)')),
                                  ),
                                  actions: [
                                    IconButton(
                        tooltip: _t('Sozlamalar (Chiroq & Printer)', 'Настройки (Свет и Принтер)'),
                        onPressed: _openProtectedSettings,
                        icon: Icon(
                          Icons.settings_outlined,
                          color: _selectedNav == 6 ? const Color(0xFF22C55E) : const Color(0xFF9EB3A8),
                          size: 21,
                        ),
                      ),
                      const SizedBox(width: 4),
                      TextButton(onPressed: () => Navigator.pop(c, false), child: Text(_t('Bekor', 'Отмена'))),
                                    ElevatedButton(
                                      style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF22C55E), foregroundColor: Colors.black),
                                      onPressed: () => Navigator.pop(c, true),
                                      child: Text(_t('Ochish', 'Открыть'), style: const TextStyle(fontWeight: FontWeight.bold)),
                                    ),
                                  ],
                                ),
                              );
                              if (ok != true) return;
                              final openAmt = int.tryParse(openCtrl.text.trim()) ?? 0;
                              setState(() {
                                _openingCash = openAmt;
                                _isShiftOpen = true;
                                _shiftOpenedAt = DateTime.now();
                              });
                              if (SyncService.instance.isOnline.value && !ApiService.instance.isAuthenticated) {
                                await ApiService.instance.ensureAuthenticated();
                              }
                              if (SyncService.instance.isOnline.value && ApiService.instance.isAuthenticated) {
                                unawaited(ApiService.instance.openShift(openingCash: openAmt).catchError((_) {}));
                              } else {
                                await DatabaseService.instance.enqueueAction(
                                  entityType: 'shift',
                                  entityId: 'shift-open-${DateTime.now().millisecondsSinceEpoch}',
                                  action: 'open',
                                  payload: {'opening_cash': openAmt, 'opened_at': DateTime.now().toIso8601String()},
                                );
                              }
                              if (!mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(_t('Smena ochildi! Boshlang\'ich kassa: ${_formatMoney(openAmt)}', 'Смена открыта!'))),
                              );
                            },
                          ),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFFF59E0B),
                              side: const BorderSide(color: Color(0xFFF59E0B)),
                              shape: const StadiumBorder(),
                              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
                            ),
                            icon: const Icon(Icons.add, size: 18),
                            label: Text(_t('Xarajat yozish', 'Добавить расход'), style: const TextStyle(fontWeight: FontWeight.w600)),
                            onPressed: () async {
                              final rCtrl = TextEditingController();
                              final aCtrl = TextEditingController();
                              final ok = await showDialog<bool>(
                                context: context,
                                builder: (c) => AlertDialog(
                                  backgroundColor: const Color(0xFF0F1814),
                                  title: Text(_t('Kassadan xarajat', 'Расход из кассы'), style: const TextStyle(color: Colors.white)),
                                  content: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      TextField(
                                        controller: rCtrl,
                                        style: const TextStyle(color: Colors.white),
                                        decoration: InputDecoration(labelText: _t('Sababi', 'Причина')),
                                      ),
                                      const SizedBox(height: 8),
                                      TextField(
                                        controller: aCtrl,
                                        keyboardType: TextInputType.number,
                                        style: const TextStyle(color: Colors.white),
                                        decoration: InputDecoration(labelText: _t('Summa (so\'m)', 'Сумма (сум)')),
                                      ),
                                    ],
                                  ),
                                  actions: [
                                    IconButton(
                        tooltip: _t('Sozlamalar (Chiroq & Printer)', 'Настройки (Свет и Принтер)'),
                        onPressed: _openProtectedSettings,
                        icon: Icon(
                          Icons.settings_outlined,
                          color: _selectedNav == 6 ? const Color(0xFF22C55E) : const Color(0xFF9EB3A8),
                          size: 21,
                        ),
                      ),
                      const SizedBox(width: 4),
                      TextButton(onPressed: () => Navigator.pop(c, false), child: Text(_t('Bekor', 'Отмена'))),
                                    ElevatedButton(
                                      style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFF59E0B), foregroundColor: Colors.black),
                                      onPressed: () => Navigator.pop(c, true),
                                      child: Text(_t('Saqlash', 'Сохранить'), style: const TextStyle(fontWeight: FontWeight.bold)),
                                    ),
                                  ],
                                ),
                              );
                              final amt = int.tryParse(aCtrl.text.trim()) ?? 0;
                              if (ok == true && rCtrl.text.trim().isNotEmpty && amt > 0) {
                                final reason = rCtrl.text.trim();
                                await DatabaseService.instance.addShiftExpenseLocal(reason, amt);
                                final updatedExpenses = await DatabaseService.instance.getShiftExpensesLocal();
                                if (mounted) {
                                  setState(() => _shiftExpenses = updatedExpenses);
                                }
                                if (SyncService.instance.isOnline.value && !ApiService.instance.isAuthenticated) {
                                  await ApiService.instance.ensureAuthenticated();
                                }
                                if (SyncService.instance.isOnline.value && ApiService.instance.isAuthenticated) {
                                  unawaited(ApiService.instance.addShiftExpense(reason: reason, amount: amt).catchError((_) {}));
                                } else {
                                  await DatabaseService.instance.enqueueAction(
                                    entityType: 'shift_expense',
                                    entityId: 'exp-${DateTime.now().millisecondsSinceEpoch}',
                                    action: 'create',
                                    payload: {'reason': reason, 'amount': amt},
                                  );
                                }
                                if (!mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(_t('Xarajat saqlandi: ${_formatMoney(amt)}', 'Расход сохранен'))),
                                );
                              }
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // 2x2 Metric Cards Grid
                Row(
                  children: [
                    Expanded(
                      child: _StatCard(
                        icon: Icons.payments_outlined,
                        iconColor: const Color(0xFF22C55E),
                        title: _t('Naqd tushum', 'Наличные'),
                        value: _formatMoney(cashTotal),
                        subtitle: _t('${cashSales.length} ta chek', '${cashSales.length} чеков'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _StatCard(
                        icon: Icons.credit_card,
                        iconColor: const Color(0xFF38BDF8),
                        title: _t('Karta / O\'tkazma', 'Карта / Перевод'),
                        value: _formatMoney(cardTotal),
                        subtitle: _t('${cardSales.length} ta chek', '${cardSales.length} чеков'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _StatCard(
                        icon: Icons.assignment_late_outlined,
                        iconColor: const Color(0xFFEF4444),
                        title: _t('Qarzga yozilgan', 'В долг'),
                        value: _formatMoney(debtTotal),
                        subtitle: _t('${debtSales.length} ta chek', '${debtSales.length} чеков'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _StatCard(
                        icon: Icons.money_off_csred_outlined,
                        iconColor: const Color(0xFFF59E0B),
                        title: _t('Xarajatlar', 'Расходы'),
                        value: _formatMoney(expensesTotal),
                        subtitle: _t('${_shiftExpenses.length} ta yozuv', '${_shiftExpenses.length} записей'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // Bottom Expenses History Card
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0F1814),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFF1D2C25)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            _t('Kassa xarajatlari tarixi', 'История расходов кассы'),
                            style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold),
                          ),
                          if (_shiftExpenses.isNotEmpty)
                            Text(
                              _formatMoney(expensesTotal),
                              style: const TextStyle(color: Color(0xFFF59E0B), fontWeight: FontWeight.bold, fontSize: 14),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (_shiftExpenses.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 34),
                          child: Center(
                            child: Column(
                              children: [
                                Icon(Icons.receipt_long_outlined, size: 32, color: const Color(0xFF7E9489).withValues(alpha: 0.55)),
                                const SizedBox(height: 8),
                                Text(
                                  _t('Hozircha xarajat yozilmagan', 'Расходов пока нет'),
                                  style: const TextStyle(color: Color(0xFF7E9489), fontSize: 13),
                                ),
                              ],
                            ),
                          ),
                        )
                      else
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 240),
                          child: ListView.separated(
                            shrinkWrap: true,
                            itemCount: _shiftExpenses.length,
                            separatorBuilder: (_, __) => const Divider(color: Color(0xFF1D2C25), height: 10),
                            itemBuilder: (_, idx) {
                              final exp = _shiftExpenses[idx];
                              final reason = (exp['reason'] ?? '').toString();
                              final amt = ((exp['amount'] as num?) ?? 0).round();
                              final dt = DateTime.tryParse((exp['created_at'] ?? '').toString());
                              final timeStr = dt != null
                                  ? '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}'
                                  : '';
                              return Row(
                                children: [
                                  Container(
                                    width: 30,
                                    height: 30,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF59E0B).withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: const Icon(Icons.receipt_outlined, color: Color(0xFFF59E0B), size: 16),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(reason, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                                        if (timeStr.isNotEmpty)
                                          Text(timeStr, style: const TextStyle(color: Color(0xFF7E9489), fontSize: 11)),
                                      ],
                                    ),
                                  ),
                                  Text(
                                    '-${_formatMoney(amt)}',
                                    style: const TextStyle(color: Color(0xFFF59E0B), fontWeight: FontWeight.bold, fontSize: 13.5),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            );
        final summaryDock = Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: const Color(0xFF0A110E),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFF1D2C25)),
            ),
            child: Column(
              mainAxisSize: isNarrow ? MainAxisSize.min : MainAxisSize.max,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _t('Tushum tarkibi', 'Структура выручки'),
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                Text(
                  _isShiftOpen
                      ? _t(
                          'Kassir: ${widget.cashier.name} • Smena ochiq ($openedAtStr) • Jami cheklar: ${allSales.length} ta',
                          'Кассир: ${widget.cashier.name} • Открыта ($openedAtStr) • Чеков: ${allSales.length}',
                        )
                      : _t(
                          'Kassir: ${widget.cashier.name} • Smena holati: Kutish • Jami cheklar: ${allSales.length} ta',
                          'Кассир: ${widget.cashier.name} • Ожидание • Чеков: ${allSales.length}',
                        ),
                  style: const TextStyle(color: Color(0xFF7E9489), fontSize: 12, height: 1.4),
                ),
                const Divider(height: 28, color: Color(0xFF1D2C25)),
                _shiftInfoRow(_t('Stol o\'yinlari', 'Игры на столах'), _formatMoney(tableRevenue), Colors.white),
                const SizedBox(height: 12),
                _shiftInfoRow(_t('Bar savdolari', 'Продажи бара'), _formatMoney(barRevenue), Colors.white),
                const SizedBox(height: 12),
                _shiftInfoRow(_t('Boshlang\'ich kassa', 'Начальная касса'), _formatMoney(_openingCash), const Color(0xFF9FB2A8)),
                const Divider(height: 28, color: Color(0xFF1D2C25)),
                _shiftInfoRow(_t('Sof tushum', 'Чистая выручка'), _formatMoney(netRevenue), const Color(0xFF22C55E), bold: true),
                const SizedBox(height: 12),
                _shiftInfoRow(_t('Jami aylanma', 'Общий оборот'), _formatMoney(netRevenue + debtTotal), Colors.white, bold: true),
                if (isNarrow) const SizedBox(height: 20) else const Spacer(),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFEAF3EE),
                      side: const BorderSide(color: Color(0xFF263B32)),
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    icon: const Icon(Icons.print_outlined, size: 18),
                    label: Text(_t('X-hisobot (Chop etish)', 'X-отчёт (Печать)'), style: const TextStyle(fontWeight: FontWeight.w600)),
                    onPressed: () => _showZReportDialog(
                      cashTotal: cashTotal,
                      cardTotal: cardTotal,
                      debtTotal: debtTotal,
                      expensesTotal: expensesTotal,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFEF4444),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    icon: const Icon(Icons.lock_clock, size: 18),
                    label: Text(_t('Smenani yopish (Z-hisobot)', 'Закрыть смену (Z-отчёт)'), style: const TextStyle(fontWeight: FontWeight.bold)),
                    onPressed: () async {
                      if (SyncService.instance.isOnline.value && !ApiService.instance.isAuthenticated) {
                        await ApiService.instance.ensureAuthenticated();
                      }
                      if (SyncService.instance.isOnline.value && ApiService.instance.isAuthenticated) {
                        try {
                          await ApiService.instance.closeShift(actualCash: expectedCashInDrawer);
                        } catch (_) {}
                      } else {
                        await DatabaseService.instance.enqueueAction(
                          entityType: 'shift',
                          entityId: 'shift-close-${DateTime.now().millisecondsSinceEpoch}',
                          action: 'close',
                          payload: {'actual_cash': expectedCashInDrawer, 'closed_at': DateTime.now().toIso8601String()},
                        );
                      }
                      final expRows = await DatabaseService.instance.getShiftExpensesLocal();
                      final expTotalNow = expRows.fold<int>(0, (sum, e) => sum + ((e['amount'] as num?)?.toInt() ?? 0));
                      if (!mounted) return;
                      setState(() {
                        _isShiftOpen = false;
                        _shiftExpenses = expRows;
                      });
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(_t('Smena yopildi!', 'Смена закрыта!'))),
                      );
                      unawaited(_showZReportDialog(
                        cashTotal: cashTotal,
                        cardTotal: cardTotal,
                        debtTotal: debtTotal,
                        expensesTotal: expTotalNow,
                      ));
                    },
                  ),
                ),
              ],
            ),
          );
        if (isNarrow) {
          return SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                mainCanvas,
                const SizedBox(height: 16),
                summaryDock,
              ],
            ),
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: SingleChildScrollView(child: mainCanvas)),
            const SizedBox(width: 16),
            SizedBox(width: 340, child: summaryDock),
          ],
        );
      },
    );
  }

  Widget _shiftInfoRow(String label, String value, Color valueColor, {bool bold = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: TextStyle(color: const Color(0xFF9FB2A8), fontSize: bold ? 14 : 13, fontWeight: bold ? FontWeight.w600 : FontWeight.normal)),
        Text(value, style: TextStyle(color: valueColor, fontSize: bold ? 15 : 13.5, fontWeight: bold ? FontWeight.bold : FontWeight.w600)),
      ],
    );
  }

  Widget _buildArchiveView() {
    final tabs = [
      _t('O\'yinlar', 'Игры'),
      _t('Bar savdolari', 'Продажи бара'),
      _t('Qarz to\'lovlari', 'Оплаты долгов'),
    ];
    var archiveItems = switch (_archiveTab) {
      1 => [..._standaloneBarSales, ..._closedSessions.where((s) => s.barTotal > 0)],
      2 => [
        ..._debtPaymentRecords,
        ..._closedSessions.where((s) => s.paymentMethod == 'debt'),
        ..._standaloneBarSales.where((s) => s.paymentMethod == 'debt'),
      ],
      _ => _closedSessions,
    };
    if (_archivePayFilter.isNotEmpty) {
      archiveItems = archiveItems.where((s) => (s.paymentMethod ?? 'cash') == _archivePayFilter).toList();
    }
    if (_archiveSearch.isNotEmpty) {
      final q = _archiveSearch.toLowerCase();
      archiveItems = archiveItems.where((s) =>
        s.id.toLowerCase().contains(q) ||
        s.tableId.toLowerCase().contains(q) ||
        s.cashierId.toLowerCase().contains(q)
      ).toList();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          children: List.generate(tabs.length, (i) {
            return ChoiceChip(
              label: Text(tabs[i], style: const TextStyle(fontSize: 12)),
              selected: _archiveTab == i,
              selectedColor: const Color(0xFF22C55E).withValues(alpha: 0.25),
              onSelected: (_) => setState(() => _archiveTab = i),
            );
          }),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                onChanged: (v) => setState(() => _archiveSearch = v.trim()),
                style: const TextStyle(color: Colors.white, fontSize: 13),
                decoration: InputDecoration(
                  hintText: _t('Qidirish: stol, kassir, #ID...', 'Поиск: стол, кассир, #ID...'),
                  hintStyle: const TextStyle(color: Color(0xFF7E9489), fontSize: 13),
                  prefixIcon: const Icon(Icons.search, size: 18, color: Color(0xFF7E9489)),
                  isDense: true,
                  filled: true,
                  fillColor: const Color(0xFF0F1814),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFF1D2C25))),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFF1D2C25))),
                ),
              ),
            ),
            const SizedBox(width: 8),
            DropdownButton<String>(
              value: _archivePayFilter,
              dropdownColor: const Color(0xFF0E1814),
              style: const TextStyle(color: Colors.white, fontSize: 13),
              items: [
                DropdownMenuItem(value: '', child: Text(_t("Barcha to'lov", "Все"))),
                DropdownMenuItem(value: 'cash', child: Text(_t('Naqd', 'Нал'))),
                DropdownMenuItem(value: 'card', child: Text(_t('Karta', 'Карта'))),
                DropdownMenuItem(value: 'debt', child: Text(_t('Qarz', 'Долг'))),
              ],
              onChanged: (v) => setState(() => _archivePayFilter = v ?? ''),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Expanded(
          child: _isLoading && _closedSessions.isEmpty
              ? const Center(child: CircularProgressIndicator(color: Color(0xFF22C55E)))
              : archiveItems.isEmpty
              ? Center(
                  child: Text(_t('Hozircha yopilgan cheklar yo\'q', 'Пока закрытых чеков нет'), style: const TextStyle(color: Color(0xFF7E9489))),
                )
              : ListView.separated(
                  itemCount: archiveItems.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
        final s = archiveItems[i];
        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFF0F1814),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFF1D2C25)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Stol: ${s.tableId}', style: const TextStyle(fontWeight: FontWeight.bold)),
                  Text(
                    'Yopilgan: ${s.endedAt?.toLocal().toString().substring(0, 16) ?? ''}',
                    style: const TextStyle(color: Color(0xFF7E9489), fontSize: 12),
                  ),
                ],
              ),
              Row(
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        _formatMoney(s.grandTotal),
                        style: const TextStyle(color: Color(0xFF22C55E), fontWeight: FontWeight.bold),
                      ),
                      Text(
                        s.paymentMethod == 'card'
                            ? _t('Karta', 'Карта')
                            : s.paymentMethod == 'debt'
                                ? _t('Qarz', 'Долг')
                                : _t('Naqd', 'Нал'),
                        style: const TextStyle(color: Color(0xFF7E9489), fontSize: 12),
                      ),
                    ],
                  ),
                  const SizedBox(width: 12),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Color(0xFF1D2C25)),
                    ),
                    onPressed: () => _showSessionReceiptDialog(s),
                    child: const Text('Chek', style: TextStyle(color: Color(0xFFEEF4F1), fontSize: 12)),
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

class _StatCard extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String value;
  final String subtitle;

  const _StatCard({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.value,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF0F1814),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: const Color(0xFF1D2C25)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(color: Color(0xFF7E9489), fontSize: 11)),
                const SizedBox(height: 2),
                Text(value, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold), overflow: TextOverflow.ellipsis),
                Text(subtitle, style: const TextStyle(color: Color(0xFF7E9489), fontSize: 11)),
              ],
            ),
          ),
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: iconColor.withValues(alpha: 0.14),
              border: Border.all(color: iconColor.withValues(alpha: 0.3)),
            ),
            child: Icon(icon, color: iconColor, size: 18),
          ),
        ],
      ),
    );
  }
}


class _StepperBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _StepperBtn({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(
          color: const Color(0xFF182620),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color(0xFF263B32)),
        ),
        child: Icon(icon, size: 15, color: Colors.white),
      ),
    );
  }
}


class _PillBadge extends StatelessWidget {
  final String label;
  final Color dotColor;

  const _PillBadge({required this.label, required this.dotColor});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.circle, size: 6, color: dotColor),
          const SizedBox(width: 5),
          Text(label, style: const TextStyle(fontSize: 11, color: Color(0xFFEEF4F1))),
        ],
      ),
    );
  }
}


class _TableActionSheet extends StatefulWidget {
  final BilliardTable table;
  final TableSession session;
  final List<OrderItem> orders;
  final List<MenuItem> menu;
  final List<Map<String, dynamic>> debtors;
  final int debtLimit;
  final String Function(int) formatMoney;
  final Future<void> Function(MenuItem) onAddOrder;
  final Future<void> Function(String, int, DateTime) onCloseSession;
  final Future<void> Function(String name, String phone, int amount, String? notes)? onRecordDebt;
  final Future<void> Function()? onTransferTable;
  final Future<void> Function()? onOpenPartiya;
  final Future<void> Function(TableSession preview, List<OrderItem> orders)? onPreviewReceipt;

  const _TableActionSheet({
    required this.table,
    required this.session,
    required this.orders,
    required this.menu,
    this.debtors = const [],
    this.debtLimit = 0,
    required this.formatMoney,
    required this.onAddOrder,
    required this.onCloseSession,
    this.onRecordDebt,
    this.onTransferTable,
    this.onOpenPartiya,
    this.onPreviewReceipt,
  });

  @override
  State<_TableActionSheet> createState() => _TableActionSheetState();
}

class _TableActionSheetState extends State<_TableActionSheet> {
  late List<OrderItem> _orders;
  late final DateTime _closedAt = DateTime.now();
  String _paymentMethod = 'cash';
  int _discountPercent = 0;
  int _playerCount = 1;
  String? _selectedDebtorId;
  int _selectedDebtorCurrentDebt = 0;
  final TextEditingController _debtorNameCtrl = TextEditingController();
  final TextEditingController _debtorPhoneCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _orders = List.from(widget.orders);
  }

  @override
  Widget build(BuildContext context) {
    final rawTableSum = widget.session.calculateLiveTableAmount(_closedAt);
    final tableSum = ((rawTableSum * (100 - _discountPercent) / 100.0) / 100.0).round() * 100;
    final barSum = _orders.fold<int>(0, (s, o) => s + o.total);
    final total = tableSum + barSum;
    final elapsedSecs = _closedAt.difference(widget.session.startedAt).inSeconds;
    final minutes = elapsedSecs ~/ 60;
    final durationText = minutes == 0 && elapsedSecs > 0
        ? '$elapsedSecs son'
        : minutes < 60
            ? '$minutes daq'
            : (minutes % 60 == 0 ? '${minutes ~/ 60} soat' : '${minutes ~/ 60} soat ${minutes % 60} daq');

    return SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    '${widget.table.name} — Hisob-kitob',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (widget.onPreviewReceipt != null)
                  IconButton(
                    tooltip: "Chekni ko'rish",
                    icon: const Icon(Icons.receipt_long_outlined, size: 20, color: Color(0xFF38BDF8)),
                    onPressed: () async {
                      final preview = TableSession(
                        id: widget.session.id,
                        tableId: widget.session.tableId,
                        cashierId: widget.session.cashierId,
                        startedAt: widget.session.startedAt,
                        endedAt: _closedAt,
                        hourlyRate: widget.session.hourlyRate,
                        nightRate: widget.session.nightRate,
                        targetMinutes: widget.session.targetMinutes,
                        tableTotal: tableSum,
                        barTotal: barSum,
                        paymentMethod: _paymentMethod,
                        status: 'active',
                      );
                      await widget.onPreviewReceipt!(preview, _orders);
                    },
                  ),
                if (widget.onOpenPartiya != null)
                  IconButton(
                    tooltip: 'Partiyalar',
                    icon: const Icon(Icons.sports_baseball_outlined, size: 20, color: Color(0xFFF59E0B)),
                    onPressed: () async {
                      Navigator.pop(context);
                      await widget.onOpenPartiya!();
                    },
                  ),
                if (widget.onTransferTable != null)
                  IconButton(
                    tooltip: "Stolni ko'chirish",
                    icon: const Icon(Icons.swap_horiz, size: 20, color: Color(0xFF22C55E)),
                    onPressed: () async {
                      Navigator.pop(context);
                      await widget.onTransferTable!();
                    },
                  ),
                IconButton(
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF070B09),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFF1D2C25)),
            ),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('O\'yin vaqti:', style: TextStyle(color: Color(0xFF7E9489))),
                    Text(durationText, style: const TextStyle(fontWeight: FontWeight.w600)),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Stol haqi:', style: TextStyle(color: Color(0xFF7E9489))),
                    Text(widget.formatMoney(tableSum), style: const TextStyle(fontWeight: FontWeight.w600)),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Bar buyurtmalari:', style: TextStyle(color: Color(0xFF7E9489))),
                    Text(widget.formatMoney(barSum), style: const TextStyle(fontWeight: FontWeight.w600)),
                  ],
                ),
                const Divider(height: 20, color: Color(0xFF1D2C25)),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Jami to\'lov:', style: TextStyle(color: Color(0xFF22C55E), fontWeight: FontWeight.bold, fontSize: 16)),
                    Text(widget.formatMoney(total), style: const TextStyle(color: Color(0xFF22C55E), fontWeight: FontWeight.bold, fontSize: 16)),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text("O'yinchilarga bo'lish:", style: TextStyle(color: Color(0xFF7E9489), fontSize: 12)),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _StepperBtn(
                          icon: Icons.remove,
                          onTap: () => setState(() {
                            if (_playerCount > 1) _playerCount--;
                          }),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: Text('$_playerCount ta', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                        ),
                        _StepperBtn(
                          icon: Icons.add,
                          onTap: () => setState(() {
                            if (_playerCount < 10) _playerCount++;
                          }),
                        ),
                      ],
                    ),
                  ],
                ),
                if (_playerCount > 1) ...[
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Har bir o\'yinchiga ($_playerCount):', style: const TextStyle(color: Color(0xFFF59E0B), fontSize: 12, fontWeight: FontWeight.w600)),
                      Text(
                        widget.formatMoney(((total / _playerCount) / 100.0).round() * 100),
                        style: const TextStyle(color: Color(0xFFF59E0B), fontSize: 13, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          const Text('To\'lov turi', style: TextStyle(color: Color(0xFF7E9489), fontSize: 12)),
          const SizedBox(height: 6),
          DropdownButtonFormField<String>(
            initialValue: _paymentMethod,
            dropdownColor: const Color(0xFF0F1814),
            decoration: InputDecoration(
              filled: true,
              fillColor: const Color(0xFF070B09),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(color: Color(0xFF1D2C25)),
              ),
            ),
            items: const [
              DropdownMenuItem(value: 'cash', child: Text('Naqd pul')),
              DropdownMenuItem(value: 'card', child: Text('Plastik karta (Terminal)')),
              DropdownMenuItem(value: 'transfer', child: Text('Click / Payme o\'tkazma')),
              DropdownMenuItem(value: 'debt', child: Text('Qarzga yozish')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _paymentMethod = v);
            },
          ),
          if (_paymentMethod == 'debt') ...[
            if (widget.debtors.isNotEmpty) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String?>(
                value: _selectedDebtorId,
                dropdownColor: const Color(0xFF0F1814),
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  labelText: 'Mavjud qarzdordan tanlash',
                  filled: true,
                  fillColor: const Color(0xFF070B09),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: Color(0xFF1D2C25)),
                  ),
                ),
                items: [
                  const DropdownMenuItem<String?>(value: null, child: Text('+ Yangi qarzdor')),
                  for (final d in widget.debtors)
                    DropdownMenuItem<String?>(
                      value: d['id'].toString(),
                      child: Text('${d['name']} (${widget.formatMoney((d['amount'] as int?) ?? 0)})'),
                    ),
                ],
                onChanged: (val) {
                  setState(() {
                    _selectedDebtorId = val;
                    if (val == null) {
                      _debtorNameCtrl.clear();
                      _debtorPhoneCtrl.clear();
                      _selectedDebtorCurrentDebt = 0;
                    } else {
                      final found = widget.debtors.firstWhere((d) => d['id'].toString() == val);
                      _debtorNameCtrl.text = (found['name'] ?? '').toString();
                      _debtorPhoneCtrl.text = (found['phone'] ?? '').toString();
                      _selectedDebtorCurrentDebt = (found['amount'] as int?) ?? 0;
                    }
                  });
                },
              ),
            ],
            const SizedBox(height: 10),
            TextField(
              controller: _debtorNameCtrl,
              decoration: InputDecoration(
                labelText: 'Qarzdor mijoz ismi',
                filled: true,
                fillColor: const Color(0xFF070B09),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(color: Color(0xFF1D2C25)),
                ),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _debtorPhoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(
                labelText: 'Telefon raqami (+998...)',
                filled: true,
                fillColor: const Color(0xFF070B09),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(color: Color(0xFF1D2C25)),
                ),
              ),
            ),
            if (widget.debtLimit > 0 && (_selectedDebtorCurrentDebt + total) > widget.debtLimit) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFEF4444).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFEF4444)),
                ),
                child: Text(
                  'Diqqat! Qarz limiti (${widget.formatMoney(widget.debtLimit)}) dan oshib ketdi. Jami qarz: ${widget.formatMoney(_selectedDebtorCurrentDebt + total)}',
                  style: const TextStyle(color: Color(0xFFFCA5A5), fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ],
          const SizedBox(height: 18),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFEF4444),
                  side: const BorderSide(color: Color(0xFFEF4444)),
                ),
                onPressed: () async {
                  await widget.onCloseSession('cancel', 0, _closedAt);
                  if (context.mounted) Navigator.pop(context);
                },
                child: const Text('O\'yinni bekor qilish', style: TextStyle(fontSize: 12)),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Orqaga', style: TextStyle(color: Color(0xFF7E9489))),
                  ),
                  const SizedBox(width: 8),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFEF4444),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: () async {
                  if (_paymentMethod == 'debt') {
                    if (_debtorNameCtrl.text.trim().isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Qarzdor ismini kiriting yoki ro‘yxatdan tanlang')),
                      );
                      return;
                    }
                    if (widget.onRecordDebt != null) {
                      await widget.onRecordDebt!(
                        _debtorNameCtrl.text.trim(),
                        _debtorPhoneCtrl.text.trim(),
                        total,
                        '${widget.table.name} o\'yin hisobi',
                      );
                    }
                  }
                  await widget.onCloseSession(_paymentMethod, _discountPercent, _closedAt);
                  if (context.mounted) Navigator.pop(context);
                },
                child: const Text('Yakunlash', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
                ],
              ),
            ],
          ),
        ],
      ),
      ),
    );
  }
}

class _CachedPosImage extends StatefulWidget {
  final String url;
  final Widget fallback;

  const _CachedPosImage({required this.url, required this.fallback});

  @override
  State<_CachedPosImage> createState() => _CachedPosImageState();
}

class _CachedPosImageState extends State<_CachedPosImage> {
  static final Map<String, File> _memCache = {};
  static Directory? _cacheDir;
  static final HttpClient _sharedClient = HttpClient()
    ..connectionTimeout = const Duration(seconds: 6);
  File? _cachedFile;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant _CachedPosImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) _resolve();
  }

  Future<void> _resolve() async {
    final mem = _memCache[widget.url];
    if (mem != null && await mem.exists()) {
      if (mounted) setState(() => _cachedFile = mem);
      return;
    }
    try {
      var cacheDir = _cacheDir;
      if (cacheDir == null) {
        final dir = await getApplicationSupportDirectory();
        cacheDir = Directory('${dir.path}${Platform.pathSeparator}img_cache');
        if (!await cacheDir.exists()) await cacheDir.create(recursive: true);
        _cacheDir = cacheDir;
      }
      final key = widget.url.hashCode.toUnsigned(32).toRadixString(16);
      final file = File('${cacheDir.path}${Platform.pathSeparator}$key.img');
      if (await file.exists() && await file.length() > 0) {
        _memCache[widget.url] = file;
        if (mounted) setState(() => _cachedFile = file);
        return;
      }
      if (!SyncService.instance.isOnline.value) return;
      final req = await _sharedClient.getUrl(Uri.parse(widget.url));
      final res = await req.close().timeout(const Duration(seconds: 8));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final bytes = await res.fold<List<int>>(<int>[], (a, b) => a..addAll(b));
        if (bytes.isNotEmpty) {
          await file.writeAsBytes(bytes, flush: true);
          _memCache[widget.url] = file;
          if (mounted) setState(() => _cachedFile = file);
        }
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final f = _cachedFile;
    if (f != null) {
      return Image.file(
        f,
        fit: BoxFit.cover,
        cacheWidth: 400,
        errorBuilder: (_, __, ___) => widget.fallback,
      );
    }
    if (!SyncService.instance.isOnline.value) {
      return widget.fallback;
    }
    return Image.network(
      widget.url,
      fit: BoxFit.cover,
      cacheWidth: 400,
      errorBuilder: (_, __, ___) => widget.fallback,
    );
  }
}
