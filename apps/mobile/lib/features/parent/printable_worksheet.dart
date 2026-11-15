import 'dart:convert';
import 'dart:typed_data';

/// Pure-Dart single-page PDF 1.4 generator for printable parent practice
/// worksheets with zero external dependencies.
Uint8List buildPracticePdfBytes({
  required String title,
  required List<String> lines,
}) {
  String esc(String s) => s
      .replaceAll(r'\', r'\\')
      .replaceAll('(', r'\(')
      .replaceAll(')', r'\)')
      .replaceAll(RegExp(r'[^\x20-\x7E]'), '?');

  final streamBuf = StringBuffer()
    ..writeln('BT')
    ..writeln('/F1 18 Tf')
    ..writeln('50 750 Td')
    ..writeln('(${esc(title)}) Tj')
    ..writeln('/F1 12 Tf')
    ..writeln('0 -28 Td');

  for (final line in lines.take(28)) {
    streamBuf.writeln('(${esc(line)}) Tj');
    streamBuf.writeln('0 -20 Td');
  }
  streamBuf.writeln('ET');

  final streamStr = streamBuf.toString();
  final objects = <String>[
    '1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n',
    '2 0 obj\n<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj\n',
    '3 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >>\nendobj\n',
    '4 0 obj\n<< /Length ${streamStr.length} >>\nstream\n$streamStr\nendstream\nendobj\n',
    '5 0 obj\n<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>\nendobj\n',
  ];

  final out = StringBuffer('%PDF-1.4\n');
  final offsets = <int>[0];
  for (final obj in objects) {
    offsets.add(out.length);
    out.write(obj);
  }
  final xrefOffset = out.length;
  out.writeln('xref');
  out.writeln('0 ${objects.length + 1}');
  out.writeln('0000000000 65535 f ');
  for (var i = 1; i < offsets.length; i++) {
    out.writeln('${offsets[i].toString().padLeft(10, '0')} 00000 n ');
  }
  out.writeln('trailer');
  out.writeln('<< /Size ${objects.length + 1} /Root 1 0 R >>');
  out.writeln('startxref');
  out.writeln('$xrefOffset');
  out.writeln('%%EOF');

  return Uint8List.fromList(latin1.encode(out.toString()));
}

/// Pure-Dart single-page PDF 1.4 generator for a framed Learner Achievement
/// Certificate celebrating nickname, XP, streak, and mastered skills.
Uint8List buildAchievementCertificatePdfBytes({
  required String childName,
  required int xp,
  required int streakDays,
  required List<String> masteredLabels,
}) {
  String esc(String s) => s
      .replaceAll(r'\', r'\\')
      .replaceAll('(', r'\(')
      .replaceAll(')', r'\)')
      .replaceAll(RegExp(r'[^\x20-\x7E]'), '?');

  final safeName = esc(childName.trim().isEmpty ? 'Watoto Learner' : childName);
  final skillsText = masteredLabels.isEmpty
      ? 'Curiosity & Daily Practice'
      : masteredLabels.take(4).map(esc).join(', ');

  final streamBuf = StringBuffer()
    ..writeln('2 w 36 36 540 720 re S')
    ..writeln('1 w 46 46 520 700 re S')
    ..writeln('BT')
    ..writeln('/F1 22 Tf')
    ..writeln('95 660 Td')
    ..writeln('(WATOTO ACHIEVEMENT CERTIFICATE) Tj')
    ..writeln('/F1 14 Tf')
    ..writeln('45 -50 Td')
    ..writeln('(Awarded with pride to:) Tj')
    ..writeln('/F1 26 Tf')
    ..writeln('0 -42 Td')
    ..writeln('($safeName) Tj')
    ..writeln('/F1 13 Tf')
    ..writeln('0 -46 Td')
    ..writeln('(Total XP Earned: $xp XP   |   Streak: $streakDays days) Tj')
    ..writeln('0 -28 Td')
    ..writeln('(Highlights: $skillsText) Tj')
    ..writeln('0 -60 Td')
    ..writeln('(Keep exploring, reading, and growing every day!) Tj')
    ..writeln('ET');

  final streamStr = streamBuf.toString();
  final objects = <String>[
    '1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n',
    '2 0 obj\n<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj\n',
    '3 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >>\nendobj\n',
    '4 0 obj\n<< /Length ${streamStr.length} >>\nstream\n$streamStr\nendstream\nendobj\n',
    '5 0 obj\n<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold >>\nendobj\n',
  ];

  final out = StringBuffer('%PDF-1.4\n');
  final offsets = <int>[0];
  for (final obj in objects) {
    offsets.add(out.length);
    out.write(obj);
  }
  final xrefOffset = out.length;
  out.writeln('xref');
  out.writeln('0 ${objects.length + 1}');
  out.writeln('0000000000 65535 f ');
  for (var i = 1; i < offsets.length; i++) {
    out.writeln('${offsets[i].toString().padLeft(10, '0')} 00000 n ');
  }
  out.writeln('trailer');
  out.writeln('<< /Size ${objects.length + 1} /Root 1 0 R >>');
  out.writeln('startxref');
  out.writeln('$xrefOffset');
  out.writeln('%%EOF');

  return Uint8List.fromList(latin1.encode(out.toString()));
}
