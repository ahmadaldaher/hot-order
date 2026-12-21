import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../../../core/widgets/order_qr_dialog.dart' show openOrderByCode;

// يستخرج رمز الطلب من رابط QR أو من نص الرمز نفسه
String? extractOrderCode(String raw) =>
    RegExp(r'HO-\d{4}-\d{6}', caseSensitive: false)
        .firstMatch(raw)
        ?.group(0)
        ?.toUpperCase();

class QrScanScreen extends StatefulWidget {
  const QrScanScreen({super.key});

  @override
  State<QrScanScreen> createState() => _QrScanScreenState();
}

class _QrScanScreenState extends State<QrScanScreen> {
  final MobileScannerController _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  bool _handled = false;
  bool _unknown = false;

  void _onDetect(BarcodeCapture capture) {
    if (_handled || !mounted) return;
    for (final b in capture.barcodes) {
      final code = extractOrderCode(b.rawValue ?? '');
      if (code != null) {
        _handled = true;
        context.pushReplacement('/order/${Uri.encodeComponent(code)}');
        return;
      }
    }
    if (!_unknown) setState(() => _unknown = true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _cameraError(MobileScannerException error) {
    final denied = error.errorCode == MobileScannerErrorCode.permissionDenied;
    return Container(
      color: Colors.black87,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(24),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.no_photography, color: Colors.white, size: 48),
        const SizedBox(height: 12),
        Text(
          denied
              ? 'تم رفض إذن الكاميرا. اسمح بالوصول إلى الكاميرا من إعدادات الموقع في المتصفح (أيقونة القفل بجانب العنوان) ثم أعد المحاولة.'
              : 'تعذر تشغيل الكاميرا على هذا الجهاز أو المتصفح. يمكنك كتابة رمز الطلب يدوياً.',
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white),
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          style: OutlinedButton.styleFrom(foregroundColor: Colors.white),
          onPressed: () => openOrderByCode(context),
          child: const Text('كتابة الرمز يدوياً'),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('مسح رمز الطلب'),
          actions: [
            IconButton(
                tooltip: 'كتابة الرمز يدوياً',
                onPressed: () => openOrderByCode(context),
                icon: const Icon(Icons.keyboard)),
          ],
        ),
        backgroundColor: Colors.black,
        body: Stack(fit: StackFit.expand, children: [
          MobileScanner(controller: _controller, onDetect: _onDetect),
          Center(
            child: Container(
              width: 250,
              height: 250,
              decoration: BoxDecoration(
                border: Border.all(color: Colors.white, width: 3),
                borderRadius: BorderRadius.circular(20),
              ),
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 32,
            child: Text(
              _unknown
                  ? 'هذا الرمز لا يخص طلبات HOT ORDER. وجّه الكاميرا إلى رمز QR للطلب.'
                  : 'وجّه الكاميرا إلى رمز QR الموجود على البوليصة',
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: _unknown ? Colors.amber : Colors.white,
                  fontWeight: FontWeight.w600),
            ),
          ),
          ValueListenableBuilder<MobileScannerState>(
            valueListenable: _controller,
            builder: (_, state, __) => state.error == null
                ? const SizedBox.shrink()
                : _cameraError(state.error!),
          ),
        ]),
      );
}
