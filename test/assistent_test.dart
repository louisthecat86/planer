import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:produktion_planer/core/constants/abteilungen.dart';
import 'package:produktion_planer/core/services/erledigt_service.dart';
import 'package:produktion_planer/core/services/reihenfolge_regeln.dart';
import 'package:produktion_planer/features/assistent/assistent_antworten.dart';
import 'package:produktion_planer/features/assistent/assistent_fragen.dart';
import 'package:produktion_planer/features/assistent/assistent_historie.dart';
import 'package:produktion_planer/features/assistent/assistent_pflege.dart';
import 'package:produktion_planer/features/assistent/assistent_screen.dart';
import 'package:produktion_planer/features/articles/artikel_luecken.dart';
import 'package:produktion_planer/features/auftragsbestand/auftragsbestand_ansicht.dart';
import 'package:produktion_planer/features/auftragsbestand/lieferfaehigkeit.dart';
import 'package:produktion_planer/features/bedarf/bedarf_screen.dart'
    show heuteProvider;
import 'package:produktion_planer/features/board/board_providers.dart';
import 'package:produktion_planer/features/planung/planungsvorschlag_service.dart'
    show OffenerBedarf;
import 'package:produktion_planer/features/statistik/statistik_daten.dart'
    show ErfassteProduktion, PlanKarte, StatistikArtikel;
import 'package:produktion_planer/features/statistik/statistik_ueberblick_daten.dart'
    show Ampel, PlanIstAuswertung, PlanIstPaar;

