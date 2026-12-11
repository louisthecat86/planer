// `show Value` statt eines vollen drift-Imports: drift bringt eine eigene
// Klasse `Column` mit, die sich sonst mit der von Flutter beißen kann.
import 'package:drift/drift.dart' show Value;
import 'package:erfassung_format/erfassung_format.dart'
    show ErfassteProduktion, ErfassungsArt, ErfassungsErgebnis, kFormatVersion;
import 'package:flutter_test/flutter_test.dart';
import 'package:produktion_planer/core/constants/abteilungen.dart';
import 'package:produktion_planer/core/constants/linien_ende.dart';
import 'package:produktion_planer/core/database/database.dart';
import 'package:produktion_planer/core/services/erledigt_service.dart';
import 'package:produktion_planer/core/services/produktion_erfassen_service.dart';
import 'package:produktion_planer/core/services/prozesskette_service.dart';
import 'package:produktion_planer/features/board/board_providers.dart'
    show BoardTask, kettenMitFolgeschritt, weitereFolgeschritte;
import 'package:produktion_planer/features/erfassung/fertigware_offen.dart';
import 'package:produktion_planer/features/handy_erfassung/handy_erfassung_dienst.dart';
import 'package:produktion_planer/features/whiteboard/whiteboard_provider.dart'
    show berechneSchrittPlan, erstelleTasksAusPlan, planBloecke;

import 'helpers/test_db.dart';

