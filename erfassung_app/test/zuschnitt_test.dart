import 'dart:io';
import 'dart:math';

import 'package:erfassung/kamera.dart';
import 'package:erfassung/modell.dart';
import 'package:erfassung/stand.dart';
import 'package:erfassung/zuschneiden_seite.dart';
import 'package:erfassung/zuschnitt.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'beispiel.dart';

/// Eine Kamera, die immer dieselbe Datei liefert.
class _Kamera implements Kamera {
  _Kamera(this.ordner, this.bytes);

  final Directory ordner;
  final List<int> bytes;
  int _n = 0;

  @override
  Future<String?> aufnehmen() async {
    final d = File('${ordner.path}/kamera_${_n++}.jpg')
      ..writeAsBytesSync(bytes);
    return d.path;
  }

  @override
  Future<String?> verlorenes() async => null;
}

/// Ein JPEG von 40 × 20: links rot, rechts blau.
List<int> rotBlau() {
  final bild = img.Image(width: 40, height: 20);
  for (var y = 0; y < 20; y++) {
    for (var x = 0; x < 40; x++) {
      bild.setPixelRgb(x, y, x < 20 ? 255 : 0, 0, x < 20 ? 0 : 255);
    }
  }
  return img.encodeJpg(bild, quality: 95);
}

bool rot(img.Pixel p) => p.r > 180 && p.b < 80;
bool blau(img.Pixel p) => p.b > 180 && p.r < 80;

