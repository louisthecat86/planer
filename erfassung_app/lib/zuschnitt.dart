import 'dart:io';
import 'dart:isolate';
import 'dart:ui' show Rect;

import 'package:erfassung_format/erfassung_format.dart' show kFotoQualitaet;
import 'package:image/image.dart' as img;

// Zuschneiden eines Fotos: was die Seite zum Zuschneiden liefert
// (zuschneiden_seite.dart) und wie das Bild danach entsteht. Ohne
// Oberfläche — die Rechnung lässt sich so prüfen.

/// Der ganze Bildausschnitt.
const Rect kGanzesBild = Rect.fromLTRB(0, 0, 1, 1);

/// Was am Foto geändert wird: erst um [vierteldrehungen] × 90° im
/// Uhrzeigersinn drehen, dann auf [ausschnitt] zuschneiden — in Anteilen
/// (0…1) des gedrehten Bilds.
class Zuschnitt {
  const Zuschnitt({
    this.ausschnitt = kGanzesBild,
    this.vierteldrehungen = 0,
  });

  final Rect ausschnitt;
  final int vierteldrehungen;

  /// Nichts gedreht, nichts abgeschnitten.
  bool get unveraendert =>
      vierteldrehungen % 4 == 0 && ausschnitt == kGanzesBild;
}

/// Der Ausschnitt [a] in Pixeln eines Bilds von [breite] × [hoehe] —
/// mindestens 1 × 1, nie über den Rand.
({int x, int y, int breite, int hoehe}) pixelAusschnitt(
  Rect a,
  int breite,
  int hoehe,
) {
  double klemme(double v) => v < 0 ? 0.0 : (v > 1 ? 1.0 : v);
  int zwischen(int v, int lo, int hi) => v < lo ? lo : (v > hi ? hi : v);
  final l = klemme(a.left);
  final t = klemme(a.top);
  final r = klemme(a.right);
  final b = klemme(a.bottom);
  final x = zwischen((l * breite).round(), 0, breite - 1);
  final y = zwischen((t * hoehe).round(), 0, hoehe - 1);
  final w = zwischen(((r - l) * breite).round(), 1, breite - x);
  final h = zwischen(((b - t) * hoehe).round(), 1, hoehe - y);
  return (x: x, y: y, breite: w, hoehe: h);
}

/// Schneidet das Bild unter [quelle] nach [z] zu und schreibt es als JPEG
/// nach [ziel] — in einem eigenen Isolate, damit die Oberfläche nicht
/// hängt. Die Ausrichtung aus der Kamera (EXIF) wird dabei ins Bild
/// übernommen, damit der Ausschnitt dem entspricht, was zu sehen war.
Future<void> bildZuschneiden(String quelle, String ziel, Zuschnitt z) {
  final a = z.ausschnitt;
  final l = a.left, t = a.top, r = a.right, b = a.bottom;
  final drehen = z.vierteldrehungen % 4;
  return Isolate.run(() {
    final bytes = File(quelle).readAsBytesSync();
    var bild = img.decodeImage(bytes);
    if (bild == null) {
      throw const FormatException('Das Bild ließ sich nicht lesen.');
    }
    bild = img.bakeOrientation(bild);
    if (drehen != 0) bild = img.copyRotate(bild, angle: 90 * drehen);
    final p = pixelAusschnitt(
      Rect.fromLTRB(l, t, r, b),
      bild.width,
      bild.height,
    );
    bild = img.copyCrop(
      bild,
      x: p.x,
      y: p.y,
      width: p.breite,
      height: p.hoehe,
    );
    // Ohne Aufnahmedaten: gedreht ist schon, und Ort oder Kamera braucht
    // der Planer nicht. So bleibt die Datei ein schlichtes JPEG.
    bild.exif = img.ExifData();
    File(ziel).writeAsBytesSync(img.encodeJpg(bild, quality: kFotoQualitaet));
  });
}
