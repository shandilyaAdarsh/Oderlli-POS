import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../theme/theme.dart';
import '../../providers/providers.dart';
import '../../models/models.dart';
import '../../routes/app_routes.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/extensions/extensions.dart';

class OrdersScreen extends ConsumerStatefulWidget {
  const OrdersScreen({super.key});

  @override
  ConsumerState<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends ConsumerState<OrdersScreen> {
  String _statusFilter = 'all'; // 'all' | 'pending' | 'preparing' | 'served' | 'completed' | 'cancelled'
  String _searchQuery = '';

  Color _statusColor(OrderStatus status) {
    return switch (status) {
      OrderStatus.pending => const Color(0xFFF59E0B),
      OrderStatus.accepted || OrderStatus.preparing => const Color(0xFF3B82F6),
      OrderStatus.ready => const Color(0xFF22C55E),
      OrderStatus.served => const Color(0xFF6366F1),
      OrderStatus.completed => const Color(0xFF10B981),
      OrderStatus.cancelled || OrderStatus.syncConflict => const Color(0xFFEF4444),
    };
  }

  Color _statusBg(OrderStatus status) {
    return _statusColor(status).withValues(alpha: 0.12);
  }

  String _statusLabel(OrderStatus status) {
    return switch (status) {
      OrderStatus.pending => 'Pending',
      OrderStatus.accepted => 'Accepted',
      OrderStatus.preparing => 'Preparing',
      OrderStatus.ready => 'Ready',
      OrderStatus.served => 'Served',
      OrderStatus.completed => 'Completed',
      OrderStatus.cancelled => 'Cancelled',
      OrderStatus.syncConflict => 'Sync Conflict',
    };
  }

  Future<void> _pickCustomDateRange() async {
    final current = ref.read(ordersPageFilterProvider);
    final now = DateTime.now();
    final initialRange = (current.from != null && current.to != null)
        ? DateTimeRange(start: current.from!, end: current.to!)
        : DateTimeRange(start: now.subtract(const Duration(days: 30)), end: now);

    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2024, 1, 1),
      lastDate: now.add(const Duration(days: 1)),
      initialDateRange: initialRange,
    );
    if (picked == null || !mounted) return;

