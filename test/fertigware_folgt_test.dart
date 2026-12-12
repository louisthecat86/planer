// `show Value` statt eines vollen drift-Imports: drift bringt eine eigene
// Klasse `Column` mit, die sich sonst mit der von Flutter beißen kann.
import 'package:drift/drift.dart' show Value;
import 'package:erfassung_format/erfassung_format.dart'
    show ErfassteProduktion, ErfassungsArt, ErfassungsErgebnis, kFormatVersion;
import 'package:flutter_test/flutter_test.dart';
import 'package:produktion_planer/core/constants/linien_ende.dart';
import 'package:produktion_planer/core/database/database.dart';
import 'package:produktion_planer/core/services/erledigt_service.dart';
import 'package:produktion_planer/core/services/produktion_erfassen_service.dart';
import 'package:produktion_planer/core/services/prozesskette_service.dart';
import 'package:produktion_planer/features/erfassung/fertigware_offen.dart';
import 'package:produktion_planer/features/erfassung/geplante_produktion.dart';
import 'package:produktion_planer/features/handy_erfassung/handy_erfassung_dienst.dart';
import 'package:produktion_planer/features/whiteboard/produktions_mengen.dart';
import 'package:produktion_planer/features/whiteboard/whiteboard_provider.dart'
    show berechneSchrittPlan, erstelleTasksAusPlan, planBloecke;

import 'helpers/test_db.dart';

