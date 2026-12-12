import 'dart:convert';
import 'dart:typed_data';

import 'package:erfassung/modell.dart' show istMailAdresse;
import 'package:erfassung/stand.dart';
import 'package:erfassung_format/erfassung_format.dart';
import 'package:flutter_test/flutter_test.dart';

import 'beispiel.dart';

/// Der Stand der Erfassung ohne Oberfläche: Paket öffnen, Produktionen,
/// Werte und Fotos erfassen, das Ergebnis — und dass alles ein Schließen
/// der App übersteht. Alles erfunden.
void main() {
  final jetzt = DateTime(2026, 11, 10, 9);

  ErfassteProduktion erfasst(String id, {String artikelId = 'a1'}) =>
      ErfassteProduktion(
        produktionId: id,
        artikelId: artikelId,
        artikel: 'Grillwurst',
        datum: DateTime(2026, 11, 10),
        rohKg: 1260,
        fertigKg: 1005,
        start: '06:00',
        ende: '13:30',
        kuerzel: 'AB',
        erfasstAm: jetzt,
      );

  test('Produktionen: offen, erfasst, ohne Plan, gelöscht', () {
    final s = Erfassungsstand()..paketOeffnen(beispielPaket());
    expect([for (final p in s.offen) p.id], ['t1', 't2']);
    expect(s.hatErfasstes, isFalse);

    s
      ..produktionErfassen(erfasst('t1'))
      ..produktionErfassen(erfasst('frei-1', artikelId: 'a2'));
    expect([for (final p in s.offen) p.id], ['t2']);
    expect([for (final e in s.frei) e.produktionId], ['frei-1']);
    expect(s.ungesichert, isTrue);

    s.gespeichertAm = jetzt;
    expect(s.ungesichert, isFalse);
    s.produktionLoeschen('frei-1');
    expect(s.frei, isEmpty);
    // Jede Änderung macht das gespeicherte Ergebnis alt.
    expect(s.ungesichert, isTrue);
  });

  group('Zwischenspeichern', () {
    ProduktionsEntwurf entwurf(
      String id, {
      String roh = '1250',
      String start = '06:10',
      String fertig = '',
      DateTime? am,
    }) =>
        ProduktionsEntwurf(
          produktionId: id,
          artikelId: 'a1',
          artikel: 'Grillwurst',
          datum: DateTime(2026, 11, 10),
          geaendertAm: am ?? jetzt,
          roh: roh,
          start: start,
          fertig: fertig,
        );

    test('begonnen ist nicht erfasst — und steht in keinem Ergebnis', () {
      final s = Erfassungsstand()..paketOeffnen(beispielPaket());

      expect(s.entwurfMerken(entwurf('t1')), isTrue);

      expect(s.entwuerfe.keys, ['t1']);
      // Die Produktion bleibt offen, und am Ergebnis ändert sich nichts.
      expect([for (final p in s.offen) p.id], ['t1', 't2']);
      expect(s.hatErfasstes, isFalse);
      expect(s.ungesichert, isFalse);
      expect(s.ergebnis(jetzt)!.produktionen, isEmpty);
    });

    test('ein gespeichertes Ergebnis bleibt gespeichert', () {
      final s = Erfassungsstand()
        ..paketOeffnen(beispielPaket())
        ..produktionErfassen(erfasst('t2'))
        ..gespeichertAm = jetzt;

      s.entwurfMerken(entwurf('t1'));

      expect(s.ungesichert, isFalse);
    });

    test('dieselben Eingaben noch einmal ändern nichts', () {
      final s = Erfassungsstand()..paketOeffnen(beispielPaket());
      s.entwurfMerken(entwurf('t1'));

      final spaeter = jetzt.add(const Duration(minutes: 5));
      expect(s.entwurfMerken(entwurf('t1', am: spaeter)), isFalse);
      expect(s.entwuerfe['t1']!.geaendertAm, jetzt);

      expect(
        s.entwurfMerken(entwurf('t1', fertig: '1000', am: spaeter)),
        isTrue,
      );
      expect(s.entwuerfe['t1']!.fertig, '1000');
      expect(s.entwuerfe['t1']!.geaendertAm, spaeter);
    });

    test('ohne Eingaben wird nichts gemerkt — und Gemerktes entfernt', () {
      final s = Erfassungsstand()..paketOeffnen(beispielPaket());

      expect(s.entwurfMerken(entwurf('t1', roh: '', start: ' ')), isFalse);
      expect(s.entwuerfe, isEmpty);

      s.entwurfMerken(entwurf('t1'));
      expect(s.entwurfMerken(entwurf('t1', roh: '', start: '')), isTrue);
      expect(s.entwuerfe, isEmpty);
    });

    test('mit dem Erfassen ist das Zwischengespeicherte erledigt', () {
      final s = Erfassungsstand()..paketOeffnen(beispielPaket());
      s
        ..entwurfMerken(entwurf('t1'))
        ..entwurfMerken(entwurf('t2'))
        ..produktionErfassen(erfasst('t1'));

      expect(s.entwuerfe.keys, ['t2']);
      expect(s.entwurfLoeschen('t2'), isTrue);
      expect(s.entwurfLoeschen('t2'), isFalse);
      expect(s.entwuerfe, isEmpty);
    });

    test('ohne Plan begonnen: eigene Liste, das Neueste zuerst', () {
      final s = Erfassungsstand()..paketOeffnen(beispielPaket());
      s
        ..entwurfMerken(entwurf('t1'))
        ..entwurfMerken(entwurf('frei-1'))
        ..entwurfMerken(
          entwurf('frei-2', am: jetzt.add(const Duration(hours: 1))),
        );

      expect(
        [for (final e in s.freiBegonnen) e.produktionId],
        ['frei-2', 'frei-1'],
      );
    });

    test('übersteht das Schließen der App — so wie getippt', () {
      final s = Erfassungsstand()..paketOeffnen(beispielPaket());
      s.entwurfMerken(
        ProduktionsEntwurf(
          produktionId: 't1',
          artikelId: 'a1',
          artikel: 'Grillwurst',
          datum: DateTime(2026, 11, 10),
          geaendertAm: jetzt,
          roh: '1250,5',
          fleisch: '1000',
          start: '0610',
          bemerkung: 'Charge 2',
        ),
      );

      final wieder = Erfassungsstand.ausText(s.alsText());

      final e = wieder.entwuerfe['t1']!;
      expect(e.artikelId, 'a1');
      expect(e.artikel, 'Grillwurst');
      expect(e.datum, DateTime(2026, 11, 10));
      expect(e.geaendertAm, jetzt);
      expect(e.roh, '1250,5');
      expect(e.fleisch, '1000');
      expect(e.fertig, '');
      expect(e.start, '0610');
      expect(e.ende, '');
      expect(e.bemerkung, 'Charge 2');
    });

    test('die Zahl der Fotos im Planer reist im Paket mit', () {
      final p = ErfassungsPaket.ausText(
        beispielPaket(fotosImPlaner: {'a1': 3}).alsText(),
      );
      expect(p.fotosImPlanerVon('a1'), 3);
      expect(p.fotosImPlanerVon('a2'), 0);
      // Ein Paket aus einem älteren Planer kennt sie nicht.
      expect(beispielPaket().alsText().contains('fotosImPlaner'), isFalse);
      expect(
        ErfassungsPaket.ausText(beispielPaket().alsText()).fotosImPlaner,
        isEmpty,
      );
    });

    test('die E-Mail-Adresse übersteht Schließen und neues Paket', () {
      final s = Erfassungsstand(kuerzel: 'AB', mailAn: 'pc@example.org')
        ..paketOeffnen(beispielPaket());
      final wieder = Erfassungsstand.ausText(s.alsText());
      expect(wieder.mailAn, 'pc@example.org');
      wieder.paketOeffnen(beispielPaket(id: 'paket-2'));
      expect(wieder.mailAn, 'pc@example.org');
      // Ältere Stände kennen sie nicht.
      expect(Erfassungsstand.ausText('{"kuerzel":"AB"}').mailAn, '');
    });

    test('was als E-Mail-Adresse durchgeht', () {
      expect(istMailAdresse('pc@example.org'), isTrue);
      expect(istMailAdresse(' pc@example.org '), isTrue);
      for (final t in ['', 'pc', 'pc@', 'pc@example', 'a b@example.org']) {
        expect(istMailAdresse(t), isFalse, reason: t);
      }
    });

    test('ein Stand von früher kennt keine Entwürfe', () {
      final s = Erfassungsstand()
        ..paketOeffnen(beispielPaket())
        ..produktionErfassen(erfasst('t1'));
      final alt = (jsonDecode(s.alsText()) as Map<String, Object?>)
        ..remove('entwuerfe');

      final wieder = Erfassungsstand.ausText(jsonEncode(alt));

      expect(wieder.entwuerfe, isEmpty);
      expect(wieder.produktionen.keys, ['t1']);
    });

    test('ein neues Paket verwirft sie', () {
      final s = Erfassungsstand()..paketOeffnen(beispielPaket());
      s.entwurfMerken(entwurf('t1'));

      s.paketOeffnen(beispielPaket(id: 'paket-2'));

      expect(s.entwuerfe, isEmpty);
    });
  });

  test('Werte: ändern, zurück auf den Stand vom PC, löschen', () {
    final s = Erfassungsstand(kuerzel: 'AB')..paketOeffnen(beispielPaket());
    final artikel = s.paket!.artikelMit('a1')!;
    final schritt = artikel.schrittMit('s1')!;
    final gewicht = schritt.feldMit('s:füllgewicht')!;
    final programm = schritt.feldMit('s:programm')!;
    void setze(PaketFeld feld, String? neu) => s.wertSetzen(
          artikel: artikel,
          schritt: schritt,
          feld: feld,
          neu: neu,
          jetzt: jetzt,
        );

    expect(s.wertVon(schritt, gewicht), '120');
    setze(gewicht, ' 125 ');
    setze(programm, 'P4');
    expect(s.wertVon(schritt, gewicht), '125');
    expect(s.istGeaendert(schritt, gewicht), isTrue);
    expect(s.geaendertIn(schritt), 2);
    final w = s.werte[wertSchluessel('s1', 's:füllgewicht')]!;
    expect(
      (w.alt, w.neu, w.kuerzel, w.art),
      ('120', '125', 'AB', FeldArt.steckbrief),
    );

    // Wieder der Wert aus dem Paket: nicht mehr geändert.
    setze(gewicht, '120');
    expect(s.istGeaendert(schritt, gewicht), isFalse);
    // Leeren ist auch eine Änderung …
    setze(gewicht, '');
    expect(s.wertVon(schritt, gewicht), isNull);
    expect(s.werte[wertSchluessel('s1', 's:füllgewicht')]!.neu, isNull);
    // … außer das Feld war schon leer.
    setze(programm, '  ');
    expect(s.istGeaendert(schritt, programm), isFalse);
  });

  test('das Ergebnis, und der Stand übersteht das Schließen', () {
    final s = Erfassungsstand(kuerzel: 'AB')..paketOeffnen(beispielPaket());
    expect(Erfassungsstand().ergebnis(jetzt), isNull);
    final artikel = s.paket!.artikelMit('a1')!;
    s
      ..produktionErfassen(erfasst('t1'))
      ..wertSetzen(
        artikel: artikel,
        schritt: artikel.schrittMit('s2')!,
        feld: artikel.schrittMit('s2')!.feldMit('t:Platte Oben 1')!,
        neu: '175',
        jetzt: jetzt,
      );
    final e = s.ergebnis(jetzt)!;
    expect(
      (e.paketId, e.produktionen.length, e.werte.length),
      ('paket-1', 1, 1),
    );
    expect(ErfassungsErgebnis.ausText(e.alsText()).werte.single.neu, '175');

    final wieder = Erfassungsstand.ausText(s.alsText());
    expect(wieder.alsText(), s.alsText());
    expect(wieder.kuerzel, 'AB');
    expect(wieder.paket!.id, 'paket-1');
    expect(wieder.produktionen.keys, ['t1']);

    // Dasselbe Paket noch einmal ändert nichts, ein anderes leert.
    expect(wieder.paketOeffnen(beispielPaket()), isFalse);
    expect(wieder.hatErfasstes, isTrue);
    expect(wieder.paketOeffnen(beispielPaket(id: 'paket-2')), isTrue);
    expect(wieder.hatErfasstes, isFalse);
    expect(wieder.kuerzel, 'AB');

    // Ein kaputter Stand: leer beginnen statt nicht starten.
    expect(Erfassungsstand.ausText('kaputt').paket, isNull);
    expect(Erfassungsstand.ausText('{"paket": {"id": 3}}').paket, isNull);
    expect(Erfassungsstand.ausText(null).hatErfasstes, isFalse);
  });

  test('Fotos: aus der Produktion und als Muster, im Ergebnis mit Bild', () {
    final s = Erfassungsstand(kuerzel: 'AB')..paketOeffnen(beispielPaket());
    final a = s.fotoAnlegen(
      id: neueFotoId(jetzt, 7),
      jetzt: jetzt,
      artikelId: 'a1',
      artikel: 'Grillwurst',
      produktionId: 't1',
    );
    expect(a.art, FotoArt.produktion);
    expect(a.kuerzel, 'AB');
    final m = s.fotoAnlegen(
      id: neueFotoId(jetzt.add(const Duration(minutes: 5)), 7),
      jetzt: jetzt.add(const Duration(minutes: 5)),
      // Ohne Artikel ein Musterfoto — eine Produktion gehört dann nicht
      // dazu.
      produktionId: 't1',
      bezeichnung: '  Pfeffer grob ',
    );
    expect(m.art, FotoArt.muster);
    expect(m.bezeichnung, 'Pfeffer grob');
    expect(m.produktionId, isNull);
    expect(a.id, isNot(m.id));

    // Noch ist nichts aufgenommen — nur gemerkt, wozu die Kamera offen ist.
    s.fotoWartend = a;
    expect(s.hatErfasstes, isFalse);

    s
      ..fotoHinzu(a, groesse: 300)
      ..fotoHinzu(m, groesse: 200)
      ..fotoWartend = null;
    expect(s.hatErfasstes, isTrue);
    expect(s.ungesichert, isTrue);
    expect([for (final f in s.fotoListe) f.id], [m.id, a.id]);
    expect([for (final f in s.fotosVon('a1')) f.id], [a.id]);
    expect(s.fotosVon('a2'), isEmpty);
    expect([for (final f in s.musterfotos) f.id], [m.id]);
    expect(s.fotoBytes, 500);

    // Im Ergebnis stehen die Fotos, deren Bild es gibt — das älteste
    // zuerst.
    final bild = Uint8List.fromList([0xFF, 0xD8, 0xFF, 1, 2, 3]);
    final nurEins = s.ergebnis(jetzt, bilder: {a.id: bild})!;
    expect([for (final f in nurEins.fotos) f.id], [a.id]);
    expect(nurEins.fotos.single.daten, bild);
    expect(nurEins.fotos.single.groesse, bild.length);
    expect((jsonDecode(nurEins.alsText()) as Map)['version'], 2);
    final beide = s.ergebnis(jetzt, bilder: {a.id: bild, m.id: bild})!;
    expect([for (final f in beide.fotos) f.id], [a.id, m.id]);
    // Ohne Bilder ein Ergebnis wie bisher.
    final ohne = s.ergebnis(jetzt)!;
    expect(ohne.fotos, isEmpty);
    expect((jsonDecode(ohne.alsText()) as Map)['version'], 1);

    s.gespeichertAm = jetzt;
    s.fotoLoeschen(m.id);
    expect(s.ungesichert, isTrue);
    expect(s.fotos.keys, [a.id]);
  });

  test('Fotos überstehen das Schließen — auch die offene Aufnahme', () {
    final s = Erfassungsstand(kuerzel: 'AB')..paketOeffnen(beispielPaket());
    final a = s.fotoAnlegen(
      id: 'f-1',
      jetzt: jetzt,
      artikelId: 'a1',
      artikel: 'Grillwurst',
    );
    final wartend = s.fotoAnlegen(id: 'f-2', jetzt: jetzt, bezeichnung: 'M');
    s
      ..fotoHinzu(a, groesse: 300)
      ..fotoWartend = wartend;

    final wieder = Erfassungsstand.ausText(s.alsText());
    expect(wieder.alsText(), s.alsText());
    expect(wieder.fotos.keys, ['f-1']);
    expect(wieder.fotos['f-1']!.groesse, 300);
    expect(wieder.fotos['f-1']!.daten, isNull);
    expect(wieder.fotoWartend!.id, 'f-2');
    expect(wieder.fotoWartend!.art, FotoArt.muster);

    // Ein anderes Paket verwirft auch die Fotos.
    wieder.paketOeffnen(beispielPaket(id: 'paket-2'));
    expect(wieder.fotos, isEmpty);
    expect(wieder.fotoWartend, isNull);
  });

  group('Maschinen in der Kette', () {
    late Erfassungsstand s;
    late PaketArtikel artikel;
    PaketMaschine maschine(String id) => s.paket!.maschineMit(id)!;

    List<(String, int, bool, bool)> kette() => [
          for (final k in s.ketteVon(artikel))
            (k.schritt.id, k.schritt.nummer, k.neu, k.entfernt),
        ];

    setUp(() {
      s = Erfassungsstand(kuerzel: 'AB')..paketOeffnen(beispielPaket());
      artikel = s.paket!.artikelMit('a1')!;
    });

    test('dazu: an ihrem Platz, mit den Feldern aus dem Katalog', () {
      expect(s.hatErfasstes, isFalse);
      s.maschineHinzu(
        id: 'n1',
        artikel: artikel,
        maschine: maschine('m-kutter'),
        nachSchrittId: 's1',
        jetzt: jetzt,
      );
      expect(kette(), [
        ('s1', 1, false, false),
        ('n1', 2, true, false),
        ('s2', 3, false, false),
      ]);
      final neu = s.ketteVon(artikel)[1].schritt;
      expect(
        (neu.anlage, neu.abteilungName, neu.felder.length),
        ('Kutter Test', 'Kutterabteilung', 2),
      );
      expect(s.kettenAenderungenIn('a1'), 1);
      expect(s.kettenAenderungenIn('a2'), 0);
      expect(s.hatErfasstes, isTrue);

      // Ganz vorn.
      s.maschineHinzu(
        id: 'n0',
        artikel: artikel,
        maschine: maschine('m-fueller'),
        nachSchrittId: null,
        jetzt: jetzt,
      );
      expect([for (final k in kette()) k.$1], ['n0', 's1', 'n1', 's2']);

      final e = s.ergebnis(jetzt)!;
      expect(
        [for (final n in e.neueSchritte) (n.id, n.nachSchrittId, n.kuerzel)],
        [('n0', null, 'AB'), ('n1', 's1', 'AB')],
      );
      expect(e.neueSchritte.last.abteilung, 'kutterabteilung');
      // Mit geänderten Ketten die neue Fassung des Formats.
      expect((jsonDecode(e.alsText()) as Map)['version'], 3);
      final gelesen = ErfassungsErgebnis.ausText(e.alsText());
      expect(gelesen.neueSchritte.last.maschineId, 'm-kutter');
    });

    test('Werte am neuen Schritt — und weg ist weg', () {
      s
        ..maschineHinzu(
          id: 'n1',
          artikel: artikel,
          maschine: maschine('m-kutter'),
          nachSchrittId: 's1',
          jetzt: jetzt,
        )
        ..maschineHinzu(
          id: 'n2',
          artikel: artikel,
          maschine: maschine('m-fueller'),
          nachSchrittId: 'n1',
          jetzt: jetzt,
        );
      final n1 = s.ketteVon(artikel)[1].schritt;
      s.wertSetzen(
        artikel: artikel,
        schritt: n1,
        feld: n1.feldMit('s:messerdrehzahl')!,
        neu: '3000',
        jetzt: jetzt,
      );
      expect(s.ergebnis(jetzt)!.werte.single.schrittId, 'n1');

      s.schrittEntfernen(artikel: artikel, schritt: n1, jetzt: jetzt);
      // Der zweite rückt an seinen Platz, der Wert ist weg.
      expect([for (final k in kette()) k.$1], ['s1', 'n2', 's2']);
      expect(s.neueSchritte['n2']!.nachSchrittId, 's1');
      expect(s.werte, isEmpty);
      expect(s.ergebnis(jetzt)!.neueSchritte.single.nachSchrittId, 's1');
    });

    test('raus aus dem Paket: steht noch da, geht nicht mit, kommt zurück', () {
      final s1 = artikel.schrittMit('s1')!;
      s.wertSetzen(
        artikel: artikel,
        schritt: s1,
        feld: s1.feldMit('s:füllgewicht')!,
        neu: '130',
        jetzt: jetzt,
      );
      s.schrittEntfernen(artikel: artikel, schritt: s1, jetzt: jetzt);
      expect(kette(), [
        ('s1', 0, false, true),
        ('s2', 1, false, false),
      ]);
      final e = s.ergebnis(jetzt)!;
      expect(
        [for (final x in e.entfernteSchritte) (x.schrittId, x.anlage)],
        [('s1', 'Füller Test')],
      );
      // Der Wert bleibt auf dem Handy, geht aber nicht mit.
      expect(e.werte, isEmpty);
      expect(s.werte, hasLength(1));

      expect(s.schrittBehalten('s1'), isTrue);
      expect(s.schrittBehalten('s1'), isFalse);
      expect(kette().first, ('s1', 1, false, false));
      expect(s.ergebnis(jetzt)!.werte.single.neu, '130');
      expect(s.ergebnis(jetzt)!.entfernteSchritte, isEmpty);
    });

    test('hinter einem Schritt, der wegfällt: hinter den davor', () {
      s
        ..maschineHinzu(
          id: 'n1',
          artikel: artikel,
          maschine: maschine('m-kutter'),
          nachSchrittId: 's2',
          jetzt: jetzt,
        )
        ..schrittEntfernen(
          artikel: artikel,
          schritt: artikel.schrittMit('s2')!,
          jetzt: jetzt,
        );
      expect(s.ergebnis(jetzt)!.neueSchritte.single.nachSchrittId, 's1');
      s.schrittEntfernen(
        artikel: artikel,
        schritt: artikel.schrittMit('s1')!,
        jetzt: jetzt,
      );
      // Fällt alles davor weg: ganz vorn.
      expect(s.ergebnis(jetzt)!.neueSchritte.single.nachSchrittId, isNull);
    });

    test('der Vorschlag: hinter die eigene Abteilung, sonst ans Ende', () {
      final schritte = artikel.schritte;
      expect(platzVorschlag(schritte, 'wurstkueche'), 's1');
      expect(platzVorschlag(schritte, 'bratstrasse'), 's2');
      expect(platzVorschlag(schritte, 'kutterabteilung'), 's2');
      expect(platzVorschlag(const [], 'kutterabteilung'), isNull);
    });

    test('übersteht das Schließen; ein neues Paket verwirft es', () {
      s
        ..maschineHinzu(
          id: 'n1',
          artikel: artikel,
          maschine: maschine('m-kutter'),
          nachSchrittId: 's1',
          jetzt: jetzt,
        )
        ..schrittEntfernen(
          artikel: artikel,
          schritt: artikel.schrittMit('s2')!,
          jetzt: jetzt,
        )
        ..gespeichertAm = jetzt;
      final wieder = Erfassungsstand.ausText(s.alsText());
      expect(wieder.alsText(), s.alsText());
      expect(wieder.neueSchritte.keys, ['n1']);
      expect(wieder.entfernteSchritte.keys, ['s2']);
      expect(wieder.ungesichert, isFalse);

      expect(wieder.paketOeffnen(beispielPaket(id: 'paket-2')), isTrue);
      expect(wieder.neueSchritte, isEmpty);
      expect(wieder.entfernteSchritte, isEmpty);
    });

    test('ein Paket aus einem älteren Planer hat keinen Katalog', () {
      final alt = ErfassungsPaket.ausText(
        beispielPaket(mitKatalog: false).alsText(),
      );
      expect(alt.maschinen, isEmpty);
      expect(alt.maschineMit('m-kutter'), isNull);
      final neu = ErfassungsPaket.ausText(beispielPaket().alsText());
      expect([for (final m in neu.maschinen) m.id], ['m-fueller', 'm-kutter']);
    });
  });

  group('Heute', () {
    // Dienstag, 10.11. um 9 Uhr: t1 ist heute geplant, t2 morgen.
    final dienstag = DateTime(2026, 11, 10, 9);
    late Erfassungsstand s;

    setUp(() {
      s = Erfassungsstand(kuerzel: 'AB')..paketOeffnen(beispielPaket());
    });

    List<String> ids(List<HeuteEintrag> l) => [for (final e in l) e.id];

    test('offen, morgen, später — nach dem Tag', () {
      var u = s.uebersicht(dienstag);
      expect(u.laeuft, isEmpty);
      expect(ids(u.offen), ['t1']);
      expect(ids(u.morgen), ['t2']);
      // Einen Tag später ist t1 liegengeblieben und t2 dran: beide offen.
      u = s.uebersicht(DateTime(2026, 11, 11, 7));
      expect(ids(u.offen), ['t1', 't2']);
      expect(u.morgen, isEmpty);
      // Einen Tag vorher steht t2 unter „später".
      u = s.uebersicht(DateTime(2026, 11, 9, 7));
      expect(u.offen, isEmpty);
      expect(ids(u.morgen), ['t1']);
      expect(ids(u.spaeter), ['t2']);
    });

    test('Start hält die Uhrzeit fest — dann läuft sie', () {
      expect(
        s.produktionStarten(
          produktionId: 't1',
          artikelId: 'a1',
          artikel: 'Grillwurst',
          jetzt: DateTime(2026, 11, 10, 6, 7),
        ),
        isTrue,
      );
      final e = s.entwuerfe['t1']!;
      expect((e.start, e.datum, e.roh), ('06:07', DateTime(2026, 11, 10), ''));
      expect(s.statusVon('t1'), ProduktionsStatus.laeuft);
      final u = s.uebersicht(dienstag);
      expect(ids(u.laeuft), ['t1']);
      expect(u.laeuft.single.start, '06:07');
      // Die geplante Menge, solange nichts eingetragen ist.
      expect(u.laeuft.single.rohKg, 1250);

      // Ein zweites Mal ändert die Startzeit nicht.
      expect(
        s.produktionStarten(
          produktionId: 't1',
          artikelId: 'a1',
          artikel: 'Grillwurst',
          jetzt: DateTime(2026, 11, 10, 8),
        ),
        isFalse,
      );
      expect(s.entwuerfe['t1']!.start, '06:07');
      // Begonnenes geht nicht in die Datei.
      expect(s.hatErfasstes, isFalse);
    });

    test('Start übernimmt, was schon eingetragen war', () {
      s.entwurfMerken(
        ProduktionsEntwurf(
          produktionId: 't2',
          artikelId: 'a2',
          artikel: 'Kochschinken',
          datum: DateTime(2026, 11, 11),
          geaendertAm: jetzt,
          roh: '310',
          bemerkung: 'neue Charge',
        ),
      );
      var u = s.uebersicht(dienstag);
      expect(u.morgen.single.begonnen, isTrue);
      expect(u.morgen.single.rohKg, 310);
      s.produktionStarten(
        produktionId: 't2',
        artikelId: 'a2',
        artikel: 'Kochschinken',
        jetzt: DateTime(2026, 11, 10, 10, 30),
      );
      final e = s.entwuerfe['t2']!;
      expect((e.roh, e.bemerkung, e.start), ('310', 'neue Charge', '10:30'));
      u = s.uebersicht(dienstag);
      expect(ids(u.laeuft), ['t2']);
      expect(u.morgen, isEmpty);
    });

    test('erfasst und ohne Plan', () {
      s
        ..produktionErfassen(erfasst('t1'))
        ..produktionErfassen(erfasst('frei-1', artikelId: 'a2'))
        ..entwurfMerken(
          ProduktionsEntwurf(
            produktionId: 'frei-2',
            artikelId: 'a2',
            artikel: 'Kochschinken',
            datum: DateTime(2026, 11, 10),
            geaendertAm: jetzt,
            start: '0700',
          ),
        );
      final u = s.uebersicht(dienstag);
      expect(ids(u.erfasst).toSet(), {'t1', 'frei-1'});
      expect(ids(u.laeuft), ['frei-2']);
      expect(u.laeuft.single.start, '07:00');
      expect(u.laeuft.single.plan, isNull);
      expect(s.postenAnzahl, 2);
      // Eine erfasste Produktion lässt sich nicht noch einmal starten.
      expect(
        s.produktionStarten(
          produktionId: 't1',
          artikelId: 'a1',
          artikel: 'Grillwurst',
          jetzt: dienstag,
        ),
        isFalse,
      );
    });

    test('zuletzt geöffnet: der jüngste vorn, höchstens acht', () {
      expect(s.artikelGeoeffnet('a1'), isTrue);
      expect(s.artikelGeoeffnet('a1'), isFalse);
      s.artikelGeoeffnet('a2');
      expect(s.zuletzt, ['a2', 'a1']);
      s.artikelGeoeffnet('a1');
      expect(s.zuletzt, ['a1', 'a2']);
      for (var i = 0; i < 10; i++) {
        s.artikelGeoeffnet('x$i');
      }
      expect(s.zuletzt, hasLength(Erfassungsstand.kZuletztMax));
      expect(s.zuletzt.first, 'x9');
      final wieder = Erfassungsstand.ausText(s.alsText());
      expect(wieder.zuletzt, s.zuletzt);
      // Ein Stand von früher kennt die Liste nicht.
      expect(Erfassungsstand.ausText('{"kuerzel": "AB"}').zuletzt, isEmpty);
    });
  });

  group('Dauer nach der Erfahrung', () {
    late Erfassungsstand s;
    setUp(() {
      s = Erfassungsstand()..paketOeffnen(beispielPaket());
    });

    test('hochgerechnet auf die Menge, mit Ende ab dem Start', () {
      final p = s.prognose(artikelId: 'a1', kg: 1250, start: '06:10');
      expect((p.minuten, p.ende), (300.0, '11:10'));
      expect(
        p.text,
        'Voraussichtlich 5:00 h für 1.250 kg Rohware — fertig gegen 11:10. '
        'Erfahrung: Ø 250 kg/h aus den letzten 7 Produktionen.',
      );
      // Ohne Start: nur die Dauer.
      final ohne = s.prognose(artikelId: 'a1', kg: 500);
      expect((ohne.minuten, ohne.ende), (120.0, null));
      expect(ohne.text, startsWith('Voraussichtlich 2:00 h für 500 kg'));
      // Über Mitternacht.
      expect(s.prognose(artikelId: 'a1', kg: 1000, start: '22').ende, '02:00');
    });

    test('ohne Erfahrung oder ohne Menge: warum nicht', () {
      final keine = s.prognose(artikelId: 'a2', kg: 300, start: '06:00');
      expect((keine.minuten, keine.ende), (null, null));
      expect(
        keine.text,
        'Keine Dauer ermittelbar — für diesen Artikel ist noch keine '
        'Produktion mit Menge und Zeit erfasst.',
      );
      final ohneKg = s.prognose(artikelId: 'a1', kg: null);
      expect(ohneKg.minuten, isNull);
      expect(ohneKg.text, contains('keine Rohware'));
      expect(ohneKg.text, contains('Ø 250 kg/h'));
    });

    test('je Teil: Ende Auflegen und Ende VPK', () {
      final j = jsonDecode(beispielPaket(id: 'paket-teile').alsText())
          as Map<String, dynamic>;
      ((j['erfahrungen'] as List).first as Map<String, dynamic>)['teile'] = [
        {'nummer': 2, 'kgProStunde': 2000, 'nachlaufMinuten': 30, 'anzahl': 3},
        {'nummer': 4, 'kgProStunde': 1000, 'nachlaufMinuten': 45},
      ];
      final paket = ErfassungsPaket.ausText(jsonEncode(j));
      expect(paket.erfahrungFuer('a1')!.teil(4)!.anzahl, 1);
      s.paketOeffnen(paket);

      final p = s.prognose(
        artikelId: 'a1',
        kg: 2000,
        start: '14:30',
        teil: 4,
      );
      expect((p.minuten, p.ende, p.bis), (120.0, '16:30', '17:15'));
      expect(p.text, contains('Ende Auflegen gegen 16:30'));
      expect(p.text, contains('Ende VPK gegen 17:15'));

      final zwei = s.prognose(
        artikelId: 'a1',
        kg: 2000,
        start: '06:00',
        teil: 2,
        bisText: 'Ende Teil 2',
      );
      expect((zwei.ende, zwei.bis), ('07:00', '07:30'));
      expect(zwei.text, contains('Ende Teil 2 gegen 07:30'));

      // Ein Teil ohne eigene Erfahrung: keine Dauer.
      final drei = s.prognose(artikelId: 'a1', kg: 2000, teil: 3);
      expect(drei.minuten, isNull);
      expect(drei.text, contains('Teil 3'));
      // Ohne Teil: wie bisher.
      expect(s.prognose(artikelId: 'a1', kg: 1000).bis, isNull);
    });

    test('ein Paket aus einem älteren Planer kennt keine Erfahrung', () {
      final alt = ErfassungsPaket.ausText(
        jsonEncode(
          (jsonDecode(beispielPaket(id: 'paket-alt').alsText())
              as Map<String, dynamic>)
            ..remove('erfahrungen'),
        ),
      );
      expect(alt.erfahrungen, isEmpty);
      s.paketOeffnen(alt);
      expect(s.prognose(artikelId: 'a1', kg: 1000).minuten, isNull);
      // Hin und zurück bleibt sie erhalten.
      final wieder = ErfassungsPaket.ausText(beispielPaket().alsText());
      expect(wieder.erfahrungFuer('a1')!.kgProStunde, closeTo(250, 1e-9));
      expect(wieder.erfahrungFuer('a1')?.anzahl, 7);
    });
  });

  group('Ende VPK', () {
    test('im Entwurf, beim Start und im Ergebnis', () {
      final s = Erfassungsstand(kuerzel: 'AB')..paketOeffnen(beispielPaket());
      s.entwurfMerken(
        ProduktionsEntwurf(
          produktionId: 't1',
          artikelId: 'a1',
          artikel: 'Grillwurst',
          datum: DateTime(2026, 11, 10),
          geaendertAm: jetzt,
          endeVpk: '10:45',
        ),
      );
      expect(s.entwuerfe['t1']!.leer, isFalse);
      // Start behält, was schon eingetragen war.
      s.produktionStarten(
        produktionId: 't1',
        artikelId: 'a1',
        artikel: 'Grillwurst',
        jetzt: DateTime(2026, 11, 10, 6),
      );
      expect(s.entwuerfe['t1']!.endeVpk, '10:45');
      final wieder = Erfassungsstand.ausText(s.alsText());
      expect(wieder.entwuerfe['t1']!.endeVpk, '10:45');
      expect(
        wieder.entwuerfe['t1']!.gleicheEingaben(s.entwuerfe['t1']!),
        isTrue,
      );

      // Ohne Ende VPK bleibt das Ergebnis bei der älteren Fassung.
      s.produktionErfassen(erfasst('t2', artikelId: 'a2'));
      expect((jsonDecode(s.ergebnis(jetzt)!.alsText()) as Map)['version'], 1);
      s.produktionErfassen(
        ErfassteProduktion(
          produktionId: 't1',
          artikelId: 'a1',
          artikel: 'Grillwurst',
          datum: DateTime(2026, 11, 10),
          rohKg: 1000,
          start: '06:00',
          ende: '09:00',
          endeVpk: '09:40',
          erfasstAm: jetzt,
        ),
      );
      final text = s.ergebnis(jetzt)!.alsText();
      expect((jsonDecode(text) as Map)['version'], 4);
      final gelesen = ErfassungsErgebnis.ausText(text);
      expect(
        gelesen.produktionen.singleWhere((p) => p.produktionId == 't1').endeVpk,
        '09:40',
      );
    });
  });

  test('ein geänderter Wert trägt Anlage und Nummer des Schritts', () {
    final s = Erfassungsstand(kuerzel: 'AB')..paketOeffnen(beispielPaket());
    final artikel = s.paket!.artikelMit('a1')!;
    final schritt = artikel.schrittMit('s2')!;
    s.wertSetzen(
      artikel: artikel,
      schritt: schritt,
      feld: schritt.felder.first,
      neu: '199',
      jetzt: jetzt,
    );
    final w =
        ErfassungsErgebnis.ausText(s.ergebnis(jetzt)!.alsText()).werte.single;
    expect((w.anlage, w.nummer), (schritt.anlage, 2));
  });

  group('Kurz-Erfassung', () {
    ErfassungsPaket paket() => ErfassungsPaket(
          id: 'paket-kurz',
          erstellt: DateTime(2026, 11, 9, 17, 45),
          von: DateTime(2026, 11, 9),
          bis: DateTime(2026, 11, 15),
          produktionen: [
            PaketProduktion(
              id: 'k1',
              artikelId: 'a1',
              artikelnummer: '4711',
              artikel: 'Grillwurst',
              datum: DateTime(2026, 11, 10),
              abteilung: 'bratstrasse',
              abteilungName: 'Bratstraße',
              rohKg: 1200,
              art: ErfassungsArt.nurZeiten,
            ),
            PaketProduktion(
              id: 'k2',
              artikelId: 'a2',
              artikelnummer: '4712',
              artikel: 'Kochschinken',
              datum: DateTime(2026, 11, 10),
              abteilung: 'bratstrasse',
              abteilungName: 'Bratstraße',
              rohKg: 800,
              art: ErfassungsArt.stichprobe,
            ),
          ],
        );

    test('die Art geht mit dem Paket hin und zurück', () {
      final p = ErfassungsPaket.ausText(paket().alsText());
      expect(
        [for (final x in p.produktionen) x.art],
        [ErfassungsArt.nurZeiten, ErfassungsArt.stichprobe],
      );
      expect(p.produktionen.first.nurZeiten, isTrue);
      // Ohne Angabe — ein Paket aus einem älteren Planer: voll.
      expect(
        beispielPaket().produktionen.map((x) => x.art).toSet(),
        {ErfassungsArt.voll},
      );
      expect(ErfassungsArt.aus('unbekannt'), ErfassungsArt.voll);
    });

    test('im Ergebnis gekennzeichnet — als neuere Fassung', () {
      final s = Erfassungsstand()..paketOeffnen(paket())
        ..produktionErfassen(
          ErfassteProduktion(
            produktionId: 'k1',
            artikelId: 'a1',
            artikel: 'Grillwurst',
            datum: DateTime(2026, 11, 10),
            rohKg: 1200,
            start: '06:05',
            ende: '08:35',
            erfasstAm: jetzt,
            nurZeiten: true,
          ),
        );
      final text = s.ergebnis(jetzt)!.alsText();
      expect(
        ErfassungsErgebnis.ausText(text).produktionen.single.nurZeiten,
        isTrue,
      );
      // Ein älterer Planer liest sie nicht, statt die geplante Rohware als
      // gewogene einzutragen.
      expect(
        (jsonDecode(text) as Map)['version'],
        kFormatVersionMitKurzErfassung,
      );
    });
  });

  group('Fertigware nachtragen', () {
    ErfassungsPaket paket() => ErfassungsPaket(
          id: 'paket-nachtrag',
          erstellt: DateTime(2026, 12, 11, 6),
          von: DateTime(2026, 12, 11),
          bis: DateTime(2026, 12, 11),
          produktionen: [
            PaketProduktion(
              id: 'h1',
              artikelId: 'a1',
              artikelnummer: '4711',
              artikel: 'Rinderrouladen',
              datum: DateTime(2026, 12, 10),
              abteilung: '',
              abteilungName: 'Fertigware nachtragen',
              rohKg: 400,
              art: ErfassungsArt.fertigwareNachtragen,
              linienEnde: 'abschnitt1',
              fertigwareFolgt: true,
            ),
            PaketProduktion(
              id: 't2',
              artikelId: 'a1',
              artikelnummer: '4711',
              artikel: 'Rinderrouladen',
              datum: DateTime(2026, 12, 11),
              abteilung: 'bratstrasse',
              abteilungName: 'Bratstraße',
              rohKg: 400,
              linienEnde: 'abkuehlen',
              fertigwareFolgt: true,
            ),
          ],
        );

    test('Art, Ende der Linie und „folgt" gehen hin und zurück', () {
      final p = ErfassungsPaket.ausText(paket().alsText()).produktionen;
      expect(p.first.nachtragen, isTrue);
      expect(p.first.linienEndeText, 'Ende Teil 1');
      // Ältere Planer schickten „abkuehlen" — gilt genauso.
      expect(p.last.linienEndeText, 'Ende Teil 1');
      expect(p.last.art, ErfassungsArt.voll);
      expect(p.last.fertigwareFolgt, isTrue);
      expect(beispielPaket().produktionen.first.linienEndeText, 'Ende VPK');
    });

    test('eigene Liste, nach dem Nachtrag erfasst — als Fassung 6', () {
      final s = Erfassungsstand()..paketOeffnen(paket());
      var u = s.uebersicht(DateTime(2026, 12, 11, 7));
      expect([for (final e in u.nachtragen) e.id], ['h1']);
      expect([for (final e in u.offen) e.id], ['t2']);

      s.produktionErfassen(
        ErfassteProduktion(
          produktionId: 'h1',
          artikelId: 'a1',
          artikel: 'Rinderrouladen',
          datum: DateTime(2026, 12, 10),
          rohKg: 400,
          fertigKg: 330,
          erfasstAm: DateTime(2026, 12, 11, 7),
          nurFertigware: true,
        ),
      );
      u = s.uebersicht(DateTime(2026, 12, 11, 7));
      expect(u.nachtragen, isEmpty);
      expect([for (final e in u.erfasst) e.id], ['h1']);

      final text = s.ergebnis(DateTime(2026, 12, 11, 8))!.alsText();
      expect(
        ErfassungsErgebnis.ausText(text).produktionen.single.nurFertigware,
        isTrue,
      );
      expect((jsonDecode(text) as Map)['version'], kFormatVersionMitNachtrag);
    });
  });

  group('Folgeschritt', () {
    ErfassungsPaket paket() => ErfassungsPaket(
          id: 'paket-folge',
          erstellt: DateTime(2026, 12, 11, 6),
          von: DateTime(2026, 12, 11),
          bis: DateTime(2026, 12, 12),
          produktionen: [
            PaketProduktion(
              id: 't1',
              artikelId: 'a1',
              artikelnummer: '4711',
              artikel: 'Rinderrouladen',
              datum: DateTime(2026, 12, 11),
              abteilung: 'bratstrasse',
              abteilungName: 'Bratstraße',
              rohKg: 400,
              linienEnde: 'abschnitt1',
              fertigwareFolgt: true,
            ),
            PaketProduktion(
              id: 't3',
              artikelId: 'a1',
              artikelnummer: '4711',
              artikel: 'Rinderrouladen',
              datum: DateTime(2026, 12, 12),
              abteilung: 'verpackung',
              abteilungName: 'Verpackung',
              rohKg: 400,
              art: ErfassungsArt.folgeschritt,
              kettenId: 't1',
            ),
          ],
        );

    test('Karte am Tag des Folgeschritts — hin und zurück als Fassung 7',
        () {
      final gelesen = ErfassungsPaket.ausText(paket().alsText());
      expect(
        (jsonDecode(paket().alsText()) as Map)['version'],
        kFormatVersionMitFolgeschritt,
      );
      final folge = gelesen.produktionen.last;
      expect(folge.folgeschritt, isTrue);
      expect(folge.kettenId, 't1');

      final s = Erfassungsstand()..paketOeffnen(gelesen);
      var u = s.uebersicht(DateTime(2026, 12, 11, 7));
      expect([for (final e in u.offen) e.id], ['t1']);
      expect([for (final e in u.morgen) e.id], ['t3']);
      u = s.uebersicht(DateTime(2026, 12, 12, 7));
      expect([for (final e in u.offen) e.id], ['t1', 't3']);

      s.produktionErfassen(
        ErfassteProduktion(
          produktionId: 't3',
          artikelId: 'a1',
          artikel: 'Rinderrouladen',
          datum: DateTime(2026, 12, 12),
          rohKg: 400,
          fertigKg: 330,
          start: '07:00',
          ende: '08:30',
          endeVpk: '09:10',
          erfasstAm: DateTime(2026, 12, 12, 9),
          folgeschritt: true,
          kettenId: 't1',
          folgeTag: DateTime(2026, 12, 12),
        ),
      );
      final text = s.ergebnis(DateTime(2026, 12, 12, 10))!.alsText();
      expect((jsonDecode(text) as Map)['version'], kFormatVersionMitFolgeschritt);
      final e = ErfassungsErgebnis.ausText(text).produktionen.single;
      expect(e.folgeschritt, isTrue);
      expect(e.kettenId, 't1');
      expect(e.folgeTag, DateTime(2026, 12, 12));
      expect(e.mitFolgeschritt, isTrue);
    });
  });

  test('Schritt des Folgeschritts geht hin und zurück', () {
    const folge = PaketSchritt(
      id: 's3',
      nummer: 3,
      abteilung: 'verpackung',
      abteilungName: 'Verpackung',
      anlage: 'Waage',
      folgeschritt: true,
    );
    const linie = PaketSchritt(
      id: 's1',
      nummer: 1,
      abteilung: 'bratstrasse',
      abteilungName: 'Bratstraße',
      anlage: 'Bratstraße',
    );
    expect(PaketSchritt.ausJson(folge.toJson()).folgeschritt, isTrue);
    expect(PaketSchritt.ausJson(linie.toJson()).folgeschritt, isFalse);
  });
}
