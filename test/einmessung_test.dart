import 'dart:convert';

// `show Value` statt eines vollen drift-Imports: drift bringt eine eigene
// Klasse `Column` mit, die sich sonst mit der von Flutter beißen kann.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:produktion_planer/core/database/database.dart';
import 'package:produktion_planer/features/erfassung/einmessung.dart';
import 'package:produktion_planer/features/erfassung/geplante_produktion.dart';

import 'helpers/test_db.dart';

/// Tests fürs Einmessen: wann ein Artikel eingemessen ist, wann neu
/// eingemessen wird und welche Produktion zu erfassen ist. Alle Artikel
/// und Werte erfunden.
void main() {
  EinmessWert w(int tag, double kgh, double ausbeute, {int monat = 9}) =>
      (datum: DateTime(2026, monat, tag), kgProStunde: kgh, ausbeute: ausbeute);

  /// Zehn ruhige Erfassungen: um 100 kg/h und 80 % Ausbeute.
  List<EinmessWert> ruhig({int abTag = 1}) => [
        for (var i = 0; i < kEinmessenAnzahl; i++)
          w(abTag + i, i.isEven ? 98 : 102, i.isEven ? 0.79 : 0.81),
      ];

  group('Stand', () {
    test('ohne Erfassung, im Einmessen, eingemessen', () {
      expect(einmessStandAus(const []).anzahl, 0);
      expect(einmessStandAus(const []).eingemessen, isFalse);

      final neun = einmessStandAus(ruhig().take(9));
      expect(neun.eingemessen, isFalse);
      expect((neun.anzahl, neun.fehlen), (9, 1));
      expect(neun.kurztext, 'Einmessen 9/10');
      expect(neun.streutZuSehr, isFalse);

      final zehn = einmessStandAus(ruhig());
      expect(zehn.eingemessen, isTrue);
      expect(zehn.kurztext, 'Eingemessen');
      expect(zehn.seit, DateTime(2026, 9, 10));
      expect(zehn.leistungKgH, closeTo(100, 1e-9));
      expect(zehn.ausbeute, closeTo(0.8, 1e-9));
      expect(zehn.streuungLeistung, closeTo(0.02, 1e-9));
      expect(zehn.stichproben, 0);
      expect(einmessText(zehn), startsWith('Eingemessen seit 10.09.2026'));
    });

    test('Reihenfolge nach Datum, nicht nach Eingabe', () {
      final s = einmessStandAus(ruhig().reversed);
      expect(s.eingemessen, isTrue);
      expect(s.seit, DateTime(2026, 9, 10));
    });

    test('streut zu sehr — erst zehn ruhige in Folge reichen', () {
      final unruhig = [
        for (var i = 0; i < kEinmessenAnzahl; i++)
          w(1 + i, i.isEven ? 50 : 150, 0.8),
      ];
      final s = einmessStandAus(unruhig);
      expect(s.eingemessen, isFalse);
      expect(s.streutZuSehr, isTrue);
      expect(s.streuungLeistung, closeTo(0.5, 1e-9));
      expect(einmessText(s), contains('streuen zu sehr'));

      // Danach zehn ruhige: Die unruhigen fallen aus dem Fenster.
      final dann = einmessStandAus([...unruhig, ...ruhig(abTag: 15)]);
      expect(dann.eingemessen, isTrue);
      expect(dann.seit, DateTime(2026, 9, 24));
      expect(dann.leistungKgH, closeTo(100, 1e-9));

      // Neun ruhige reichen noch nicht: Der letzte unruhige Wert (150 kg/h)
      // ist noch im Fenster und lässt es zu sehr streuen.
      final fast = einmessStandAus([...unruhig, ...ruhig(abTag: 15).take(9)]);
      expect(fast.eingemessen, isFalse);
    });

    test('auch die Ausbeute muss ruhig sein', () {
      final s = einmessStandAus([
        for (var i = 0; i < kEinmessenAnzahl; i++)
          w(1 + i, 100, i.isEven ? 0.6 : 0.9),
      ]);
      expect(s.eingemessen, isFalse);
      expect(s.streuungAusbeute, closeTo(0.15, 1e-9));
    });

    test('Stichprobe passt: bleibt eingemessen, Werte fest', () {
      final s = einmessStandAus([
        ...ruhig(),
        // 19 % langsamer und 4 Prozentpunkte weniger Ausbeute — noch im
        // Rahmen.
        w(1, 81, 0.76, monat: 10),
        w(8, 110, 0.82, monat: 10),
      ]);
      expect(s.eingemessen, isTrue);
      expect(s.stichproben, 2);
      expect(s.leistungKgH, closeTo(100, 1e-9));
      expect(s.letzteVolle, DateTime(2026, 10, 8));
      expect(einmessText(s), contains('passten 2 Erfassungen'));
    });

    test('Abweichung über 20 %: neu einmessen, sie zählt als erste', () {
      final s = einmessStandAus([
        ...ruhig(),
        w(1, 105, 0.8, monat: 10),
        // Leistung 25 % höher — neue Anlage?
        w(8, 125, 0.8, monat: 10),
      ]);
      expect(s.eingemessen, isFalse);
      expect(s.anzahl, 1);
      expect(s.abweichungAm, DateTime(2026, 10, 8));
      expect(einmessText(s), contains('seitdem wird neu eingemessen'));

      // Die Ausbeute allein reicht auch — ab 5 Prozentpunkten, nicht erst
      // ab 20 % (80 % → 74 % sind nur 7,5 % relativ).
      final a = einmessStandAus([...ruhig(), w(1, 100, 0.74, monat: 10)]);
      expect(a.eingemessen, isFalse);
      expect(einmessText(a), contains('Ausbeute um mehr als 5 Prozentpunkte'));
      final knapp = einmessStandAus([...ruhig(), w(1, 100, 0.76, monat: 10)]);
      expect(knapp.eingemessen, isTrue);

      // Mit zehn neuen ruhigen Werten wieder eingemessen — auf dem neuen
      // Niveau.
      final wieder = einmessStandAus([
        ...ruhig(),
        for (var i = 0; i < kEinmessenAnzahl; i++)
          w(1 + i, i.isEven ? 123 : 127, 0.8, monat: 10),
      ]);
      expect(wieder.eingemessen, isTrue);
      expect(wieder.leistungKgH, closeTo(125, 1e-9));
      expect(wieder.seit, DateTime(2026, 10, 10));
      expect(wieder.abweichungAm, DateTime(2026, 10, 1));
    });

    test('Ausbeute: Streuung in Prozentpunkten', () {
      // ±2 Punkte um 80 %: eingemessen. ±3 Punkte: noch nicht — relativ
      // wären das nur knapp 4 % und hätten früher gereicht.
      List<EinmessWert> reihe(double um) => [
            for (var i = 0; i < kEinmessenAnzahl; i++)
              w(1 + i, 100, i.isEven ? 0.8 - um : 0.8 + um),
          ];
      final ruhig2 = einmessStandAus(reihe(0.02));
      expect(ruhig2.eingemessen, isTrue);
      expect(ruhig2.streuungAusbeute, closeTo(0.02, 1e-9));
      expect(einmessText(ruhig2), contains('2 Prozentpunkte (Ausbeute)'));
      final unruhig3 = einmessStandAus(reihe(0.03));
      expect(unruhig3.eingemessen, isFalse);
      expect(unruhig3.streutZuSehr, isTrue);
      expect(einmessText(unruhig3), contains('höchstens 2,5 Prozentpunkte'));
      expect(standardabweichungVon([0.78, 0.82]), closeTo(0.02, 1e-9));
    });

    test('Streuung', () {
      expect(streuungVon([100, 100]), 0);
      expect(streuungVon([90, 110]), closeTo(0.1, 1e-9));
      expect(streuungVon(const []), double.infinity);
      expect(streuungVon([0, 0]), double.infinity);
    });
  });

  group('Stichprobe', () {
    test('stabil und etwa jede zwölfte', () {
      expect(stabilerHash('abc'), stabilerHash('abc'));
      expect(zufallsStichprobe('t1'), zufallsStichprobe('t1'));
      final n = [
        for (var i = 0; i < 2400; i++)
          if (zufallsStichprobe('karte-$i')) i,
      ].length;
      expect(n, inInclusiveRange(140, 260));
    });

    test('neu ab: was davor liegt, zählt nicht', () {
      expect(
        einmessenNeuAbAusText(jsonEncode({'p1': '2026-10-01', 'p2': 7})),
        {'p1': DateTime(2026, 10)},
      );
      expect(einmessenNeuAbAusText('kaputt'), isEmpty);
      expect(einmessenNeuAbAusText(null), isEmpty);
    });
  });

  group('zu erfassen', () {
    late AppDatabase db;
    var erfassungen = 0;

    setUp(() async {
      db = testDatenbank();
      erfassungen = 0;
      await seedArtikel(db, id: 'p1', nummer: '9101', bezeichnung: 'Braten');
      await seedArtikel(db, id: 'p2', nummer: '9102', bezeichnung: 'Wurst');
    });
    tearDown(() => db.close());

    Future<void> erfasse(
      String productId,
      DateTime tag, {
      double roh = 100,
      double? fertig = 80,
      double? minuten = 60,
    }) =>
        db.into(db.productionHistory).insert(
              ProductionHistoryCompanion.insert(
                id: 'h${++erfassungen}',
                productId: productId,
                datum: tag,
                kgRohware: Value(roh),
                kgFertigware: Value(fertig),
                produktionszeitMinuten: Value(minuten),
              ),
            );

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

    /// p1 eingemessen: zehn gleiche Erfassungen im September.
    Future<void> einmessen() async {
      for (var t = 1; t <= kEinmessenAnzahl; t++) {
        await erfasse('p1', DateTime(2026, 9, t));
      }
    }

    test('brauchbar nur mit Rohware, Ausbeute und Zeit', () async {
      await erfasse('p1', DateTime(2026, 9, 1));
      await erfasse('p1', DateTime(2026, 9, 2), fertig: null);
      await erfasse('p1', DateTime(2026, 9, 3), minuten: null);
      await erfasse('p1', DateTime(2026, 9, 4), fertig: 100);
      final historie = await db.select(db.productionHistory).get();
      final werte = [
        for (final h in historie)
          if (einmessWertAus(h) case final w?) w,
      ];
      expect(werte, hasLength(1));
      expect(werte.single.datum, DateTime(2026, 9, 1));
      expect(werte.single.kgProStunde, closeTo(100, 1e-9));
      expect(werte.single.ausbeute, closeTo(0.8, 1e-9));
    });

    test('eingemessen: nur Stichproben sind zu erfassen', () async {
      await einmessen();
      // Karten-IDs, die nicht zufällig gezogen sind — und eine, die es ist.
      final ohneZufall = [
        for (var i = 0; i < 200; i++)
          if (!zufallsStichprobe('k$i')) 'k$i',
      ].take(kStichprobeSpaetestens).toList();
      final gezogen = [
        for (var i = 0; i < 200; i++)
          if (zufallsStichprobe('z$i')) 'z$i',
      ].first;
      for (final (i, id) in ohneZufall.indexed) {
        await plane(id, 'p1', DateTime(2026, 10, 1 + i));
      }
      await plane(gezogen, 'p1', DateTime(2026, 10, 30));
      // p2 hat keine Erfassung: im Einmessen, also zu erfassen.
      await plane('w1', 'p2', DateTime(2026, 10, 5));

      final lage = await einmessLageLaden(db);
      expect(lage.eingemessen('p1'), isTrue);
      expect(lage.eingemessen('p2'), isFalse);
      // Die 20. ohne volle Erfassung ist Pflicht, die 19 davor nicht.
      expect(
        [for (final id in ohneZufall) lage.pflicht(id, 'p1')],
        [for (var i = 1; i <= kStichprobeSpaetestens; i++) i == 20],
      );
      expect(lage.stichprobe(gezogen, 'p1'), isTrue);
      expect(lage.pflicht('w1', 'p2'), isTrue);
      expect(lage.stichprobe('w1', 'p2'), isFalse);

      final woche = await geplanteProduktionenLaden(
        db,
        DateTime(2026, 10, 5),
        DateTime(2026, 10, 6),
      );
      final tag = woche[DateTime(2026, 10, 5)]!;
      final braten = tag.firstWhere((g) => g.task.productId == 'p1');
      final wurst = tag.firstWhere((g) => g.task.productId == 'p2');
      expect(braten.pflicht, isFalse);
      expect(braten.einmessung.eingemessen, isTrue);
      expect(wurst.pflicht, isTrue);
      expect(wurst.einmessung.kurztext, 'Einmessen 0/10');

      // Eine volle Erfassung dazwischen: Die Zählung beginnt neu.
      await erfasse('p1', DateTime(2026, 10, 10));
      final danach = await einmessLageLaden(db);
      expect(danach.pflicht(ohneZufall.last, 'p1'), isFalse);
      expect(danach.standVon('p1').stichproben, 1);
    });

    test('neu einmessen setzen und zurücknehmen', () async {
      await einmessen();
      expect((await einmessLageLaden(db)).eingemessen('p1'), isTrue);

      final vorher =
          await neuEinmessenSetzen(db, 'p1', DateTime(2026, 10, 1, 14, 30));
      expect(vorher, isNull);
      expect(await einmessenNeuAbLaden(db), {'p1': DateTime(2026, 10)});
      final neu = (await einmessLageLaden(db)).standVon('p1');
      expect(neu.eingemessen, isFalse);
      expect(neu.anzahl, 0);
      expect(neu.neuAb, DateTime(2026, 10));
      expect(einmessText(neu), contains('Seit 01.10.2026 wird neu'));

      // Ein zweiter Artikel bleibt unberührt, das Zurücknehmen auch.
      await neuEinmessenSetzen(db, 'p2', DateTime(2026, 10, 2));
      expect(
        await neuEinmessenSetzen(db, 'p1', vorher),
        DateTime(2026, 10),
      );
      expect(await einmessenNeuAbLaden(db), {'p2': DateTime(2026, 10, 2)});
      expect((await einmessLageLaden(db)).eingemessen('p1'), isTrue);
    });

    test('neu einmessen ab: ältere Erfassungen zählen nicht', () async {
      await einmessen();
      await db.into(db.appSettings).insert(
            AppSettingsCompanion.insert(
              key: kEinmessenNeuAbSchluessel,
              value: jsonEncode({'p1': '2026-09-05'}),
            ),
          );
      final lage = await einmessLageLaden(db);
      expect(lage.eingemessen('p1'), isFalse);
      expect(lage.standVon('p1').anzahl, 6);
    });
  });
}
