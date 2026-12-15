import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/errors/error_handler.dart';
import '../../../core/utils/phone_utils.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../core/widgets/status_chip.dart';

class PublicTrackingScreen extends StatefulWidget {
  const PublicTrackingScreen({super.key, this.initialCode});
  final String? initialCode;

  @override
  State<PublicTrackingScreen> createState() => _PublicTrackingScreenState();
}

class _PublicTrackingScreenState extends State<PublicTrackingScreen> {
  late final _code = TextEditingController(text: widget.initialCode);
  Map<String, dynamic>? _result;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (_code.text.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _search());
    }
  }

  Future<void> _search() async {
    final code = _code.text.trim().toUpperCase();
    if (_busy || code.isEmpty) return;
    setState(() {
      _busy = true;
      _result = null;
    });
    try {
      final data = await Supabase.instance.client
          .rpc('track_order', params: {'p_code': code});
      if (!mounted) return;
      if (data == null) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('لا يوجد طرد بهذا الرمز. تأكد منه وأعد البحث')));
      } else {
        setState(() => _result = Map<String, dynamic>.from(data as Map));
      }
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('تتبع الطرد')),
        body: CenteredBody(children: [
          TextField(
            controller: _code,
            textDirection: TextDirection.ltr,
            decoration: const InputDecoration(
                labelText: 'رمز التتبع', hintText: 'HO-2026-000000'),
            onSubmitted: (_) => _search(),
          ),
          const SizedBox(height: 12),
          FilledButton(
              onPressed: _busy ? null : _search, child: const Text('تتبع')),
          const SizedBox(height: 16),
          if (_busy) const Center(child: CircularProgressIndicator()),
          if (_result != null) ..._details(_result!),
        ]),
      );

  List<Widget> _details(Map<String, dynamic> r) {
    final code = r['tracking_code'] as String;
    final phone = r['driver_phone'] as String?;
    final message = 'مرحباً، أستفسر عن الطرد $code';
    return [
      Center(child: StatusChip(r['status'] as String)),
      Text('المسار: ${r['route_tag']}', textAlign: TextAlign.center),
      if (r['driver_name'] != null)
        Card(
          child: ListTile(
            title: Text('المندوب: ${r['driver_name']}'),
            subtitle: Text(phone ?? ''),
            trailing: phone == null || phone.isEmpty
                ? null
                : Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(
                        tooltip: 'اتصال',
                        icon: const Icon(Icons.call),
                        onPressed: () => callPhone(context, phone)),
                    IconButton(
                        tooltip: 'واتساب',
                        icon: const Icon(Icons.chat),
                        onPressed: () =>
                            openWhatsApp(context, phone, message)),
                  ]),
          ),
        ),
      for (final step in (r['timeline'] as List? ?? []))
        ListTile(
          leading: const Icon(Icons.check_circle_outline),
          title: Text(orderStatuses[step['status']]?.$1 ?? '${step['status']}'),
          subtitle: Text(DateFormat('yyyy/MM/dd - HH:mm')
              .format(DateTime.parse(step['at'] as String).toLocal())),
        ),
    ];
  }
}
