import 'package:drift/drift.dart';

import '../../core/constants/linien_ende.dart';
import '../../core/database/database.dart';
import '../../core/services/produktion_erfassen_service.dart'
    show kQuelleNurZeiten;
import '../../core/utils/datum.dart';

// ═══════════════════════════════════════════════════════════════════════
// Offene Folgeschritte
//
// Artikel mit Zwischenabschluss in der Prozesskette laufen nach der Linie
// weiter (linien_ende.dart). Am Produktionstag wird der erste Abschnitt
// erfasst — Rohware, Fleischeinwaage, Zeiten; die Produktion ist damit
// teilabgeschlossen. Bis der Folgeschritt mit der Fertigware erfasst ist,
// steht sie hier — erst dann zählt die Ausbeute (und das Einmessen).
//
// Bewusst ohne Flutter: Die Regel lässt sich so prüfen.
// ═══════════════════════════════════════════════════════════════════════

/// So weit zurück wird nach offenen Folgeschritten gesucht. Was älter
/// ist, wird nicht mehr nachgetragen — sonst stünden auch Produktionen von
/// vor dem Zwischenabschluss ewig in der Liste.
const int kFertigwareOffenTage = 30;

/// Die IDs der Artikel mit Zwischenabschluss in der Prozesskette.
Future<Set<String>> artikelMitZwischenabschluss(AppDatabase db) async {
  final markiert = await (db.select(db.productSteps)
        ..where((s) => s.deletedAt.isNull())
        ..where((s) => s.zwischenabschlussDanach.equals(true)))
      .get();
  final kandidaten = {for (final s in markiert) s.productId};
  if (kandidaten.isEmpty) return const {};
  // Am letzten Schritt zählt der Zwischenabschluss nicht — dafür die
  // ganze Kette.
  final schritte = await (db.select(db.productSteps)
        ..where((s) => s.deletedAt.isNull())
        ..where((s) => s.productId.isIn(kandidaten)))
      .get();
  final jeArtikel = <String, List<ProductStep>>{};
  for (final s in schritte) {
    (jeArtikel[s.productId] ??= []).add(s);
  }
  return {
    for (final MapEntry(:key, :value) in jeArtikel.entries)
      if (hatZwischenabschluss(value)) key,
  };
}

/// Eine teilabgeschlossene Produktion: Der erste Abschnitt ist erfasst,
/// der Folgeschritt noch nicht.
class OffeneFertigware {
  const OffeneFertigware({
    required this.eintrag,
    required this.artikelName,
    required this.artikelNummer,
  });

  final ProductionHistoryData eintrag;
  final String artikelName;
  final String artikelNummer;
}

/// Die Erfassungen der letzten [kFertigwareOffenTage] Tage vor [heute]
/// (heute eingeschlossen) von Artikeln mit Zwischenabschluss, deren
/// Folgeschritt noch fehlt — die älteste zuerst. Kurz-Erfassungen (nur
/// Zeiten) gehören nicht dazu: Dort wird nichts gewogen.
Future<List<OffeneFertigware>> offeneFertigwareLaden(
  AppDatabase db, {
  required DateTime heute,
}) async {
  final ids = await artikelMitZwischenabschluss(db);
  if (ids.isEmpty) return const [];
  final artikel = await (db.select(db.products)
        ..where((p) => p.deletedAt.isNull())
        ..where((p) => p.id.isIn(ids)))
      .get();
  if (artikel.isEmpty) return const [];
  final jeId = {for (final a in artikel) a.id: a};
  final bis = tagPlus(tagOhneZeit(heute), 1);
  final zeilen = await (db.select(db.productionHistory)
        ..where((h) => h.deletedAt.isNull())
        ..where((h) => h.productId.isIn(jeId.keys))
        ..where((h) => h.kgFertigware.isNull())
        ..where((h) => h.kgRohware.isBiggerThanValue(0))
        ..where(
          (h) => h.datum.isBiggerOrEqualValue(
            tagPlus(tagOhneZeit(heute), -kFertigwareOffenTage),
          ),
        )
        ..where((h) => h.datum.isSmallerThanValue(bis))
        ..orderBy([(h) => OrderingTerm.asc(h.datum)]))
      .get();
  return [
    for (final h in zeilen)
      if (h.quelle != kQuelleNurZeiten && !folgeschrittErfasst(h))
        OffeneFertigware(
          eintrag: h,
          artikelName: jeId[h.productId]!.artikelbezeichnung,
          artikelNummer: jeId[h.productId]!.artikelnummer,
        ),
  ];
}
