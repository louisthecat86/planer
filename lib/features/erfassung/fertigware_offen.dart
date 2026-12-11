import 'package:drift/drift.dart';

import '../../core/database/database.dart';
import '../../core/services/produktion_erfassen_service.dart'
    show kQuelleNurZeiten;
import '../../core/utils/datum.dart';

// ═══════════════════════════════════════════════════════════════════════
// Fertigware nachtragen
//
// Bei manchen Artikeln steht die Fertigware erst später fest — etwa wenn
// sie nach der Linie noch im Beutel gekocht und am Folgetag ausgezeichnet
// werden (`products.fertigware_folgt`). Am Produktionstag werden Rohware
// und Zeiten erfasst; die Produktion gilt damit als erfasst. Bis die
// Fertigware nachgetragen ist, steht sie hier — erst mit ihr zählt die
// Ausbeute (und das Einmessen).
//
// Bewusst ohne Flutter: Die Regel lässt sich so prüfen.
// ═══════════════════════════════════════════════════════════════════════

/// So weit zurück wird nach offener Fertigware gesucht. Was älter ist,
/// wird nicht mehr nachgetragen — sonst stünden auch Produktionen von vor
/// der Einstellung am Artikel ewig in der Liste.
const int kFertigwareOffenTage = 30;

/// Eine Erfassung, deren Fertigware noch fehlt.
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
/// (heute eingeschlossen) von Artikeln mit „Fertigware folgt", denen die
/// Fertigware noch fehlt — die älteste zuerst. Kurz-Erfassungen (nur
/// Zeiten) gehören nicht dazu: Dort wird nichts gewogen.
Future<List<OffeneFertigware>> offeneFertigwareLaden(
  AppDatabase db, {
  required DateTime heute,
}) async {
  final artikel = await (db.select(db.products)
        ..where((p) => p.deletedAt.isNull())
        ..where((p) => p.fertigwareFolgt.equals(true)))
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
        OffeneFertigware(
          eintrag: h,
          artikelName: jeId[h.productId]!.artikelbezeichnung,
          artikelNummer: jeId[h.productId]!.artikelnummer,
        ),
  ];
}