/// Artikel in Teilen: Je Anlage „in der App" oder „nach Leistungsdaten" —
/// wo das wechselt, beginnt ein neuer Teil, der für sich im Board steht.
/// Alle Artikel erfunden.
///
/// p1, wie eine Bratwurst in Scheiben:
/// - Teil 1 (Leistungsdaten): s1 Kutter
/// - Teil 2 (erster erfasster): s2 Braten, s3 Froster (Bratstraße)
/// - Teil 3 (Leistungsdaten): s4 Rollenschneider (Bratstraße)
/// - Teil 4 (letzter erfasster): s5 Verpacken
void main() {
  late AppDatabase db;
  var n = 0;
  final heute = DateTime(2026, 12, 11);
  final gestern = DateTime(2026, 12, 10);

  setUp(() async {
    db = testDatenbank();
    n = 0;
    await seedArtikel(db, id: 'p1', nummer: '9101', bezeichnung: 'Bratwurst');
    await seedArtikel(db, id: 'p2', nummer: '9102', bezeichnung: 'Würfel');
    // Der Kutter ohne Leistungsdaten — er soll nie mit der Messung der
    // Bratstraße rechnen.
    await seedSchritt(
      db,
      id: 's1',
      productId: 'p1',
      reihenfolge: 1,
      abteilung: 'kutterabteilung',
      basisMengeKg: 0,
      basisDauerMinuten: 0,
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
      prozessschritt: 'Froster',
    );
    await seedSchritt(
      db,
      id: 's4',
      productId: 'p1',
      reihenfolge: 4,
      abteilung: 'bratstrasse',
      prozessschritt: 'Schneiden',
    );
    await seedSchritt(
      db,
      id: 's5',
      productId: 'p1',
      reihenfolge: 5,
      abteilung: 'verpackung',
      prozessschritt: 'Verpacken',
    );
    await seedSchritt(
      db,
      id: 's9',
      productId: 'p2',
      reihenfolge: 1,
      abteilung: 'bratstrasse',
    );
    // Kutter und Rollenschneider (an der Bratstraße) nach Leistungsdaten,
    // der Rest in der App: vier Teile.
    await ProzesskettenService.setzeAppErfassen(db, 's1', app: false);
    await ProzesskettenService.setzeAppErfassen(db, 's4', app: false);
  });
  tearDown(() => db.close());

  Future<List<ProductStep>> schritte(String productId) =>
      ProzesskettenService.schritte(db, productId);

  Future<String> erfasse(
    DateTime tag, {
    double? roh = 100,
    double? fertig,
    String quelle = 'app',
    String productId = 'p1',
  }) async {
    final id = 'h${++n}';
    await db.into(db.productionHistory).insert(
          ProductionHistoryCompanion.insert(
            id: id,
            productId: productId,
            datum: tag,
            kgRohware: Value(roh),
            kgFertigware: Value(fertig),
            startzeit: const Value('06:00'),
            endzeit: const Value('08:00'),
            quelle: Value(quelle),
          ),
        );
    return id;
  }

  /// Plant p1 mit [fertigKg] und legt den Kutter auf [kutterTag], alles
  /// andere auf heute. Gibt die Wurzel zurück.
  Future<String> plane({double fertigKg = 80, DateTime? kutterTag}) async {
    final plan = await berechneSchrittPlan(
      db: db,
      productId: 'p1',
      mengeKg: fertigKg,
      startTag: heute,
    );
    final wurzel = await erstelleTasksAusPlan(
      db: db,
      productId: 'p1',
      schritte: plan.schritte,
    );
    if (kutterTag != null) {
      await (db.update(db.productionTasks)
            ..where((t) => t.id.equals(wurzel!)))
          .write(ProductionTasksCompanion(datum: Value(kutterTag)));
    }
    return wurzel!;
  }

  group('Abschnitte in der Kette', () {
    test('vier Teile: Wechsel zwischen App und Leistungsdaten', () async {
      final a = abschnitteVon(await schritte('p1'));
      expect([for (final x in a) x.nummer], [1, 2, 3, 4]);
      expect([for (final x in a) x.erfassen], [false, true, false, true]);
      expect([for (final x in a) x.letzter], [false, false, false, true]);
      expect(
        [for (final x in a) x.endeText],
        ['Ende Teil 1', 'Ende Teil 2', 'Ende Teil 3', 'Ende VPK'],
      );
      expect(ersterErfassterAbschnitt(a), 2);
      expect(letzterErfassterAbschnitt(a), 4);
      expect(abschnittJeSchritt(await schritte('p1')), {
        's1': 1,
        's2': 2,
        's3': 2,
        's4': 3,
        's5': 4,
      });
      expect(hatZwischenabschluss(await schritte('p2')), isFalse);
      expect(await artikelMitZwischenabschluss(db), {'p1'});
    });

    test('Namen, was erfasst wird, Stationen je Teil', () async {
      final kette = await schritte('p1');
      final a = abschnitteVon(kette);
      expect(
        [for (final x in a) x.name],
        [null, 'Braten', 'Schneiden', 'Verpacken'],
      );
      expect(
        [for (final x in a) x.erfasstText(a)],
        [
          'nach Leistungsdaten — nicht in der App',
          'App: Rohware, Fleisch, Zeiten',
          'nach Leistungsdaten — nicht in der App',
          'App: Zeiten, Ende VPK, Fertigware',
        ],
      );
      // Der Rollenschneider teilt die Bratstraße: zwei Stationen, wie zwei
      // Karten im Board.
      expect(
        [
          for (final b in ProzesskettenService.bloeckeMitAbschnitten(kette))
            [for (final s in b) s.id].join(','),
        ],
        ['s1', 's2,s3', 's4', 's5'],
      );
    });

    test('alles in der App oder alles nach Leistungsdaten: ein Teil',
        () async {
      await ProzesskettenService.setzeAppErfassen(db, 's4', app: true);
      expect(abschnitteVon(await schritte('p1')), hasLength(2));
      await ProzesskettenService.setzeAppErfassen(db, 's1', app: true);
      expect(hatZwischenabschluss(await schritte('p1')), isFalse);
      for (final id in ['s1', 's2', 's3', 's4', 's5']) {
        await ProzesskettenService.setzeAppErfassen(db, id, app: false);
      }
      final a = abschnitteVon(await schritte('p1'));
      expect(a, hasLength(1));
      expect((a.single.erfassen, a.single.letzter), (true, true));
    });

    test('nach dem letzten erfassten Teil: Fertigware dort', () async {
      await ProzesskettenService.setzeAppErfassen(db, 's5', app: false);
      final a = abschnitteVon(await schritte('p1'));
      // [s1] [s2,s3] [s4,s5] — der zweite Teil trägt die Fertigware.
      expect([for (final x in a) x.letzter], [false, true, false]);
      expect(a[1].endeText, 'Ende VPK');
      expect(letzterErfassterAbschnitt(a), 2);
    });

    test('Leistungsdaten je Abschnitt, auch mitten in einer Abteilung',
        () async {
      await ProzesskettenService.setzeLeistungsdaten(
        db,
        productId: 'p1',
        stepId: 's4',
        mengeKg: 200,
        minuten: 50,
      );
      final s = {for (final x in await schritte('p1')) x.id: x};
      // Die Werte am Braten (Abschnitt 2) bleiben stehen.
      expect((s['s2']!.basisMengeKg, s['s2']!.basisDauerMinuten), (100, 60));
      expect((s['s4']!.basisMengeKg, s['s4']!.basisDauerMinuten), (200, 50));
    });
  });

  group('Planung', () {
    test('der Plan trennt je Abschnitt und Abteilung', () async {
      final bloecke = planBloecke(await schritte('p1'));
      // Als Text: Records vergleichen Listen nicht nach Inhalt.
      expect(
        [
          for (final b in bloecke)
            '${[for (final s in b.schritte) s.id].join(',')}'
                ' a${b.abschnitt?.nummer}'
                '${b.ersterImAbschnitt ? ' erster' : ''}',
        ],
        ['s1 a1 erster', 's2,s3 a2 erster', 's4 a3 erster', 's5 a4 erster'],
      );
    });

    test('Teile an derselben Abteilung zählen die Rohware nicht doppelt',
        () async {
      await plane();
      final alle = await db.select(db.productionTasks).get();
      final abt = await prozessAbteilungen(db, 'p1');
      expect(abt, ['kutterabteilung', 'bratstrasse', 'bratstrasse', 'verpackung']);
      final braten = alle.firstWhere((t) => t.abschnitt == 2);
      final schneiden = alle.firstWhere((t) => t.abschnitt == 3);
      final kette = ProduktionsKette.aus(schneiden.id, alle, abt)!;
      // Kein Stück eines auf Tage verteilten Auftrags.
      expect([for (final t in kette.teileVon(schneiden)) t.id], [schneiden.id]);
      expect(kette.rohKg, closeTo(braten.mengeKg, 1e-6));
      // Speichern ohne Änderung lässt Braten und Schneiden, wie sie sind.
      final neu = kette.neueMengen(rohKg: kette.rohKg, fertigKg: kette.fertigKg);
      expect(neu.containsKey(braten.id), isFalse);
      expect(neu.containsKey(schneiden.id), isFalse);
    });

    test('jeder Abschnitt rechnet mit seiner Grundlage', () async {
      // Gemessen: Teil 2 in 2 h, Teil 4 in 1 h — für 100 kg.
      await db.into(db.productionHistory).insert(
            ProductionHistoryCompanion.insert(
              id: 'hx',
              productId: 'p1',
              datum: DateTime(2026, 12, 1),
              kgRohware: const Value(100),
              kgFertigware: const Value(80),
              startzeit: const Value('06:00'),
              endzeit: const Value('08:00'),
              abschnitte: Value(
                abschnittZeitenText([
                  const AbschnittZeiten(nummer: 4, start: '07:00', ende: '08:00'),
                ]),
              ),
              quelle: const Value('app'),
            ),
          );
      final plan = await berechneSchrittPlan(
        db: db,
        productId: 'p1',
        mengeKg: 80,
        startTag: heute,
      );
      expect([for (final s in plan.schritte) s.abschnitt], [1, 2, 3, 4]);
      expect(
        [for (final s in plan.schritte) s.dauerMinuten],
        // Kutter: ohne Leistungsdaten ein Platzhalter — nie die Messung
        // der Bratstraße. Braten: Ø der Produktionen. Rollenschneider:
        // Leistungsdaten (100 kg in 60 min). Verpacken: Ø von Teil 4.
        [kPlatzhalterMinutenFuerTest, 120, 60, 60],
      );
      await erstelleTasksAusPlan(
        db: db,
        productId: 'p1',
        schritte: plan.schritte,
      );
      final tasks = await db.select(db.productionTasks).get();
      expect(
        [for (final t in tasks) t.abschnitt]..sort(),
        [1, 2, 3, 4],
      );
    });
  });

  group('Erledigt und Tag der Produktion', () {
    test('Tag des ersten erfassten Abschnitts, jeder Abschnitt für sich',
        () async {
      // Gekuttert wird am Vortag — erfasst am Tag der Bratstraße.
      await plane(kutterTag: gestern);
      final tasks = await db.select(db.productionTasks).get();
      int nr(ProductionTask t) => t.abschnitt!;

      final h = await erfasse(heute);
      var stand = await ErledigtService.stand(db, tasks);
      expect(
        {for (final t in tasks) nr(t): stand[t.id]},
        {1: Erledigt.erfasst, 2: Erledigt.erfasst, 3: null, 4: null},
      );

      await ProduktionErfassenService.abschnittEintragen(
        db: db,
        historieId: h,
        zeiten: AbschnittZeiten(
          nummer: 4,
          tag: DateTime(2026, 12, 12),
          start: '07:00',
          ende: '08:30',
          bis: '09:10',
        ),
        kgFertigware: 85,
      );
      stand = await ErledigtService.stand(db, tasks);
      expect(tasks.every((t) => stand[t.id] == Erledigt.erfasst), isTrue);

      final zeile = (await db.select(db.productionHistory).get()).single;
      final z = abschnittZeitenNr(zeile, 4)!;
      expect(
        (z.tag, z.start, z.ende, z.bis),
        (DateTime(2026, 12, 12), '07:00', '08:30', '09:10'),
      );
      expect(zeile.verlustAnteil, closeTo(0.15, 1e-9));
    });

    test('in der Produktionserfassung steht der erste erfasste Abschnitt',
        () async {
      final wurzel = await plane(kutterTag: gestern);
      final geplant = await geplanteProduktionenLaden(
        db,
        gestern,
        DateTime(2026, 12, 14),
      );
      final alle = [for (final l in geplant.values) ...l];
      expect(alle, hasLength(1));
      final g = alle.single;
      expect(g.task.id, isNot(wurzel));
      expect(g.task.datum, heute);
      expect(g.abschnitt, 2);
      expect(g.wurzel?.id, wurzel);
    });

    test('Speichern ohne Abschnitte lässt sie, wie sie sind', () async {
      final h = await erfasse(heute);
      await ProduktionErfassenService.speichere(
        db: db,
        productId: 'p1',
        datum: heute,
        kgRohware: 100,
        vorhandeneId: h,
        abschnitte: const [
          AbschnittZeiten(nummer: 4, start: '07:00', ende: '08:00'),
        ],
      );
      await ProduktionErfassenService.fertigwareNachtragen(
        db: db,
        historieId: h,
        kgFertigware: 90,
      );
      final zeile = (await db.select(db.productionHistory).get()).single;
      expect(abschnittZeitenNr(zeile, 4)?.start, '07:00');
      expect(zeile.kgFertigware, 90);
    });
  });

  group('Abschnitt offen', () {
    test('nur teilabgeschlossene Produktionen von Artikeln mit Abschnitten',
        () async {
      await erfasse(DateTime(2026, 12, 10));
      await erfasse(DateTime(2026, 12, 9), fertig: 92);
      await erfasse(
        DateTime(2026, 12, 8),
        roh: null,
        quelle: kQuelleNurZeiten,
      );
      await erfasse(DateTime(2026, 10, 1));
      await erfasse(DateTime(2026, 12, 10), productId: 'p2');
      await erfasse(heute);

      final offen = await offeneFertigwareLaden(db, heute: heute);
      expect(
        [
          for (final o in offen)
            (o.eintrag.datum, o.artikelNummer, o.abschnitt.nummer),
        ],
        [(DateTime(2026, 12, 10), '9101', 4), (heute, '9101', 4)],
      );
    });
  });

  group('Handy', () {
    test('Karten je erfasstem Abschnitt, beides in einem Ergebnis',
        () async {
      final morgen = DateTime(2026, 12, 12);
      final wurzel = await plane(kutterTag: gestern);
      // Teil 4 läuft am nächsten Tag.
      await (db.update(db.productionTasks)
            ..where((t) => t.abschnitt.equals(4)))
          .write(ProductionTasksCompanion(datum: Value(morgen)));

      final dienst = HandyErfassungDienst(db);
      final paket = await dienst.paketErstellen(
        von: gestern,
        bis: morgen,
        jetzt: heute,
      );
      expect(paket.toJson()['version'], kFormatVersion);
      // Der Kutter (Leistungsdaten) kommt nicht aufs Handy.
      expect(paket.produktionen.where((p) => p.id == wurzel), isEmpty);
      final linie = paket.produktionen.singleWhere((p) => p.abschnitt == 2);
      expect(linie.datum, heute);
      expect(linie.linienEndeText, 'Ende Teil 2');
      expect(linie.fertigwareFolgt, isTrue);
      final folge = paket.produktionen.singleWhere((p) => p.folgeschritt);
      expect((folge.abschnitt, folge.kettenId, folge.datum), (4, wurzel, morgen));
      expect(folge.linienEndeText, 'Ende VPK');
      expect(folge.fertigwareFolgt, isFalse);
      // Die Schritte kennen ihren Abschnitt.
      final artikel = paket.artikel.firstWhere((a) => a.id == 'p1');
      expect(
        [for (final s in artikel.schritte) s.abschnitt],
        [1, 2, 2, 3, 4],
      );

      final ergebnis = ErfassungsErgebnis(
        paketId: paket.id,
        erstellt: morgen,
        produktionen: [
          ErfassteProduktion(
            produktionId: folge.id,
            artikelId: 'p1',
            artikel: 'Bratwurst',
            datum: morgen,
            rohKg: 100,
            fertigKg: 85,
            start: '07:00',
            ende: '08:30',
            endeVpk: '09:10',
            kuerzel: 'AB',
            erfasstAm: morgen,
            folgeschritt: true,
            kettenId: wurzel,
            folgeTag: morgen,
            abschnitt: 4,
          ),
          ErfassteProduktion(
            produktionId: linie.id,
            artikelId: 'p1',
            artikel: 'Bratwurst',
            datum: heute,
            rohKg: 100,
            fleischKg: 60,
            start: '06:00',
            ende: '08:00',
            endeVpk: '08:40',
            erfasstAm: heute,
          ),
        ],
      );
      final gelesen = ErfassungsErgebnis.ausText(ergebnis.alsText());
      expect(gelesen.produktionen.first.abschnitt, 4);

      final v = await dienst.vorschau(gelesen);
      expect(
        [for (final x in v.produktionen) x.stand],
        [ProduktionStand.neu, ProduktionStand.neu],
      );
      expect(v.produktionen.first.hinweis, contains('kommt mit'));
      await dienst.uebernehmen(produktionen: v.produktionen, werte: const []);

      final h = (await db.select(db.productionHistory).get()).single;
      expect(h.datum, heute);
      expect((h.kgRohware, h.kgFleischeinwaage, h.kgFertigware), (100, 60, 85));
      expect(abschnittZeitenNr(h, 4)?.bis, '09:10');
      expect(h.endeVpk, '08:40');

      final tasks = await db.select(db.productionTasks).get();
      final stand = await ErledigtService.stand(db, tasks);
      expect(tasks.every((t) => stand[t.id] == Erledigt.erfasst), isTrue);

      // Erfasst: Im nächsten Paket steht der Abschnitt nicht mehr.
      final danach = await dienst.paketErstellen(
        von: gestern,
        bis: morgen,
        jetzt: morgen,
      );
      expect(danach.produktionen.where((p) => p.folgeschritt), isEmpty);
      // Die Erfahrung je Teil — für die Prognose am Handy: Teil 2 hat
      // 100 kg in 2 h aufgelegt, Teil 4 in 1:30 h, beide 40 min danach.
      final erfahrung = danach.erfahrungFuer('p1')!;
      expect(erfahrung.teil(2)!.kgProStunde, closeTo(50, 1e-9));
      expect(erfahrung.teil(2)!.nachlaufMinuten, closeTo(40, 1e-9));
      expect(erfahrung.teil(4)!.kgProStunde, closeTo(100 / 1.5, 1e-9));
      expect(erfahrung.teil(4)!.nachlaufMinuten, closeTo(40, 1e-9));
      expect(erfahrung.teil(3), isNull);
    });

    test('Nachtrag aus einer älteren App: Fertigware in die Erfassung',
        () async {
      final h = await erfasse(DateTime(2026, 12, 10));
      final dienst = HandyErfassungDienst(db);
      final paket = await dienst.paketErstellen(
        von: heute,
        bis: heute,
        jetzt: heute,
      );
      final nachtrag = paket.produktionen.single;
      expect(nachtrag.art, ErfassungsArt.fertigwareNachtragen);
      expect((nachtrag.id, nachtrag.abschnitt), (h, 4));
      expect(nachtrag.fertigwareFolgt, isFalse);

      ErfassungsErgebnis ergebnis(double fertig) => ErfassungsErgebnis(
            paketId: paket.id,
            erstellt: heute,
            produktionen: [
              ErfassteProduktion(
                produktionId: h,
                artikelId: 'p1',
                artikel: 'Bratwurst',
                datum: DateTime(2026, 12, 10),
                rohKg: 100,
                fertigKg: fertig,
                kuerzel: 'AB',
                erfasstAm: heute,
                nurFertigware: true,
              ),
            ],
          );

      final falsch = await dienst.vorschau(ergebnis(120));
      expect(falsch.produktionen.single.stand, ProduktionStand.fehlerhaft);

      final v = await dienst.vorschau(ergebnis(85));
      expect(v.produktionen.single.stand, ProduktionStand.neu);
      await dienst.uebernehmen(produktionen: v.produktionen, werte: const []);

      final zeile = (await db.select(db.productionHistory).get()).single;
      expect(zeile.kgFertigware, 85);
      expect(zeile.notizen, 'Fertigware: erfasst von AB');
      expect(await offeneFertigwareLaden(db, heute: heute), isEmpty);
    });

    test('ohne ersten erfassten Abschnitt: abgelehnt', () async {
      final wurzel = await plane();
      final folgeId = (await (db.select(db.productionTasks)
                ..where((t) => t.abschnitt.equals(4)))
              .get())
          .first
          .id;
      final v = await HandyErfassungDienst(db).vorschau(
        ErfassungsErgebnis(
          paketId: 'x',
          erstellt: heute,
          produktionen: [
            ErfassteProduktion(
              produktionId: folgeId,
              artikelId: 'p1',
              artikel: 'Bratwurst',
              datum: heute,
              rohKg: 100,
              fertigKg: 85,
              start: '07:00',
              ende: '08:30',
              erfasstAm: heute,
              folgeschritt: true,
              kettenId: wurzel,
              abschnitt: 4,
            ),
          ],
        ),
      );
      expect(v.produktionen.single.stand, ProduktionStand.fehlerhaft);
      expect(v.produktionen.single.hinweis, contains('erste Teil'));
    });
  });
}

/// Die Platzhalter-Dauer der Planung (kPlatzhalterMinuten).
const double kPlatzhalterMinutenFuerTest = 30;
