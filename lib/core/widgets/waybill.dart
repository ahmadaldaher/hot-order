import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../shared/models/order.dart';
import 'order_card.dart' show formatMoney;
import 'order_qr_dialog.dart';

// بوليصة واحدة (تُطبع 8 منها في صفحة A4)
class Waybill extends StatelessWidget {
  const Waybill({
    super.key,
    required this.order,
    required this.color,
    required this.driverName,
    this.companyName = 'HOT ORDER',
  });

  final Order order;
  final Color color;
  final String driverName;
  final String companyName;

  @override
  Widget build(BuildContext context) {
    final fg = color.computeLuminance() > 0.55 ? Colors.black87 : Colors.white;
    final code = order.text('tracking_code');
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color, width: 2.5),
        ),
        child: Column(children: [
          Container(
            height: 46,
            color: color,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.asset('assets/images/logo.jpg',
                    width: 34, height: 34, fit: BoxFit.cover),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(order.text('route_tag'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: fg, fontWeight: FontWeight.w800, fontSize: 17)),
              ),
              Text(companyName,
                  textDirection: TextDirection.ltr,
                  style: TextStyle(
                      color: fg,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                      letterSpacing: 1.2)),
            ]),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(order.text('customer_name'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 16)),
                        Text(
                            '${order.text('customer_city')} - ${order.text('customer_address')}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12.5, height: 1.3)),
                        Text(order.text('customer_phone_call'),
                            textDirection: TextDirection.ltr,
                            style: const TextStyle(
                                fontWeight: FontWeight.w700, fontSize: 13.5)),
                        const Spacer(),
                        Text('التاجر: ${order.text('merchant_name')}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11.5)),
                        Text('المندوب: $driverName',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11.5)),
                        const SizedBox(height: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 5),
                          decoration: BoxDecoration(
                            color: color.withAlpha(28),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: color, width: 1.5),
                          ),
                          child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                    order.data['fee_payer'] == 'merchant'
                                        ? 'المطلوب (الأجور على التاجر)'
                                        : 'المطلوب تحصيله',
                                    style: TextStyle(fontSize: 11)),
                                Text(
                                    '${formatMoney(order.money('total_cod'))} ${order.text('currency')}',
                                    textDirection: TextDirection.ltr,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 16)),
                              ]),
                        ),
                      ]),
                ),
                const SizedBox(width: 10),
                Column(children: [
                  QrImageView(
                    data: orderLink(code),
                    size: 100,
                    padding: EdgeInsets.zero,
                    backgroundColor: Colors.white,
                  ),
                  const SizedBox(height: 4),
                  Text(code,
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 10.5,
                          letterSpacing: .3)),
                ]),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

class _DashedRectPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF9E9E9E)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final path = Path()..addRect(Offset.zero & size);
    for (final m in path.computeMetrics()) {
      var d = 0.0;
      while (d < m.length) {
        canvas.drawPath(m.extractPath(d, d + 6), paint);
        d += 11;
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// صفحة A4 (794 × 1123) فيها 8 بوليصات بإطار منقّط للقص
class WaybillPage extends StatelessWidget {
  const WaybillPage({super.key, required this.cells});
  final List<Widget> cells;

  static const double width = 794;
  static const double height = 1123;

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Container(
          width: width,
          height: height,
          color: Colors.white,
          padding: const EdgeInsets.all(18),
          child: Column(children: [
            for (var row = 0; row < 4; row++)
              Expanded(
                child: Row(children: [
                  for (var col = 0; col < 2; col++)
                    Expanded(child: _cell(row * 2 + col)),
                ]),
              ),
          ]),
        ),
      );

  Widget _cell(int i) => i >= cells.length
      ? const SizedBox.shrink()
      : CustomPaint(
          foregroundPainter: _DashedRectPainter(),
          child: Padding(padding: const EdgeInsets.all(9), child: cells[i]),
        );
}