/// Zuschneiden: der Rahmen, die Pixel und das Bild danach. Alles erfunden.
void main() {
  group('Rahmen', () {
    test('Ecke ziehen, verschieben — nie über den Rand, nie zu klein', () {
      var r = rahmenZiehen(kGanzesBild, Griff.obenLinks, const Offset(.2, .1));
      expect(r, const Rect.fromLTRB(.2, .1, 1, 1));
      r = rahmenZiehen(r, Griff.verschieben, const Offset(.5, .5));
      // Schon am rechten und unteren Rand: weiter geht es nicht.
      expect(r, const Rect.fromLTRB(.2, .1, 1, 1));
      r = rahmenZiehen(r, Griff.verschieben, const Offset(-.5, -.5));
      expect(r.left, closeTo(0, 1e-9));
      expect(r.top, closeTo(0, 1e-9));
      expect(r.width, closeTo(.8, 1e-9));
      // Zu klein geht nicht.
      r = rahmenZiehen(kGanzesBild, Griff.rechts, const Offset(-2, 0));
      expect(r.width, closeTo(kMinAnteil, 1e-9));
    });

    test('welcher Griff wo liegt', () {
      const r = Rect.fromLTRB(100, 100, 300, 300);
      expect(griffBei(const Offset(105, 98), r), Griff.obenLinks);
      expect(griffBei(const Offset(300, 300), r), Griff.untenRechts);
      expect(griffBei(const Offset(200, 102), r), Griff.oben);
      expect(griffBei(const Offset(298, 200), r), Griff.rechts);
      expect(griffBei(const Offset(200, 200), r), Griff.verschieben);
      expect(griffBei(const Offset(10, 10), r), isNull);
    });

    test('in Pixeln: mindestens 1 × 1, nie über den Rand', () {
      expect(
        pixelAusschnitt(const Rect.fromLTRB(.25, 0, .75, .5), 40, 20),
        (x: 10, y: 0, breite: 20, hoehe: 10),
      );
      expect(
        pixelAusschnitt(const Rect.fromLTRB(-1, -1, 2, 2), 40, 20),
        (x: 0, y: 0, breite: 40, hoehe: 20),
      );
      expect(
        pixelAusschnitt(const Rect.fromLTRB(1, 1, 1, 1), 40, 20),
        (x: 39, y: 19, breite: 1, hoehe: 1),
      );
    });

    test('unverändert', () {
      expect(const Zuschnitt().unveraendert, isTrue);
      expect(const Zuschnitt(vierteldrehungen: 4).unveraendert, isTrue);
      expect(const Zuschnitt(vierteldrehungen: 1).unveraendert, isFalse);
      expect(
        const Zuschnitt(ausschnitt: Rect.fromLTRB(0, 0, .5, 1)).unveraendert,
        isFalse,
      );
    });
  });

  group('Bild', () {
    late Directory ordner;
    setUp(() => ordner = Directory.systemTemp.createTempSync('zuschnitt_'));
    tearDown(() => ordner.deleteSync(recursive: true));

    test('zuschneiden: nur die linke, rote Hälfte bleibt', () async {
      final quelle = File('${ordner.path}/a.jpg')..writeAsBytesSync(rotBlau());
      final ziel = '${ordner.path}/b.jpg';
      await bildZuschneiden(
        quelle.path,
        ziel,
        const Zuschnitt(ausschnitt: Rect.fromLTRB(0, 0, .5, 1)),
      );
      final b = img.decodeJpg(File(ziel).readAsBytesSync())!;
      expect((b.width, b.height), (20, 20));
      expect(rot(b.getPixel(5, 10)), isTrue);
      expect(rot(b.getPixel(14, 10)), isTrue);
      // Ohne Aufnahmedaten — ein schlichtes JPEG für den Planer.
      final exif = img.decodeJpgExif(File(ziel).readAsBytesSync());
      expect(exif == null || exif.isEmpty, isTrue);
    });

    test('drehen: im Uhrzeigersinn — links landet oben', () async {
      final quelle = File('${ordner.path}/a.jpg')..writeAsBytesSync(rotBlau());
      final ziel = '${ordner.path}/b.jpg';
      await bildZuschneiden(
        quelle.path,
        ziel,
        const Zuschnitt(vierteldrehungen: 1),
      );
      final b = img.decodeJpg(File(ziel).readAsBytesSync())!;
      expect((b.width, b.height), (20, 40));
      expect(rot(b.getPixel(10, 5)), isTrue);
      expect(blau(b.getPixel(10, 34)), isTrue);
    });

    test('Modell: verwerfen nach der Aufnahme, später zuschneiden', () async {
      final zwischen = Directory('${ordner.path}/cache')..createSync();
      final m = ErfassungsModell(
        datei: File('${ordner.path}/stand.json'),
        stand: Erfassungsstand(kuerzel: 'AB'),
        fotoOrdner: Directory('${ordner.path}/fotos'),
        kamera: _Kamera(zwischen, rotBlau()),
        zufall: Random(1),
      );
      await m.paketOeffnen(beispielPaket());

      // Gleich nach der Aufnahme verworfen: Nichts bleibt.
      expect(
        await m.fotoAufnehmen(
          bezeichnung: 'Muster 1',
          nachAufnahme: (_) async => null,
        ),
        isFalse,
      );
      expect(m.stand.fotos, isEmpty);
      expect(m.stand.fotoWartend, isNull);

      expect(await m.fotoAufnehmen(bezeichnung: 'Muster 2'), isTrue);
      final foto = m.stand.fotos.values.single;
      final vorher = foto.groesse;

      await m.fotoZuschneiden(
        foto.id,
        const Zuschnitt(ausschnitt: Rect.fromLTRB(0, 0, .5, 1)),
      );
      final b = img.decodeJpg(m.fotoDatei(foto.id)!.readAsBytesSync())!;
      expect((b.width, b.height), (20, 20));
      final nachher = m.stand.fotos[foto.id]!.groesse;
      expect(nachher, m.fotoDatei(foto.id)!.lengthSync());
      expect(nachher, isNot(vorher));
      // Keine Reste im Ordner.
      expect(Directory('${ordner.path}/fotos').listSync(), hasLength(1));
    });
  });

  testWidgets('die Seite: Ecke ziehen, übernehmen', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    ZuschneidenAntwort? antwort;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  antwort = await Navigator.of(context).push(
                    MaterialPageRoute<ZuschneidenAntwort>(
                      builder: (_) => ZuschneidenSeite(
                        bild: MemoryImage(
                          img.encodePng(img.Image(width: 4, height: 2)),
                        ),
                        groesse: const Size(400, 200),
                        verwerfbar: true,
                      ),
                    ),
                  );
                },
                child: const Text('los'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('los'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('foto-verwerfen')), findsOneWidget);

    // Die linke obere Ecke um ein Viertel der Breite nach rechts ziehen.
    final flaeche = find.byKey(const ValueKey('zuschnitt-flaeche'));
    final groesse = tester.getSize(flaeche);
    final ecke = tester.getTopLeft(flaeche);
    await tester.dragFrom(
      ecke + const Offset(2, 2),
      Offset(groesse.width / 4, 0),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('zuschnitt-uebernehmen')));
    await tester.pumpAndSettle();

    final z = antwort!.zuschnitt!;
    expect(z.vierteldrehungen, 0);
    // Die Geste beginnt erst nach dem Schwellwert — ungefähr ein Viertel.
    expect(z.ausschnitt.left, closeTo(.25, .06));
    expect(z.ausschnitt.top, closeTo(0, .06));
    expect(z.ausschnitt.right, 1);
    expect(z.ausschnitt.bottom, 1);
  });
}
