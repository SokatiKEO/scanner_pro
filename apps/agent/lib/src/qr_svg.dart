import 'package:qr/qr.dart';

/// Generates an offline, crisp vector SVG QR code string with zero external dependencies.
String renderQrSvg(String payload, {int quietZone = 3}) {
  final qrCode = QrCode.fromData(
    data: payload,
    errorCorrectLevel: QrErrorCorrectLevel.H,
  );
  final image = QrImage(qrCode);
  final count = image.moduleCount;
  final total = count + quietZone * 2;

  final path = StringBuffer();
  for (var y = 0; y < count; y++) {
    for (var x = 0; x < count; x++) {
      if (image.isDark(y, x)) {
        path.write('M${x + quietZone},${y + quietZone}h1v1h-1z');
      }
    }
  }

  return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 $total $total" shape-rendering="crispEdges">'
      '<rect width="$total" height="$total" fill="#ffffff" rx="2"/>'
      '<path d="$path" fill="#0f172a"/>'
      '</svg>';
}
