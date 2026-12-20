import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/errors/error_handler.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../core/widgets/waybill.dart';
import '../../../shared/models/order.dart';

typedef Rows = List<Map<String, dynamic>>;

Color hexColor(String? hex) {
  try {
    return Color(int.parse('FF${hex!.substring(1)}', radix: 16));
  } catch (_) {
    return const Color(0xFFD90429);
  }
}

// اختيار الطلبات المراد طباعة بوليصاتها (المُسندة إلى مندوب)
class WaybillPrintScreen extends StatefulWidget {
  const WaybillPrintScreen({super.key});

  @override
  State<WaybillPrintScreen> createState() => _WaybillPrintScreenState();
}

class _WaybillPrintScreenState extends State<WaybillPrintScreen> {
  final _db = Supabase.instance.client;
  late Future<Rows> _future = _load();
  final Set<String> _selected = {};
  bool _initialized = false;

  Future<Rows> _load() async => Rows.from(await _db
      .from('orders')
      .select()
      .inFilter('status', ['assigned', 'picked_up', 'in_transit'])
      .order('created_at'));

  Future<void> _preview(Rows all) async {
    final chosen = all.where((o) => _selected.contains(o['id'])).toList();
    await Navigator.push(context,
        MaterialPageRoute(builder: (_) => WaybillPreviewScreen(orders: chosen)));
    if (!mounted) return;
    setState(() {
      _future = _load();
      _initialized = false;
      _selected.clear();
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('طباعة البوليصات')),
        body: FutureBuilder<Rows>(
          future: _future,
          builder: (_, snap) {
            if (snap.hasError) {
              return Center(child: Text(errorMessage(snap.error!)));
            }
            if (!snap.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final all = snap.data!;
            if (!_initialized) {
              _selected
                ..clear()
                ..addAll(all
                    .where((o) => (o['print_count'] ?? 0) == 0)
                    .map((o) => o['id'] as String));
              _initialized = true;
            }
            if (all.isEmpty) {
              return const Center(
                  child: Text('لا توجد طلبات مُسندة إلى مناديب لطباعتها'));
            }
            return Column(children: [
              Expanded(
                child: CenteredBody(children: [
                  Row(children: [
                    TextButton(
                        onPressed: () => setState(() => _selected
                          ..clear()
                          ..addAll(all.map((o) => o['id'] as String))),
                        child: const Text('تحديد الكل')),
                    TextButton(
                        onPressed: () => setState(_selected.clear),
                        child: const Text('إلغاء التحديد')),
                  ]),
                  for (final o in all.map(Order.new))
                    CheckboxListTile(
                      value: _selected.contains(o.id),
                      onChanged: (v) => setState(
                          () => v == true ? _selected.add(o.id) : _selected.remove(o.id)),
                      title: Text(
                          '${o.text('tracking_code')} • ${o.text('customer_name')}',
                          textDirection: TextDirection.rtl),
                      subtitle: Text(
                          '${o.text('route_tag')} • ${(o.data['print_count'] ?? 0) == 0 ? 'لم تُطبع بعد' : 'طُبعت ${o.data['print_count']} مرة'}'),
                    ),
                ]),
              ),
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: FilledButton.icon(
                    onPressed: _selected.isEmpty ? null : () => _preview(all),
                    icon: const Icon(Icons.print),
                    label: Text('معاينة وطباعة (${_selected.length})'),
                  ),
                ),
              ),
            ]);
          },
        ),
      );
}

// معاينة الصفحات ثم الطباعة (تُحوَّل كل صفحة إلى صورة ثم PDF ليظهر العربي سليماً)
class WaybillPreviewScreen extends StatefulWidget {
  const WaybillPreviewScreen({super.key, required this.orders});
  final Rows orders;

  @override
  State<WaybillPreviewScreen> createState() => _WaybillPreviewScreenState();
}

class _WaybillPreviewScreenState extends State<WaybillPreviewScreen> {
  final _db = Supabase.instance.client;
  Map<String, Color> _colors = {};
  Map<String, String> _drivers = {};
  bool _ready = false;
  bool _busy = false;
  late final List<Rows> _chunks = [
    for (var i = 0; i < widget.orders.length; i += 8)
      widget.orders.sublist(i, math.min(i + 8, widget.orders.length))
  ];
  late final List<GlobalKey> _keys = [for (final _ in _chunks) GlobalKey()];

  @override
  void initState() {
    super.initState();
    _loadExtras();
  }

  Future<void> _loadExtras() async {
    try {
      final routes = await _db.from('routes').select('name, color');
      final ids = {
        for (final o in widget.orders)
          if (o['driver_id'] != null) o['driver_id'] as String
      }.toList();
      final drivers = ids.isEmpty
          ? <Map<String, dynamic>>[]
          : await _db.from('profiles').select('id, full_name').inFilter('id', ids);
      if (!mounted) return;
      setState(() {
        _colors = {
          for (final r in routes) r['name'] as String: hexColor(r['color'] as String?)
        };
        _drivers = {
          for (final d in drivers) d['id'] as String: d['full_name'] as String
        };
        _ready = true;
      });
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Widget _page(Rows orders) => WaybillPage(cells: [
        for (final o in orders)
          Waybill(
            order: Order(o),
            color: _colors[o['route_tag']] ?? const Color(0xFFD90429),
            driverName: _drivers[o['driver_id']] ?? '—',
          ),
      ]);

  Future<void> _print() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final doc = pw.Document();
      for (final key in _keys) {
        final boundary =
            key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 2.5);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        final png = data!.buffer.asUint8List();
        doc.addPage(pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: pw.EdgeInsets.zero,
          build: (_) => pw.Image(pw.MemoryImage(png),
              width: PdfPageFormat.a4.width,
              height: PdfPageFormat.a4.height,
              fit: pw.BoxFit.fill),
        ));
      }
      final bytes = await doc.save();
      await Printing.layoutPdf(
          onLayout: (_) async => bytes,
          name: 'HOT-ORDER-waybills',
          format: PdfPageFormat.a4);
      await _db.rpc('mark_printed',
          params: {'p_orders': [for (final o in widget.orders) o['id']]});
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
            title: Text(
                'معاينة: ${widget.orders.length} بوليصة في ${_chunks.length} صفحة')),
        body: !_ready
            ? const Center(child: CircularProgressIndicator())
            : Column(children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(12),
                    children: [
                      for (var i = 0; i < _chunks.length; i++)
                        Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 640),
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 16),
                              child: Card(
                                clipBehavior: Clip.antiAlias,
                                child: FittedBox(
                                  fit: BoxFit.fitWidth,
                                  child: RepaintBoundary(
                                      key: _keys[i], child: _page(_chunks[i])),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: FilledButton.icon(
                      onPressed: _busy ? null : _print,
                      icon: _busy
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.print),
                      label: const Text('طباعة (ورق A4)'),
                    ),
                  ),
                ),
              ]),
      );
}
