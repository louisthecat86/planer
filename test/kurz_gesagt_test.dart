import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:produktion_planer/features/statistik/kurz_gesagt.dart';
import 'package:produktion_planer/features/statistik/statistik_daten.dart';

/// „Kurz gesagt": Sätze aus Zahlen, Fachbegriffe, zuklappbarer Bereich.
void main() {
  test('Nachlauf in Worten', () {
    expect(
      kurzNachlauf(
        const NachlaufAuswertung(
          produktionen: 4,
          mitNachlauf: 3,
          median: 35,
          artikel: [],
        ),
      ),
      [
        'Nach dem letzten Auflegen dauert es typischerweise 35 min, bis '
            'alles verpackt ist.',
      ],
    );
    expect(
      kurzNachlauf(
        const NachlaufAuswertung(
          produktionen: 0,
          mitNachlauf: 0,
          median: null,
          artikel: [],
        ),
      ),
      isEmpty,
    );
  });

  test('Stammdaten in Worten', () {
    expect(
      kurzPflege(
        const PflegeAuswertung(
          artikel: 10,
          vollstaendig: 10,
          aktiv: 4,
          zeilen: [],
        ),
      ),
      ['Alle 10 Artikel sind vollständig gepflegt.'],
    );
    expect(
      kurzPflege(
        const PflegeAuswertung(
          artikel: 10,
          vollstaendig: 7,
          aktiv: 4,
          zeilen: [],
        ),
      ).single,
      startsWith('3 von 10 Artikeln fehlt noch etwas'),
    );
  });

  test('jeder Begriff hat eine Erklärung', () {
    for (final b in [
      'Ausbeute',
      'Garverlust',
      'Leistung',
      'Leistungsdaten',
      'Nachlauf',
      'Auslastung',
      'Engpass',
      'Nebenzeiten',
      'Planerfüllung',
      'Mengentreue',
      'Zeittreue',
      'Produktmix',
      'Durchlaufzeit',
      'Wartezeit',
    ]) {
      expect(kBegriffe[b], isNotNull, reason: b);
    }
  });

  testWidgets('zugeklappt bleibt nur „Kurz gesagt"', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: StatistikBereich(
            titel: 'Test',
            kurz: ['Alles gut.'],
            begriffe: ['Ausbeute'],
            zuklappbar: true,
            anfangsZu: true,
            child: Text('Zahlen'),
          ),
        ),
      ),
    );
    expect(find.text('Alles gut.'), findsOneWidget);
    expect(find.text('Zahlen'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('bereich-klappen-Test')));
    await tester.pump();
    expect(find.text('Zahlen'), findsOneWidget);
    expect(find.byKey(const ValueKey('begriffe-Ausbeute')), findsOneWidget);
  });
}
