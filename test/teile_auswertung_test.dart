import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:produktion_planer/core/constants/linien_ende.dart';
import 'package:produktion_planer/core/database/database.dart';
import 'package:produktion_planer/core/services/prozesskette_service.dart';
import 'package:produktion_planer/features/erfassung/teile_auswertung.dart';

import 'helpers/test_db.dart';

/// Kennzahlen je Teil einer Produktion. Alle Daten erfunden.
///
/// p1: s1 Kutter (Leistungsdaten 100 kg in 20 min), s2 Braten (App),
/// s3 Schneiden (Leistungsdaten), s4 Schocken (App, Fertigware).
void main() {
  late AppDatabase db;

  setUp(() async {
    db = testDatenbank();
    await seedArtikel(db, id: 'p1', nummer: '9201', bezeichnung: 'Wurst');
    await seedSchritt(
      db,
      id: 's1',
      productId: 'p1',
      reihenfolge: 1,
      abteilung: 'kutterabteilung',
      basisDauerMinuten: 20,
    );
    await seedSchritt(
      db,
      id: 's2',
      productId: 'p1',
      reihenfolge: 2,
      abteilung: 'bratstrasse',
      prozessschritt: 'Braten',
    );
    await seedSchritt(
      db,
      id: 's3',
      productId: 'p1',
      reihenfolge: 3,
      abteilung: 'bratstrasse',
      prozessschritt: 'Schneiden',
    );
    await seedSchritt(
      db,
      id: 's4',
      productId: 'p1',
      reihenfolge: 4,
      abteilung: 'bratstrasse',
      prozessschritt: 'Schocken',
    );
    await ProzesskettenService.setzeAppErfassen(db, 's1', app: false);
    await ProzesskettenService.setzeAppErfassen(db, 's3', app: false);

    // Vollständig: Teil 2 am 15.12., Teil 4 am 16.12.
    await db.into(db.productionHistory).insert(
          ProductionHistoryCompanion.insert(
            id: 'h1',
            productId: 'p1',
            datum: DateTime(2026, 12, 15),
            kgRohware: const Value(2000),
            kgFertigware: const Value(1750),
            startzeit: const Value('11:36'),
            endzeit: const Value('12:36'),
            endeVpk: const Value('13:10'),
            abschnitte: Value(
              abschnittZeitenText([
                AbschnittZeiten(
                  nummer: 4,
                  tag: DateTime(2026, 12, 16),
                  start: '14:30',
                  ende: '15:30',
                  bis: '16:00',
                ),
              ]),
            ),
            quelle: const Value('app'),
          ),
        );
    // Offen: nur Teil 2.
    await db.into(db.productionHistory).insert(
          ProductionHistoryCompanion.insert(
            id: 'h2',
            productId: 'p1',
            datum: DateTime(2026, 12, 11),
            kgRohware: const Value(1000),
            startzeit: const Value('06:00'),
            endzeit: const Value('07:00'),
            quelle: const Value('app'),
          ),
        );
  });
  tearDown(() => db.close());

  Future<List<ProductionHistoryData>> zeilen() async {
    final alle = await db.select(db.productionHistory).get();
    return alle..sort((a, b) => b.datum.compareTo(a.datum));
  }

  Future<List<ProductStep>> schritte() =>
      ProzesskettenService.schritte(db, 'p1');

  test('eine Produktion: Teile, Durchlauf, Wartezeit', () async {
    final abschnitte = abschnitteVon(await schritte());
    final h1 = (await zeilen()).first;
    final p = produktionTeileVon(h1, abschnitte);
    expect([for (final t in p.teile) t.nummer], [2, 4]);
    final braten = p.teil(2)!;
    expect((braten.auflegenMinuten, braten.nachlaufMinuten), (60, 34));
    expect(braten.kgProStunde(p.rohKg), closeTo(2000, 1e-9));
    final schocken = p.teil(4)!;
    expect((schocken.auflegenMinuten, schocken.nachlaufMinuten), (60, 30));
    expect(p.fertig, isTrue);
    // 15.12. 11:36 bis 16.12. 16:00.
    expect(p.durchlaufMinuten, 28 * 60 + 24);
    // 94 min Braten bis Ende, 90 min Schocken bis VPK.
    expect(p.anlagenMinuten, 184);
    // 15.12. 13:10 bis 16.12. 14:30.
    expect(p.wartezeitMinuten, 25 * 60 + 20);
  });

  test('über Mitternacht weiter gezählt', () {
    final t = TeilMessung(
      nummer: 2,
      tag: DateTime(2026, 12, 15),
      start: '23:30',
      ende: '00:30',
      bis: '01:00',
      letzter: false,
    );
    expect((t.auflegenMinuten, t.nachlaufMinuten), (60, 30));
    expect(t.bisZeitpunkt, DateTime(2026, 12, 16, 1));
  });

  test('Kennzahlen je Teil, Plan gegen Ist', () async {
    final a = teileAuswerten(
      rows: await zeilen(),
      schritte: await schritte(),
      planJeProduktion: const {
        'h1': {2: 50, 4: 75},
      },
    );
    expect(a.leer, isFalse);
    expect([for (final t in a.teile) t.abschnitt.nummer], [1, 2, 3, 4]);
    expect(a.teil(1)!.leistungsdatenKgProStunde, closeTo(300, 1e-9));
    expect(a.teil(1)!.messungen, 0);

    final braten = a.teil(2)!;
    expect(braten.messungen, 2);
    // 2.000 kg/h und 1.000 kg/h.
    expect(braten.kgProStunde, closeTo(1500, 1e-9));
    expect(braten.auflegenMinuten, closeTo(60, 1e-9));
    expect((braten.planMinuten, braten.istMinuten), (50, 60));
    expect(braten.abweichung, closeTo(0.2, 1e-9));

    final schocken = a.teil(4)!;
    expect(schocken.messungen, 1);
    expect(schocken.kgProStunde, closeTo(2000, 1e-9));
    expect(schocken.nachlaufMinuten, closeTo(30, 1e-9));
    expect(schocken.abweichung, closeTo(-0.2, 1e-9));

    expect((a.vollstaendig, a.offen), (1, 1));
    expect(a.durchlaufMinuten, closeTo(28 * 60 + 24, 1e-9));
    expect(a.wartezeitMinuten, closeTo(25 * 60 + 20, 1e-9));
  });

  test('ohne Teile: leer', () async {
    await ProzesskettenService.setzeAppErfassen(db, 's1', app: true);
    await ProzesskettenService.setzeAppErfassen(db, 's3', app: true);
    final a = teileAuswerten(rows: await zeilen(), schritte: await schritte());
    expect(a.leer, isTrue);
  });
}
