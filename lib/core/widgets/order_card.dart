import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show NumberFormat;
import '../../shared/models/order.dart';
import '../utils/phone_utils.dart';
import 'order_qr_dialog.dart';
import 'status_chip.dart';

String formatMoney(num value) => NumberFormat('#,##0.##', 'en').format(value);

class OrderCard extends StatelessWidget {
  const OrderCard({
    super.key,
    required this.order,
    this.onCancel,
    this.extra = const [],
    this.showMerchant = false,
  });
  final Order order;
  final VoidCallback? onCancel;
  final List<Widget> extra;
  final bool showMerchant;

  @override
  Widget build(BuildContext context) {
    final color = switch (order.status) {
      'returned' => Colors.red,
      'cancelled' => Colors.grey,
      _ => Colors.transparent,
    };
    final name = order.text('customer_name');
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: color, width: 2),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SelectableText(order.text('tracking_code'),
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                StatusChip(order.status),
              ]),
          Text('$name، ${order.text('customer_city')}'),
          Text(order.text('customer_address')),
          Text('المسار: ${order.text('route_tag')}'),
          Text('البضاعة: ${formatMoney(order.money('goods_price'))}   '
              'التوصيل: ${formatMoney(order.money('delivery_fee'))}   '
              'المطلوب: ${formatMoney(order.money('total_cod'))} '
              '${order.text('currency')}'),
          if (showMerchant)
            Text('المتجر: ${order.text('merchant_name')} - '
                '${order.text('store_address')}'),
          if (order.text('notes').isNotEmpty)
            Text('ملاحظات: ${order.text('notes')}'),
          Wrap(children: [
            TextButton.icon(
              onPressed: () =>
                  callPhone(context, order.text('customer_phone_call')),
              icon: const Icon(Icons.call),
              label: const Text('اتصال بالعميل'),
            ),
            TextButton.icon(
              onPressed: () => openWhatsApp(
                  context,
                  order.text('customer_phone_whatsapp'),
                  orderMessage(name, order.text('tracking_code'))),
              icon: const Icon(Icons.chat),
              label: const Text('واتساب'),
            ),
            if (showMerchant) ...[
              TextButton.icon(
                onPressed: () =>
                    callPhone(context, order.text('merchant_phone_call')),
                icon: const Icon(Icons.store),
                label: const Text('اتصال بالتاجر'),
              ),
              TextButton.icon(
                onPressed: () => openWhatsApp(
                    context,
                    order.text('merchant_phone_whatsapp'),
                    orderMessage(order.text('merchant_name'),
                        order.text('tracking_code'))),
                icon: const Icon(Icons.chat_outlined),
                label: const Text('واتساب التاجر'),
              ),
            ],
            ...extra,
            TextButton.icon(
              onPressed: () =>
                  showOrderQr(context, order.text('tracking_code')),
              icon: const Icon(Icons.qr_code_2),
              label: const Text('QR'),
            ),
            if (onCancel != null)
              TextButton.icon(
                onPressed: onCancel,
                icon: const Icon(Icons.cancel_outlined),
                label: const Text('إلغاء الطلب'),
              ),
          ]),
        ]),
      ),
    );
  }
}
