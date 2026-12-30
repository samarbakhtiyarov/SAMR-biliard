import 'dart:async';
import 'dart:convert';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'api_service.dart';
import 'database_service.dart';

class SyncService {
  SyncService._();
  static final SyncService instance = SyncService._();

  final ValueNotifier<bool> isOnline = ValueNotifier<bool>(false);
  final ValueNotifier<int> pendingCount = ValueNotifier<int>(0);

  StreamSubscription<List<ConnectivityResult>>? _sub;
  Timer? _periodicTimer;
  Future<void>? _activeSyncFuture;

  Future<void> init() async {
    final results = await Connectivity().checkConnectivity();
    _updateConnectivity(results);
    await refreshPendingCount();

    _sub = Connectivity().onConnectivityChanged.listen((results) {
      _updateConnectivity(results);
      if (isOnline.value) {
        syncNow();
      }
    });

    _periodicTimer = Timer.periodic(const Duration(seconds: 25), (_) {
      if (isOnline.value) {
        syncNow();
      }
    });
  }

  void _updateConnectivity(List<ConnectivityResult> results) {
    isOnline.value = results.any((r) => r != ConnectivityResult.none);
  }

  Future<void> refreshPendingCount() async {
    pendingCount.value = await DatabaseService.instance.getPendingSyncCount();
  }

  Future<void> syncNow() async {
    if (_activeSyncFuture != null) {
      await _activeSyncFuture;
      return;
    }
    if (!isOnline.value) {
      await refreshPendingCount();
      return;
    }
    final completer = Completer<void>();
    _activeSyncFuture = completer.future;
    try {
      await _runSyncLoop();
    } finally {
      _activeSyncFuture = null;
      if (!completer.isCompleted) completer.complete();
      await refreshPendingCount();
    }
  }

