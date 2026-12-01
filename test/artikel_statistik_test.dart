import 'package:flutter_test/flutter_test.dart';
import 'package:produktion_planer/core/constants/abteilungen.dart';
import 'package:produktion_planer/core/services/erledigt_service.dart';
import 'package:produktion_planer/features/statistik/artikel_statistik_daten.dart';
import 'package:produktion_planer/features/statistik/statistik_daten.dart';

/// Tests für die Statistik eines Artikels. Alle Artikel erfunden.
void main() {
  final spanne = StatistikSpanne(
    zeitraum: StatistikZeitraum.quartal,
    von: DateTime(2026, 9, 7),
    bisExkl: DateTime(2026, 12, 7),
  );

  ErfassteProduktion p(
    int monat,
    int tag, {
    String id = 'p1',
    double? roh = 100,
    double? fertig,
    double? verlust,
    bool angegeben = false,
    double? minuten,
    double? nachlauf,
  }) =>
      ErfassteProduktion(
        productId: id,
        datum: DateTime(2026, monat, tag),
        kgRohware: roh,
        kgFertigware: fertig,
        verlust: verlust,
        ausbeuteAngegeben: angegeben || verlust != null,
        minuten: minuten,
        nachlaufMinuten: nachlauf,
      );

  StatistikDaten daten({
    required List<ErfassteProduktion> produktionen,
    List<PlanKarte> karten = const [],
    double? leistung,
  }) =>
      StatistikDaten(
        spanne: spanne,
        stand: DateTime(2026, 12, 1),
        belegung: const [],
        karten: karten,
        produktionen: produktionen,
        artikel: {
          'p1': StatistikArtikel(
            id: 'p1',
            artikelnummer: '9101',
            bezeichnung: 'Testbraten',
            leistungKgH: leistung,
          ),
          'p2': const StatistikArtikel(
            id: 'p2',
            artikelnummer: '9102',
            bezeichnung: 'Testwurst',
          ),
        },
      );

  test('Kopfzahlen, Monate, Rhythmus, Auffälligkeiten', () {
    final s = werteArtikelAus(
      daten(
        produktionen: [
          p(9, 14, fertig: 80, verlust: 0.2, minuten: 60, nachlauf: 30),
          p(9, 21, fertig: 80, verlust: 0.2, minuten: 60, nachlauf: 50),
          // Oktober ohne Produktion — der Monat erscheint mit 0.
          p(11, 2, roh: 200, verlust: 0.3, minuten: 120),
          // Nicht plausibel: zählt bei der Ausbeute nicht.
          p(11, 9, angegeben: true),
          p(11, 9, id: 'p2'),
        ],
      ),
      'p1',
    )!;
    expect(s.produktionen, hasLength(4));
    expect(s.produktionsTage, 4);
    expect(s.rohKg, 500);
    expect(s.fertigKg, 160);
    expect(s.ausbeute!.anzahl, 3);
    expect(s.ausbeute!.mittel, closeTo(0.7667, 0.001));
    expect(s.ausbeute!.min, closeTo(0.7, 1e-9));
    expect(s.ausbeute!.belastbar, isFalse);
    expect(s.leistung!.mittel, 100);
    expect(s.nachlauf!.mittel, 40);
    expect(s.unplausibel, 1);
    expect(s.ohneZeit, 1);
    expect(s.leistungsMessung!.anzahl, 3);
    expect(s.leistungAnpassbar, isFalse);
    expect(s.abstandTage, 7);
    expect(s.zuletzt, DateTime(2026, 11, 9));
    expect(
      [for (final m in s.mengeJeMonat) (m.monat.month, m.rohKg)],
      [(9, 200.0), (10, 0.0), (11, 300.0)],
    );
    expect(s.ausbeuteVerlauf, hasLength(3));
    expect(s.leistungVerlauf, hasLength(3));

    expect(werteArtikelAus(daten(produktionen: const []), 'gibtsnicht'), isNull);
    expect(werteArtikelAus(daten(produktionen: const []), 'p1')!.leer, isTrue);
  });

  test('Planung gegen Wirklichkeit: Ausbeute driftet, Leistung weicht ab', () {
    final s = werteArtikelAus(
      daten(
        leistung: 150,
        produktionen: [
          for (var t = 1; t <= 7; t++)
            p(10, t, verlust: 0.2, minuten: 60),
          // Die letzten drei schlechter.
          for (var t = 20; t <= 22; t++)
            p(10, t, verlust: 0.3, minuten: 60),
        ],
      ),
      'p1',
    )!;
    // Planung: Ø der letzten 10 = (7 × 0,8 + 3 × 0,7) / 10.
    expect(s.ausbeutePlanung!.mittel, closeTo(0.77, 1e-9));
    expect(s.ausbeuteJuengst!.mittel, closeTo(0.7, 1e-9));
    expect(s.ausbeuteDrift, closeTo(-0.07, 1e-9));
    expect(s.ausbeute!.belastbar, isTrue);
    // 100 kg/h gemessen gegen 150 hinterlegt: ein Drittel langsamer.
    expect(s.leistungAbweichung, closeTo(-1 / 3, 1e-9));
    // Genug Messungen: anpassbar — mit Ø Menge und Ø Zeit.
    expect(s.leistungAnpassbar, isTrue);
    expect(s.leistungsMessung, (mengeKg: 100.0, minuten: 60.0, anzahl: 10));

    // Eine Messung reicht nicht, auch wenn sie weit danebenliegt.
    final wenig = werteArtikelAus(
      daten(leistung: 150, produktionen: [p(10, 1, minuten: 60)]),
      'p1',
    )!;
    expect(wenig.leistungAbweichung, closeTo(-1 / 3, 1e-9));
    expect(wenig.leistungAnpassbar, isFalse);
  });

  test('Plan gegen Ist nur für den Artikel', () {
    final s = werteArtikelAus(
      daten(
        produktionen: [
          p(10, 5, roh: 130, minuten: 60),
          p(10, 5, id: 'p2', roh: 50),
        ],
        karten: [
          PlanKarte(
            productId: 'p1',
            abteilung: Abteilung.bratstrasse,
            datum: DateTime(2026, 10, 5),
            erledigt: Erledigt.erfasst,
            mengeKg: 100,
            dauerMinuten: 60,
          ),
          PlanKarte(
            productId: 'p2',
            abteilung: Abteilung.bratstrasse,
            datum: DateTime(2026, 10, 5),
            mengeKg: 50,
          ),
        ],
      ),
      'p1',
    )!;
    expect(s.karten, 1);
    expect(s.planIst.produktionen, 1);
    expect(s.planIst.paare.single.artikel.id, 'p1');
    expect(s.planIst.mengentreue, 0);
  });
}
