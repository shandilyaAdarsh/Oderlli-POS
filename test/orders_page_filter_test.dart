import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orderlli_pos/core/repositories/order_repository.dart';
import 'package:orderlli_pos/core/services/cart_service.dart';
import 'package:orderlli_pos/core/services/connectivity_service.dart';
import 'package:orderlli_pos/core/services/order_service.dart';
import 'package:orderlli_pos/core/services/secure_storage_service.dart';
import 'package:orderlli_pos/models/models.dart';
import 'package:orderlli_pos/providers/providers.dart';
import 'package:orderlli_pos/screens/orders/orders_screen.dart';

class _FakeOrderService extends OrderService {
  _FakeOrderService() : super(null);
}

class _FakeCartService extends CartService {
  _FakeCartService() : super(null);
}

class _FakeOrderRepository extends OrderRepository {
  _FakeOrderRepository()
      : super(
          _FakeOrderService(),
          _FakeCartService(),
          ConnectivityService(),
          SecureStorageService(),
        );

  final List<({String branchId, int? days, DateTime? from, DateTime? to, bool all, int? limit})>
      calls = [];

  @override
  Future<List<OrderSummary>> getOrders({
    required String branchId,
    String? status,
    int? days,
    DateTime? from,
    DateTime? to,
    bool all = false,
    int? limit,
  }) async {
    calls.add((
      branchId: branchId,
      days: days,
      from: from,
      to: to,
      all: all,
      limit: limit,
    ));
    return [
      OrderSummary(
        id: 'ord-old-1',
        orderNumber: 'ORD-261120-0005',
        status: OrderStatus.completed,
        createdAt: DateTime.utc(2026, 11, 20, 15, 37),
        tableId: 'tbl-1',
        grandTotalMinor: 45000,
      ),
      OrderSummary(
        id: 'ord-cancel-1',
        orderNumber: 'ORD-261118-0002',
        status: OrderStatus.cancelled,
        createdAt: DateTime.utc(2026, 11, 18, 12, 0),
        tableId: 'tbl-2',
        grandTotalMinor: 12000,
      ),
    ];
  }
}

void main() {
  test('OrdersPageFilter maps presets to exact backend query args', () {
    expect(
      const OrdersPageFilter().toQueryArgs(),
      (days: 30, from: null, to: null, all: false, limit: 500),
    );
    expect(
      const OrdersPageFilter(preset: OrderDateRangePreset.last7Days).toQueryArgs(),
      (days: 7, from: null, to: null, all: false, limit: 200),
    );
    expect(
      const OrdersPageFilter(preset: OrderDateRangePreset.allTime).toQueryArgs(),
      (days: null, from: null, to: null, all: true, limit: 500),
    );
    final from = DateTime.utc(2026, 11, 1);
    final to = DateTime.utc(2026, 11, 21);
    expect(
      OrdersPageFilter(preset: OrderDateRangePreset.custom, from: from, to: to).toQueryArgs(),
      (days: null, from: from, to: to, all: false, limit: 500),
    );
  });

  testWidgets('OrdersScreen filters past orders by date preset and status', (tester) async {
    final repo = _FakeOrderRepository();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          orderRepositoryProvider.overrideWithValue(repo),
          ordersPageProvider.overrideWith((ref) async {
            final filter = ref.watch(ordersPageFilterProvider);
            final args = filter.toQueryArgs();
            final summaries = await ref.read(orderRepositoryProvider).getOrders(
              branchId: 'branch-1',
              days: args.days,
              from: args.from,
              to: args.to,
              all: args.all,
              limit: args.limit,
            );
            return summaries
                .map((s) => Order(
                      id: s.id,
                      tableId: s.tableId,
                      tableNumber: 1,
                      tableName: 'Table 1',
                      orderNumber: s.orderNumber,
                      items: const [],
                      createdAt: s.createdAt,
                      status: s.status,
                      grandTotalMinor: s.grandTotalMinor,
                    ))
                .toList();
          }),
        ],
        child: ScreenUtilInit(
          designSize: const Size(1280, 800),
          builder: (_, _) => const MaterialApp(home: OrdersScreen()),
        ),
      ),
    );

    await tester.pumpAndSettle();

    // Default loads Last 30 Days with limit 500 and displays both past orders
    expect(repo.calls.last.days, 30);
    expect(repo.calls.last.limit, 500);
    expect(find.text('#ORD-261120-0005'), findsOneWidget);
    expect(find.text('#ORD-261118-0002'), findsOneWidget);

    // Tap "All Past" -> triggers all=true backend query
    await tester.tap(find.text('All Past'));
    await tester.pumpAndSettle();
    expect(repo.calls.last.all, true);

    // Filter status by Cancelled
    final cancelledChip = find.text('Cancelled').first;
    await tester.ensureVisible(cancelledChip);
    await tester.tap(cancelledChip);
    await tester.pumpAndSettle();
    expect(find.text('#ORD-261118-0002'), findsOneWidget);
    expect(find.text('#ORD-261120-0005'), findsNothing);
  });
}
