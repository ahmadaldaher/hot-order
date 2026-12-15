import 'package:flutter/material.dart';

const orderStatuses = <String, (String, Color)>{
  'pending': ('بانتظار التعيين', Colors.orange),
  'assigned': ('تم تعيين مندوب', Colors.blue),
  'picked_up': ('تم الاستلام', Colors.indigo),
  'in_transit': ('قيد التوصيل', Colors.purple),
  'delivered': ('تم التسليم', Colors.green),
  'returned': ('مرتجع', Colors.red),
  'cancelled': ('ملغي', Colors.grey),
};

class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key});
  final String status;

  @override
  Widget build(BuildContext context) {
    final (label, color) = orderStatuses[status] ?? (status, Colors.grey);
    return Chip(
      label: Text(label, style: TextStyle(color: color)),
      backgroundColor: color.withAlpha(30),
      side: BorderSide(color: color),
    );
  }
}
