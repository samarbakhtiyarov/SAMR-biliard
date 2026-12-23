import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../models/models.dart';
import '../services/api_service.dart';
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
  final Map<String, int> _barCart = {};
  String _barPaymentMethod = 'Naqd';
  String? _selectedBarCategory;
  String _barSearch = '';
  String _debtorSearch = '';
  int _archiveTab = 0;
  final List<Map<String, String>> _barCategories = [];
  final List<Map<String, String>> _reservations = [];
  final List<Map<String, dynamic>> _debtors = [];
  int _todayRevenue = 0;
  DateTime _now = DateTime.now();
  final ValueNotifier<DateTime> _nowNotifier = ValueNotifier<DateTime>(DateTime.now());
  Timer? _ticker;
  Timer? _refreshTimer;
  int _selectedNav = 0;
  bool _isLoading = false;
  late String _lang = widget.lang;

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
    _loadData();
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
    _refreshTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted && _selectedNav == 0 && SyncService.instance.isOnline.value) {
        _loadData();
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
    super.dispose();
  }

  Future<void> _loadData() async {
    if (_isLoading) return;
    _isLoading = true;
    try {
      final tables = await DatabaseService.instance.getTables();
    final menu = await DatabaseService.instance.getMenuItems();
    final sessions = await DatabaseService.instance.getActiveSessionsByTable();
    final closed = await DatabaseService.instance.getClosedSessions();
    final revenue = await DatabaseService.instance.getTodayRevenue();
    if (SyncService.instance.isOnline.value && ApiService.instance.isAuthenticated) {
      try {
        await SyncService.instance.syncNow();
        final results = await Future.wait([
          ApiService.instance.fetchTables(),
          if (_selectedNav == 1) ApiService.instance.fetchBarCategories() else Future.value(<dynamic>[]),
          if (_selectedNav == 2) ApiService.instance.fetchReservations() else Future.value(<dynamic>[]),
          if (_selectedNav == 3) ApiService.instance.fetchDebtors() else Future.value(<dynamic>[]),
          if (_selectedNav == 4) ApiService.instance.fetchArchiveSessions() else Future.value(<dynamic>[]),
        ]);
        final tablesJson = results[0];
        final closedIds = await DatabaseService.instance.getClosedSessionIds();
        for (final t in tablesJson) {
          final m = t as Map<String, dynamic>;
          final tId = m['id'].toString();
          final active = m['active_session'] as Map<String, dynamic>?;
          if (active != null && !closedIds.contains(active['id'].toString())) {
            sessions[tId] = TableSession(
              id: active['id'].toString(),
              tableId: tId,
              cashierId: widget.cashier.id,
              startedAt: DateTime.parse(active['started_at'] as String),
              hourlyRate: ((m['tariff']?['day_rate'] as num?) ?? 50000).round(),
              barTotal: ((active['bar_amount'] as num?) ?? 0).round(),
              status: 'active',
            );
          } else {
            sessions.remove(tId);
          }
        }
        if (_selectedNav == 1) {
          _barCategories
            ..clear()
            ..addAll(results[1].map((c) {
              final m = c as Map<String, dynamic>;
              return {
                'name': (m['name'] as String?) ?? 'Kategoriya',
                'image_url': (m['image_url'] as String?) ?? '',
              };
            }));
        }
        if (_selectedNav == 2) {
          await DatabaseService.instance.syncReservationsFromServer(results[2]);
          _reservations
            ..clear()
            ..addAll(results[2].map((r) {
              final m = r as Map<String, dynamic>;
              return {
                'id': m['id']?.toString() ?? '',
                'name': '${m['customer_name'] ?? ''} (${m['customer_phone'] ?? ''})',
                'time': (m['reserved_for'] as String?) ?? '',
              };
            }));
        }
        if (_selectedNav == 3) {
          await DatabaseService.instance.syncDebtorsFromServer(results[3]);
          _debtors
            ..clear()
            ..addAll(results[3].map((d) {
              final m = d as Map<String, dynamic>;
              return {
                'id': m['id']?.toString() ?? '',
                'name': (m['customer_name'] as String?) ?? 'Qarzdor',
                'amount': ((m['remaining_amount'] as num?) ?? 0).round(),
              };
            }));
        }
        if (_selectedNav == 4) {
          closed.clear();
          closed.addAll(results[4].map((a) {
            final m = a as Map<String, dynamic>;
            return TableSession(
              id: m['id'].toString(),
              tableId: (m['table_name'] as String?) ?? m['table_id'].toString(),
              cashierId: (m['cashier_name'] as String?) ?? '',
              startedAt: DateTime.parse(m['started_at'] as String),
              endedAt: m['ended_at'] != null ? DateTime.parse(m['ended_at'] as String) : null,
              hourlyRate: 0,
              tableTotal: ((m['table_amount'] as num?) ?? 0).round(),
              barTotal: ((m['bar_amount'] as num?) ?? 0).round(),
              paymentMethod: m['payment_method'] as String?,
              status: 'closed',
            );
          }));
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
    await SyncService.instance.refreshPendingCount();
    if (!mounted) return;
    setState(() {
      _tables = tables;
      _menu = menu;
      _activeSessions = sessions;
      _closedSessions = closed;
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

  Future<void> _onTableTap(BilliardTable table) async {
    final active = _activeSessions[table.id];
    if (active == null) {
      final tempSession = TableSession(
        id: 'temp-${DateTime.now().millisecondsSinceEpoch}',
        tableId: table.id,
        cashierId: widget.cashier.id,
        startedAt: DateTime.now(),
        hourlyRate: table.currentRate,
        status: 'active',
      );
      setState(() => _activeSessions[table.id] = tempSession);
      unawaited(
        DatabaseService.instance
            .startSession(table: table, cashier: widget.cashier)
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
          width: 480,
          child: _TableActionSheet(
            table: table,
            session: active,
            orders: orders,
            menu: _menu,
            formatMoney: _formatMoney,
            onAddOrder: (item) async {
              await DatabaseService.instance.addOrderItem(
                sessionId: active.id,
                item: item,
              );
              await _loadData();
            },
            onCloseSession: (method, discountPercent) async {
              setState(() => _activeSessions.remove(table.id));
              unawaited(
                DatabaseService.instance
                    .closeSession(
                      session: active,
                      paymentMethod: method,
                      discountPercent: discountPercent,
                    )
                    .then((_) => SyncService.instance.syncNow()),
              );
            },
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
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'SAMR Biliard',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                    ),
                    Text(
                      'Offline Kassir',
                      style: TextStyle(color: Color(0xFF7E9489), fontSize: 11),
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
      drawer: isWide ? null : Drawer(child: _buildSidebar()),
      body: Container(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(-0.6, -0.7),
            radius: 1.5,
            colors: [
              Color(0xFF0D2618),
              Color(0xFF070B09),
            ],
          ),
        ),
        child: Row(
        children: [
          if (isWide) _buildSidebar(),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(20),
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
                            1 => _t('Bar (Alohida savdo)', 'Бар (Отдельная продажа)'),
                            2 => _t('Bronlar', 'Брони'),
                            3 => _t('Qarzdorlar', 'Должники'),
                            4 => _t('Arxiv (Cheklar tarixi)', 'Архив (История чеков)'),
                            5 => _t('Kassa smenasi', 'Смена кассы'),
                            _ => _t('Stollar', 'Столы'),
                          },
                          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                        ),
                      ),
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
                  else ...[
                    // 4 Stats Cards
                  Builder(
                    builder: (_) {
                      final cashTotal = _closedSessions
                          .where((s) => s.paymentMethod != 'card')
                          .fold<int>(0, (sum, s) => sum + s.grandTotal);
                      final cardTotal = _closedSessions
                          .where((s) => s.paymentMethod == 'card')
                          .fold<int>(0, (sum, s) => sum + s.grandTotal);
                      final debtTotal = _debtors.fold<int>(
                        0,
                        (sum, d) => sum + (d['amount'] as int),
                      );
                      return Row(
                        children: [
                          Expanded(
                            child: _StatCard(
                              icon: Icons.table_restaurant_outlined,
                              iconColor: const Color(0xFF10B981),
                              title: _t('Band stollar', 'Занятые столы'),
                              value: '$busyCount / $totalCount',
                              subtitle: _t('${totalCount - busyCount} ta bo\'sh', '${totalCount - busyCount} свободно'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _StatCard(
                              icon: Icons.account_balance_wallet_outlined,
                              iconColor: const Color(0xFFF59E0B),
                              title: _t('Smena tushumi', 'Выручка смены'),
                              value: '${_numFormat.format(_todayRevenue)} so\'m',
                              subtitle: _t('Bugungi tushum', 'За сегодня'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _StatCard(
                              icon: Icons.pie_chart_outline,
                              iconColor: const Color(0xFF38BDF8),
                              title: _t('Naqd / Karta', 'Наличные / Карта'),
                              value: '${_numFormat.format(cashTotal)} / ${_numFormat.format(cardTotal)}',
                              subtitle: _t('To\'lovlar nisbati', 'Оплаты'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _StatCard(
                              icon: Icons.error_outline,
                              iconColor: const Color(0xFFEF4444),
                              title: _t('Qarzdorlik', 'Долги'),
                              value: _numFormat.format(debtTotal),
                              subtitle: _t('${_debtors.length} ta qarzdor', '${_debtors.length} должников'),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 20),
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
                            : constraints.maxWidth > 600
                                ? 2
                                : 1;
                        return GridView.builder(
                          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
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

                            return Container(
                              decoration: BoxDecoration(
                                color: const Color(0xFF0F1814),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: isBusy
                                      ? const Color(0xFF10B981).withValues(alpha: 0.7)
                                      : const Color(0xFF1D2C25),
                                  width: isBusy ? 1.5 : 1,
                                ),
                                boxShadow: isBusy
                                    ? [
                                        BoxShadow(
                                          color: const Color(0xFF10B981).withValues(alpha: 0.12),
                                          blurRadius: 14,
                                        ),
                                      ]
                                    : null,
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  // Top photo banner
                                  SizedBox(
                                    height: 112,
                                    width: double.infinity,
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        Image.asset(
                                          isBusy
                                              ? 'assets/images/table_on.jpg'
                                              : 'assets/images/table_off.jpg',
                                          fit: BoxFit.cover,
                                        ),
                                        Container(
                                          decoration: BoxDecoration(
                                            gradient: LinearGradient(
                                              begin: Alignment.topCenter,
                                              end: Alignment.bottomCenter,
                                              colors: [
                                                Colors.transparent,
                                                const Color(0xFF0F1814).withValues(alpha: isBusy ? 0.35 : 0.75),
                                              ],
                                            ),
                                          ),
                                        ),
                                        Positioned(
                                          top: 8,
                                          left: 10,
                                          right: 10,
                                          child: Row(
                                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                            children: [
                                              _PillBadge(
                                                label: isBusy ? _t('Chiroq yoniq', 'Свет включен') : _t('Chiroq o\'chiq', 'Свет выключен'),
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
                                  Expanded(
                                    child: Padding(
                                      padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          Row(
                                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                            children: [
                                              Text(
                                                table.name,
                                                style: const TextStyle(
                                                  fontSize: 16,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFF15211C),
                                                  borderRadius: BorderRadius.circular(6),
                                                  border: Border.all(color: const Color(0xFF1D2C25)),
                                                ),
                                                child: Text(
                                                  _formatTableType(table.type),
                                                  style: const TextStyle(color: Color(0xFF7E9489), fontSize: 11),
                                                ),
                                              ),
                                            ],
                                          ),
                                          // Timer box
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF15211C),
                                              borderRadius: BorderRadius.circular(10),
                                              border: Border.all(color: const Color(0xFF1D2C25)),
                                            ),
                                            child: Row(
                                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                              children: [
                                                Text(
                                                  _formatDuration(elapsed),
                                                  style: const TextStyle(
                                                    fontSize: 20,
                                                    fontWeight: FontWeight.bold,
                                                    fontFeatures: [FontFeature.tabularFigures()],
                                                  ),
                                                ),
                                                Text(
                                                  _formatMoney(totalSum),
                                                  style: TextStyle(
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.w600,
                                                    color: isBusy ? const Color(0xFFF59E0B) : const Color(0xFF7E9489),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          Row(
                                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                            children: [
                                              Text(
                                                isBusy ? _t('O\'yin davom etmoqda', 'Идет игра') : _t('Boshlashga tayyor', 'Готов к игре'),
                                                style: const TextStyle(color: Color(0xFF7E9489), fontSize: 11),
                                              ),
                                              Text(
                                                '${_numFormat.format(table.hourlyRate)}/soat',
                                                style: const TextStyle(color: Color(0xFF7E9489), fontSize: 11),
                                              ),
                                            ],
                                          ),
                                          if (isBusy)
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: OutlinedButton.icon(
                                                    style: OutlinedButton.styleFrom(
                                                      padding: const EdgeInsets.symmetric(vertical: 8),
                                                      side: const BorderSide(color: Color(0xFF1D2C25)),
                                                    ),
                                                    onPressed: () => _openTableBarDialog(table, session),
                                                    icon: const Icon(Icons.local_bar_outlined, size: 14, color: Color(0xFF10B981)),
                                                    label: Text(_t('Bar', 'Бар'), style: const TextStyle(fontSize: 12, color: Color(0xFFEEF4F1))),
                                                  ),
                                                ),
                                                const SizedBox(width: 6),
                                                Expanded(
                                                  child: OutlinedButton.icon(
                                                    style: OutlinedButton.styleFrom(
                                                      padding: const EdgeInsets.symmetric(vertical: 8),
                                                      side: const BorderSide(color: Color(0xFF1D2C25)),
                                                    ),
                                                    onPressed: () async {
                                                      final freeTables = _tables.where((t) => !_activeSessions.containsKey(t.id)).toList();
                                                      if (freeTables.isEmpty) return;
                                                      final target = await showDialog<BilliardTable>(
                                                        context: context,
                                                        builder: (ctx) => SimpleDialog(
                                                          backgroundColor: const Color(0xFF0F1814),
                                                          title: Text('${table.name} -> Ko\'chirish'),
                                                          children: freeTables.map((t) => SimpleDialogOption(
                                                            onPressed: () => Navigator.pop(ctx, t),
                                                            child: Text('${t.name} (${_numFormat.format(t.currentRate)}/soat)'),
                                                          )).toList(),
                                                        ),
                                                      );
                                                      if (target != null) {
                                                        await DatabaseService.instance.transferSession(
                                                          session: session,
                                                          targetTable: target,
                                                        );
                                                        unawaited(SyncService.instance.syncNow());
                                                        await _loadData();
                                                      }
                                                    },
                                                    icon: const Icon(Icons.swap_horiz, size: 14, color: Color(0xFFEEF4F1)),
                                                    label: Text(_t('Ko\'chirish', 'Перенос'), style: const TextStyle(fontSize: 11, color: Color(0xFFEEF4F1))),
                                                  ),
                                                ),
                                                const SizedBox(width: 6),
                                                Expanded(
                                                  child: ElevatedButton.icon(
                                                    style: ElevatedButton.styleFrom(
                                                      backgroundColor: const Color(0xFFE53935),
                                                      foregroundColor: Colors.white,
                                                      padding: const EdgeInsets.symmetric(vertical: 8),
                                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                                    ),
                                                    onPressed: () => _onTableTap(table),
                                                    icon: const Icon(Icons.stop_circle_outlined, size: 14),
                                                    label: Text(_t('Yopish', 'Закрыть'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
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
                                                          onTap: () => _onTableTap(table),
                                                          child: Container(
                                                            padding: const EdgeInsets.symmetric(vertical: 5),
                                                            decoration: BoxDecoration(
                                                              color: const Color(0xFF10B981),
                                                              borderRadius: BorderRadius.circular(7),
                                                            ),
                                                            alignment: Alignment.center,
                                                            child: Text(_t('Ochiq vaqt', 'Открытое'), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.black)),
                                                          ),
                                                        ),
                                                      ),
                                                      Expanded(
                                                        child: InkWell(
                                                          onTap: () => _onTableTap(table),
                                                          child: Container(
                                                            padding: const EdgeInsets.symmetric(vertical: 5),
                                                            alignment: Alignment.center,
                                                            child: Text(_t('60 daq', '60 мин'), style: const TextStyle(fontSize: 11, color: Color(0xFF7E9489))),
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
                );
              }
              final tId = int.tryParse(table.id);
              final itemId = int.tryParse(item.id);
              if (tId != null && itemId != null && SyncService.instance.isOnline.value && ApiService.instance.isAuthenticated) {
                unawaited(
                  ApiService.instance
                      .addTableBarOrder(tableId: tId, barItemId: itemId, quantity: entry.value)
                      .catchError((_) {}),
                );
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

          return Dialog(
            backgroundColor: const Color(0xFF0F1814),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: const BorderSide(color: Color(0xFF1D2C25)),
            ),
            child: SizedBox(
              width: 820,
              height: 520,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '${table.name} — ${_t('Bar buyurtmasi', 'Заказ бара')}',
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close, size: 20),
                          onPressed: tryClose,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Left 60% — Catalog
                          Expanded(
                            flex: 3,
                            child: Column(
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
                                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: 2,
                                      mainAxisSpacing: 8,
                                      crossAxisSpacing: 8,
                                      childAspectRatio: 2.1,
                                    ),
                                    itemCount: filtered.length,
                                    itemBuilder: (_, i) {
                                      final item = filtered[i];
                                      final q = draftCart[item.id] ?? 0;
                                      return InkWell(
                                        borderRadius: BorderRadius.circular(12),
                                        onTap: () => setModalState(() => draftCart[item.id] = q + 1),
                                        child: Container(
                                          padding: const EdgeInsets.all(10),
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
                                                    Text(_formatMoney(item.price), style: const TextStyle(color: Color(0xFF22C55E), fontSize: 12)),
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
                            ),
                          ),
                          const SizedBox(width: 16),
                          // Right 40% — Cart & CTA
                          Expanded(
                            flex: 2,
                            child: Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: const Color(0xFF070B09),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: const Color(0xFF1D2C25)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (existingOrders.isNotEmpty) ...[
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
                                  Text(
                                    _t('Tanlangan mahsulotlar', 'Выбранные товары'),
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                                  ),
                                  const Divider(height: 16, color: Color(0xFF1D2C25)),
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
                                  const Divider(height: 16, color: Color(0xFF1D2C25)),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(_t('Jami bar:', 'Итого бар:'), style: const TextStyle(fontWeight: FontWeight.bold)),
                                      Text(
                                        _formatMoney(draftTotal),
                                        style: const TextStyle(color: Color(0xFF22C55E), fontWeight: FontWeight.bold, fontSize: 18),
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
                            ),
                          ),
                        ],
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
          m.name.toLowerCase().contains(_barSearch.toLowerCase());
      return matchCat && matchSearch;
    }).toList();

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          flex: 65,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 46,
                child: TextField(
                  onChanged: (v) => setState(() => _barSearch = v.trim()),
                  decoration: InputDecoration(
                    hintText: _t('Mahsulot qidirish...', 'Поиск товара...'),
                    hintStyle: const TextStyle(color: Color(0xFF8FA399), fontSize: 13),
                    prefixIcon: const Icon(Icons.search, color: Color(0xFF8FA399), size: 20),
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
                    final imgUrl = isAll ? '' : (categories[idx - 1]['image_url'] ?? '');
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
                                    ? Image.network(
                                        imgUrl.startsWith('http') ? imgUrl : '${ApiService.baseUrl}$imgUrl',
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, __, ___) => Image.asset('assets/images/billiard-table.jpg', fit: BoxFit.cover),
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
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: 1.55,
                  ),
                  itemCount: filteredItems.length,
                  itemBuilder: (_, i) {
                    final item = filteredItems[i];
                    final qty = _barCart[item.id] ?? 0;
                    return InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => setState(() => _barCart[item.id] = qty + 1),
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFF111C17),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: qty > 0 ? const Color(0xFF10B981) : const Color(0xFF1E2E26),
                          ),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: item.imageUrl.isNotEmpty
                                      ? Image.network(
                                          item.imageUrl.startsWith('http')
                                              ? item.imageUrl
                                              : '${ApiService.baseUrl}${item.imageUrl}',
                                          width: 34,
                                          height: 34,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, __, ___) => const Icon(Icons.local_bar, color: Color(0xFF10B981), size: 28),
                                        )
                                      : const Icon(Icons.local_bar, color: Color(0xFF10B981), size: 28),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.name,
                                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Colors.white),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      Text(
                                        _t('Mavjud', 'В наличии'),
                                        style: const TextStyle(color: Color(0xFF8FA399), fontSize: 11),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  _formatMoney(item.price),
                                  style: const TextStyle(color: Color(0xFF22C55E), fontWeight: FontWeight.bold, fontSize: 14),
                                ),
                                Container(
                                  width: 28,
                                  height: 28,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF10B981),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: const Icon(Icons.add, color: Color(0xFF05140D), size: 18),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          flex: 35,
          child: Container(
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
                      onPressed: _barCart.isEmpty ? null : () => setState(() => _barCart.clear()),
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
                                      onTap: () => setState(() {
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
                                      onTap: () => setState(() => _barCart[m.id] = q + 1),
                                    ),
                                    const Spacer(),
                                    Text(_formatMoney(m.price * q), style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
                                    const SizedBox(width: 6),
                                    IconButton(
                                      icon: const Icon(Icons.delete_outline, size: 18, color: Color(0xFFEF4444)),
                                      onPressed: () => setState(() => _barCart.remove(m.id)),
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
                    Text(_formatMoney(cartTotal), style: const TextStyle(color: Color(0xFF22C55E), fontWeight: FontWeight.bold, fontSize: 20)),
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
                      onTap: () => setState(() => _barPaymentMethod = m),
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
                      '${_t('Sotish', 'Продать')} — ${_formatMoney(cartTotal)}',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                    ),
                    onPressed: cartTotal == 0
                        ? null
                        : () async {
                            final items = _barCart.entries
                                .map((e) => {'bar_item_id': int.tryParse(e.key) ?? 0, 'quantity': e.value})
                                .where((e) => (e['bar_item_id'] as int) > 0)
                                .toList();
                            final method = switch (_barPaymentMethod) {
                              'Karta' => 'card',
                              'Click / Payme' => 'click',
                              'Qarzga' => 'debt',
                              _ => 'cash',
                            };
                            if (SyncService.instance.isOnline.value && ApiService.instance.isAuthenticated) {
                              if (method == 'debt') {
                                final nCtrl = TextEditingController();
                                final pCtrl = TextEditingController();
                                final ok = await showDialog<bool>(
                                  context: context,
                                  builder: (c) => AlertDialog(
                                    backgroundColor: const Color(0xFF0F1814),
                                    title: Text(_t('Qarzdor ma\'lumoti', 'Данные должника')),
                                    content: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        TextField(controller: nCtrl, decoration: InputDecoration(labelText: _t('Ismi', 'Имя'))),
                                        TextField(controller: pCtrl, decoration: InputDecoration(labelText: _t('Telefon', 'Телефон'))),
                                      ],
                                    ),
                                    actions: [
                                      TextButton(onPressed: () => Navigator.pop(c, false), child: Text(_t('Bekor', 'Отмена'))),
                                      ElevatedButton(onPressed: () => Navigator.pop(c, true), child: Text(_t('Saqlash', 'Сохранить'))),
                                    ],
                                  ),
                                );
                                if (ok != true || nCtrl.text.trim().isEmpty) return;
                                unawaited(ApiService.instance.createDebtor(customerName: nCtrl.text.trim(), customerPhone: pCtrl.text.trim(), amount: cartTotal).catchError((_) {}));
                              }
                              try {
                                await ApiService.instance.sellBarItems(
                                  items: items,
                                  paymentMethod: method,
                                );
                              } catch (_) {}
                            } else {
                              await DatabaseService.instance.enqueueAction(
                                entityType: 'bar_sell',
                                entityId: 'bar-${DateTime.now().millisecondsSinceEpoch}',
                                action: 'sell',
                                payload: {'items': items, 'payment_method': method},
                              );
                            }
                            if (!mounted) return;
                            setState(() => _barCart.clear());
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('Bar savdosi ($_barPaymentMethod): ${_formatMoney(cartTotal)}')),
                            );
                          },
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBarPosViewOld() {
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
    final filteredItems = _menu.where((m) {
      if (_barSearch.isNotEmpty) {
        return m.name.toLowerCase().contains(_barSearch.toLowerCase());
      }
      if (_selectedBarCategory != null) {
        return m.category == _selectedBarCategory;
      }
      return false;
    }).toList();

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 2,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                onChanged: (v) => setState(() => _barSearch = v.trim()),
                decoration: InputDecoration(
                  hintText: _t('Mahsulot qidirish...', 'Поиск товара...'),
                  prefixIcon: const Icon(Icons.search, color: Color(0xFF7E9489)),
                  filled: true,
                  fillColor: const Color(0xFF0F1814),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: Color(0xFF1D2C25)),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              if (_selectedBarCategory != null && _barSearch.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Row(
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => setState(() => _selectedBarCategory = null),
                        icon: const Icon(Icons.arrow_back, size: 16),
                        label: const Text('Orqaga'),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        _selectedBarCategory!,
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                )
              else if (_barSearch.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    _t('Kategoriyalar', 'Категории'),
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
              Expanded(
                child: (_selectedBarCategory == null && _barSearch.isEmpty)
                    ? GridView.builder(
                        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 280,
                          mainAxisSpacing: 12,
                          crossAxisSpacing: 12,
                          childAspectRatio: 1.5,
                        ),
                        itemCount: categories.length,
                        itemBuilder: (_, i) {
                          final catMap = categories[i];
                          final cat = catMap['name'] ?? '';
                          final imgUrl = catMap['image_url'] ?? '';
                          final count = _menu.where((m) => m.category == cat).length;
                          return InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () => setState(() => _selectedBarCategory = cat),
                            child: Container(
                              decoration: BoxDecoration(
                                color: const Color(0xFF0F1814),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: const Color(0xFF1D2C25)),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  SizedBox(
                                    height: 85,
                                    width: double.infinity,
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        if (imgUrl.isNotEmpty)
                                          Image.network(
                                            imgUrl.startsWith('http')
                                                ? imgUrl
                                                : '${ApiService.baseUrl}$imgUrl',
                                            fit: BoxFit.cover,
                                            errorBuilder: (_, __, ___) => Image.asset(
                                              'assets/images/billiard-table.jpg',
                                              fit: BoxFit.cover,
                                            ),
                                          )
                                        else
                                          Image.asset(
                                            'assets/images/billiard-table.jpg',
                                            fit: BoxFit.cover,
                                          ),
                                        Container(
                                          decoration: BoxDecoration(
                                            gradient: LinearGradient(
                                              begin: Alignment.topCenter,
                                              end: Alignment.bottomCenter,
                                              colors: [
                                                Colors.black.withValues(alpha: 0.25),
                                                const Color(0xFF0F1814),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(cat, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                                        const SizedBox(height: 2),
                                        Text('$count ta mahsulot', style: const TextStyle(color: Color(0xFF7E9489), fontSize: 12)),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      )
                    : GridView.builder(
                        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 220,
                          mainAxisSpacing: 12,
                          crossAxisSpacing: 12,
                          childAspectRatio: 1.35,
                        ),
                        itemCount: filteredItems.length,
                        itemBuilder: (_, i) {
                          final item = filteredItems[i];
                          final qty = _barCart[item.id] ?? 0;
                          return InkWell(
                            borderRadius: BorderRadius.circular(13),
                            onTap: () => setState(() => _barCart[item.id] = qty + 1),
                            child: Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: const Color(0xFF0F1814),
                                borderRadius: BorderRadius.circular(13),
                                border: Border.all(
                                  color: qty > 0 ? const Color(0xFF22C55E) : const Color(0xFF1D2C25),
                                ),
                              ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Row(
                                      children: [
                                        if (item.imageUrl.isNotEmpty)
                                          ClipRRect(
                                            borderRadius: BorderRadius.circular(8),
                                            child: Image.network(
                                              item.imageUrl.startsWith('http')
                                                  ? item.imageUrl
                                                  : '${ApiService.baseUrl}${item.imageUrl}',
                                              width: 36,
                                              height: 36,
                                              fit: BoxFit.cover,
                                              errorBuilder: (_, __, ___) => const Icon(Icons.local_bar, color: Color(0xFF22C55E), size: 28),
                                            ),
                                          )
                                        else
                                          const Icon(Icons.local_bar, color: Color(0xFF22C55E), size: 28),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Text(item.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15), overflow: TextOverflow.ellipsis),
                                        ),
                                      ],
                                    ),
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(_formatMoney(item.price), style: const TextStyle(color: Color(0xFF22C55E), fontSize: 13)),
                                        if (qty > 0)
                                          CircleAvatar(
                                            radius: 11,
                                            backgroundColor: const Color(0xFF22C55E),
                                            child: Text('$qty', style: const TextStyle(fontSize: 11, color: Colors.black, fontWeight: FontWeight.bold)),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 16),
        Container(
          width: 300,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFF0F1814),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFF1D2C25)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_t('Savat', 'Корзина'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
              const Divider(height: 20),
              Expanded(
                child: _barCart.isEmpty
                    ? Center(child: Text(_t('Mahsulot tanlang', 'Выберите товар'), style: const TextStyle(color: Color(0xFF7E9489))))
                    : ListView(
                        children: _menu.where((m) => (_barCart[m.id] ?? 0) > 0).map((m) {
                          final q = _barCart[m.id]!;
                          return ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(m.name),
                            subtitle: Text('${_formatMoney(m.price)} x $q'),
                            trailing: IconButton(
                              icon: const Icon(Icons.remove_circle_outline, size: 18),
                              onPressed: () => setState(() {
                                if (q <= 1) {
                                  _barCart.remove(m.id);
                                } else {
                                  _barCart[m.id] = q - 1;
                                }
                              }),
                            ),
                          );
                        }).toList(),
                      ),
              ),
              const Divider(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(_t('Jami:', 'Итого:'), style: const TextStyle(fontWeight: FontWeight.bold)),
                  Text(_formatMoney(cartTotal), style: const TextStyle(color: Color(0xFF22C55E), fontWeight: FontWeight.bold, fontSize: 16)),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: ['Naqd', 'Karta', 'Click / Payme', 'Qarzga'].map((m) {
                  final selected = _barPaymentMethod == m;
                  return ChoiceChip(
                    label: Text(m, style: const TextStyle(fontSize: 11)),
                    selected: selected,
                    selectedColor: const Color(0xFF22C55E).withValues(alpha: 0.25),
                    onSelected: (_) => setState(() => _barPaymentMethod = m),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF22C55E),
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  onPressed: cartTotal == 0
                      ? null
                      : () async {
                          final items = _barCart.entries
                              .map((e) => {'bar_item_id': int.tryParse(e.key) ?? 0, 'quantity': e.value})
                              .where((e) => (e['bar_item_id'] as int) > 0)
                              .toList();
                          final method = switch (_barPaymentMethod) {
                            'Karta' => 'card',
                            'Click / Payme' => 'click',
                            'Qarzga' => 'debt',
                            _ => 'cash',
                          };
                          if (SyncService.instance.isOnline.value && ApiService.instance.isAuthenticated) {
                            if (method == 'debt') {
                              final nCtrl = TextEditingController();
                              final pCtrl = TextEditingController();
                              final ok = await showDialog<bool>(
                                context: context,
                                builder: (c) => AlertDialog(
                                  backgroundColor: const Color(0xFF0F1814),
                                  title: Text(_t('Qarzdor ma\'lumoti', 'Данные должника')),
                                  content: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      TextField(controller: nCtrl, decoration: InputDecoration(labelText: _t('Ismi', 'Имя'))),
                                      TextField(controller: pCtrl, decoration: InputDecoration(labelText: _t('Telefon', 'Телефон'))),
                                    ],
                                  ),
                                  actions: [
                                    TextButton(onPressed: () => Navigator.pop(c, false), child: Text(_t('Bekor', 'Отмена'))),
                                    ElevatedButton(onPressed: () => Navigator.pop(c, true), child: Text(_t('Saqlash', 'Сохранить'))),
                                  ],
                                ),
                              );
                              if (ok != true || nCtrl.text.trim().isEmpty) return;
                              unawaited(ApiService.instance.createDebtor(customerName: nCtrl.text.trim(), customerPhone: pCtrl.text.trim(), amount: cartTotal).catchError((_) {}));
                            }
                            try {
                              await ApiService.instance.sellBarItems(
                                items: items,
                                paymentMethod: method,
                              );
                            } catch (_) {}
                          } else {
                            await DatabaseService.instance.enqueueAction(
                              entityType: 'bar_sell',
                              entityId: 'bar-${DateTime.now().millisecondsSinceEpoch}',
                              action: 'sell',
                              payload: {'items': items, 'payment_method': method},
                            );
                          }
                          if (!mounted) return;
                          setState(() => _barCart.clear());
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Bar savdosi ($_barPaymentMethod): ${_formatMoney(cartTotal)}')),
                          );
                        },
                  child: Text(_t('Sotish', 'Продать'), style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
        ),
      ],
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
            final nameCtrl = TextEditingController();
            final timeCtrl = TextEditingController(text: '20:00');
            final ok = await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                backgroundColor: const Color(0xFF0F1814),
                title: const Text('Yangi bron'),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(labelText: 'Mijoz ismi / Tel'),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: timeCtrl,
                      decoration: const InputDecoration(labelText: 'Vaqti (masalan 20:00)'),
                    ),
                  ],
                ),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Bekor')),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF22C55E)),
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Saqlash'),
                  ),
                ],
              ),
            );
            if (ok == true && nameCtrl.text.trim().isNotEmpty) {
              final name = nameCtrl.text.trim();
              final time = timeCtrl.text.trim();
              await DatabaseService.instance.saveReservationLocal(
                tableId: _tables.isNotEmpty ? _tables.first.id : '1',
                tableName: _tables.isNotEmpty ? _tables.first.name : '1',
                customerName: name,
                customerPhone: '',
                reservedFor: time,
              );
              if (SyncService.instance.isOnline.value && ApiService.instance.isAuthenticated && _tables.isNotEmpty) {
                try {
                  await ApiService.instance.createReservation(
                    tableId: int.tryParse(_tables.first.id) ?? 1,
                    customerName: name,
                    customerPhone: '',
                    reservedFor: time,
                  );
                } catch (_) {}
              } else {
                await DatabaseService.instance.enqueueAction(
                  entityType: 'reservation',
                  entityId: 'res-${DateTime.now().millisecondsSinceEpoch}',
                  action: 'create',
                  payload: {
                    'table_id': int.tryParse(_tables.isNotEmpty ? _tables.first.id : '1') ?? 1,
                    'customer_name': name,
                    'customer_phone': '',
                    'reserved_for': time,
                  },
                );
              }
              if (!mounted) return;
              setState(() {
                _reservations.insert(0, {'name': name, 'time': time});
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
                      subtitle: Text('Vaqti: ${r['time']}', style: const TextStyle(color: Color(0xFF7E9489))),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TextButton(
                            onPressed: () {
                              setState(() => _reservations.removeAt(i));
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(_t('Mijoz keldi', 'Клиент пришел'))),
                              );
                            },
                            child: Text(_t('Keldi', 'Пришел'), style: const TextStyle(color: Color(0xFF22C55E))),
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline, color: Color(0xFFEF4444)),
                            onPressed: () => setState(() => _reservations.removeAt(i)),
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
    final filteredDebtors = _debtors.where((d) {
      if (_debtorSearch.isEmpty) return true;
      return (d['name'] as String).toLowerCase().contains(_debtorSearch.toLowerCase());
    }).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                onChanged: (v) => setState(() => _debtorSearch = v.trim()),
                decoration: InputDecoration(
                  hintText: _t('Ism bo\'yicha qidirish...', 'Поиск по имени...'),
                  prefixIcon: const Icon(Icons.search, color: Color(0xFF7E9489)),
                  filled: true,
                  fillColor: const Color(0xFF0F1814),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: Color(0xFF1D2C25)),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: Color(0xFF1D2C25)),
              ),
              icon: const Icon(Icons.download, size: 16),
              label: const Text('Excel (CSV)', style: TextStyle(fontSize: 12)),
              onPressed: () async {
                final desktop = Platform.environment['USERPROFILE'] ?? '.';
                final file = File('$desktop\\Desktop\\qarzdorlar.csv');
                final buf = StringBuffer('Ism,Summa\n');
                for (final d in _debtors) {
                  buf.writeln('"${d['name']}",${d['amount']}');
                }
                await file.writeAsString(buf.toString());
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(_t('Desktopga qarzdorlar.csv saqlandi', 'Сохранено на рабочий стол: qarzdorlar.csv'))),
                );
              },
            ),
            const SizedBox(width: 12),
            ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFFF59E0B),
            foregroundColor: Colors.black,
          ),
          icon: const Icon(Icons.person_add_alt_1),
          label: Text(_t('Qarzdor qo\'shish', 'Добавить должника'), style: const TextStyle(fontWeight: FontWeight.bold)),
          onPressed: () async {
            final nameCtrl = TextEditingController();
            final amountCtrl = TextEditingController();
            final ok = await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                backgroundColor: const Color(0xFF0F1814),
                title: const Text('Yangi qarzdor'),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(labelText: 'Mijoz ismi'),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: amountCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Qarz summasi (so\'m)'),
                    ),
                  ],
                ),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Bekor')),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFF59E0B)),
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Saqlash'),
                  ),
                ],
              ),
            );
            final amount = int.tryParse(amountCtrl.text.trim()) ?? 0;
            if (ok == true && nameCtrl.text.trim().isNotEmpty && amount > 0) {
              final name = nameCtrl.text.trim();
              final debId = await DatabaseService.instance.saveDebtorLocal(
                customerName: name,
                customerPhone: '',
                amount: amount,
              );
              if (SyncService.instance.isOnline.value && ApiService.instance.isAuthenticated) {
                try {
                  await ApiService.instance.createDebtor(
                    customerName: name,
                    amount: amount,
                  );
                } catch (_) {}
              } else {
                await DatabaseService.instance.enqueueAction(
                  entityType: 'debtor',
                  entityId: 'deb-${DateTime.now().millisecondsSinceEpoch}',
                  action: 'create',
                  payload: {'customer_name': name, 'customer_phone': '', 'amount': amount},
                );
              }
              if (!mounted) return;
              setState(() {
                _debtors.insert(0, {'id': debId, 'name': name, 'amount': amount});
              });
            }
          },
          ),
          ],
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
                      tileColor: const Color(0xFF0F1814),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: const BorderSide(color: Color(0xFF1D2C25)),
                      ),
                      leading: const Icon(Icons.account_balance_wallet, color: Color(0xFFEF4444)),
                      title: Text(d['name'] as String),
                      subtitle: Text(
                        _formatMoney(d['amount'] as int),
                        style: const TextStyle(color: Color(0xFFEF4444), fontWeight: FontWeight.bold),
                      ),
                      trailing: TextButton(
                        onPressed: () {
                          final amount = d['amount'] as int;
                          setState(() => _debtors.removeAt(i));
                          final rawId = (d['id'] ?? '').toString();
                          if (rawId.isNotEmpty) {
                            unawaited(DatabaseService.instance.payDebtorLocal(rawId, amount));
                          }
                          final dId = int.tryParse(rawId);
                          if (dId != null && SyncService.instance.isOnline.value && ApiService.instance.isAuthenticated) {
                            unawaited(ApiService.instance.payDebtor(debtorId: dId, amount: amount).catchError((_) {}));
                          } else if (rawId.isNotEmpty) {
                            unawaited(DatabaseService.instance.enqueueAction(
                              entityType: 'debtor',
                              entityId: rawId,
                              action: 'pay',
                              payload: {'debtor_id': dId ?? rawId, 'amount': amount},
                            ));
                          }
                        },
                        child: Text(_t('To\'landi', 'Оплачено'), style: const TextStyle(color: Color(0xFF22C55E))),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildShiftView() {
    final cashTotal = _closedSessions
        .where((s) => s.paymentMethod != 'card')
        .fold<int>(0, (sum, s) => sum + s.grandTotal);
    final cardTotal = _closedSessions
        .where((s) => s.paymentMethod == 'card')
        .fold<int>(0, (sum, s) => sum + s.grandTotal);

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFF0F1814),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF1D2C25)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_t('Kassir: ${widget.cashier.name}', 'Кассир: ${widget.cashier.name}'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 16),
          Text(_t('Naqd tushum: ${_formatMoney(cashTotal)}', 'Наличные: ${_formatMoney(cashTotal)}'), style: const TextStyle(fontSize: 15, color: Color(0xFF22C55E))),
          const SizedBox(height: 8),
          Text(_t('Karta tushum: ${_formatMoney(cardTotal)}', 'Карта: ${_formatMoney(cardTotal)}'), style: const TextStyle(fontSize: 15, color: Colors.blueAccent)),
          const Divider(height: 28),
          Text(
            _t('Jami smena tushumi: ${_formatMoney(cashTotal + cardTotal)}', 'Итого за смену: ${_formatMoney(cashTotal + cardTotal)}'),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Color(0xFFF59E0B)),
          ),
          const SizedBox(height: 20),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF22C55E),
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                ),
                icon: const Icon(Icons.play_circle_outline),
                label: Text(_t('Smenani ochish', 'Открыть смену'), style: const TextStyle(fontWeight: FontWeight.bold)),
                onPressed: () async {
                  if (SyncService.instance.isOnline.value && ApiService.instance.isAuthenticated) {
                    unawaited(ApiService.instance.openShift().catchError((_) {}));
                  } else {
                    await DatabaseService.instance.enqueueAction(
                      entityType: 'shift',
                      entityId: 'shift-open-${DateTime.now().millisecondsSinceEpoch}',
                      action: 'open',
                      payload: {'opened_at': DateTime.now().toIso8601String()},
                    );
                  }
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(_t('Smena ochildi!', 'Смена открыта!'))),
                  );
                },
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFF59E0B),
                  side: const BorderSide(color: Color(0xFFF59E0B)),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                ),
                icon: const Icon(Icons.add),
                label: Text(_t('Xarajat yozish', 'Добавить расход')),
                onPressed: () async {
                  final rCtrl = TextEditingController();
                  final aCtrl = TextEditingController();
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (c) => AlertDialog(
                      backgroundColor: const Color(0xFF0F1814),
                      title: Text(_t('Kassadan xarajat', 'Расход из кассы')),
                      content: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TextField(controller: rCtrl, decoration: InputDecoration(labelText: _t('Sababi', 'Причина'))),
                          TextField(controller: aCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: _t('Summa', 'Сумма'))),
                        ],
                      ),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(_t('Bekor', 'Отмена'))),
                        ElevatedButton(onPressed: () => Navigator.pop(c, true), child: Text(_t('Saqlash', 'Сохранить'))),
                      ],
                    ),
                  );
                  final amt = int.tryParse(aCtrl.text.trim()) ?? 0;
                  if (ok == true && rCtrl.text.trim().isNotEmpty && amt > 0) {
                    final reason = rCtrl.text.trim();
                    await DatabaseService.instance.addShiftExpenseLocal(reason, amt);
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
                      SnackBar(content: Text(_t('Xarajat saqlandi', 'Расход сохранен'))),
                    );
                  }
                },
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFEF4444),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                ),
                icon: const Icon(Icons.lock_clock),
                label: Text(_t('Smenani yopish (Z-hisobot)', 'Закрыть смену (Z-отчёт)'), style: const TextStyle(fontWeight: FontWeight.bold)),
                onPressed: () async {
                  if (SyncService.instance.isOnline.value && ApiService.instance.isAuthenticated) {
                    try {
                      await ApiService.instance.closeShift(actualCash: cashTotal);
                    } catch (_) {}
                  } else {
                    await DatabaseService.instance.enqueueAction(
                      entityType: 'shift',
                      entityId: 'shift-close-${DateTime.now().millisecondsSinceEpoch}',
                      action: 'close',
                      payload: {'actual_cash': cashTotal, 'closed_at': DateTime.now().toIso8601String()},
                    );
                  }
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(_t('Smena yopildi!', 'Смена закрыта!'))),
                  );
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildArchiveView() {
    final tabs = [
      _t('O\'yinlar', 'Игры'),
      _t('Bar savdolari', 'Продажи бара'),
      _t('Qarz to\'lovlari', 'Оплаты долгов'),
    ];
    final archiveItems = switch (_archiveTab) {
      1 => _closedSessions.where((s) => s.barTotal > 0).toList(),
      2 => _closedSessions.where((s) => s.paymentMethod == 'debt').toList(),
      _ => _closedSessions,
    };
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
        const SizedBox(height: 12),
        Expanded(
          child: _isLoading && _closedSessions.isEmpty
              ? const Center(child: CircularProgressIndicator(color: Color(0xFF22C55E)))
              : _closedSessions.isEmpty
              ? Center(
                  child: Text(_t('Hozircha yopilgan cheklar yo\'q', 'Пока закрытых чеков нет'), style: const TextStyle(color: Color(0xFF7E9489))),
                )
              : ListView.separated(
                  itemCount: _closedSessions.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
        final s = _closedSessions[i];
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
                        s.paymentMethod == 'card' ? 'Karta' : 'Naqd',
                        style: const TextStyle(color: Color(0xFF7E9489), fontSize: 12),
                      ),
                    ],
                  ),
                  const SizedBox(width: 12),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Color(0xFF1D2C25)),
                    ),
                    onPressed: () {
                      showDialog(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          backgroundColor: const Color(0xFF0F1814),
                          title: Text('Chek — ${s.tableId}'),
                          content: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Stol haqi: ${_formatMoney(s.tableTotal)}'),
                              Text('Bar: ${_formatMoney(s.barTotal)}'),
                              const Divider(),
                              Text(
                                'Jami: ${_formatMoney(s.grandTotal)}',
                                style: const TextStyle(color: Color(0xFF22C55E), fontWeight: FontWeight.bold),
                              ),
                            ],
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
                                final doc = pw.Document();
                                doc.addPage(
                                  pw.Page(
                                    pageFormat: PdfPageFormat.roll80,
                                    build: (_) => pw.Column(
                                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                                      children: [
                                        pw.Text('SAMR BILIARD', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
                                        pw.Text('samr.uz · Kassa cheki', style: const pw.TextStyle(fontSize: 9)),
                                        pw.SizedBox(height: 6),
                                        pw.Text('Kassir: ${widget.cashier.name}'),
                                        pw.Text('Sana: ${DateTime.now().toString().substring(0, 16)}'),
                                        pw.Text('Stol: ${s.tableId}'),
                                        pw.Text('Stol haqi: ${_formatMoney(s.tableTotal)}'),
                                        pw.Text('Bar: ${_formatMoney(s.barTotal)}'),
                                        pw.Divider(),
                                        pw.Text('JAMI: ${_formatMoney(s.grandTotal)}', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                                        pw.SizedBox(height: 6),
                                        pw.Text('Tashrifingiz uchun rahmat!', style: const pw.TextStyle(fontSize: 9)),
                                      ],
                                    ),
                                  ),
                                );
                                await Printing.layoutPdf(onLayout: (_) async => doc.save());
                              },
                            ),
                          ],
                        ),
                      );
                    },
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
  final String Function(int) formatMoney;
  final Future<void> Function(MenuItem) onAddOrder;
  final Future<void> Function(String, int) onCloseSession;

  const _TableActionSheet({
    required this.table,
    required this.session,
    required this.orders,
    required this.menu,
    required this.formatMoney,
    required this.onAddOrder,
    required this.onCloseSession,
  });

  @override
  State<_TableActionSheet> createState() => _TableActionSheetState();
}