/// Artikel mit Zwischenabschluss in der Prozesskette: Abschnitt 1 (die
/// Linie) und der Folgeschritt danach — eigene Karte, eigene Erfassung.
/// Alle Artikel erfunden.
void main() {
  late AppDatabase db;
  var n = 0;
  final heute = DateTime(2026, 12, 11);

  setUp(() async {
    db = testDatenbank();
    n = 0;
    await seedArtikel(db, id: 'p1', nummer: '9101', bezeichnung: 'Rouladen');
    await seedArtikel(db, id: 'p2', nummer: '9102', bezeichnung: 'Würfel');
    // p1: Braten → Abkühlen | Kochen im Beutel → Verpacken.
    await seedSchritt(
      db,
      id: 's1',
      productId: 'p1',
      reihenfolge: 1,
      abteilung: 'bratstrasse',
      prozessschritt: 'Braten',
    );
    await seedSchritt(
      db,
      id: 's2',
      productId: 'p1',
      reihenfolge: 2,
      abteilung: 'bratstrasse',
      prozessschritt: 'Abkühlen',
    );
    await seedSchritt(
      db,
      id: 's3',
      productId: 'p1',
      reihenfolge: 3,
      abteilung: 'bratstrasse',
      prozessschritt: 'Kochen im Beutel',
    );
    await seedSchritt(
      db,
      id: 's4',
      productId: 'p1',
      reihenfolge: 4,
      abteilung: 'verpackung',
    );
    await seedSchritt(
      db,
      id: 's5',
      productId: 'p2',
      reihenfolge: 1,
      abteilung: 'bratstrasse',
    );
    await ProzesskettenService.setzeZwischenabschluss(db, 'p1', 's2');
  });
  tearDown(() => db.close());

  Future<List<ProductStep>> schritte(String productId) =>
      ProzesskettenService.schritte(db, productId);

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

  group('Zwischenabschluss in der Kette', () {
    test('gesetzt, versetzt, entfernt — höchstens einer', () async {
      expect(zwischenabschlussIndex(await schritte('p1')), 1);
      expect(LinienEnde.von(await schritte('p1')), LinienEnde.abschnitt1);
      expect(folgeschrittIds(await schritte('p1')), {'s3', 's4'});
      expect(LinienEnde.von(await schritte('p2')), LinienEnde.vpk);

      await ProzesskettenService.setzeZwischenabschluss(db, 'p1', 's3');
      final neu = await schritte('p1');
      expect(
        [for (final s in neu) s.zwischenabschlussDanach ?? false],
        [false, false, true, false],
      );
      expect(folgeschrittIds(neu), {'s4'});

      await ProzesskettenService.setzeZwischenabschluss(db, 'p1', null);
      expect(hatZwischenabschluss(await schritte('p1')), isFalse);
    });

    test('am letzten Schritt zählt er nicht', () async {
      await ProzesskettenService.setzeZwischenabschluss(db, 'p1', 's4');
      expect(hatZwischenabschluss(await schritte('p1')), isFalse);
      expect(await artikelMitZwischenabschluss(db), isEmpty);
    });

    test('der Plan trennt — auch mitten in einer Abteilung', () async {
      final bloecke = planBloecke(await schritte('p1'));
      // Als Text: Records vergleichen Listen nicht nach Inhalt.
      expect(
        [
          for (final b in bloecke)
            '${[for (final s in b.schritte) s.id].join(',')}'
                '${b.folge ? ' folge' : ''}',
        ],
        ['s1,s2', 's3 folge', 's4 folge'],
      );

      final plan = await berechneSchrittPlan(
        db: db,
        productId: 'p1',
        mengeKg: 100,
        startTag: heute,
      );
      expect(
        [for (final s in plan.schritte) s.folgeschritt],
        [false, true, true],
      );
      await erstelleTasksAusPlan(
        db: db,
        productId: 'p1',
        schritte: plan.schritte,
      );
      final tasks = await db.select(db.productionTasks).get();
      expect(tasks.where((t) => t.folgeschritt ?? false), hasLength(2));
      expect(tasks.where((t) => t.folgeschritt == null), hasLength(1));
    });

    test('Folgeschritt-Dauer: gemessen, nie die Zeit der Linie', () async {
      // Linie 2 h für 100 kg, Folgeschritt 1 h — beides gemessen.
      await db.into(db.productionHistory).insert(
            ProductionHistoryCompanion.insert(
              id: 'hx',
              productId: 'p1',
              datum: DateTime(2026, 12, 1),
              kgRohware: const Value(100),
              kgFertigware: const Value(80),
              startzeit: const Value('06:00'),
              endzeit: const Value('08:00'),
              folgeStartzeit: const Value('07:00'),
              folgeEndzeit: const Value('08:00'),
              quelle: const Value('app'),
            ),
          );
      final plan = await berechneSchrittPlan(
        db: db,
        productId: 'p1',
        mengeKg: 80,
        startTag: heute,
      );
      // Ausbeute 0,8: 80 kg Fertigware brauchen 100 kg Rohware.
      expect(plan.schritte.first.dauerMinuten, 120);
      // Gemessen wird der Folgeschritt an seinem ersten Block …
      expect(plan.schritte[1].dauerMinuten, 60);
      // … die Verpackung danach rechnet mit ihren Leistungsdaten
      // (100 kg in 60 min, hier 80 kg Fertigware).
      expect(plan.schritte[2].dauerMinuten, 48);
    });
  });

  group('Erledigt im Board', () {
    test('Linie mit Abschnitt 1, Folgeschritt erst mit seiner Erfassung',
        () async {
      final plan = await berechneSchrittPlan(
        db: db,
        productId: 'p1',
        mengeKg: 100,
        startTag: heute,
      );
      await erstelleTasksAusPlan(
        db: db,
        productId: 'p1',
        schritte: plan.schritte,
      );
      final tasks = await db.select(db.productionTasks).get();
      final linie = tasks.where((t) => !(t.folgeschritt ?? false)).toList();
      final folge = tasks.where((t) => t.folgeschritt ?? false).toList();

      // Abschnitt 1 erfasst: teilabgeschlossen.
      await erfasse('p1', heute);
      var stand = await ErledigtService.stand(db, tasks);
      expect(linie.every((t) => stand[t.id] == Erledigt.erfasst), isTrue);
      expect(folge.every((t) => stand[t.id] == null), isTrue);

      // Folgeschritt mit Fertigware: fertig.
      await ProduktionErfassenService.speichere(
        db: db,
        productId: 'p1',
        datum: heute,
        kgRohware: 100,
        kgFertigware: 85,
        startzeit: '06:00',
        endzeit: '08:00',
        vorhandeneId: 'h1',
        folge: FolgeErfassung(
          datum: DateTime(2026, 12, 12),
          startzeit: '07:00',
          endzeit: '08:30',
          endeVpk: '09:10',
        ),
      );
      stand = await ErledigtService.stand(db, tasks);
      expect(tasks.every((t) => stand[t.id] == Erledigt.erfasst), isTrue);

      final h = await (db.select(db.productionHistory)
            ..where((z) => z.id.equals('h1')))
          .getSingle();
      expect(h.folgeDatum, DateTime(2026, 12, 12));
      expect(
        (h.folgeStartzeit, h.folgeEndzeit, h.folgeEndeVpk),
        ('07:00', '08:30', '09:10'),
      );
      expect(h.verlustAnteil, closeTo(0.15, 1e-9));
    });

    test('Speichern ohne Folgeschritt lässt ihn, wie er ist', () async {
      await erfasse('p1', heute);
      await ProduktionErfassenService.speichere(
        db: db,
        productId: 'p1',
        datum: heute,
        kgRohware: 100,
        vorhandeneId: 'h1',
        folge: const FolgeErfassung(startzeit: '07:00', endzeit: '08:00'),
      );
      await ProduktionErfassenService.fertigwareNachtragen(
        db: db,
        historieId: 'h1',
        kgFertigware: 90,
      );
      final h = await (db.select(db.productionHistory)
            ..where((z) => z.id.equals('h1')))
          .getSingle();
      expect((h.folgeStartzeit, h.folgeEndzeit), ('07:00', '08:00'));
      expect(h.kgFertigware, 90);
    });
  });

  group('Folgeschritt offen', () {
    test('nur teilabgeschlossene Produktionen von Artikeln mit '
        'Zwischenabschluss', () async {
      // Gestern, ohne Folgeschritt: offen.
      await erfasse('p1', DateTime(2026, 12, 10));
      // Vorgestern, schon mit Fertigware.
      await erfasse('p1', DateTime(2026, 12, 9), fertig: 92);
      // Kurz-Erfassung: nichts gewogen.
      await erfasse(
        'p1',
        DateTime(2026, 12, 8),
        roh: null,
        quelle: kQuelleNurZeiten,
      );
      // Zu alt.
      await erfasse('p1', DateTime(2026, 10, 1));
      // Anderer Artikel ohne Zwischenabschluss.
      await erfasse('p2', DateTime(2026, 12, 10));
      // Heute, ohne Folgeschritt: auch schon dabei.
      await erfasse('p1', heute);

      final offen = await offeneFertigwareLaden(db, heute: heute);
      expect(
        [for (final o in offen) (o.eintrag.datum, o.artikelNummer)],
        [(DateTime(2026, 12, 10), '9101'), (heute, '9101')],
      );
      expect(offen.first.artikelName, 'Rouladen');
    });

    test('Zwischenabschluss entfernt: nichts mehr offen', () async {
      await erfasse('p1', DateTime(2026, 12, 10));
      await ProzesskettenService.setzeZwischenabschluss(db, 'p1', null);
      expect(await offeneFertigwareLaden(db, heute: heute), isEmpty);
    });

    test('aufs Handy und zurück: Fertigware in die vorhandene Erfassung',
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
      expect(nachtrag.linienEndeText, 'Ende Abschnitt 1');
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
      expect(h.notizen, 'Folgeschritt: erfasst von AB');
      expect(await offeneFertigwareLaden(db, heute: heute), isEmpty);

      // Noch einmal: schon eingetragen — anhaken überschreibt.
      final nochmal = await dienst.vorschau(ergebnis(86));
      expect(nochmal.produktionen.single.stand, ProduktionStand.schonErfasst);
    });
  });

  group('Folgeschritt übers Handy', () {
    test('eigene Karte am Tag des Folgeschritts, beides in einem Ergebnis',
        () async {
      final morgen = DateTime(2026, 12, 12);
      final plan = await berechneSchrittPlan(
        db: db,
        productId: 'p1',
        mengeKg: 85,
        startTag: heute,
      );
      final wurzel = await erstelleTasksAusPlan(
        db: db,
        productId: 'p1',
        schritte: plan.schritte,
      );
      // Der Folgeschritt läuft am nächsten Tag.
      await (db.update(db.productionTasks)
            ..where((t) => t.folgeschritt.equals(true)))
          .write(ProductionTasksCompanion(datum: Value(morgen)));

      final dienst = HandyErfassungDienst(db);
      final paket = await dienst.paketErstellen(
        von: heute,
        bis: morgen,
        jetzt: heute,
      );
      expect(paket.toJson()['version'], kFormatVersion);
      final linie =
          paket.produktionen.singleWhere((p) => p.id == wurzel);
      expect(linie.linienEndeText, 'Ende Abschnitt 1');
      expect(linie.fertigwareFolgt, isTrue);
      final folge = paket.produktionen.singleWhere((p) => p.folgeschritt);
      expect(folge.kettenId, wurzel);
      expect(folge.datum, morgen);

      final ergebnis = ErfassungsErgebnis(
        paketId: paket.id,
        erstellt: morgen,
        produktionen: [
          ErfassteProduktion(
            produktionId: folge.id,
            artikelId: 'p1',
            artikel: 'Rouladen',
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
          ),
          ErfassteProduktion(
            produktionId: wurzel!,
            artikelId: 'p1',
            artikel: 'Rouladen',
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
      // Hin und zurück als Datei.
      final gelesen = ErfassungsErgebnis.ausText(ergebnis.alsText());
      expect(gelesen.produktionen.first.folgeschritt, isTrue);
      expect(gelesen.produktionen.first.kettenId, wurzel);
      expect(gelesen.produktionen.first.folgeTag, morgen);

      final v = await dienst.vorschau(gelesen);
      expect(
        [for (final x in v.produktionen) x.stand],
        [ProduktionStand.neu, ProduktionStand.neu],
      );
      expect(v.produktionen.first.hinweis, contains('kommt mit'));
      await dienst.uebernehmen(produktionen: v.produktionen, werte: const []);

      final h = (await db.select(db.productionHistory).get()).single;
      expect((h.kgRohware, h.kgFleischeinwaage, h.kgFertigware), (100, 60, 85));
      expect(h.folgeDatum, morgen);
      expect(
        (h.folgeStartzeit, h.folgeEndzeit, h.folgeEndeVpk),
        ('07:00', '08:30', '09:10'),
      );
      expect(h.endeVpk, '08:40');

      final tasks = await db.select(db.productionTasks).get();
      final stand = await ErledigtService.stand(db, tasks);
      expect(tasks.every((t) => stand[t.id] == Erledigt.erfasst), isTrue);

      // Erfasst: Im nächsten Paket steht der Folgeschritt nicht mehr.
      final danach = await dienst.paketErstellen(
        von: heute,
        bis: morgen,
        jetzt: morgen,
      );
      expect(danach.produktionen.where((p) => p.folgeschritt), isEmpty);
    });

    test('ohne Abschnitt 1: abgelehnt', () async {
      final plan = await berechneSchrittPlan(
        db: db,
        productId: 'p1',
        mengeKg: 85,
        startTag: heute,
      );
      final wurzel = await erstelleTasksAusPlan(
        db: db,
        productId: 'p1',
        schritte: plan.schritte,
      );
      final folgeId = (await (db.select(db.productionTasks)
                ..where((t) => t.folgeschritt.equals(true)))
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
              artikel: 'Rouladen',
              datum: heute,
              rohKg: 100,
              fertigKg: 85,
              start: '07:00',
              ende: '08:30',
              erfasstAm: heute,
              folgeschritt: true,
              kettenId: wurzel,
            ),
          ],
        ),
      );
      expect(v.produktionen.single.stand, ProduktionStand.fehlerhaft);
      expect(v.produktionen.single.hinweis, contains('Abschnitt 1'));
    });
  });

  group('Board und Paket: zwei Schritte', () {
    test('Kette geteilt, Folgeschritt wandert als Ganzes', () async {
      final plan = await berechneSchrittPlan(
        db: db,
        productId: 'p1',
        mengeKg: 85,
        startTag: heute,
      );
      final wurzel = await erstelleTasksAusPlan(
        db: db,
        productId: 'p1',
        schritte: plan.schritte,
      );
      expect(await kettenMitFolgeschritt(db, {'p1', 'p2'}), {wurzel});

      final folge = await (db.select(db.productionTasks)
            ..where((t) => t.folgeschritt.equals(true)))
          .get();
      expect(folge, hasLength(2));
      final erster = folge.firstWhere((t) => t.abteilung == 'bratstrasse');
      final karte = BoardTask(
        id: erster.id,
        productId: 'p1',
        productName: 'Rouladen',
        abteilung: Abteilung.bratstrasse,
        datum: heute,
        startZeit: null,
        dauerMinuten: 60,
        mengeKg: 85,
        sortierung: 0,
        status: 'geplant',
        mitgliederIds: [erster.id],
        kettenId: wurzel,
        spurId: 'bratstrasse|',
        folgeschritt: true,
      );
      final mit = await weitereFolgeschritte(db, karte);
      expect([for (final t in mit) t.abteilung], ['verpackung']);
    });

    test('Schritte im Paket kennen ihren Abschnitt', () async {
      final paket = await HandyErfassungDienst(db).paketErstellen(
        von: heute,
        bis: heute,
        jetzt: heute,
      );
      final artikel = paket.artikel.firstWhere((a) => a.id == 'p1');
      expect(
        [for (final s in artikel.schritte) s.folgeschritt],
        [false, false, true, true],
      );
      final gelesen = paket.artikel.firstWhere((a) => a.id == 'p2');
      expect(gelesen.schritte.single.folgeschritt, isFalse);
    });
  });
}
