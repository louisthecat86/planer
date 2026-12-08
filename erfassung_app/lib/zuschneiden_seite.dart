import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'zuschnitt.dart';

// Ein Foto zuschneiden — gleich nach der Aufnahme oder später aus der
// großen Ansicht. Ecken und Kanten des Rahmens ziehen, innen verschieben,
// in Vierteldrehungen drehen. Das Bild selbst entsteht danach
// (bildZuschneiden in zuschnitt.dart).

/// Kleinster Rahmen: so viel des Bilds bleibt mindestens — je Seite.
const double kMinAnteil = 0.08;

/// Was am Rahmen gezogen wird.
enum Griff {
  obenLinks(zLinks: true, zOben: true),
  obenRechts(zRechts: true, zOben: true),
  untenLinks(zLinks: true, zUnten: true),
  untenRechts(zRechts: true, zUnten: true),
  links(zLinks: true),
  rechts(zRechts: true),
  oben(zOben: true),
  unten(zUnten: true),
  verschieben();

  const Griff({
    this.zLinks = false,
    this.zRechts = false,
    this.zOben = false,
    this.zUnten = false,
  });

  /// Welche Kanten dieser Griff bewegt.
  final bool zLinks;
  final bool zRechts;
  final bool zOben;
  final bool zUnten;
}

/// Welcher [Griff] bei [p] liegt — für den Rahmen [r], beides in Pixeln.
/// Ecken vor Kanten, innen verschieben; weit daneben: null.
Griff? griffBei(Offset p, Rect r, {double toleranz = 28}) {
  bool nah(double a, double b) => (a - b).abs() <= toleranz;
  final innenX = p.dx >= r.left - toleranz && p.dx <= r.right + toleranz;
  final innenY = p.dy >= r.top - toleranz && p.dy <= r.bottom + toleranz;
  if (!innenX || !innenY) return null;
  final l = nah(p.dx, r.left);
  final re = nah(p.dx, r.right);
  final o = nah(p.dy, r.top);
  final u = nah(p.dy, r.bottom);
  if (o && l) return Griff.obenLinks;
  if (o && re) return Griff.obenRechts;
  if (u && l) return Griff.untenLinks;
  if (u && re) return Griff.untenRechts;
  if (l) return Griff.links;
  if (re) return Griff.rechts;
  if (o) return Griff.oben;
  if (u) return Griff.unten;
  return r.contains(p) ? Griff.verschieben : null;
}

/// Der Rahmen [r] (Anteile 0…1), an [g] um [d] (Anteile) gezogen — nie
/// über den Rand, nie kleiner als [kMinAnteil].
Rect rahmenZiehen(Rect r, Griff g, Offset d) {
  double zwischen(double v, double lo, double hi) =>
      v < lo ? lo : (v > hi ? hi : v);
  if (g == Griff.verschieben) {
    final dx = zwischen(d.dx, -r.left, 1 - r.right);
    final dy = zwischen(d.dy, -r.top, 1 - r.bottom);
    return r.shift(Offset(dx, dy));
  }
  var l = r.left, t = r.top, re = r.right, b = r.bottom;
  if (g.zLinks) l = zwischen(l + d.dx, 0, re - kMinAnteil);
  if (g.zRechts) re = zwischen(re + d.dx, l + kMinAnteil, 1);
  if (g.zOben) t = zwischen(t + d.dy, 0, b - kMinAnteil);
  if (g.zUnten) b = zwischen(b + d.dy, t + kMinAnteil, 1);
  return Rect.fromLTRB(l, t, re, b);
}

/// Was die Seite zurückgibt. Zurück ohne Antwort (null): das Foto bleibt,
/// wie es ist.
class ZuschneidenAntwort {
  const ZuschneidenAntwort.zuschnitt(Zuschnitt this.zuschnitt)
      : verwerfen = false;
  const ZuschneidenAntwort.verwerfen()
      : zuschnitt = null,
        verwerfen = true;

  final Zuschnitt? zuschnitt;

  /// Das Foto gar nicht behalten — nur gleich nach der Aufnahme.
  final bool verwerfen;
}

/// Die Seite zum Zuschneiden von [bild]. [groesse]: die Pixel des Bilds,
/// wenn sie schon bekannt sind (sonst liest die Seite sie). [verwerfbar]:
/// gleich nach der Aufnahme — dann darf das Foto auch weg.
class ZuschneidenSeite extends StatefulWidget {
  const ZuschneidenSeite({
    super.key,
    required this.bild,
    this.groesse,
    this.verwerfbar = false,
  });

  final ImageProvider bild;
  final Size? groesse;
  final bool verwerfbar;

  @override
  State<ZuschneidenSeite> createState() => _ZuschneidenSeiteState();
}

class _ZuschneidenSeiteState extends State<ZuschneidenSeite> {
  late Size? _groesse = widget.groesse;
  ImageStream? _strom;
  late final ImageStreamListener _hoerer = ImageStreamListener(
    (info, _) {
      if (!mounted) return;
      setState(() {
        _groesse = Size(
          info.image.width.toDouble(),
          info.image.height.toDouble(),
        );
      });
    },
    onError: (_, __) {},
  );