class _TableActionSheetState extends State<_TableActionSheet> {
  late List<OrderItem> _orders;
  String _paymentMethod = 'cash';
  int _discountPercent = 0;
  final TextEditingController _debtorNameCtrl = TextEditingController();
  final TextEditingController _debtorPhoneCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _orders = List.from(widget.orders);
  }

  @override
  Widget build(BuildContext context) {
    final rawTableSum = widget.session.calculateLiveTableAmount(DateTime.now());
    final tableSum = (rawTableSum * (100 - _discountPercent) / 100).round();
    final barSum = _orders.fold<int>(0, (s, o) => s + o.total);
    final total = tableSum + barSum;
    final minutes = DateTime.now().difference(widget.session.startedAt).inMinutes;

    return Padding(
      padding: const EdgeInsets.all(22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '${widget.table.name} — Hisob-kitob',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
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
                    Text('$minutes daqiqa', style: const TextStyle(fontWeight: FontWeight.w600)),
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
              ],
            ),
          ),
          const SizedBox(height: 14),
          const Text('VIP mijoz / Chegirma', style: TextStyle(color: Color(0xFF7E9489), fontSize: 12)),
          const SizedBox(height: 6),
          DropdownButtonFormField<int>(
            initialValue: _discountPercent,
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
              DropdownMenuItem(value: 0, child: Text('Oddiy mijoz (chegirmasiz)')),
              DropdownMenuItem(value: 10, child: Text('VIP 10% chegirma')),
              DropdownMenuItem(value: 20, child: Text('VIP 20% chegirma')),
              DropdownMenuItem(value: 50, child: Text('50% chegirma')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _discountPercent = v);
            },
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
              DropdownMenuItem(value: 'click', child: Text('Click / Payme o\'tkazma')),
              DropdownMenuItem(value: 'debt', child: Text('Qarzga yozish')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _paymentMethod = v);
            },
          ),
          if (_paymentMethod == 'debt') ...[
            const SizedBox(height: 12),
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
          ],
          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFEF4444),
                  side: const BorderSide(color: Color(0xFFEF4444)),
                ),
                onPressed: () async {
                  await widget.onCloseSession('cancel', 0);
                  if (context.mounted) Navigator.pop(context);
                },
                child: const Text('O\'yinni bekor qilish', style: TextStyle(fontSize: 12)),
              ),
              Row(
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Orqaga', style: TextStyle(color: Color(0xFF7E9489))),
                  ),
                  const SizedBox(width: 10),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFEF4444),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: () async {
                  if (_paymentMethod == 'debt' && _debtorNameCtrl.text.trim().isNotEmpty) {
                    if (SyncService.instance.isOnline.value && ApiService.instance.isAuthenticated) {
                      unawaited(
                        ApiService.instance
                            .createDebtor(
                              customerName: _debtorNameCtrl.text.trim(),
                              customerPhone: _debtorPhoneCtrl.text.trim(),
                              amount: total,
                            )
                            .catchError((_) {}),
                      );
                    }
                  }
                  await widget.onCloseSession(_paymentMethod, _discountPercent);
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
    );
  }
}
