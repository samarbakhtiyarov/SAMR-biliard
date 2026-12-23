class Cashier {
  final String id;
  final String name;
  final String pin;
  final String role; // 'admin' | 'cashier'

  Cashier({
    required this.id,
    required this.name,
    required this.pin,
    this.role = 'cashier',
  });

  factory Cashier.fromMap(Map<String, dynamic> map) => Cashier(
        id: map['id'] as String,
        name: map['name'] as String,
        pin: map['pin'] as String,
        role: map['role'] as String? ?? 'cashier',
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'pin': pin,
        'role': role,
      };
}

class BilliardTable {
  final String id;
  final String name;
  final String type; // 'Oddiy' | 'VIP'
  final int hourlyRate; // day_rate UZS per hour
  final int nightRate; // night_rate UZS per hour

  BilliardTable({
    required this.id,
    required this.name,
    required this.type,
    required this.hourlyRate,
    int? nightRate,
  }) : nightRate = nightRate ?? hourlyRate;

  int get currentRate {
    final hour = DateTime.now().hour;
    return (hour >= 18 || hour < 8) ? nightRate : hourlyRate;
  }

  factory BilliardTable.fromMap(Map<String, dynamic> map) => BilliardTable(
        id: map['id'] as String,
        name: map['name'] as String,
        type: map['type'] as String,
        hourlyRate: map['hourly_rate'] as int,
        nightRate: map['night_rate'] as int? ?? map['hourly_rate'] as int,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'type': type,
        'hourly_rate': hourlyRate,
        'night_rate': nightRate,
      };
}

class TableSession {
  final String id; // UUID
  final String tableId;
  final String cashierId;
  final DateTime startedAt;
  final DateTime? endedAt;
  final int hourlyRate;
  final int tableTotal;
  final int barTotal;
  final String? paymentMethod; // 'cash' | 'card'
  final String status; // 'active' | 'closed'

  TableSession({
    required this.id,
    required this.tableId,
    required this.cashierId,
    required this.startedAt,
    this.endedAt,
    required this.hourlyRate,
    this.tableTotal = 0,
    this.barTotal = 0,
    this.paymentMethod,
    this.status = 'active',
  });

  int get grandTotal => tableTotal + barTotal;

  int calculateLiveTableAmount(DateTime now) {
    final end = endedAt ?? now;
    final seconds = end.difference(startedAt).inSeconds;
    if (seconds <= 0) return 0;
    // Round up to nearest 100 UZS
    final raw = (seconds / 3600.0) * hourlyRate;
    return ((raw / 100).ceil()) * 100;
  }

  factory TableSession.fromMap(Map<String, dynamic> map) => TableSession(
        id: map['id'] as String,
        tableId: map['table_id'] as String,
        cashierId: map['cashier_id'] as String,
        startedAt: DateTime.parse(map['started_at'] as String),
        endedAt: map['ended_at'] != null
            ? DateTime.parse(map['ended_at'] as String)
            : null,
        hourlyRate: map['hourly_rate'] as int,
        tableTotal: map['table_total'] as int? ?? 0,
        barTotal: map['bar_total'] as int? ?? 0,
        paymentMethod: map['payment_method'] as String?,
        status: map['status'] as String? ?? 'active',
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'table_id': tableId,
        'cashier_id': cashierId,
        'started_at': startedAt.toIso8601String(),
        'ended_at': endedAt?.toIso8601String(),
        'hourly_rate': hourlyRate,
        'table_total': tableTotal,
        'bar_total': barTotal,
        'payment_method': paymentMethod,
        'status': status,
      };
}

class MenuItem {
  final String id;
  final String name;
  final String category;
  final int price;
  final String imageUrl;

  MenuItem({
    required this.id,
    required this.name,
    required this.category,
    required this.price,
    this.imageUrl = '',
  });

  factory MenuItem.fromMap(Map<String, dynamic> map) => MenuItem(
        id: map['id'] as String,
        name: map['name'] as String,
        category: map['category'] as String,
        price: map['price'] as int,
        imageUrl: (map['image_url'] as String?) ?? '',
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'category': category,
        'price': price,
        'image_url': imageUrl,
      };
}

class OrderItem {
  final String id; // UUID
  final String sessionId;
  final String menuItemId;
  final String name;
  final int price;
  final int quantity;

  OrderItem({
    required this.id,
    required this.sessionId,
    required this.menuItemId,
    required this.name,
    required this.price,
    required this.quantity,
  });

  int get total => price * quantity;

  factory OrderItem.fromMap(Map<String, dynamic> map) => OrderItem(
        id: map['id'] as String,
        sessionId: map['session_id'] as String,
        menuItemId: map['menu_item_id'] as String,
        name: map['name'] as String,
        price: map['price'] as int,
        quantity: map['quantity'] as int,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'session_id': sessionId,
        'menu_item_id': menuItemId,
        'name': name,
        'price': price,
        'quantity': quantity,
      };
}