/// Tests für den Assistenten: Fragen erkennen, Tag und Zeitraum aus dem
/// Text lesen, Antworten aus fertigen Daten. Alle Artikel erfunden.
void main() {
  // Montag, 30.11.2026.
  final montag = DateTime(2026, 11, 30);

  group('Tag und Zeitraum aus dem Text', () {
    test('Wochentage, heute, morgen, Datum', () {
      expect(
        tagAusText('Was geht am Freitag noch?', montag),
        DateTime(2026, 12, 4),
      );
      // Der Wochentag von heute ist heute.
      expect(tagAusText('montag', montag), montag);
      expect(
        tagAusText('Freitag nächste Woche', montag),
        DateTime(2026, 12, 11),
      );
      expect(tagAusText('und morgen?', montag), DateTime(2026, 12, 1));
      expect(tagAusText('übermorgen', montag), DateTime(2026, 12, 2));
      expect(tagAusText('heute', montag), montag);
      expect(tagAusText('am 4.12.', montag), DateTime(2026, 12, 4));
      expect(tagAusText('am 07.01.2027', montag), DateTime(2027, 1, 7));
      // Ohne Jahr und schon vorbei: nächstes Jahr.
      expect(tagAusText('am 2.3.', montag), DateTime(2027, 3, 2));
      expect(tagAusText('Lieferfähigkeit', montag), isNull);
    });

    test('Zeitraum in Tagen', () {
      expect(tageAusText('die nächsten 10 Tage'), 10);
      expect(tageAusText('2 Wochen'), 14);
      expect(tageAusText('diese Woche'), kAssistentStandardTage);
      expect(tageAusText('500 Tage'), kAssistentTageMax);
      expect(tageAusText('in den letzten 6 Monaten'), kAssistentHalbjahr);
      expect(tageAusText('ein halbes Jahr'), kAssistentHalbjahr);
      expect(tageAusText('im letzten Jahr'), kAssistentJahr);
      expect(tageAusText('Quartal'), kAssistentQuartal);
      expect(zeitraumText(7), '7 Tage');
      expect(zeitraumText(28), '4 Wochen');
      expect(zeitraumText(kAssistentHalbjahr), '6 Monate');
      expect(zeitraumText(kAssistentJahr), '12 Monate');
      expect(tageAusText('Freitag'), isNull);
    });

    test('Arbeitstage', () {
      final samstag = DateTime(2026, 12, 5);
      expect(naechsterArbeitstag(samstag), DateTime(2026, 12, 7));
      expect(naechsterArbeitstag(montag), DateTime(2026, 12, 1));
      expect(naechsterArbeitstag(montag, mitHeute: true), montag);
      final tage = arbeitstageAb(DateTime(2026, 12, 3));
      expect(tage, hasLength(6));
      expect(tage.first, DateTime(2026, 12, 3));
      // Über das Wochenende.
      expect(tage[2], DateTime(2026, 12, 7));
    });
  });

  group('Fragen erkennen', () {
    test('ein Tag zieht die Fragen zu einem Tag vor', () {
      final t = erkenneFragen(
        'Was kann ich am Freitag noch produzieren?',
        heute: montag,
      );
      expect(t.first.frage, AssistentFrage.tagNochFrei);
      expect(t.first.anfrage.tag, DateTime(2026, 12, 4));
    });

    test('Stichworte führen zur Frage, Umlaute egal', () {
      AssistentFrage? erste(String text) =>
          erkenneFragen(text, heute: montag).firstOrNull?.frage;
      expect(
        erste('Wie ist die Lieferfähigkeit?'),
        AssistentFrage.lieferfaehigkeit,
      );
      expect(
        erste('was fehlt in den nächsten 14 Tagen'),
        AssistentFrage.ungedeckt,
      );
      expect(erste('Ist Mittwoch überbucht?'), AssistentFrage.tagAuslastung);
      expect(erste('Reihenfolge Donnerstag'), AssistentFrage.tagPlanen);
      expect(erste('wurde was storniert?'), AssistentFrage.planungPruefen);
      expect(erste('Was ist noch nicht erfasst?'), AssistentFrage.nichtErfasst);
      expect(erste('überfällige Bedarfe'), AssistentFrage.bedarfeUeberfaellig);
      expect(erste('Lücken in den Stammdaten'), AssistentFrage.artikelLuecken);
      expect(erste('Wo weicht der Plan ab?'), AssistentFrage.planIst);
      expect(
        erste('welche Artikel laufen regelmäßig'),
        AssistentFrage.regelmaessig,
      );
      expect(erkenneFragen('Bratwurst', heute: montag), isEmpty);
      expect(erkenneFragen('   ', heute: montag), isEmpty);
    });

    test('Zeitraum kommt mit, Tag nur bei Fragen zu einem Tag', () {
      final t = erkenneFragen('was fehlt in 14 Tagen', heute: montag).first;
      expect(t.anfrage.tage, 14);
      expect(t.anfrage.tag, isNull);
    });

    test('Vorrat: die lange Frage aus dem Alltag', () {
      final t = erkenneFragen(
        'schau in die Historie nach Artikeln, die wir in den letzten 6 '
        'Monaten sehr häufig produziert haben — auch wenn der '
        'Auftragsbestand es nicht fordert: Welche Artikel kann man '
        'perspektivisch produzieren, um genug vorrätig zu haben?',
        heute: montag,
      ).first;
      expect(t.frage, AssistentFrage.vorrat);
      expect(t.anfrage.tage, kAssistentHalbjahr);
    });

    test('Fragetext mit Tag und Zeitraum', () {
      expect(
        frageText(AssistentFrage.tagNochFrei, tag: DateTime(2026, 12, 4)),
        contains('04.12.'),
      );
      expect(
        frageText(AssistentFrage.ungedeckt, tage: 3),
        'Was ist in den nächsten 3 Tagen nicht gedeckt?',
      );
      // Jede Frage hat Stichworte ohne Umlaute.
      for (final f in AssistentFrage.values) {
        expect(f.stichworte, isNotEmpty);
        for (final s in [...f.stichworte, ...f.starkeStichworte]) {
          expect(normalisiere(s), s, reason: '${f.name}: $s');
        }
      }
    });
  });

  group('Antworten', () {
    test('ohne Auftragsbestand: der Weg zum Einlesen', () {
      const leer = AuftragsbestandAnsicht(zeilen: []);
      for (final a in [
        antwortUngedeckt(leer, heute: montag, tage: 7),
        antwortPlanungPruefen(leer),
        antwortLieferfaehigkeit(const Lieferfaehigkeit.leer()),
      ]) {
        expect(a.kernsatz, contains('kein Auftragsbestand'));
        expect(a.aktionen.single.route, 'auftragsbestand');
      }
    });

    test('Lieferfähigkeit: Anteil, gefährdete Tage, alter Bericht', () {
      final l = Lieferfaehigkeit(
        von: montag,
        bisExkl: DateTime(2026, 12, 7),
        auftragKg: 1000,
        gedecktKg: 900,
        fehltKg: 60,
        zuSpaetKg: 40,
        versandtage: 12,
        gefaehrdet: [
          GefaehrdeterVersand(
            artikelnummer: '9101',
            bezeichnung: 'Testbraten',
            tag: DateTime(2026, 12, 2),
            fehltKg: 60,
            zuSpaetKg: 0,
          ),
        ],
        berichtTag: DateTime(2026, 11, 23),
        heute: montag,
      );
      final a = antwortLieferfaehigkeit(l);
      expect(a.kernsatz, contains('90,0 %'));
      expect(a.kernsatz, contains('1 von 12'));
      expect(a.tabelle!.zeilen.single[1], '9101');
      // Sieben Tage alt: Hinweis zum Einlesen, Ampel grau.
      expect(a.hinweise.single, contains('7 Tage alt'));
      expect(a.ampel, Ampel.neutral);
    });

    BoardTask karte(String id, String produkt, int sortierung) => BoardTask(
          id: id,
          productId: produkt,
          productName: 'Test $produkt',
          artikelnummer: produkt,
          abteilung: Abteilung.bratstrasse,
          datum: montag,
          startZeit: null,
          dauerMinuten: 200,
          mengeKg: 300,
          sortierung: sortierung,
          status: 'geplant',
          mitgliederIds: [id],
          spurId: 'brat',
        );

    DayBoard board(List<BoardTask> karten, {double kapazitaet = 480}) =>
        DayBoard(
          tag: montag,
          lanes: [
            DayLane(
              spur: BoardSpur(
                abteilung: Abteilung.bratstrasse,
                kapazitaetMinuten: kapazitaet,
              ),
              tasks: karten,
              kapazitaetMinuten: kapazitaet,
            ),
          ],
        );

    // 9201 mit Allergenen vor 9202 ohne — dazwischen muss gereinigt werden.
    const regeln = {
      '9201': ArtikelRegel(allergenRang: 2),
      '9202': ArtikelRegel(),
    };

    test('Tag planen: Reihenfolge nach den Regeln, Reinigung', () {
      final a = antwortTagPlanen(
        board([karte('a', '9201', 0), karte('b', '9202', 1)]),
        regeln,
      );
      expect(a.kernsatz, contains('umgestellt'));
      expect(a.kernsatz, contains('1×'));
      expect(a.ampel, Ampel.kritisch);
      final z = a.tabelle!.zeilen;
      expect(z, hasLength(2));
      expect(z[0][2], startsWith('9201'));
      expect(z[0][3], startsWith('9202'));
      expect(z[1][4], contains('gereinigt'));

      // In der richtigen Reihenfolge: nichts umzustellen.
      final gut = antwortTagPlanen(
        board([karte('b', '9202', 0), karte('a', '9201', 1)]),
        regeln,
      );
      expect(gut.kernsatz, contains('passt'));
      expect(gut.ampel, Ampel.gut);

      expect(
        antwortTagPlanen(board(const []), regeln).kernsatz,
        contains('noch nichts geplant'),
      );
    });

    test('Auslastung: überbucht und Reinigung', () {
      final a = antwortTagAuslastung(
        board([karte('a', '9201', 0), karte('b', '9202', 1)], kapazitaet: 300),
        regeln,
      );
      expect(a.ampel, Ampel.kritisch);
      expect(a.kernsatz, contains('überbucht'));
      final zeile = a.tabelle!.zeilen.single;
      expect(zeile[1], '2');
      expect(zeile[5], contains('überbucht um'));
      expect(zeile[6], '1× reinigen');

      final ruhig = antwortTagAuslastung(
        board([karte('b', '9202', 0)]),
        regeln,
      );
      expect(ruhig.ampel, Ampel.gut);
      expect(ruhig.tabelle!.zeilen.single[5], contains('frei'));
    });
  });

  group('Historie', () {
    const braten = StatistikArtikel(
      id: 'p1',
      artikelnummer: '9101',
      bezeichnung: 'Testbraten',
    );
    const wurst = StatistikArtikel(
      id: 'p2',
      artikelnummer: '9102',
      bezeichnung: 'Testwurst',
    );

    test('Rhythmus: Tage, Menge, Abstand', () {
      final r = rhythmusAus(
        [
          for (final d in [2, 9, 16, 23])
            ErfassteProduktion(
              productId: 'p1',
              datum: DateTime(2026, 11, d),
              kgRohware: 120,
              kgFertigware: 100,
            ),
          // Zweimal am selben Tag zählt als ein Tag.
          ErfassteProduktion(
            productId: 'p1',
            datum: DateTime(2026, 11, 23),
            kgRohware: 60,
          ),
          ErfassteProduktion(
            productId: 'p2',
            datum: DateTime(2026, 11, 10),
            kgRohware: 50,
          ),
          // Vor dem Zeitraum.
          ErfassteProduktion(
            productId: 'p2',
            datum: DateTime(2026, 9, 1),
            kgRohware: 50,
          ),
        ],
        {'p1': braten, 'p2': wurst},
        von: DateTime(2026, 10, 1),
        bisExkl: montag,
      );
      expect(r, hasLength(2));
      final b = r.first;
      expect((b.artikelnummer, b.produktionen, b.mengeKg), ('9101', 4, 460.0));
      expect(b.abstandTage, 7);
      expect(b.zuletzt, DateTime(2026, 11, 23));
      expect(b.regelmaessig, isTrue);
      expect(r.last.abstandTage, isNull);

      final a = antwortRegelmaessig(r, tage: kAssistentQuartal);
      expect(a.kernsatz, startsWith('1 von 2 Artikeln'));
      expect(a.tabelle!.zeilen.single[5], 'wöchentlich');
    });

    ArtikelRhythmus rhythmus(String id, String nummer) => ArtikelRhythmus(
          productId: id,
          artikelnummer: nummer,
          bezeichnung: 'Test $nummer',
          produktionen: 4,
          mengeKg: 400,
          zuletzt: DateTime(2026, 11, 23),
          abstandTage: 7,
        );

    test('Vorrat: fällig, zu kurz haltbar, eingeplant, Lager reicht', () {
      final a = antwortVorrat(
        [
          rhythmus('p1', '9101'),
          rhythmus('p3', '9103'),
          rhythmus('p4', '9104'),
          rhythmus('p5', '9105'),
        ],
        heute: montag,
        tage: 28,
        lagerKg: {'9105': 1000},
        berichtTag: montag,
        haltbarkeitTage: {'p1': 21, 'p3': 3},
        naechsteProduktion: {'p4': DateTime(2026, 12, 2)},
      );
      expect(a.kernsatz, startsWith('1 Artikel sollte'));
      final z = a.tabelle!.zeilen.single;
      expect(z[0], '9101');
      expect(z[4], 'Mo 30.11.');
      expect(z[5], 'unbekannt');
      expect(z[7], '100 kg');
      expect(a.hinweise.any((h) => h.contains('schon eingeplant')), isTrue);
      expect(a.hinweise.any((h) => h.contains('9103')), isTrue);
    });

    test('Plan gegen Ist: Treue, ohne Karte, wiederholt daneben', () {
      PlanIstPaar paar(int tag, double ist) => PlanIstPaar(
            artikel: braten,
            datum: DateTime(2026, 11, tag),
            planKg: 100,
            istKg: ist,
            planMinuten: 60,
            istMinuten: 90,
          );
      final a = antwortPlanIst(
        PlanIstAuswertung(
          produktionen: 3,
          ungeplant: 1,
          paare: [paar(24, 130), paar(25, 125)],
          verlauf: const [],
        ),
        tage: kAssistentQuartal,
      );
      expect(a.kernsatz, contains('0 % bei der Rohware im Band'));
      expect(a.kernsatz, contains('1 ohne Karte'));
      expect(a.ampel, Ampel.kritisch);
      expect(a.tabelle!.zeilen, hasLength(2));
      expect(a.hinweise.first, contains('Wiederholt daneben: 9101'));
      expect(a.hinweise.first, contains('2×'));
    });
  });

  group('Datenpflege', () {
    test('Lücken: nur aktive Artikel, je Lücke ein Weg', () {
      final a = antwortArtikelLuecken(
        const {
          'p1': StatistikArtikel(
            id: 'p1',
            artikelnummer: '9101',
            bezeichnung: 'Testbraten',
            luecken: {ArtikelLuecke.ohneAusbeute, ArtikelLuecke.ohneSchritte},
          ),
          'p2': StatistikArtikel(
            id: 'p2',
            artikelnummer: '9102',
            bezeichnung: 'Testwurst',
          ),
          'p3': StatistikArtikel(
            id: 'p3',
            artikelnummer: '9103',
            bezeichnung: 'Testschinken',
            luecken: {ArtikelLuecke.ohneProduktgruppe},
          ),
        },
        {'p1', 'p2'},
        tage: kAssistentQuartal,
      );
      expect(a.kernsatz, startsWith('1 von 2 aktiven Artikeln hat Lücken'));
      expect(a.ampel, Ampel.kritisch);
      expect(
        a.tabelle!.zeilen.single,
        ['9101', 'Testbraten', 'Ohne Prozessschritte, Ohne Ausbeute'],
      );
      expect(
        [for (final x in a.aktionen) x.query['luecke']],
        ['ohneSchritte', 'ohneAusbeute'],
      );
    });

    test('nicht erfasst: Wurzeln der letzten Tage ohne Erfassung', () {
      PlanKarte k(
        int tag, {
        Erledigt? erledigt,
        bool wurzel = true,
        bool pflicht = true,
      }) =>
          PlanKarte(
            productId: 'p1',
            abteilung: Abteilung.bratstrasse,
            datum: DateTime(2026, 11, tag),
            erledigt: erledigt,
            mengeKg: 300,
            wurzel: wurzel,
            pflicht: pflicht,
          );
      final a = antwortNichtErfasst(
        [
          k(1),
          k(25),
          k(26, erledigt: Erledigt.abgehakt),
          k(27, erledigt: Erledigt.erfasst),
          k(27, wurzel: false),
          // Eingemessen, keine Stichprobe: muss nicht erfasst werden.
          k(28, pflicht: false),
          k(30),
        ],
        const {
          'p1': StatistikArtikel(
            id: 'p1',
            artikelnummer: '9101',
            bezeichnung: 'Testbraten',
          ),
        },
        heute: montag,
        tage: 14,
      );
      expect(
        a.kernsatz,
        '2 Produktionen der letzten 14 Tage sind nicht erfasst — 1 davon '
        'abgehakt.',
      );
      final z = a.tabelle!.zeilen;
      expect([for (final r in z) r[4]], ['offen', 'abgehakt, nicht erfasst']);
    });

    test('überfällige Bedarfe: Termin vor heute, der älteste zuerst', () {
      OffenerBedarf b(String id, DateTime? termin, double kg) => OffenerBedarf(
            bedarfId: id,
            productId: 'p1',
            artikelnummer: '9101',
            bezeichnung: 'Testbraten',
            offenKg: kg,
            quelle: 'sonstiges',
            prioritaet: 0,
            termin: termin,
          );
      final a = antwortBedarfeUeberfaellig(
        [
          b('b1', DateTime(2026, 12, 3), 50),
          b('b2', DateTime(2026, 11, 20), 100),
          b('b3', null, 70),
          b('b4', DateTime(2026, 11, 27), 20),
        ],
        heute: montag,
      );
      expect(a.kernsatz, '2 Bedarfe sind überfällig — zusammen 120 kg offen.');
      expect(a.tabelle!.zeilen.first.first, 'Fr 20.11.');
      expect(a.aktionen.single.query, {'reiter': 'bedarf'});
      expect(
        antwortBedarfeUeberfaellig(const [], heute: montag).kernsatz,
        contains('keine offenen Bedarfe'),
      );
    });
  });

  testWidgets('Seite: alle Fragen, die Suche schlägt die passende vor',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [heuteProvider.overrideWithValue(montag)],
        child: const MaterialApp(home: AssistentScreen()),
      ),
    );
    for (final f in AssistentFrage.values) {
      expect(
        find.byKey(ValueKey('assistent-frage-${f.name}')),
        findsOneWidget,
      );
    }
    expect(find.textContaining('Links eine Frage wählen'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('assistent-suche')),
      'Was geht am Freitag noch?',
    );
    await tester.pump();
    expect(
      find.text('Was kann ich am Fr 04.12. noch produzieren?'),
      findsOneWidget,
    );
  });
}
