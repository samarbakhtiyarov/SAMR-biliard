import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:uuid/uuid.dart';
import '../models/models.dart';

class DatabaseService {
  DatabaseService._();
  static final DatabaseService instance = DatabaseService._();

  static const _uuid = Uuid();
  Database? _db;

  Future<Database> get db async {
    if (_db != null) return _db!;
    _db = await _initDb();
    return _db!;
  }

  Future<Database> _initDb() async {
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }

    final dir = await getApplicationSupportDirectory();
    final dbPath = p.join(dir.path, 'billiard_cashier.db');

    return openDatabase(
      dbPath,
      version: 1,
      onOpen: (db) async {
        try {
          await db.execute('ALTER TABLE billiard_tables ADD COLUMN night_rate INTEGER');
        } catch (_) {}
        try {
          await db.execute('ALTER TABLE menu_items ADD COLUMN stock_quantity INTEGER DEFAULT 0');
        } catch (_) {}
        try {
          await db.execute("ALTER TABLE menu_items ADD COLUMN image_url TEXT DEFAULT ''");
        } catch (_) {}
        try {
          await db.execute("ALTER TABLE menu_items ADD COLUMN barcode TEXT DEFAULT ''");
        } catch (_) {}
        await db.execute('''
          CREATE TABLE IF NOT EXISTS app_settings (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE IF NOT EXISTS reservations (
            id TEXT PRIMARY KEY,
            table_id TEXT,
            table_name TEXT,
            customer_name TEXT NOT NULL,
            customer_phone TEXT,
            reserved_for TEXT NOT NULL,
            status TEXT NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE IF NOT EXISTS debtors (
            id TEXT PRIMARY KEY,
            customer_name TEXT NOT NULL,
            customer_phone TEXT,
            amount INTEGER NOT NULL,
            paid_amount INTEGER NOT NULL DEFAULT 0,
            status TEXT NOT NULL,
            created_at TEXT NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE IF NOT EXISTS shift_expenses (
            id TEXT PRIMARY KEY,
            reason TEXT NOT NULL,
            amount INTEGER NOT NULL,
            created_at TEXT NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE IF NOT EXISTS bar_sales (
            id TEXT PRIMARY KEY,
            items_json TEXT NOT NULL,
            total_amount INTEGER NOT NULL,
            payment_method TEXT NOT NULL,
            created_at TEXT NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE IF NOT EXISTS app_meta (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
          )
        ''');
        try {
          await db.execute('ALTER TABLE sessions ADD COLUMN night_rate INTEGER NOT NULL DEFAULT 0');
        } catch (_) {}
        try {
          await db.execute('ALTER TABLE sessions ADD COLUMN target_minutes INTEGER');
        } catch (_) {}
        try {
          await db.delete('cashiers', where: 'id IN (?, ?)', whereArgs: ['c-1', 'c-2']);
        } catch (_) {}
      },
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE cashiers (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            pin TEXT NOT NULL,
            role TEXT NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE billiard_tables (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            type TEXT NOT NULL,
            hourly_rate INTEGER NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE sessions (
            id TEXT PRIMARY KEY,
            table_id TEXT NOT NULL,
            cashier_id TEXT NOT NULL,
            started_at TEXT NOT NULL,
            ended_at TEXT,
            hourly_rate INTEGER NOT NULL,
            night_rate INTEGER NOT NULL DEFAULT 0,
            target_minutes INTEGER,
            table_total INTEGER NOT NULL DEFAULT 0,
            bar_total INTEGER NOT NULL DEFAULT 0,
            payment_method TEXT,
            status TEXT NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE menu_items (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            category TEXT NOT NULL,
            price INTEGER NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE order_items (
            id TEXT PRIMARY KEY,
            session_id TEXT NOT NULL,
            menu_item_id TEXT NOT NULL,
            name TEXT NOT NULL,
            price INTEGER NOT NULL,
            quantity INTEGER NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE sync_queue (
            id TEXT PRIMARY KEY,
            entity_type TEXT NOT NULL,
            entity_id TEXT NOT NULL,
            action TEXT NOT NULL,
            payload TEXT NOT NULL,
            created_at TEXT NOT NULL,
            synced INTEGER NOT NULL DEFAULT 0
          )
        ''');

        await _seedInitialData(db);
      },
    );
  }

  Future<void> _seedInitialData(Database db) async {
    // Standart demo PIN kodlar kiritilmaydi — kassirlar birinchi marta server bazasidan olinadi.
    final tables = [
      BilliardTable(id: 't-1', name: 'Stol #1', type: 'Oddiy', hourlyRate: 40000),
      BilliardTable(id: 't-2', name: 'Stol #2', type: 'Oddiy', hourlyRate: 40000),
      BilliardTable(id: 't-3', name: 'Stol #3', type: 'Oddiy', hourlyRate: 40000),
      BilliardTable(id: 't-4', name: 'Stol #4', type: 'Oddiy', hourlyRate: 40000),
      BilliardTable(id: 't-5', name: 'VIP #1', type: 'VIP', hourlyRate: 70000),
      BilliardTable(id: 't-6', name: 'VIP #2', type: 'VIP', hourlyRate: 70000),
    ];
    for (final t in tables) {
      await db.insert('billiard_tables', t.toMap());
    }

    final menu = [
      MenuItem(id: 'm-1', name: 'Choy (choynak)', category: 'Ichimlik', price: 10000),
      MenuItem(id: 'm-2', name: 'Kofe (Americano)', category: 'Ichimlik', price: 15000),
      MenuItem(id: 'm-3', name: 'Coca-Cola 0.5L', category: 'Ichimlik', price: 12000),
      MenuItem(id: 'm-4', name: 'Suv 0.5L', category: 'Ichimlik', price: 5000),
      MenuItem(id: 'm-5', name: 'Club Sandwich', category: 'Yegulik', price: 35000),
      MenuItem(id: 'm-6', name: 'Fri kartoshka', category: 'Yegulik', price: 20000),
    ];
    for (final m in menu) {
      await db.insert('menu_items', m.toMap());
    }
  }

  Future<void> saveSetting(String key, String value) async {
    final database = await db;
    await database.insert(
      'app_settings',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<String?> getSetting(String key) async {
    final database = await db;
    final rows = await database.query(
      'app_settings',
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['value'] as String?;
  }

  Future<void> cacheCashier(Cashier cashier) async {
    final database = await db;
    await database.insert(
      'cashiers',
      cashier.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<Cashier?> authenticateByPin(String pin) async {
    final database = await db;
    final rows = await database.query(
      'cashiers',
      where: 'pin = ?',
      whereArgs: [pin],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Cashier.fromMap(rows.first);
  }

  Future<List<BilliardTable>> getTables() async {
    final database = await db;
    final rows = await database.query('billiard_tables', orderBy: 'id ASC');
    return rows.map(BilliardTable.fromMap).toList();
  }

  Future<List<MenuItem>> getMenuItems() async {
    final database = await db;
    final rows = await database.query('menu_items', orderBy: 'category ASC, name ASC');
    return rows.map(MenuItem.fromMap).toList();
  }

  Future<Map<String, TableSession>> getActiveSessionsByTable() async {
    final database = await db;
    final rows = await database.query(
      'sessions',
      where: 'status = ?',
      whereArgs: ['active'],
    );
    final map = <String, TableSession>{};
    for (final r in rows) {
      final s = TableSession.fromMap(r);
      map[s.tableId] = s;
    }
    return map;
  }

  Future<List<OrderItem>> getSessionOrders(String sessionId) async {
    final database = await db;
    final rows = await database.query(
      'order_items',
      where: 'session_id = ?',
      whereArgs: [sessionId],
    );
    return rows.map(OrderItem.fromMap).toList();
  }

  Future<TableSession> startSession({
    required BilliardTable table,
    required Cashier cashier,
    int? targetMinutes,
  }) async {
    final database = await db;
    final session = TableSession(
      id: _uuid.v4(),
      tableId: table.id,
      cashierId: cashier.id,
      startedAt: DateTime.now(),
      hourlyRate: table.hourlyRate,
      nightRate: table.nightRate,
      targetMinutes: targetMinutes,
      status: 'active',
    );
    await database.insert('sessions', session.toMap());
    await _enqueueSync(
      database,
      entityType: 'session',
      entityId: session.id,
      action: 'start',
      payload: {
        ...session.toMap(),
        if (targetMinutes != null) 'target_minutes': targetMinutes,
      },
    );
    return session;
  }

  Future<void> transferSession({
    required TableSession session,
    required BilliardTable targetTable,
  }) async {
    final database = await db;
    final updatedCount = await database.update(
      'sessions',
      {'table_id': targetTable.id, 'hourly_rate': targetTable.hourlyRate},
      where: 'id = ?',
      whereArgs: [session.id],
    );
    if (updatedCount == 0) {
      await database.update(
        'sessions',
        {'table_id': targetTable.id, 'hourly_rate': targetTable.hourlyRate},
        where: 'table_id = ? AND status = ?',
        whereArgs: [session.tableId, 'active'],
      );
    }
    await _enqueueSync(
      database,
      entityType: 'session',
      entityId: session.id,
      action: 'transfer',
      payload: {
        'session_id': session.id,
        'table_id': session.tableId,
        'target_table_id': targetTable.id,
      },
    );
  }

  Future<void> addOrderItem({
    required String sessionId,
    required MenuItem item,
    bool enqueueSync = true,
  }) async {
    final database = await db;
    final existing = await database.query(
      'order_items',
      where: 'session_id = ? AND menu_item_id = ?',
      whereArgs: [sessionId, item.id],
      limit: 1,
    );

    if (existing.isNotEmpty) {
      final current = OrderItem.fromMap(existing.first);
      final updated = OrderItem(
        id: current.id,
        sessionId: sessionId,
        menuItemId: item.id,
        name: item.name,
        price: item.price,
        quantity: current.quantity + 1,
      );
      await database.update(
        'order_items',
        updated.toMap(),
        where: 'id = ?',
        whereArgs: [current.id],
      );
      if (enqueueSync) {
        await _enqueueSync(
          database,
          entityType: 'order_item',
          entityId: updated.id,
          action: 'update',
          payload: updated.toMap(),
        );
      }
    } else {
      final order = OrderItem(
        id: _uuid.v4(),
        sessionId: sessionId,
        menuItemId: item.id,
        name: item.name,
        price: item.price,
        quantity: 1,
      );
      await database.insert('order_items', order.toMap());
      if (enqueueSync) {
        await _enqueueSync(
          database,
          entityType: 'order_item',
          entityId: order.id,
          action: 'create',
          payload: order.toMap(),
        );
      }
    }

    // Recalculate bar_total on session
    final orders = await getSessionOrders(sessionId);
    final barTotal = orders.fold<int>(0, (sum, o) => sum + o.total);
    await database.update(
      'sessions',
      {'bar_total': barTotal},
      where: 'id = ?',
      whereArgs: [sessionId],
    );
  }

  Future<void> syncSessionOrdersFromServer(
    String sessionId,
    List<dynamic> rawOrders,
  ) async {
    if (rawOrders.isEmpty) return;
    final database = await db;
    await database.transaction((txn) async {
      await txn.delete(
        'order_items',
        where: 'session_id = ?',
        whereArgs: [sessionId],
      );
      for (final raw in rawOrders) {
        if (raw is! Map) continue;
        final m = Map<String, dynamic>.from(raw);
        final qty = (m['quantity'] as num?)?.toInt() ?? 1;
        final unitPrice = (m['unit_price'] as num?)?.toInt() ?? 0;
        await txn.insert('order_items', {
          'id': 'srv-${m['id'] ?? _uuid.v4()}',
          'session_id': sessionId,
          'menu_item_id': (m['bar_item_id'] ?? m['menu_item_id'] ?? '').toString(),
          'name': (m['item_name'] ?? m['name'] ?? 'Mahsulot').toString(),
          'price': unitPrice,
          'quantity': qty,
        });
      }
    });
  }

  Future<TableSession> closeSession({
    required TableSession session,
    required String paymentMethod,
    int discountPercent = 0,
    String? debtorName,
    String? debtorPhone,
    DateTime? endedAt,
  }) async {
    final database = await db;
    final now = endedAt ?? DateTime.now();
    final rawTableTotal = session.calculateLiveTableAmount(now);
    final discountedRaw = rawTableTotal * (100 - discountPercent) / 100.0;
    final tableTotal = (discountedRaw / 100.0).round() * 100;
    final closed = TableSession(
      id: session.id,
      tableId: session.tableId,
      cashierId: session.cashierId,
      startedAt: session.startedAt,
      endedAt: now,
      hourlyRate: session.hourlyRate,
      nightRate: session.nightRate,
      targetMinutes: session.targetMinutes,
      tableTotal: tableTotal,
      barTotal: session.barTotal,
      paymentMethod: paymentMethod,
      status: 'closed',
    );
    // Ensure any local orphan active row for this table is marked closed, and upsert
    // closed.id so getClosedSessionIds() always knows this session (even if started on server).
    await database.update(
      'sessions',
      {'status': 'closed', 'ended_at': now.toIso8601String()},
      where: 'table_id = ? AND status = ?',
      whereArgs: [session.tableId, 'active'],
    );
    await database.insert(
      'sessions',
      closed.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    final closePayload = Map<String, dynamic>.from(closed.toMap());
    if (debtorName != null && debtorName.isNotEmpty) closePayload['debtor_name'] = debtorName;
    if (debtorPhone != null && debtorPhone.isNotEmpty) closePayload['debtor_phone'] = debtorPhone;
    await _enqueueSync(
      database,
      entityType: 'session',
      entityId: closed.id,
      action: 'close',
      payload: closePayload,
    );
    return closed;
  }

  Future<int> getTodayRevenue() async {
    final database = await db;
    final cutoff = DateTime.now().subtract(const Duration(hours: 24)).toIso8601String();
    final rows = await database.query(
      'sessions',
      where: 'status = ? AND ended_at >= ?',
      whereArgs: ['closed', cutoff],
    );
    return rows.fold<int>(
      0,
      (sum, r) => sum + (r['table_total'] as int? ?? 0) + (r['bar_total'] as int? ?? 0),
    );
  }

  Future<Map<String, int>> getAllSessionOrderTotals() async {
    final database = await db;
    final rows = await database.rawQuery(
      'SELECT session_id, COALESCE(SUM(price * quantity), 0) AS total FROM order_items GROUP BY session_id',
    );
    return {
      for (final r in rows)
        if (r['session_id'] != null)
          r['session_id'].toString(): (r['total'] as num?)?.toInt() ?? 0,
    };
  }

  Future<List<TableSession>> getClosedSessions({int limit = 50}) async {
    final database = await db;
    final rows = await database.query(
      'sessions',
      where: 'status = ?',
      whereArgs: ['closed'],
      orderBy: 'ended_at DESC',
      limit: limit,
    );
    return rows.map(TableSession.fromMap).toList();
  }

  Future<Set<String>> getClosedSessionIds() async {
    final database = await db;
    final rows = await database.query(
      'sessions',
      columns: ['id'],
      where: 'status = ?',
      whereArgs: ['closed'],
    );
    return rows.map((r) => r['id'].toString()).toSet();
  }

  Future<int> getPendingSyncCount() async {
    final database = await db;
    final res = await database.rawQuery(
      'SELECT COUNT(*) as cnt FROM sync_queue WHERE synced = 0',
    );
    return (res.first['cnt'] as int?) ?? 0;
  }

  Future<List<Map<String, dynamic>>> getUnsyncedItems() async {
    final database = await db;
    return database.query(
      'sync_queue',
      where: 'synced = 0',
      orderBy: 'created_at ASC',
      limit: 50,
    );
  }

  Future<void> markSynced(String queueId) async {
    final database = await db;
    await database.update(
      'sync_queue',
      {'synced': 1},
      where: 'id = ?',
      whereArgs: [queueId],
    );
  }

  Future<void> syncCatalogFromServer({
    required List<dynamic> tablesJson,
    required List<dynamic> barJson,
  }) async {
    final database = await db;
    await database.transaction((txn) async {
      if (tablesJson.isNotEmpty) {
        await txn.delete('billiard_tables');
        for (final t in tablesJson) {
          final m = t as Map<String, dynamic>;
          final tariff = m['tariff'] as Map<String, dynamic>?;
          final rate = ((tariff?['day_rate'] as num?) ?? 40000).round();
          final nightRate = ((tariff?['night_rate'] as num?) ?? rate).round();
          await txn.insert('billiard_tables', {
            'id': m['id'].toString(),
            'name': (m['name'] as String?) ?? 'Stol #${m['id']}',
            'type': (m['table_type'] as String?) ?? 'Oddiy',
            'hourly_rate': rate,
            'night_rate': nightRate,
          });
        }
      }

      if (barJson.isNotEmpty) {
        await txn.delete('menu_items');
        for (final b in barJson) {
          final m = b as Map<String, dynamic>;
          final cat = (m['category_name'] as String?) ??
              (m['category'] is Map
                  ? (m['category'] as Map)['name'] as String?
                  : m['category'] as String?) ??
              'Bar';
          await txn.insert('menu_items', {
            'id': m['id'].toString(),
            'name': (m['name'] as String?) ?? 'Mahsulot',
            'category': cat,
            'price': ((m['price'] as num?) ?? 0).round(),
            'stock_quantity': ((m['stock_qty'] as num?) ?? (m['stock_quantity'] as num?) ?? (m['stock'] as num?) ?? 0).round(),
            'image_url': (m['image_url'] as String?) ?? '',
            'barcode': (m['barcode'] as String?) ?? '',
          });
        }
      }
    });
  }

  Future<void> updateMenuItemBarcode(String id, String barcode) async {
    final database = await db;
    await database.update(
      'menu_items',
      {'barcode': barcode.trim()},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> enqueueAction({
    required String entityType,
    required String entityId,
    required String action,
    required Map<String, dynamic> payload,
  }) async {
    final database = await db;
    await _enqueueSync(
      database,
      entityType: entityType,
      entityId: entityId,
      action: action,
      payload: payload,
    );
  }

  Future<void> _enqueueSync(
    Database database, {
    required String entityType,
    required String entityId,
    required String action,
    required Map<String, dynamic> payload,
  }) async {
    await database.insert('sync_queue', {
      'id': _uuid.v4(),
      'entity_type': entityType,
      'entity_id': entityId,
      'action': action,
      'payload': jsonEncode(payload),
      'created_at': DateTime.now().toIso8601String(),
      'synced': 0,
    });
  }

  // --- Offline Reservations ---
  Future<List<Map<String, dynamic>>> getReservationsLocal() async {
    final database = await db;
    return database.query('reservations', orderBy: 'reserved_for ASC');
  }

  Future<void> saveReservationLocal({
    required String tableId,
    required String tableName,
    required String customerName,
    required String customerPhone,
    required String reservedFor,
  }) async {
    final database = await db;
    await database.insert('reservations', {
      'id': _uuid.v4(),
      'table_id': tableId,
      'table_name': tableName,
      'customer_name': customerName,
      'customer_phone': customerPhone,
      'reserved_for': reservedFor,
      'status': 'confirmed',
    });
  }

  Future<void> syncReservationsFromServer(List<dynamic> list) async {
    final database = await db;
    await database.transaction((txn) async {
      await txn.delete('reservations');
      for (final r in list) {
        final m = r as Map<String, dynamic>;
        await txn.insert('reservations', {
          'id': m['id'].toString(),
          'table_id': m['table_id']?.toString() ?? '',
          'table_name': m['table_name']?.toString() ?? '',
          'customer_name': (m['customer_name'] as String?) ?? '',
          'customer_phone': (m['phone'] as String?) ?? (m['customer_phone'] as String?) ?? '',
          'reserved_for': (m['reserved_for'] as String?) ?? '',
          'status': (m['status'] as String?) ?? 'confirmed',
        });
      }
    });
  }

  // --- Offline Debtors ---
  Future<List<Map<String, dynamic>>> getDebtorsLocal() async {
    final database = await db;
    return database.query('debtors', orderBy: 'created_at DESC');
  }

  Future<String> saveDebtorLocal({
    required String customerName,
    required String customerPhone,
    required int amount,
  }) async {
    final database = await db;
    final id = _uuid.v4();
    await database.insert('debtors', {
      'id': id,
      'customer_name': customerName,
      'customer_phone': customerPhone,
      'amount': amount,
      'paid_amount': 0,
      'status': 'open',
      'created_at': DateTime.now().toIso8601String(),
    });
    return id;
  }

  Future<void> payDebtorLocal(String id, int amount) async {
    final database = await db;
    final rows = await database.query('debtors', where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) return;
    final row = rows.first;
    final total = (row['amount'] as int?) ?? 0;
    final paid = ((row['paid_amount'] as int?) ?? 0) + amount;
    final status = paid >= total ? 'paid' : 'open';
    await database.update(
      'debtors',
      {'paid_amount': paid, 'status': status},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> syncDebtorsFromServer(List<dynamic> list) async {
    final database = await db;
    await database.transaction((txn) async {
      await txn.delete('debtors');
      for (final d in list) {
        final m = d as Map<String, dynamic>;
        await txn.insert('debtors', {
          'id': m['id'].toString(),
          'customer_name': (m['full_name'] as String?) ?? (m['customer_name'] as String?) ?? 'Qarzdor',
          'customer_phone': (m['phone'] as String?) ?? (m['customer_phone'] as String?) ?? '',
          'amount': ((m['total_debt'] as num?) ?? (m['amount'] as num?) ?? 0).round(),
          'paid_amount': ((m['paid_amount'] as num?) ?? 0).round(),
          'status': (m['status'] as String?) ?? 'open',
          'created_at': (m['created_at'] as String?) ?? DateTime.now().toIso8601String(),
        });
      }
    });
  }

  Future<void> setMeta(String key, String value) async {
    final database = await db;
    await database.insert(
      'app_meta',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<String?> getMeta(String key) async {
    final database = await db;
    final rows = await database.query('app_meta', where: 'key = ?', whereArgs: [key], limit: 1);
    if (rows.isEmpty) return null;
    return rows.first['value'] as String?;
  }

  // --- Offline Shift Expenses & Bar Sales ---
  Future<void> addShiftExpenseLocal(String reason, int amount) async {
    final database = await db;
    await database.insert('shift_expenses', {
      'id': _uuid.v4(),
      'reason': reason,
      'amount': amount,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  Future<List<Map<String, dynamic>>> getShiftExpensesLocal() async {
    final database = await db;
    return database.query('shift_expenses', orderBy: 'created_at DESC');
  }

  Future<void> saveBarSaleLocal({
    required List<Map<String, dynamic>> items,
    required int totalAmount,
    required String paymentMethod,
  }) async {
    final database = await db;
    await database.insert('bar_sales', {
      'id': _uuid.v4(),
      'items_json': jsonEncode(items),
      'total_amount': totalAmount,
      'payment_method': paymentMethod,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  Future<List<Map<String, dynamic>>> getBarSalesLocal({int limit = 50}) async {
    final database = await db;
    return database.query('bar_sales', orderBy: 'created_at DESC', limit: limit);
  }

  Future<void> decrementMenuItemStock(String id, int qty) async {
    final database = await db;
    await database.rawUpdate(
      'UPDATE menu_items SET stock_quantity = MAX(0, COALESCE(stock_quantity, 0) - ?) WHERE id = ?',
      [qty, id],
    );
  }

  Future<bool> hasAnyCashier() async {
    final database = await db;
    final rows = await database.query('cashiers', limit: 1);
    return rows.isNotEmpty;
  }

  Future<void> deleteCashierByPin(String pin) async {
    final database = await db;
    await database.delete('cashiers', where: 'pin = ?', whereArgs: [pin]);
  }

  Future<void> deleteCashierById(String id) async {
    final database = await db;
    await database.delete('cashiers', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> clearClubCache() async {
    final database = await db;
    await database.transaction((txn) async {
      await txn.delete('cashiers');
      await txn.delete('billiard_tables');
      await txn.delete('menu_items');
      await txn.delete('reservations');
      await txn.delete('debtors');
    });
  }
}