    final start = DateTime(picked.start.year, picked.start.month, picked.start.day);
    final end = DateTime(picked.end.year, picked.end.month, picked.end.day, 23, 59, 59, 999);
    ref.read(ordersPageFilterProvider.notifier).state = OrdersPageFilter(
      preset: OrderDateRangePreset.custom,
      from: start,
      to: end,
    );
  }

  void _refreshOrders() {
    ref.invalidate(ordersPageProvider);
    ref.read(ordersProvider.notifier).fetchOrders();
  }

  @override
  Widget build(BuildContext context) {
    final ordersAsync = ref.watch(ordersPageProvider);
    final dateFilter = ref.watch(ordersPageFilterProvider);

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Column(
          children: [
            // ── Header ────────────────────────────────────────────────────
            Container(
              padding: EdgeInsets.symmetric(horizontal: 24.w, vertical: 14.h),
              decoration: BoxDecoration(
                color: AppColors.surface,
                border: Border(bottom: BorderSide(color: AppColors.border)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            InkWell(
                              onTap: () => context.go(AppRoutes.dashboard),
                              borderRadius: BorderRadius.circular(10.r),
                              child: Container(
                                padding: EdgeInsets.all(8.r),
                                decoration: BoxDecoration(
                                  color: AppColors.surfaceVariant,
                                  borderRadius: BorderRadius.circular(10.r),
                                ),
                                child: Icon(Icons.arrow_back_ios_new, color: AppColors.textPrimary, size: 18),
                              ),
                            ),
                            Gap(12.w),
                            Text(
                              'Orders',
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 22.sp,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            Gap(10.w),
                            ordersAsync.when(
                              data: (orders) => Container(
                                padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 4.h),
                                decoration: BoxDecoration(
                                  color: AppColors.surfaceVariant,
                                  borderRadius: BorderRadius.circular(8.r),
                                ),
                                child: Text(
                                  '${orders.length} orders',
                                  style: TextStyle(color: AppColors.textSecondary, fontSize: 12.sp),
                                ),
                              ),
                              loading: () => const SizedBox.shrink(),
                              error: (_, _) => const SizedBox.shrink(),
                            ),
                          ],
                        ),
                      ),
                      InkWell(
                        onTap: _refreshOrders,
                        borderRadius: BorderRadius.circular(8.r),
                        child: Container(
                          padding: EdgeInsets.all(8.r),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceVariant,
                            borderRadius: BorderRadius.circular(8.r),
                          ),
                          child: Icon(Icons.refresh, color: AppColors.textSecondary, size: 18),
                        ),
                      ),
                    ],
                  ),
                  Gap(10.h),
                  // Past orders date-range selector
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _buildDateChip('Last 7 Days', OrderDateRangePreset.last7Days, dateFilter),
                        Gap(8.w),
                        _buildDateChip('Last 30 Days', OrderDateRangePreset.last30Days, dateFilter),
                        Gap(8.w),
                        _buildDateChip('All Past', OrderDateRangePreset.allTime, dateFilter),
                        Gap(8.w),
                        _buildCustomDateChip(dateFilter),
                      ],
                    ),
                  ),
                  Gap(8.h),
                  // Order status filter chips
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _buildFilterChip('All', 'all'),
                        Gap(8.w),
                        _buildFilterChip('Pending', 'pending'),
                        Gap(8.w),
                        _buildFilterChip('Preparing', 'preparing'),
                        Gap(8.w),
                        _buildFilterChip('Served', 'served'),
                        Gap(8.w),
                        _buildFilterChip('Completed', 'completed'),
                        Gap(8.w),
                        _buildFilterChip('Cancelled', 'cancelled'),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // ── Search bar ────────────────────────────────────────────────
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 24.w, vertical: 12.h),
              child: TextField(
                onChanged: (v) => setState(() => _searchQuery = v.toLowerCase()),
                style: TextStyle(color: AppColors.textPrimary),
                decoration: InputDecoration(
                  hintText: 'Search by table, order #, or customer...',
                  hintStyle: TextStyle(color: AppColors.textTertiary),
                  prefixIcon: Icon(Icons.search, color: AppColors.textTertiary),
                  filled: true,
                  fillColor: AppColors.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10.r),
                    borderSide: BorderSide(color: AppColors.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10.r),
                    borderSide: BorderSide(color: AppColors.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10.r),
                    borderSide: BorderSide(color: AppColors.primary),
                  ),
                  contentPadding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 12.h),
                ),
              ),
            ),

            // ── Orders List ───────────────────────────────────────────────
            Expanded(
              child: ordersAsync.when(
                loading: () => const Center(child: CircularProgressIndicator(color: AppColors.primary)),
                error: (err, _) => Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.wifi_off, size: 48.sp, color: AppColors.textTertiary),
                      Gap(16.h),
                      Text('Could not load orders', style: TextStyle(color: AppColors.textPrimary, fontSize: 16.sp)),
                      Gap(8.h),
                      Text(err.toString(), style: TextStyle(color: AppColors.textSecondary), textAlign: TextAlign.center),
                      Gap(16.h),
                      OutlinedButton(
                        onPressed: _refreshOrders,
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
                data: (allOrders) {
                  final filtered = allOrders.where((o) {
                    if (_statusFilter == 'pending' && o.status != OrderStatus.pending) return false;
                    if (_statusFilter == 'preparing' &&
                        o.status != OrderStatus.preparing &&
                        o.status != OrderStatus.accepted &&
                        o.status != OrderStatus.ready) {
                      return false;
                    }
                    if (_statusFilter == 'served' && o.status != OrderStatus.served) return false;
                    if (_statusFilter == 'completed' && o.status != OrderStatus.completed) return false;
                    if (_statusFilter == 'cancelled' && o.status != OrderStatus.cancelled) return false;
                    if (_searchQuery.isNotEmpty) {
                      final tableStr = '${o.tableNumber} ${o.displayTableName}'.toLowerCase();
                      final orderNum = o.orderNumber?.toLowerCase() ?? '';
                      final customer = (o.notes ?? o.servedBy ?? '').toLowerCase();
                      return tableStr.contains(_searchQuery) ||
                          orderNum.contains(_searchQuery) ||
                          o.id.toLowerCase().contains(_searchQuery) ||
                          customer.contains(_searchQuery);
                    }
                    return true;
                  }).toList()
                    ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

                  if (filtered.isEmpty) {
                    return Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.receipt_long_outlined, size: 48.sp, color: AppColors.textTertiary),
                          Gap(12.h),
                          Text('No orders found', style: TextStyle(color: AppColors.textSecondary, fontSize: 16.sp)),
                        ],
                      ),
                    );
                  }

                  return ListView.separated(
                    padding: EdgeInsets.symmetric(horizontal: 24.w, vertical: 8.h),
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => Divider(color: AppColors.border, height: 1),
                    itemBuilder: (context, i) => _buildOrderRow(filtered[i]),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDateChip(String label, OrderDateRangePreset preset, OrdersPageFilter current) {
    final isSelected = current.preset == preset;
    return _chipButton(
      label: label,
      isSelected: isSelected,
      onTap: () {
        ref.read(ordersPageFilterProvider.notifier).state = OrdersPageFilter(preset: preset);
      },
    );
  }

  Widget _buildCustomDateChip(OrdersPageFilter current) {
    final isSelected = current.preset == OrderDateRangePreset.custom;
    final label = (isSelected && current.from != null && current.to != null)
        ? '${DateFormat('MMM d').format(current.from!)} - ${DateFormat('MMM d').format(current.to!)}'
        : 'Date Range';
    return _chipButton(
      label: label,
      icon: Icons.calendar_today_outlined,
      isSelected: isSelected,
      onTap: _pickCustomDateRange,
    );
  }

  Widget _buildFilterChip(String label, String value) {
    return _chipButton(
      label: label,
      isSelected: _statusFilter == value,
      onTap: () => setState(() => _statusFilter = value),
    );
  }

  Widget _chipButton({
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
    IconData? icon,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10.r),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 8.h),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.sidebarActiveBg : Colors.transparent,
          borderRadius: BorderRadius.circular(10.r),
          border: Border.all(color: isSelected ? AppColors.primary : AppColors.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 14.sp, color: isSelected ? AppColors.sidebarActive : AppColors.textSecondary),
              Gap(6.w),
            ],
            Text(
              label,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 13.sp,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                color: isSelected ? AppColors.sidebarActive : AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOrderRow(Order order) {
    final statusColor = _statusColor(order.status);
    final timeLabel = DateFormat('hh:mm a').format(order.createdAt);
    final dateLabel = order.createdAt.shortDate;
    final total = order.grandTotalMinor > 0
        ? CurrencyFormatter.format(order.grandTotalMinor / 100.0)
        : (order.total > 0 ? CurrencyFormatter.format(order.total) : '—');

    return InkWell(
      onTap: () {
        // Navigate to checkout/billing for this order
        ref.read(activeTableIdProvider.notifier).state = order.tableId;
        ref.read(activeBillProvider.notifier).setOrder(order);
        context.go(AppRoutes.billing);
      },
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 14.h),
        child: Row(
          children: [
            // Status indicator
            Container(
              width: 4.w,
              height: 52.h,
              decoration: BoxDecoration(
                color: statusColor,
                borderRadius: BorderRadius.circular(2.r),
              ),
            ),
            Gap(16.w),

            // Order info
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        order.displayTableName,
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 15.sp,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      if (order.orderNumber != null) ...[
                        Gap(8.w),
                        Flexible(
                          child: Text(
                            '#${order.orderNumber}',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.sp,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  Gap(4.h),
                  Text(
                    '${order.items.length} item${order.items.length != 1 ? 's' : ''}'
                    '${order.servedBy != null ? ' · ${order.servedBy}' : ''}'
                    ' · $timeLabel, $dateLabel',
                    style: TextStyle(
                      fontSize: 12.sp,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),

            Gap(16.w),

            // Amount
            Text(
              total,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 15.sp,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),

            Gap(12.w),

            // Status badge
            Container(
              padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 5.h),
              decoration: BoxDecoration(
                color: _statusBg(order.status),
                borderRadius: BorderRadius.circular(6.r),
              ),
              child: Text(
                _statusLabel(order.status),
                style: TextStyle(
                  fontSize: 11.sp,
                  fontWeight: FontWeight.w700,
                  color: statusColor,
                ),
              ),
            ),

            Gap(8.w),
            Icon(Icons.chevron_right, color: AppColors.textTertiary, size: 20),
          ],
        ),
      ),
    );
  }
}
