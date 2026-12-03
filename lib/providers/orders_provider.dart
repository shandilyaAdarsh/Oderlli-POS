import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/constants/app_config.dart';
import '../models/models.dart';
import 'customer_provider.dart';
import '../core/repositories/order_repository.dart';
import '../core/repositories/cart_repository.dart';
import 'pos_cart_provider.dart';
import 'table_provider.dart';
import 'auth_provider.dart';


// ─── Infrastructure Providers ─────────────────────────────────────────────────

final orderRepositoryProvider = Provider<OrderRepository>((ref) {
  final service = ref.watch(orderServiceProvider);
  final cartService = ref.watch(cartServiceProvider);
  final conn = ref.watch(connectivityServiceProvider);
  final secureStorage = ref.watch(secureStorageProvider);
  return OrderRepository(service, cartService, conn, secureStorage);
});

// ─── Orders Page History Filter ───────────────────────────────────────────────

enum OrderDateRangePreset { last7Days, last30Days, allTime, custom }

class OrdersPageFilter {
  final OrderDateRangePreset preset;
  final DateTime? from;
  final DateTime? to;

  const OrdersPageFilter({
    this.preset = OrderDateRangePreset.last30Days,
    this.from,
    this.to,
  });

  ({int? days, DateTime? from, DateTime? to, bool all, int limit}) toQueryArgs() {
    return switch (preset) {
      OrderDateRangePreset.last7Days => (days: 7, from: null, to: null, all: false, limit: 200),
      OrderDateRangePreset.last30Days => (days: 30, from: null, to: null, all: false, limit: 500),
      OrderDateRangePreset.allTime => (days: null, from: null, to: null, all: true, limit: 500),
      OrderDateRangePreset.custom => (days: null, from: from, to: to, all: false, limit: 500),
    };
  }

  @override
  bool operator ==(Object other) =>
      other is OrdersPageFilter &&
      other.preset == preset &&
      other.from == from &&
      other.to == to;

  @override
  int get hashCode => Object.hash(preset, from, to);
}

final ordersPageFilterProvider = StateProvider<OrdersPageFilter>((ref) {
  return const OrdersPageFilter();
});

List<Order> _mapSummariesToOrders(
  List<OrderSummary> summaryList,
  List<TableModel> tables,
) {
  return summaryList.map((summary) {
    final matchingTable = tables.firstWhere(
      (t) => t.id == summary.tableId,
      orElse: () => TableModel(
        id: summary.tableId,
        tableName: 'Table',
        capacity: 4,
        status: POSTableStatus.available,
        sectionName: '',
        floorName: '',
      ),
    );
    final rawTableName = matchingTable.tableName;
    final parsedDigits = RegExp(r'\d+').firstMatch(rawTableName)?.group(0);
    final tableNum = int.tryParse(parsedDigits ?? '') ?? int.tryParse(rawTableName) ?? 0;

    final customerStr = summary.customerName != null && summary.customerName!.isNotEmpty
        ? 'Customer: ${summary.customerName}'
        : null;
    final effectiveNotes = summary.orderNotes ?? customerStr;

    return Order(
      id: summary.id,
      tableId: summary.tableId,
      tableNumber: tableNum,
      tableName: rawTableName,
      orderNumber: summary.orderNumber,
      items: summary.items.map((i) => OrderItem(
        id: '',
        menuItemId: '',
        itemNameSnapshot: i.name,
        unitPriceMinor: i.unitPriceMinor,
        quantity: i.qty,
      )).toList(),
      createdAt: summary.createdAt,
      status: summary.status,
      notes: effectiveNotes,
      grandTotalMinor: summary.grandTotalMinor,
      customerPaymentIntent: summary.customerPaymentIntent,
    );
  }).toList();
}

final ordersPageProvider = FutureProvider.autoDispose<List<Order>>((ref) async {
  final session = ref.watch(
    authProvider.select((s) => (userId: s.user?.id, branchId: s.branchId)),
  );
  if (session.userId == null) return [];
  final branchId = session.branchId;
  if (branchId == null) {
    if (AppConfig.allowMockFallbackInDebug) return [];
    throw Exception('No branchId context configured. Please verify your login session.');
  }

  final filter = ref.watch(ordersPageFilterProvider);
  final args = filter.toQueryArgs();
  final summaryList = await ref.read(orderRepositoryProvider).getOrders(
    branchId: branchId,
    days: args.days,
    from: args.from,
    to: args.to,
    all: args.all,
    limit: args.limit,
  );
  final tables = ref.read(posTablesProvider).valueOrNull ?? [];
  return _mapSummariesToOrders(summaryList, tables);
});

// ─── Orders Provider & Notifier ───────────────────────────────────────────────

final ordersProvider =
    AsyncNotifierProvider<OrdersNotifier, List<Order>>(OrdersNotifier.new);

class OrdersNotifier extends AsyncNotifier<List<Order>> {
  OrderRepository get repository => ref.watch(orderRepositoryProvider);

  @override
  FutureOr<List<Order>> build() async {
    final session = ref.watch(
      authProvider.select((s) => (userId: s.user?.id, branchId: s.branchId)),
    );
    return _fetchOrders(userId: session.userId, branchId: session.branchId);
  }

  Future<List<Order>> _fetchOrders({String? userId, String? branchId}) async {
    final effectiveUserId = userId ?? ref.read(authProvider).user?.id;
    if (effectiveUserId == null) return [];
    final effectiveBranchId = branchId ?? ref.read(cartSessionIdsProvider).branchId;
    if (effectiveBranchId == null) {
      if (AppConfig.allowMockFallbackInDebug) {
        return [];
      }
      throw Exception('No branchId context configured. Please verify your login session.');
    }

    final summaryList = await repository.getOrders(branchId: effectiveBranchId);
    final tables = ref.read(posTablesProvider).valueOrNull ?? [];
    return _mapSummariesToOrders(summaryList, tables);
  }