  int _drehungen = 0;
  Rect _rahmen = kGanzesBild;
  Griff? _griff;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_groesse != null || _strom != null) return;
    _strom = widget.bild.resolve(createLocalImageConfiguration(context))
      ..addListener(_hoerer);
  }

  @override
  void dispose() {
    _strom?.removeListener(_hoerer);
    super.dispose();
  }

  void _drehen() => setState(() {
        _drehungen = (_drehungen + 1) % 4;
        // Nach dem Drehen passt der alte Rahmen nicht mehr.
        _rahmen = kGanzesBild;
      });

  void _uebernehmen() => Navigator.of(context).pop(
        ZuschneidenAntwort.zuschnitt(
          Zuschnitt(ausschnitt: _rahmen, vierteldrehungen: _drehungen),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final f = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Zuschneiden'),
        actions: [
          if (widget.verwerfbar)
            IconButton(
              key: const ValueKey('foto-verwerfen'),
              tooltip: 'Foto verwerfen',
              onPressed: () => Navigator.of(context)
                  .pop(const ZuschneidenAntwort.verwerfen()),
              icon: const Icon(Icons.delete_outline),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                'Ecken oder Kanten ziehen, innen verschieben — der helle '
                'Bereich bleibt.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: f.onSurfaceVariant,
                ),
              ),
            ),
            Expanded(child: _flaeche(context)),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          key: const ValueKey('zuschnitt-drehen'),
                          onPressed: _drehen,
                          icon: const Icon(Icons.rotate_90_degrees_cw),
                          label: const Text('Drehen'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          key: const ValueKey('zuschnitt-alles'),
                          onPressed: () =>
                              setState(() => _rahmen = kGanzesBild),
                          icon: const Icon(Icons.crop_free),
                          label: const Text('Ganzes Bild'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    key: const ValueKey('zuschnitt-uebernehmen'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(56),
                    ),
                    onPressed: _groesse == null ? null : _uebernehmen,
                    icon: const Icon(Icons.check),
                    label: const Text('Übernehmen'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _flaeche(BuildContext context) {
    final g = _groesse;
    if (g == null) return const Center(child: CircularProgressIndicator());
    final gedreht = _drehungen.isOdd ? Size(g.height, g.width) : g;
    return LayoutBuilder(
      builder: (context, c) {
        // Rand, damit die Griffe an den Ecken greifbar bleiben.
        const rand = 20.0;
        final platz = Size(
          math.max(1.0, c.maxWidth - 2 * rand),
          math.max(1.0, c.maxHeight - 2 * rand),
        );
        final massstab = math.min(
          platz.width / gedreht.width,
          platz.height / gedreht.height,
        );
        final anzeige = Size(
          gedreht.width * massstab,
          gedreht.height * massstab,
        );
        Rect inPixeln(Rect r) => Rect.fromLTRB(
              r.left * anzeige.width,
              r.top * anzeige.height,
              r.right * anzeige.width,
              r.bottom * anzeige.height,
            );
        return Center(
          child: SizedBox.fromSize(
            size: anzeige,
            child: GestureDetector(
              key: const ValueKey('zuschnitt-flaeche'),
              behavior: HitTestBehavior.opaque,
              onPanStart: (d) =>
                  _griff = griffBei(d.localPosition, inPixeln(_rahmen)),
              onPanUpdate: (d) {
                final griff = _griff;
                if (griff == null) return;
                setState(() {
                  _rahmen = rahmenZiehen(
                    _rahmen,
                    griff,
                    Offset(
                      d.delta.dx / anzeige.width,
                      d.delta.dy / anzeige.height,
                    ),
                  );
                });
              },
              onPanEnd: (_) => _griff = null,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  RotatedBox(
                    quarterTurns: _drehungen,
                    child: Image(
                      image: widget.bild,
                      fit: BoxFit.fill,
                      gaplessPlayback: true,
                      errorBuilder: (_, __, ___) => const Center(
                        child: Icon(Icons.broken_image_outlined, size: 48),
                      ),
                    ),
                  ),
                  CustomPaint(
                    painter: _RahmenMaler(
                      rahmen: inPixeln(_rahmen),
                      farbe: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Dunkelt außerhalb des Rahmens ab, zeichnet Rahmen, Drittel-Linien und
/// die Griffe an den Ecken.
class _RahmenMaler extends CustomPainter {
  _RahmenMaler({required this.rahmen, required this.farbe});

  final Rect rahmen;
  final Color farbe;

  @override
  void paint(Canvas canvas, Size size) {
    final aussen = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRect(rahmen);
    canvas.drawPath(
      aussen,
      Paint()..color = Colors.black.withValues(alpha: 0.55),
    );

    final linie = Paint()
      ..color = farbe.withValues(alpha: 0.45)
      ..strokeWidth = 1;
    for (var i = 1; i <= 2; i++) {
      final x = rahmen.left + rahmen.width * i / 3;
      final y = rahmen.top + rahmen.height * i / 3;
      canvas.drawLine(Offset(x, rahmen.top), Offset(x, rahmen.bottom), linie);
      canvas.drawLine(Offset(rahmen.left, y), Offset(rahmen.right, y), linie);
    }
    canvas.drawRect(
      rahmen,
      Paint()
        ..color = farbe
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );

    final griff = Paint()
      ..color = farbe
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;
    final lang = math.min(24.0, math.min(rahmen.width, rahmen.height) / 3);
    for (final (ecke, sx, sy) in [
      (rahmen.topLeft, 1.0, 1.0),
      (rahmen.topRight, -1.0, 1.0),
      (rahmen.bottomLeft, 1.0, -1.0),
      (rahmen.bottomRight, -1.0, -1.0),
    ]) {
      canvas.drawLine(ecke, ecke.translate(sx * lang, 0), griff);
      canvas.drawLine(ecke, ecke.translate(0, sy * lang), griff);
    }
  }

  @override
  bool shouldRepaint(_RahmenMaler alt) =>
      alt.rahmen != rahmen || alt.farbe != farbe;
}
