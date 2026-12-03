// `show Value` statt eines vollen drift-Imports: drift bringt eine eigene
// Klasse `Column` mit, die sich sonst mit der von Flutter beißen kann.
import 'package:drift/drift.dart' show Value;
import 'package:erfassung_format/erfassung_format.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:produktion_planer/core/database/database.dart';
import 'package:produktion_planer/core/services/produktion_erfassen_service.dart';
import 'package:produktion_planer/features/erfassung/einmessung.dart';
import 'package:produktion_planer/features/handy_erfassung/handy_erfassung_dienst.dart';
import 'package:produktion_planer/features/statistik/statistik_daten.dart'
    as statistik;

import 'helpers/test_db.dart';

/// Tests für die Kurz-Erfassung eingemessener Artikel: was aufs Handy
/// geht, wie sie eingelesen wird und wann die Dauer neu einmessen lässt.
/// Alle Artikel und Werte erfunden.
void main() {
  late AppDatabase db;
  var erfassungen = 0;

  setUp(() async {
    db = testDatenbank();
    erfassungen = 0;
    await seedArtikel(db, id: 'p1', nummer: '9101', bezeichnung: 'Braten');
    await seedArtikel(db, id: 'p2', nummer: '9102', bezeichnung: 'Wurst');
    // p1 eingemessen: zehn gleiche Erfassungen, 100 kg in 60 Minuten.
    for (var t = 1; t <= kEinmessenAnzahl; t++) {
      await db.into(db.productionHistory).insert(
            ProductionHistoryCompanion.insert(
              id: 'h${++erfassungen}',
              productId: 'p1',
              datum: DateTime(2026, 9, t),
              kgRohware: const Value(100),
              kgFertigware: const Value(80),
              produktionszeitMinuten: const Value(60),
            ),
          );
    }
  });
  tearDown(() => db.close());

  Future<void> plane(String id, String productId, DateTime tag) =>
      db.into(db.productionTasks).insert(
            ProductionTasksCompanion.insert(
              id: id,
              productId: productId,
              mengeKg: 100,
              datum: tag,
              abteilung: 'bratstrasse',
              geplanteDauerMinuten: 60,
              geplanteMitarbeiter: 2,
            ),
          );

  /// Karten-IDs, die nicht zufällig als Stichprobe gezogen sind.
  List<String> ohneZufall(int n) => [
        for (var i = 0; i < 400; i++)
          if (!zufallsStichprobe('k$i')) 'k$i',
      ].take(n).toList();

  Future<void> kurz(DateTime tag, String start, String ende) =>
      ProduktionErfassenService.speichereZeiten(
        db: db,
        productId: 'p1',
        datum: tag,
        startzeit: start,
        endzeit: ende,
      );

  test('aufs Handy: eingemessen nur Zeiten, sonst voll', () async {
    final id = ohneZufall(1).single;
    await plane(id, 'p1', DateTime(2026, 10, 5));
    await plane('w1', 'p2', DateTime(2026, 10, 5));
    final paket = await HandyErfassungDienst(db).paketErstellen(
      von: DateTime(2026, 10, 5),
      bis: DateTime(2026, 10, 5),
    );
    final art = {for (final p in paket.produktionen) p.artikelId: p.art};
    expect(art, {'p1': ErfassungsArt.nurZeiten, 'p2': ErfassungsArt.voll});
  });

  test('eingelesen: nur Zeiten, keine Rohware — die Produktion ist erfasst',
      () async {
    final id = ohneZufall(1).single;
    await plane(id, 'p1', DateTime(2026, 10, 5));
    final dienst = HandyErfassungDienst(db);
    ErfassteProduktion kurzVomHandy({String? ende}) => ErfassteProduktion(
          produktionId: id,
          artikelId: 'p1',
          artikel: 'Braten',
          datum: DateTime(2026, 10, 5),
          rohKg: 100,
          start: '06:00',
          ende: ende,
          kuerzel: 'AB',
          erfasstAm: DateTime(2026, 10, 5, 7),
          nurZeiten: true,
        );

    final ohneEnde = await dienst.vorschau(
      ErfassungsErgebnis(
        paketId: 'x',
        erstellt: DateTime(2026, 10, 5, 18),
        produktionen: [kurzVomHandy()],
      ),
    );
    expect(ohneEnde.produktionen.single.stand, ProduktionStand.fehlerhaft);

    final v = await dienst.vorschau(
      ErfassungsErgebnis(
        paketId: 'x',
        erstellt: DateTime(2026, 10, 5, 18),
        produktionen: [kurzVomHandy(ende: '07:00')],
      ),
    );
    expect(v.produktionen.single.stand, ProduktionStand.neu);
    await dienst.uebernehmen(produktionen: v.produktionen, werte: const []);

    final h = (await (db.select(db.productionHistory)
              ..where((h) => h.quelle.equals(kQuelleNurZeiten)))
            .get())
        .single;
    expect(h.kgRohware, isNull);
    expect(h.kgFertigware, isNull);
    expect((h.startzeit, h.endzeit), ('06:00', '07:00'));
    expect(h.produktionszeitMinuten, 60);
    expect(h.notizen, 'Kurz-Erfassung (nur Zeiten) · erfasst von AB');

    // Zählt nicht fürs Einmessen und nicht für Leistung oder Ausbeute —
    // aber für die Dauer.
    expect(einmessWertAus(h), isNull);
    final p = statistik.ErfassteProduktion.aus(h);
    expect(p.minuten, 60);
    expect(p.kgProStunde, isNull);
    expect(p.verlust, isNull);

    final stand = await einmessStandLaden(db, 'p1');
    expect(stand.eingemessen, isTrue);
  });

  test('Dauer zweimal in Folge daneben: neu einmessen', () async {
    final ids = ohneZufall(4);
    for (final (i, id) in ids.indexed) {
      await plane(id, 'p1', DateTime(2026, 10, 5 + i));
    }
    // Erwartet: 100 kg bei 100 kg/h = 60 Minuten.
    await kurz(DateTime(2026, 10, 5), '06:00', '07:30'); // +50 %
    await kurz(DateTime(2026, 10, 6), '06:00', '07:05'); // passt
    await kurz(DateTime(2026, 10, 7), '06:00', '07:30'); // +50 %
    var lage = await einmessLageLaden(db);
    expect(lage.eingemessen('p1'), isTrue, reason: 'erst einmal daneben');

    await kurz(DateTime(2026, 10, 8), '06:00', '06:40'); // −33 %
    lage = await einmessLageLaden(db);
    final s = lage.standVon('p1');
    expect(s.eingemessen, isFalse);
    expect(s.anzahl, 0);
    expect(s.abweichungAm, DateTime(2026, 10, 8));
    expect(s.abweichungDurchDauer, isTrue);
    expect(einmessText(s), contains('wich die Dauer zum 2. Mal in Folge'));
    // Jetzt ist wieder jede Produktion voll zu erfassen.
    expect(lage.pflicht(ids.last, 'p1'), isTrue);
    // Der Artikel sieht es genauso.
    expect((await einmessStandLaden(db, 'p1')).eingemessen, isFalse);
  });

  test('ohne geplante Rohware kein Signal', () async {
    await kurz(DateTime(2026, 10, 5), '06:00', '08:00');
    await kurz(DateTime(2026, 10, 6), '06:00', '08:00');
    expect((await einmessLageLaden(db)).eingemessen('p1'), isTrue);
  });
}
