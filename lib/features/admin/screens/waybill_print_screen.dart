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

// ملفات الطباعة: مقاس الورقة وعدد البوليصات ولونها
class PrintProfile {
  const PrintProfile({
    required this.id,
    required this.name,
    required this.paper,
    required this.widthMm,
    required this.heightMm,
    required this.cols,
    required this.rows,
    this.mono = false,
    this.guides = true,
    this.pagePadding = 18,
    this.cellPadding = 9,
  });

  final String id;
  final String name;
  final String paper;
  final double widthMm;
  final double heightMm;
  final int cols;
  final int rows;
  final bool mono;
  final bool guides;
  final double pagePadding;
  final double cellPadding;

  int get perPage => cols * rows;
  bool get portrait => perPage == 1 && heightMm > widthMm;
  double get pxWidth => (widthMm * 96 / 25.4).roundToDouble();
  double get pxHeight => (heightMm * 96 / 25.4).roundToDouble();
  PdfPageFormat get pdfFormat =>
      PdfPageFormat(widthMm * PdfPageFormat.mm, heightMm * PdfPageFormat.mm);
  double get previewWidth => pxWidth > 600 ? 640 : pxWidth * 1.1;
}

const printProfiles = <PrintProfile>[
  PrintProfile(
      id: 'a4x8',
      name: 'A4 — 8 بوليصات (ملوّن)',
      paper: 'A4',
      widthMm: 210,
      heightMm: 297,
      cols: 2,
      rows: 4),
  PrintProfile(
      id: 'a4x8bw',
      name: 'A4 — 8 بوليصات (أبيض وأسود)',
      paper: 'A4',
      widthMm: 210,
      heightMm: 297,
      cols: 2,
      rows: 4,
      mono: true),
  PrintProfile(
      id: 'a4x6',
      name: 'A4 — 6 بوليصات (ملوّن)',
      paper: 'A4',
      widthMm: 210,
      heightMm: 297,
      cols: 2,
      rows: 3),
  PrintProfile(
      id: 'a4x4',
      name: 'A4 — 4 بوليصات (ملوّن)',
      paper: 'A4',
      widthMm: 210,
      heightMm: 297,
      cols: 2,
      rows: 2),
  PrintProfile(
      id: 'a5x2',
      name: 'A5 — بوليصتان (ملوّن)',
      paper: 'A5',
      widthMm: 148,
      heightMm: 210,
      cols: 1,
      rows: 2,
      pagePadding: 14),
  PrintProfile(
      id: 'label100x150',
      name: 'ملصق حراري 10×15 سم (أحادي اللون)',
      paper: 'ملصق 10×15',
      widthMm: 100,
      heightMm: 150,
      cols: 1,
      rows: 1,
      mono: true,
      guides: false,
      pagePadding: 6,
      cellPadding: 4),
];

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
  PrintProfile _profile = printProfiles.first;
  String _sort = 'route';
  bool _pageBreak = false;
  List<Rows> _chunks = [];
  List<GlobalKey> _keys = [];

  @override
  void initState() {
    super.initState();
    _rebuildPages();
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
        _rebuildPages();
      });
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  int _compare(Map<String, dynamic> a, Map<String, dynamic> b) {
    final byRoute = '${a['route_tag']}'.compareTo('${b['route_tag']}');
    final byTime = '${a['created_at']}'.compareTo('${b['created_at']}');
    if (_sort == 'driver') {
      final d = (_drivers[a['driver_id']] ?? '')
          .compareTo(_drivers[b['driver_id']] ?? '');
      if (d != 0) return d;
      return byRoute != 0 ? byRoute : byTime;
    }
    if (_sort == 'time') return byTime;
    return byRoute != 0 ? byRoute : byTime;
  }

  void _rebuildPages() {
    final sorted = [...widget.orders]..sort(_compare);
    final per = _profile.perPage;
    final chunks = <Rows>[];
    void addChunks(Rows list) {
      for (var i = 0; i < list.length; i += per) {
        chunks.add(list.sublist(i, math.min(i + per, list.length)));
      }
    }

    if (_pageBreak && per > 1) {
      final groups = <String, Rows>{};
      for (final o in sorted) {
        groups.putIfAbsent('${o['route_tag']}', () => []).add(o);
      }
      for (final g in groups.values) {
        addChunks(g);
      }
    } else {
      addChunks(sorted);
    }
    _chunks = chunks;
    _keys = [for (final _ in chunks) GlobalKey()];
  }

  Widget _page(Rows orders) => WaybillPage(
        width: _profile.pxWidth,
        height: _profile.pxHeight,
        cols: _profile.cols,
        rows: _profile.rows,
        guides: _profile.guides,
        pagePadding: _profile.pagePadding,
        cellPadding: _profile.cellPadding,
        cells: [
          for (final o in orders)
            Waybill(
              order: Order(o),
              color: _profile.mono
                  ? Colors.black
                  : (_colors[o['route_tag']] ?? const Color(0xFFD90429)),
              driverName: _drivers[o['driver_id']] ?? '—',
              mono: _profile.mono,
              portrait: _profile.portrait,
            ),
        ],
      );

  Future<void> _print() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final doc = pw.Document();
      final fmt = _profile.pdfFormat;
      for (final key in _keys) {
        final boundary =
            key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 2.5);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        final png = data!.buffer.asUint8List();
        doc.addPage(pw.Page(
          pageFormat: fmt,
          margin: pw.EdgeInsets.zero,
          build: (_) => pw.Image(pw.MemoryImage(png),
              width: fmt.width,
              height: fmt.height,
              fit: pw.BoxFit.fill),
        ));
      }
      final bytes = await doc.save();
      await Printing.layoutPdf(
          onLayout: (_) async => bytes,
          name: 'HOT-ORDER-waybills',
          format: fmt);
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
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: 300,
                        child: DropdownButtonFormField<String>(
                          initialValue: _profile.id,
                          decoration:
                              const InputDecoration(labelText: 'ملف الطباعة'),
                          items: [
                            for (final p in printProfiles)
                              DropdownMenuItem(value: p.id, child: Text(p.name))
                          ],
                          onChanged: (v) => setState(() {
                            _profile = printProfiles
                                .firstWhere((p) => p.id == v, orElse: () => _profile);
                            _rebuildPages();
                          }),
                        ),
                      ),
                      SizedBox(
                        width: 200,
                        child: DropdownButtonFormField<String>(
                          initialValue: _sort,
                          decoration: const InputDecoration(labelText: 'الترتيب'),
                          items: const [
                            DropdownMenuItem(value: 'route', child: Text('حسب المسار')),
                            DropdownMenuItem(value: 'driver', child: Text('حسب المندوب')),
                            DropdownMenuItem(value: 'time', child: Text('حسب وقت الإنشاء')),
                          ],
                          onChanged: (v) => setState(() {
                            _sort = v ?? _sort;
                            _rebuildPages();
                          }),
                        ),
                      ),
                      if (_profile.perPage > 1)
                        FilterChip(
                          label: const Text('صفحة جديدة لكل مسار'),
                          selected: _pageBreak,
                          onSelected: (v) => setState(() {
                            _pageBreak = v;
                            _rebuildPages();
                          }),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(12),
                    children: [
                      for (var i = 0; i < _chunks.length; i++)
                        Center(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(maxWidth: _profile.previewWidth),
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
                      label: Text('طباعة (${_profile.paper})'),
                    ),
                  ),
                ),
              ]),
      );
}
