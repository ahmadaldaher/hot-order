import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat, NumberFormat;
import '../../shared/models/order.dart';
import '../utils/phone_utils.dart';
import 'order_qr_dialog.dart';
import 'status_chip.dart';

String formatMoney(num value) => NumberFormat('#,##0.##', 'en').format(value);

String _when(String iso) {
  final d = DateTime.tryParse(iso);
  return d == null ? '—' : DateFormat('yyyy/MM/dd HH:mm').format(d.toLocal());
}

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
          Text('آخر تغيير للحالة: ${_when(order.text('status_changed_at'))}'),
          Text('التاجر: ${order.data['sent_by_merchant'] == true ? 'أرسل الطلب ✓' : 'لم يرسله بعد'}'
              '   •   الإدارة: ${order.data['received_by_admin'] == true ? 'استلمته ✓ (${_when(order.text('received_at'))})' : 'لم تستلمه بعد'}'),
          if (order.data['fee_payer'] == 'merchant')
            const Text('أجور التوصيل: على حساب التاجر'),
          if (order.status == 'returned' && order.data['return_fee_charged'] == true)
            const Text('مرتجع غير مجاني: أجور التوصيل محسوبة على التاجر'),
          if (order.data['entered_by_company'] == true)
            const Text('أضافته الشركة نيابةً عن التاجر ✓'),
          if (order.data['assignment_status'] == 'awaiting')
            const Text('بانتظار قبول المندوب'),
          if (order.status == 'returned')
            Text(order.data['returned_to_merchant'] == true
                ? 'أُعيد إلى المتجر ✓ (${_when(order.text('returned_to_merchant_at'))})'
                : order.data['returned_to_company'] == true
                    ? 'مرتجع: سُلِّم للشركة ✓ (${_when(order.text('returned_to_company_at'))}) وبانتظار إعادته للمتجر'
                    : 'مرتجع: لدى المندوب ولم يُسلَّم للشركة بعد'),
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