  Future<void> fetchOrders() async {
    if (!state.hasValue) {
      state = const AsyncLoading();
    }
    try {
      final orderList = await _fetchOrders();
      state = AsyncData(orderList);
      ref.invalidate(ordersPageProvider);
    } catch (e, stackTrace) {
      if (state.valueOrNull == null || state.valueOrNull!.isEmpty) {
        state = AsyncError(e, stackTrace);
      }
      if (kDebugMode) {
        debugPrint('[OrdersNotifier] fetchOrders failed: $e');
      }
    }
  }

  Future<Order> checkout({
    required String tenantId,
    required String branchId,
    required String tableId,
    required String cartId,
    required int expectedCartRevision,
    String? orderNotes,
  }) async {
    debugPrint('[DEBUG] orders_provider checkout: tableId=$tableId, cartId=$cartId');
    debugPrint('[DEBUG] checkout tableId=$tableId');

    // 1. Pre-condition Validation
    final cartState = ref.read(posCartProvider);
    if (cartState.items.isEmpty) {
      throw const CartValidationException('Pre-checkout Validation Failed: Cart is empty.');
    }

    final selectedTableId = ref.read(cartSelectedTableProvider);
    debugPrint('[DEBUG] selectedTableId=$selectedTableId');
    if (selectedTableId == null || selectedTableId != tableId) {
      throw const CartValidationException('Pre-checkout Validation Failed: Selected table mismatch.');
    }

    try {
      String finalCartId = cartId;
      int finalCartRevision = expectedCartRevision;

      final counterTable = ref.read(counterTableProvider);
      final isCounter = counterTable != null && tableId == counterTable.id;
      if (isCounter || finalCartId.isEmpty) {
        debugPrint('[DEBUG] Syncing cart to backend for tableId=$tableId...');
        final itemsToSync = cartState.items.map((item) => {
          'menuItem': item.menuItem,
          'quantity': item.qty,
          'notes': item.notes,
          'selectedModifiers': item.selectedModifiers,
        }).toList();

        final backendCart = await ref.read(cartRepositoryProvider).syncCartToBackend(
          tenantId: tenantId,
          branchId: branchId,
          tableId: tableId,
          items: itemsToSync,
        );

        finalCartId = backendCart.id;
        finalCartRevision = backendCart.versionNum;
        debugPrint('[DEBUG] Sync completed. finalCartId=$finalCartId, versionNum=$finalCartRevision');
      }

      final customerDetails = ref.read(customerDetailsProvider);

      debugPrint('[DEBUG] Proceeding to repository checkout with finalCartId=$finalCartId');
      // 2. Perform checkout REST API request via repository
      final newOrder = await repository.checkout(
        tenantId: tenantId,
        branchId: branchId,
        tableId: tableId,
        cartId: finalCartId,
        expectedCartRevision: finalCartRevision,
        orderNotes: orderNotes,
        customerName: customerDetails.name,
        customerPhone: customerDetails.phone,
      );

      // 3. Clear/Refresh active cart
      ref.read(posCartProvider.notifier).clear();

      // 4. Refresh POS tables so floor plan is updated
      ref.read(posTablesProvider.notifier).refreshTables();

      // 5. Re-fetch branch orders list
      await fetchOrders();

      return newOrder;
    } catch (e) {
      rethrow;
    }
  }

  void addOrder(Order order) {
    final oldData = state.valueOrNull ?? [];
    state = AsyncData([...oldData, order]);
  }

  void updateStatus(String orderId, OrderStatus status) {
    final oldData = state.valueOrNull ?? [];
    final idx = oldData.indexWhere((o) => o.id == orderId);
    if (idx != -1) {
      final updated = List<Order>.from(oldData);
      updated[idx] = updated[idx].copyWith(status: status, updatedAt: DateTime.now());
      state = AsyncData(updated);
    }
  }

  void addItemToOrder(String orderId, OrderItem item) {
    final oldData = state.valueOrNull ?? [];
    final idx = oldData.indexWhere((o) => o.id == orderId);
    if (idx != -1) {
      final updated = List<Order>.from(oldData);
      updated[idx] = updated[idx].copyWith(items: [...updated[idx].items, item]);
      state = AsyncData(updated);
    }
  }

  void removeItemFromOrder(String orderId, String itemId) {
    final oldData = state.valueOrNull ?? [];
    final idx = oldData.indexWhere((o) => o.id == orderId);
    if (idx != -1) {
      final updated = List<Order>.from(oldData);
      updated[idx] = updated[idx].copyWith(
        items: updated[idx].items.where((i) => i.id != itemId).toList(),
      );
      state = AsyncData(updated);
    }
  }

  void cancelOrder(String orderId) {
    updateStatus(orderId, OrderStatus.cancelled);
  }
}

// ─── Active & Filtered Orders Providers ──────────────────────────────────────

/// Active orders (not completed / cancelled).
final activeOrdersProvider = Provider<List<Order>>((ref) {
  final list = ref.watch(ordersProvider).valueOrNull ?? [];
  return list.where((o) {
    return o.status != OrderStatus.completed &&
        o.status != OrderStatus.cancelled;
  }).toList();
});

/// Orders by status.
final ordersByStatusProvider =
    Provider.family<List<Order>, OrderStatus>((ref, status) {
  final list = ref.watch(ordersProvider).valueOrNull ?? [];
  return list.where((o) => o.status == status).toList();
});
