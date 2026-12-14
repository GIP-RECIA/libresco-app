// Génère un QR code SVG à partir d'une URL passée en argument.
// Usage : dart run tool/gen_qr_svg.dart "<url>" <sortie.svg>
import 'dart:io';

import 'package:qr/qr.dart' as qr;

void main(List<String> args) {
  if (args.length != 2) {
    stderr.writeln('usage: dart run tool/gen_qr_svg.dart "<url>" <out.svg>');
    exit(64);
  }
  final code = qr.QrCode.fromData(
    data: args[0],
    errorCorrectLevel: qr.QrErrorCorrectLevel.M,
  );
  final image = qr.QrImage(code);
  const margin = 4;
  final size = image.moduleCount + margin * 2;
  final buffer = StringBuffer()
    ..writeln('<svg xmlns="http://www.w3.org/2000/svg" '
        'viewBox="0 0 $size $size" shape-rendering="crispEdges">')
    ..writeln('<rect width="$size" height="$size" fill="white"/>');
  for (var y = 0; y < image.moduleCount; y++) {
    for (var x = 0; x < image.moduleCount; x++) {
      if (image.isDark(y, x)) {
        buffer.writeln('<rect x="${x + margin}" y="${y + margin}" '
            'width="1" height="1" fill="black"/>');
      }
    }
  }
  buffer.writeln('</svg>');
  File(args[1]).writeAsStringSync(buffer.toString());
  stdout.writeln('SVG écrit : ${args[1]} (${size}x$size modules)');
}
