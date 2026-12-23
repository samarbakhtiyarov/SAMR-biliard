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
  bool _isSyncing = false;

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

    _periodicTimer = Timer.periodic(const Duration(seconds: 15), (_) {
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
    if (!isOnline.value || _isSyncing || !ApiService.instance.isAuthenticated) {
      await refreshPendingCount();
      return;
    }

    _isSyncing = true;
    try {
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
            // Skip old demo seed items so they never block real club sync
            if (rawTableId.startsWith('t-') || rawCashierId.startsWith('c-')) {
              await DatabaseService.instance.markSynced(queueId);
              continue;
            }
            final tableIdInt = int.tryParse(
              rawTableId.replaceAll(RegExp(r'[^0-9]'), ''),
            );
            if (tableIdInt == null) {
              await DatabaseService.instance.markSynced(queueId);
              continue;
            }

            if (action == 'start') {
              await ApiService.instance.startTableSession(
                tableId: tableIdInt,
                targetMinutes: payload['target_minutes'] as int?,
              );
            } else if (action == 'close') {
              await ApiService.instance.stopTableSession(
                tableId: tableIdInt,
                paymentMethod: (payload['payment_method'] as String?) ?? 'cash',
              );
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
          } else if (entityType == 'bar_sell') {
            await ApiService.instance.sellBarItems(
              items: (payload['items'] as List<dynamic>).cast<Map<String, dynamic>>(),
              paymentMethod: (payload['payment_method'] as String?) ?? 'cash',
            );
          } else if (entityType == 'reservation') {
            await ApiService.instance.createReservation(
              tableId: (payload['table_id'] as int?) ?? 1,
              customerName: (payload['customer_name'] as String?) ?? '',
              customerPhone: (payload['customer_phone'] as String?) ?? '',
              reservedFor: (payload['reserved_for'] as String?) ?? '',
            );
          } else if (entityType == 'debtor') {
            await ApiService.instance.createDebtor(
              customerName: (payload['customer_name'] as String?) ?? '',
              customerPhone: (payload['customer_phone'] as String?) ?? '',
              amount: (payload['amount'] as int?) ?? 0,
            );
          }
          await DatabaseService.instance.markSynced(queueId);
        } catch (e) {
          // Only pause queue on network/timeout; skip permanent HTTP/data errors
          final msg = e.toString();
          if (msg.contains('SocketException') || msg.contains('TimeoutException')) {
            break;
          }
          await DatabaseService.instance.markSynced(queueId);
        }
      }
    } finally {
      _isSyncing = false;
      await refreshPendingCount();
    }
  }

  void dispose() {
    _sub?.cancel();
    _periodicTimer?.cancel();
  }
}
