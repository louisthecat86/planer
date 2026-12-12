import 'package:drift/drift.dart';

import '../../core/constants/linien_ende.dart';
import '../../core/database/database.dart';
import '../../core/services/erledigt_service.dart';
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
Future<Set<String>> artikelMitZwischenabschluss(AppDatabase db) async =>
    (await abschnitteAllerArtikel(db)).keys.toSet();

/// Die Abschnitte aller Artikel mit Zwischenabschluss, nach Artikel-ID.
Future<Map<String, List<Abschnitt>>> abschnitteAllerArtikel(
  AppDatabase db,
) async {
  final markiert = await (db.select(db.productSteps)
        ..where((s) => s.deletedAt.isNull())
        ..where((s) => s.abschnittOhneErfassung.equals(true)))
      .get();
  final kandidaten = {for (final s in markiert) s.productId};
  if (kandidaten.isEmpty) return const {};
  return ErledigtService.abschnitteJeArtikel(db, kandidaten);
}

/// Eine teilabgeschlossene Produktion: Der erste erfasste Abschnitt ist
/// erfasst, ein weiterer noch nicht.
class OffeneFertigware {
  const OffeneFertigware({
    required this.eintrag,
    required this.artikelName,
    required this.artikelNummer,
    required this.abschnitt,
    required this.abschnitte,
  });

  final ProductionHistoryData eintrag;
  final String artikelName;
  final String artikelNummer;

  /// Der nächste Abschnitt, der noch fehlt.
  final Abschnitt abschnitt;

  /// Alle Abschnitte des Artikels.
  final List<Abschnitt> abschnitte;
}

/// Die Erfassungen der letzten [kFertigwareOffenTage] Tage vor [heute]
/// (heute eingeschlossen) von Artikeln mit Zwischenabschluss, denen noch
/// ein erfasster Abschnitt fehlt — die älteste zuerst. Kurz-Erfassungen
/// (nur Zeiten) gehören nicht dazu: Dort wird nichts gewogen.
Future<List<OffeneFertigware>> offeneFertigwareLaden(
  AppDatabase db, {
  required DateTime heute,
}) async {
  final abschnitte = await abschnitteAllerArtikel(db);
  if (abschnitte.isEmpty) return const [];
  final artikel = await (db.select(db.products)
        ..where((p) => p.deletedAt.isNull())
        ..where((p) => p.id.isIn(abschnitte.keys)))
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
      if (h.quelle != kQuelleNurZeiten)
        if (naechsterOffenerAbschnitt(h, abschnitte[h.productId]!)
            case final a?)
          OffeneFertigware(
            eintrag: h,
            artikelName: jeId[h.productId]!.artikelbezeichnung,
            artikelNummer: jeId[h.productId]!.artikelnummer,
            abschnitt: a,
            abschnitte: abschnitte[h.productId]!,
          ),
  ];
}
