import 'dart:convert';

import 'package:latlong2/latlong.dart';

import 'main.dart';

/// Erzeugt eine iCalendar-Datei (RFC 5545) für genau einen Ausschanktermin.
///
/// Der Termin wird als ganztägiges Ereignis über alle Ausschanktage angelegt
/// (meist ein Wochenende); die Öffnungszeiten stehen in der Beschreibung, weil
/// sie je Tag verschieden sind und oft nur als Text vorliegen.
String buildIcs(
  ZoiglEvent e, {
  String? adresse,
  String? homepage,
  LatLng? position,
  DateTime? now,
}) {
  final von = DateTime(e.datumVon.year, e.datumVon.month, e.datumVon.day);
  // DTEND ist bei ganztägigen Ereignissen exklusiv: Tag nach dem letzten Tag
  final bisExklusiv = DateTime(
    e.datumBis.year,
    e.datumBis.month,
    e.datumBis.day + 1,
  );

  final beschreibung = <String>[
    if (e.bemerkung.isNotEmpty) 'Anlass: ${e.bemerkung}',
    if (e.oeffnungszeiten.isNotEmpty) 'Öffnungszeiten: ${e.oeffnungszeiten}',
    'Ausschank: ${e.zeitraum} (${e.wochentage})',
    if (homepage != null) 'Homepage: $homepage',
    'Angaben ohne Gewähr – kurzfristige Änderungen sind möglich.',
    'Aus der App ZoiglZeit: https://zoiglzeit.grafm.net/',
  ].join('\n');

  final stamp = (now ?? DateTime.now()).toUtc();
  final lines = <String>[
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    'PRODID:-//ZoiglZeit//Zoiglkalender//DE',
    'CALSCALE:GREGORIAN',
    'METHOD:PUBLISH',
    'BEGIN:VEVENT',
    // Gleicher Termin ergibt dieselbe UID: erneuter Import ersetzt statt doppelt
    'UID:${_datum(von)}-${_slug('${e.zoiglstube}-${e.ort}')}@zoiglzeit.grafm.net',
    'DTSTAMP:${_utc(stamp)}',
    'DTSTART;VALUE=DATE:${_datum(von)}',
    'DTEND;VALUE=DATE:${_datum(bisExklusiv)}',
    'SUMMARY:${_text('Zoigl: ${e.zoiglstube} (${e.ort})')}',
    'LOCATION:${_text(adresse ?? '${e.zoiglstube}, ${e.ort}')}',
    if (position != null)
      'GEO:${position.latitude.toStringAsFixed(5)};'
          '${position.longitude.toStringAsFixed(5)}',
    'DESCRIPTION:${_text(beschreibung)}',
    if (homepage != null) 'URL:$homepage',
    // Ganztägig, aber nicht „beschäftigt“: blockiert keine anderen Termine
    'TRANSP:TRANSPARENT',
    'END:VEVENT',
    'END:VCALENDAR',
  ];
  return '${lines.map(_falten).join('\r\n')}\r\n';
}

/// Kurzer, lesbarer Text, der beim Teilen mit der .ics-Datei mitgeht, z. B.
/// als Bildunterschrift in WhatsApp oder Signal.
String icsBegleittext(ZoiglEvent e, {String? adresse, String? homepage}) {
  const tage = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];
  String tag(DateTime d) =>
      '${tage[d.weekday - 1]} ${d.day.toString().padLeft(2, '0')}.'
      '${d.month.toString().padLeft(2, '0')}.';
  final von = e.datumVon;
  final bis = e.datumBis;
  final zeitraum = von == bis
      ? '${tag(von)}${von.year}'
      : '${tag(von)}${von.year == bis.year ? '' : von.year} – '
            '${tag(bis)}${bis.year}';
  return [
    '🍺 Zoigl: ${e.zoiglstube} (${e.ort})',
    '📅 $zeitraum',
    if (e.bemerkung.isNotEmpty) '🎉 ${e.bemerkung}',
    if (e.oeffnungszeiten.isNotEmpty) '🕒 ${e.oeffnungszeiten}',
    '📍 ${adresse ?? e.ort}',
    if (homepage != null) '🔗 $homepage',
    '',
    'Kalendereintrag im Anhang · aus der App ZoiglZeit: '
        'https://zoiglzeit.grafm.net/',
  ].join('\n');
}

/// Dateiname für den Export, z. B. `zoigl-zum-waldhauser-2027-01-08.ics`.
String icsDateiname(ZoiglEvent e) {
  final d = e.datumVon;
  final datum =
      '${d.year}-${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
  return 'zoigl-${_slug(e.zoiglstube)}-$datum.ics';
}

String _datum(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}'
    '${d.month.toString().padLeft(2, '0')}'
    '${d.day.toString().padLeft(2, '0')}';

String _utc(DateTime d) =>
    '${_datum(d)}T'
    '${d.hour.toString().padLeft(2, '0')}'
    '${d.minute.toString().padLeft(2, '0')}'
    '${d.second.toString().padLeft(2, '0')}Z';

/// Maskiert Sonderzeichen in TEXT-Werten (RFC 5545, 3.3.11).
String _text(String s) => s
    .replaceAll(r'\', r'\\')
    .replaceAll(';', r'\;')
    .replaceAll(',', r'\,')
    .replaceAll(RegExp(r'\r?\n'), r'\n');

String _slug(String s) {
  const ersatz = {'ä': 'ae', 'ö': 'oe', 'ü': 'ue', 'ß': 'ss'};
  final klein = s.toLowerCase().split('').map((c) => ersatz[c] ?? c).join();
  return klein
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
}

/// Bricht Zeilen nach höchstens 75 Bytes um (RFC 5545, 3.1), ohne
/// UTF-8-Zeichen zu zerteilen; Folgezeilen beginnen mit einem Leerzeichen.
String _falten(String zeile) {
  if (utf8.encode(zeile).length <= 75) return zeile;
  final teile = <String>[];
  var aktuell = StringBuffer();
  var bytes = 0;
  for (final rune in zeile.runes) {
    final zeichen = String.fromCharCode(rune);
    final laenge = utf8.encode(zeichen).length;
    final grenze = teile.isEmpty ? 75 : 74; // Folgezeilen: 1 Byte für Leerzeichen
    if (bytes + laenge > grenze) {
      teile.add(aktuell.toString());
      aktuell = StringBuffer();
      bytes = 0;
    }
    aktuell.write(zeichen);
    bytes += laenge;
  }
  teile.add(aktuell.toString());
  return teile.join('\r\n ');
}
