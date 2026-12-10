// Génère un QR code SVG à partir d'une URL (usage : dart run tool/generate_qr.dart <data> <sortie.svg>)
import 'dart:io';

import 'package:qr/qr.dart';

void main(List<String> args) {
  if (args.isEmpty) {
    stderr.writeln('Usage: dart run tool/generate_qr.dart <data> [sortie.svg]');
    exit(1);
  }
  final data = args[0];
  final out = args.length > 1 ? args[1] : 'qr.svg';

  final qr = QrImage(
    QrCode.fromData(
      data: data,
      errorCorrectLevel: QrErrorCorrectLevel.M,
    ),
  );
  final size = qr.moduleCount;
  const scale = 10;

  final buffer = StringBuffer()
    ..write(
      '<svg xmlns="http://www.w3.org/2000/svg" '
      'viewBox="0 0 ${size * scale} ${size * scale}" '
      'shape-rendering="crispEdges">',
    )
    ..write('<rect width="100%" height="100%" fill="white"/>');
  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      if (qr.isDark(y, x)) {
        buffer.write(
          '<rect x="${x * scale}" y="${y * scale}" '
          'width="$scale" height="$scale" fill="black"/>',
        );
      }
    }
  }
  buffer.write('</svg>');
  File(out).writeAsStringSync(buffer.toString());
  stdout.writeln('QR $data -> $out (${size}x$size modules)');
}