  Future<void> _runSyncLoop() async {
    if (!ApiService.instance.isAuthenticated) {
      final ok = await ApiService.instance.ensureAuthenticated();
      if (!ok) return;
    }

    final items = await DatabaseService.instance.getUnsyncedItems();
    for (final item in items) {
      final queueId = item['id'] as String;
      final entityType = item['entity_type'] as String;
      final action = item['action'] as String;
      final payload = jsonDecode(item['payload'] as String) as Map<String, dynamic>;

      try {
        if (entityType == 'session') {
          final rawTableId = (payload['table_id'] as String?) ?? '';
          final rawCashierId = (payload['cashier_id'] as String?) ?? '';
          if (rawTableId.startsWith('t-') || rawCashierId.startsWith('c-')) {
            await DatabaseService.instance.markSynced(queueId);
            continue;
          }
          final tableIdInt = int.tryParse(rawTableId.replaceAll(RegExp(r'[^0-9]'), ''));
          if (tableIdInt == null) {
            await DatabaseService.instance.markSynced(queueId);
            continue;
          }

          if (action == 'start') {
            await ApiService.instance.startTableSession(
              tableId: tableIdInt,
              targetMinutes: payload['target_minutes'] as int?,
              startedAt: payload['started_at'] as String?,
            );
          } else if (action == 'close') {
            final payMethod = (payload['payment_method'] as String?) ?? 'cash';
            if (payMethod == 'cancel') {
              await ApiService.instance.cancelTableSession(tableId: tableIdInt);
            } else {
              await ApiService.instance.stopTableSession(
                tableId: tableIdInt,
                paymentMethod: payMethod,
                endedAt: payload['ended_at'] as String?,
                debtorName: payload['debtor_name'] as String?,
                debtorPhone: payload['debtor_phone'] as String?,
              );
            }
          } else if (action == 'transfer') {
            final targetId = int.tryParse(
              ((payload['target_table_id'] as String?) ?? '').replaceAll(RegExp(r'[^0-9]'), ''),
            );
            if (targetId != null) {
              await ApiService.instance.transferTableSession(
                tableId: tableIdInt,
                targetTableId: targetId,
              );
            }
          }
        } else if (entityType == 'bar_barcode') {
          await ApiService.instance.updateBarItemBarcode(
            itemId: (item['entity_id'] ?? '').toString(),
            barcode: (payload['barcode'] as String?) ?? '',
          );
        } else if (entityType == 'bar_sell') {
          await ApiService.instance.sellBarItems(
            items: (payload['items'] as List<dynamic>).cast<Map<String, dynamic>>(),
            paymentMethod: (payload['payment_method'] as String?) ?? 'cash',
            debtorName: payload['debtor_name'] as String?,
            debtorPhone: payload['debtor_phone'] as String?,
          );
        } else if (entityType == 'reservation') {
          await ApiService.instance.createReservation(
            tableId: (payload['table_id'] as int?) ?? 1,
            customerName: (payload['customer_name'] as String?) ?? '',
            customerPhone: (payload['phone'] as String?) ?? (payload['customer_phone'] as String?) ?? '',
            reservedFor: (payload['reserved_for'] as String?) ?? '',
            durationMinutes: (payload['duration_minutes'] as int?) ?? 60,
            prepayment: ((payload['prepayment'] as num?) ?? 0).toDouble(),
          );
        } else if (entityType == 'debtor') {
          if (action == 'pay') {
            int? dId = int.tryParse((payload['debtor_id'] ?? '').toString());
            if (dId == null) {
              final localDebtors = await DatabaseService.instance.getDebtorsLocal();
              final localMatch = localDebtors.where((d) => d['id'].toString() == (payload['debtor_id'] ?? '').toString()).firstOrNull;
              final searchName = ((payload['customer_name'] ?? localMatch?['customer_name']) ?? '').toString().trim().toLowerCase();
              if (searchName.isNotEmpty) {
                final serverDebtors = await ApiService.instance.fetchDebtors();
                final matched = serverDebtors.where((d) {
                  final m = d as Map<String, dynamic>;
                  final n = ((m['full_name'] ?? m['customer_name']) ?? '').toString().trim().toLowerCase();
                  return n == searchName;
                }).firstOrNull;
                if (matched != null) {
                  dId = int.tryParse(((matched as Map<String, dynamic>)['id'] ?? '').toString());
                }
              }
            }
            if (dId != null) {
              await ApiService.instance.payDebtor(
                debtorId: dId,
                amount: (payload['amount'] as int?) ?? 0,
                paymentMethod: (payload['payment_method'] as String?) ?? 'cash',
                notes: payload['notes'] as String?,
              );
            }
          } else {
            await ApiService.instance.createDebtor(
              customerName: (payload['customer_name'] as String?) ?? '',
              customerPhone: (payload['customer_phone'] as String?) ?? '',
              amount: (payload['amount'] as int?) ?? 0,
              notes: payload['notes'] as String?,
            );
          }
        } else if (entityType == 'shift') {
          if (action == 'open') {
            await ApiService.instance.openShift(
              openingCash: (payload['opening_cash'] as int?) ?? 0,
            );
          } else if (action == 'close') {
            await ApiService.instance.closeShift(
              actualCash: (payload['actual_cash'] as int?) ?? 0,
            );
          }
        } else if (entityType == 'shift_expense') {
          await ApiService.instance.addShiftExpense(
            reason: (payload['reason'] as String?) ?? '',
            amount: (payload['amount'] as int?) ?? 0,
          );
        } else if (entityType == 'table_bar' || entityType == 'order_item') {
          var tId = int.tryParse((payload['table_id'] ?? '').toString());
          if (tId == null && payload['session_id'] != null) {
            final sessions = await DatabaseService.instance.getActiveSessionsByTable();
            final sess = sessions.values.where((s) => s.id == payload['session_id']).firstOrNull;
            if (sess != null) {
              tId = int.tryParse(sess.tableId.replaceAll(RegExp(r'[^0-9]'), ''));
            }
          }
          final itemId = int.tryParse((payload['bar_item_id'] ?? payload['menu_item_id'] ?? '').toString());
          final qty = (payload['quantity'] as int?) ?? 1;
          if (tId != null && itemId != null) {
            await ApiService.instance.addTableBarOrder(
              tableId: tId,
              barItemId: itemId,
              quantity: qty,
            );
          }
        }
        await DatabaseService.instance.markSynced(queueId);
      } catch (e) {
        if (e is ApiHttpException) {
          if (e.statusCode == 401) {
            final reAuthed = await ApiService.instance.ensureAuthenticated();
            if (!reAuthed) break;
            break; // Retry cleanly on next cycle with fresh token
          }
          if (e.statusCode == 403 || e.statusCode == 429 || e.statusCode >= 500) {
            break; // Transient server/subscription error: keep in queue!
          }
          // Permanent 400/404/409/422 validation error: drop so it doesn't block queue
          await DatabaseService.instance.markSynced(queueId);
          continue;
        }
        // Network, timeout, TLS, or socket errors: pause and retry later
        break;
      }
    }
  }

  void dispose() {
    _sub?.cancel();
    _periodicTimer?.cancel();
  }
}
