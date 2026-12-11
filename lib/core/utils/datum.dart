/// Rechnen mit Kalendertagen — immer über die Tageszahl, nie mit
/// `Duration(days: …)`.
///
/// Am Wochenende der Zeitumstellung hat ein Tag 23 oder 25 Stunden.
/// `DateTime(2026, 10, 25).add(Duration(days: 1))` ergibt deshalb
/// 25.10. 23:00 statt 26.10. 00:00 — auf den Tag gekürzt bleibt man auf
/// dem Sonntag stehen. So lief der Planungsvorschlag in eine Endlosschleife,
/// und das Board zeigte nach „nächste Woche" dieselbe Woche noch einmal.
///
/// `DateTime(jahr, monat, tag + n)` rechnet dagegen im Kalender und rollt
/// Monats- und Jahresgrenzen selbst weiter.
///
/// Bewusst ohne Flutter-Abhängigkeit, damit auch Dienste und Isolates sie
/// benutzen können.
library;

/// Der Kalendertag von [d], 00:00 Uhr.
DateTime tagOhneZeit(DateTime d) => DateTime(d.year, d.month, d.day);

/// Der Kalendertag [tage] Tage nach [d] (negativ: davor), 00:00 Uhr.
DateTime tagPlus(DateTime d, int tage) =>
    DateTime(d.year, d.month, d.day + tage);

/// Ob [d] auf Samstag oder Sonntag fällt — dort wird nicht produziert.
bool istWochenende(DateTime d) =>
    d.weekday == DateTime.saturday || d.weekday == DateTime.sunday;

/// [d] selbst, wenn es ein Werktag (Montag bis Freitag) ist — sonst der
/// Montag danach. 00:00 Uhr.
DateTime werktagAbOder(DateTime d) {
  var tag = tagOhneZeit(d);
  while (istWochenende(tag)) {
    tag = tagPlus(tag, 1);
  }
  return tag;
}

/// Der Werktag [werktage] Werktage nach [d] (negativ: davor) — Samstag
/// und Sonntag zählen nicht. Ein Freitag plus 1 ist der Montag danach.
/// Fällt [d] selbst aufs Wochenende, zählt es ab dem Montag danach.
DateTime werktagPlus(DateTime d, int werktage) {
  var tag = werktagAbOder(d);
  final schritt = werktage < 0 ? -1 : 1;
  for (var i = 0; i < werktage.abs(); i++) {
    tag = tagPlus(tag, schritt);
    while (istWochenende(tag)) {
      tag = tagPlus(tag, schritt);
    }
  }
  return tag;
}
