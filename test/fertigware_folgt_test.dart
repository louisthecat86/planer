// `show Value` statt eines vollen drift-Imports: drift bringt eine eigene
// Klasse `Column` mit, die sich sonst mit der von Flutter beißen kann.
import 'package:drift/drift.dart' show Value;
import 'package:erfassung_format/erfassung_format.dart'
    show ErfassteProduktion, ErfassungsArt, ErfassungsErgebnis;
import 'package:flutter_test/flutter_test.dart';
import 'package:produktion_planer/core/constants/linien_ende.dart';
import 'package:produktion_planer/core/database/database.dart';
import 'package:produktion_planer/core/services/produktion_erfassen_service.dart';
import 'package:produktion_planer/features/erfassung/fertigware_offen.dart';
import 'package:produktion_planer/features/handy_erfassung/handy_erfassung_dienst.dart';

import 'helpers/test_db.dart';

/// Artikel, die nach der Linie weiterlaufen: wie das dritte Zeitfeld heißt
/// und welche Fertigware noch nachzutragen ist. Alle Artikel erfunden.
void main() {
  test('Ende der Linie: gespeichert, unbekannt, fehlt', () {
    expect(LinienEnde.aus(null), LinienEnde.vpk);
    expect(LinienEnde.aus('abkuehlen'), LinienEnde.abkuehlen);
    expect(LinienEnde.aus('gibtsnicht'), LinienEnde.vpk);
    expect(LinienEnde.abkuehlen.bezeichnung, 'Ende Abkühlen');
    expect(LinienEnde.von(null), LinienEnde.vpk);
    expect(fertigwareFolgt(null), isFalse);
  });

  group('Fertigware nachtragen', () {
    late AppDatabase db;
    var n = 0;
    final heute = DateTime(2026, 12, 11);

    setUp(() async {
      db = testDatenbank();
      n = 0;
      await seedArtikel(db, id: 'p1', nummer: '9101', bezeichnung: 'Rouladen');
      await seedArtikel(db, id: 'p2', nummer: '9102', bezeichnung: 'Würfel');
      await (db.update(db.products)..where((p) => p.id.equals('p1'))).write(
        const ProductsCompanion(
          fertigwareFolgt: Value(true),
          linienEnde: Value('abkuehlen'),
        ),
      );
    });
    tearDown(() => db.close());

    Future<void> erfasse(
      String productId,
      DateTime tag, {
      double? roh = 100,
      double? fertig,
      String quelle = 'app',
    }) =>
        db.into(db.productionHistory).insert(
              ProductionHistoryCompanion.insert(
                id: 'h${++n}',
                productId: productId,
                datum: tag,
                kgRohware: Value(roh),
                kgFertigware: Value(fertig),
                startzeit: const Value('06:00'),
                endzeit: const Value('08:00'),
                quelle: Value(quelle),
              ),
            );

    test('nur fehlende Fertigware bei Artikeln, die sie später haben',
        () async {
      // Gestern, ohne Fertigware: nachzutragen.
      await erfasse('p1', DateTime(2026, 12, 10));
      // Vorgestern, schon nachgetragen.
      await erfasse('p1', DateTime(2026, 12, 9), fertig: 92);
      // Kurz-Erfassung: nichts gewogen, nichts nachzutragen.
      await erfasse(
        'p1',
        DateTime(2026, 12, 8),
        roh: null,
        quelle: kQuelleNurZeiten,
      );
      // Zu alt.
      await erfasse('p1', DateTime(2026, 10, 1));
      // Anderer Artikel ohne „Fertigware folgt".
      await erfasse('p2', DateTime(2026, 12, 10));
      // Heute, ohne Fertigware: auch schon dabei.
      await erfasse('p1', heute);

      final offen = await offeneFertigwareLaden(db, heute: heute);
      expect(
        [for (final o in offen) (o.eintrag.datum, o.artikelNummer)],
        [(DateTime(2026, 12, 10), '9101'), (heute, '9101')],
      );
      expect(offen.first.artikelName, 'Rouladen');

      final p1 = await (db.select(db.products)
            ..where((p) => p.id.equals('p1')))
          .getSingle();
      expect(LinienEnde.von(p1), LinienEnde.abkuehlen);
      expect(fertigwareFolgt(p1), isTrue);
    });

    test('nachgetragen: fällt heraus', () async {
      await erfasse('p1', DateTime(2026, 12, 10));
      final h = (await offeneFertigwareLaden(db, heute: heute)).single;
      await ProduktionErfassenService.speichere(
        db: db,
        productId: 'p1',
        datum: h.eintrag.datum,
        kgRohware: 100,
        kgFertigware: 88,
        startzeit: '06:00',
        endzeit: '08:00',
        vorhandeneId: h.eintrag.id,
      );
      expect(await offeneFertigwareLaden(db, heute: heute), isEmpty);
    });

    test('ohne Artikel mit „Fertigware folgt" nichts', () async {
      await (db.update(db.products)..where((p) => p.id.equals('p1')))
          .write(const ProductsCompanion(fertigwareFolgt: Value(null)));
      await erfasse('p1', DateTime(2026, 12, 10));
      expect(await offeneFertigwareLaden(db, heute: heute), isEmpty);
    });

    test('aufs Handy und zurück: Nachtrag in die vorhandene Erfassung',
        () async {
      await erfasse('p1', DateTime(2026, 12, 10));
      final dienst = HandyErfassungDienst(db);
      final paket = await dienst.paketErstellen(
        von: heute,
        bis: heute,
        jetzt: heute,
      );
      final nachtrag = paket.produktionen.single;
      expect(nachtrag.art, ErfassungsArt.fertigwareNachtragen);
      expect(nachtrag.id, 'h1');
      expect(nachtrag.rohKg, 100);
      expect(nachtrag.linienEndeText, 'Ende Abkühlen');
      expect(nachtrag.fertigwareFolgt, isTrue);

      ErfassungsErgebnis ergebnis(double fertig) => ErfassungsErgebnis(
            paketId: paket.id,
            erstellt: heute,
            produktionen: [
              ErfassteProduktion(
                produktionId: 'h1',
                artikelId: 'p1',
                artikel: 'Rouladen',
                datum: DateTime(2026, 12, 10),
                rohKg: 100,
                fertigKg: fertig,
                kuerzel: 'AB',
                erfasstAm: heute,
                nurFertigware: true,
              ),
            ],
          );

      // Mehr als Rohware: abgelehnt.
      final falsch = await dienst.vorschau(ergebnis(120));
      expect(falsch.produktionen.single.stand, ProduktionStand.fehlerhaft);

      final v = await dienst.vorschau(ergebnis(85));
      expect(v.produktionen.single.stand, ProduktionStand.neu);
      await dienst.uebernehmen(produktionen: v.produktionen, werte: const []);

      final zeilen = await db.select(db.productionHistory).get();
      expect(zeilen, hasLength(1), reason: 'keine zweite Zeile');
      final h = zeilen.single;
      expect(h.kgFertigware, 85);
      expect(h.verlustAnteil, closeTo(0.15, 1e-9));
      expect((h.startzeit, h.endzeit), ('06:00', '08:00'));
      expect(h.notizen, 'Fertigware: erfasst von AB');
      expect(await offeneFertigwareLaden(db, heute: heute), isEmpty);

      // Noch einmal: schon eingetragen — anhaken überschreibt.
      final nochmal = await dienst.vorschau(ergebnis(86));
      expect(nochmal.produktionen.single.stand, ProduktionStand.schonErfasst);
    });
  });
}
