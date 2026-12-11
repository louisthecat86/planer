import '../database/database.dart';

// ═══════════════════════════════════════════════════════════════════════
// Zwischenabschluss
//
// Manche Artikel laufen nach der Linie weiter: gebraten und abgekühlt,
// danach geschnitten und geschockt — oder verpackt und am Folgetag im
// Beutel gekocht. In der Prozesskette sitzt dafür der Zwischenabschluss
// hinter einem Schritt (`product_steps.zwischenabschluss_danach`):
//
// - **Abschnitt 1 (die Linie):** alles bis zum Zwischenabschluss. Erfasst
//   werden Rohware, Fleischeinwaage, Start, Ende Auflegen und „Ende
//   Abschnitt 1". Danach ist die Produktion teilabgeschlossen.
// - **Folgeschritt:** alles danach — eigene Karte im Board, frei
//   verschiebbar. Erfasst werden Start, Ende Auflegen, Ende VPK und die
//   Fertigware. Danach ist die Produktion fertig.
//
// Bewusst ohne Flutter: Die Regel lässt sich so prüfen.
// ═══════════════════════════════════════════════════════════════════════

/// Wie das dritte Zeitfeld der Erfassung heißt. Gemessen wird immer
/// dasselbe — wie lange die Linie nach dem Ende des Auflegens noch belegt
/// ist (Nachlauf); nur der Name passt sich dem Artikel an.
enum LinienEnde {
  /// Das Letzte ist verpackt.
  vpk('vpk', 'Ende VPK', 'VPK', 'Wann das Letzte verpackt ist.'),

  /// Das Letzte hat den ersten Abschnitt verlassen — danach folgt der
  /// Folgeschritt.
  abschnitt1(
    'abschnitt1',
    'Ende Abschnitt 1',
    'Abschn. 1',
    'Wann das Letzte den ersten Abschnitt verlassen hat. Danach kommt der '
        'Folgeschritt.',
  );

  const LinienEnde(this.dbWert, this.bezeichnung, this.kurz, this.erklaerung);

  /// Wie es im Handy-Paket steht.
  final String dbWert;

  /// Die Beschriftung des Felds.
  final String bezeichnung;

  /// Kurz, für enge Spalten: „VPK", „Abschn. 1".
  final String kurz;

  /// Ein Satz darunter.
  final String erklaerung;

  /// Wie die Linie bei einem Artikel mit den Schritten [schritte] endet.
  static LinienEnde von(Iterable<ProductStep> schritte) =>
      zwischenabschlussIndex(schritte) == null ? vpk : abschnitt1;
}

/// Die aktiven Schritte von [schritte] in Prozessreihenfolge.
List<ProductStep> _aktivSortiert(Iterable<ProductStep> schritte) =>
    [
      for (final s in schritte)
        if (s.deletedAt == null) s,
    ]..sort((a, b) => a.reihenfolge.compareTo(b.reihenfolge));

/// Position (in den aktiven, sortierten Schritten) des Schritts, hinter
/// dem der Zwischenabschluss liegt — null ohne. Trägt ihn der letzte
/// Schritt, zählt er nicht: Danach kommt nichts mehr. Tragen ihn mehrere
/// (sollte nicht vorkommen), gilt der erste.
int? zwischenabschlussIndex(Iterable<ProductStep> schritte) {
  final liste = _aktivSortiert(schritte);
  for (var i = 0; i < liste.length - 1; i++) {
    if (liste[i].zwischenabschlussDanach ?? false) return i;
  }
  return null;
}

/// Hat ein Artikel mit den Schritten [schritte] einen Zwischenabschluss —
/// also einen Folgeschritt?
bool hatZwischenabschluss(Iterable<ProductStep> schritte) =>
    zwischenabschlussIndex(schritte) != null;

/// Die IDs der Schritte, die zum Folgeschritt gehören — leer ohne
/// Zwischenabschluss.
Set<String> folgeschrittIds(Iterable<ProductStep> schritte) {
  final i = zwischenabschlussIndex(schritte);
  if (i == null) return const {};
  final liste = _aktivSortiert(schritte);
  return {for (final s in liste.sublist(i + 1)) s.id};
}

/// Ist der Folgeschritt der Erfassung [h] erfasst? Erst dann ist die
/// Produktion fertig: mit der Fertigware — oder wenigstens mit seinen
/// Zeiten.
bool folgeschrittErfasst(ProductionHistoryData h) =>
    h.kgFertigware != null ||
    (h.folgeStartzeit != null && h.folgeEndzeit != null);
