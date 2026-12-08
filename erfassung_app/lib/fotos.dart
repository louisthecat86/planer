import 'dart:io';

import 'package:erfassung_format/erfassung_format.dart';
import 'package:flutter/material.dart';

import 'bausteine.dart';
import 'kamera.dart';
import 'modell.dart';
import 'stil.dart';
import 'zuschneiden_seite.dart';
import 'zuschnitt.dart';

// Fotos: aus der laufenden Produktion eines Artikels und Musterfotos. Die
// Kamera-App des Handys nimmt auf, die App bekommt das Bild verkleinert
// zurück und legt es in ihren Ordner. Mit „An PC" gehen die
// Fotos in der Ergebnis-Datei an den Planer: Fotos aus der Produktion zum
// Artikel, Musterfotos in den Foto-Eingang der Produktentwicklung.

/// „312 KB" oder „1,4 MB".
String groesseText(int bytes) => bytes < 1024 * 1024
    ? '${(bytes / 1024).round()} KB'
    : '${zahlText(bytes / (1024 * 1024))} MB';

/// „3 Fotos · 1,2 MB".
String fotoAnzahlText(int anzahl, int bytes) =>
    '${anzahl == 1 ? '1 Foto' : '$anzahl Fotos'} · ${groesseText(bytes)}';

/// Wozu ein Foto gehört — als Zeile: „Grillwurst" oder „Musterfoto ·
/// Pfeffer grob".
String fotoTitel(ErfasstesFoto f) => switch (f.art) {
      FotoArt.produktion => f.artikel ?? 'Foto aus der Produktion',
      FotoArt.muster => (f.bezeichnung ?? '').isEmpty
          ? 'Musterfoto'
          : 'Musterfoto · ${f.bezeichnung}',
    };

/// Gleich nach der Aufnahme: das Foto zuschneiden, so lassen oder
/// verwerfen. Gibt den Pfad des Bilds zurück, das bleibt — null:
/// verworfen. Geht das Zuschneiden schief, bleibt das Foto, wie es ist.
Future<String?> fotoNachAufnahme(BuildContext context, String pfad) async {
  if (!context.mounted) return pfad;
  final antwort = await Navigator.of(context).push<ZuschneidenAntwort>(
    MaterialPageRoute<ZuschneidenAntwort>(
      builder: (_) => ZuschneidenSeite(
        bild: FileImage(File(pfad)),
        verwerfbar: true,
      ),
    ),
  );
  if (antwort != null && antwort.verwerfen) {
    try {
      await File(pfad).delete();
    } on FileSystemException {
      // Android räumt den Zwischenspeicher selbst auf.
    }
    return null;
  }
  final z = antwort?.zuschnitt;
  if (z == null || z.unveraendert) return pfad;
  final ziel = '${pfad}_zugeschnitten.jpg';
  try {
    await bildZuschneiden(pfad, ziel, z);
  } catch (_) {
    if (context.mounted) {
      melde(context, 'Zuschneiden ging nicht — das Foto bleibt, wie es ist.');
    }
    return pfad;
  }
  try {
    await File(pfad).delete();
  } on FileSystemException {
    // Siehe oben.
  }
  return ziel;
}

/// Öffnet die Kamera für ein Foto aus der Produktion des Artikels und
/// sagt, was daraus wurde.
Future<void> produktionsfotoAufnehmen(
  BuildContext context,
  ErfassungsModell modell, {
  required String artikelId,
  required String artikel,
  String? produktionId,
}) async {
  try {
    final neu = await modell.fotoAufnehmen(
      artikelId: artikelId,
      artikel: artikel,
      produktionId: produktionId,
      nachAufnahme: (pfad) => fotoNachAufnahme(context, pfad),
    );
    if (neu && context.mounted) melde(context, 'Foto gespeichert: $artikel');
  } on FotoFehler catch (e) {
    if (context.mounted) melde(context, e.meldung);
  } catch (e) {
    if (context.mounted) melde(context, 'Das Foto ging nicht: $e');
  }
}

/// Fragt, wie das Muster heißt, und öffnet dann die Kamera.
Future<void> musterfotoAufnehmen(
  BuildContext context,
  ErfassungsModell modell,
) async {
  final feld = TextEditingController();
  final bezeichnung = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Musterfoto'),
      content: TextField(
        key: const ValueKey('muster-bezeichnung'),
        controller: feld,
        autofocus: true,
        maxLength: 60,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(
          labelText: 'Bezeichnung',
          hintText: 'z. B. Muster 2, grob gewolft',
          helperText: 'Im Planer ordnest du das Foto einem Projekt zu.',
          helperMaxLines: 2,
        ),
        onSubmitted: (t) => Navigator.of(ctx).pop(t),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Abbrechen'),
        ),
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
          onPressed: () => Navigator.of(ctx).pop(feld.text),
          icon: const Icon(Icons.photo_camera_outlined),
          label: const Text('Kamera'),
        ),
      ],
    ),
  );
  if (bezeichnung == null || !context.mounted) return;
  try {
    final neu = await modell.fotoAufnehmen(
      bezeichnung: bezeichnung,
      nachAufnahme: (pfad) => fotoNachAufnahme(context, pfad),
    );
    if (neu && context.mounted) melde(context, 'Musterfoto gespeichert.');
  } on FotoFehler catch (e) {
    if (context.mounted) melde(context, e.meldung);
  } catch (e) {
    if (context.mounted) melde(context, 'Das Foto ging nicht: $e');
  }
}

/// Ein Foto klein, beschnitten auf ein festes Maß.
class FotoBild extends StatelessWidget {
  const FotoBild({
    super.key,
    required this.datei,
    this.breite = 72,
    this.hoehe = 72,
  });

  final File? datei;
  final double breite;
  final double hoehe;

  @override
  Widget build(BuildContext context) {
    final f = Theme.of(context).colorScheme;
    final fehlt = Center(
      child: Icon(Icons.broken_image_outlined, color: f.onSurfaceVariant),
    );
    final d = datei;
    return ClipRRect(
      borderRadius: Masse.eckenKlein,
      child: Container(
        width: breite,
        height: hoehe,
        color: Farben.von(context).flaeche2,
        child: d == null
            ? fehlt
            : Image.file(
                d,
                fit: BoxFit.cover,
                // Nur so groß entpacken, wie die Kachel braucht.
                cacheWidth: (breite * 3).round(),
                gaplessPlayback: true,
                errorBuilder: (_, __, ___) => fehlt,
              ),
      ),
    );
  }
}

/// Die Fotos zu einem Artikel als Streifen — mit dem Knopf für ein
/// weiteres. Antippen zeigt ein Foto groß.
class FotoStreifen extends StatelessWidget {
  const FotoStreifen({
    super.key,
    required this.modell,
    required this.artikelId,
    required this.artikel,
    this.produktionId,
  });

  final ErfassungsModell modell;
  final String artikelId;
  final String artikel;
  final String? produktionId;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: modell,
      builder: (context, _) {
        final fotos = modell.stand.fotosVon(artikelId);
        final imPlaner = modell.stand.paket?.fotosImPlanerVon(artikelId) ?? 0;
        // Hat der Planer schon ein Bild und hier ist noch keins gemacht,
        // ist der Knopf ausgegraut — ein neues geht nur mit „Trotzdem".
        final schonDa = imPlaner > 0 && fotos.isEmpty;
        void aufnehmen() => produktionsfotoAufnehmen(
              context,
              modell,
              artikelId: artikelId,
              artikel: artikel,
              produktionId: produktionId,
            );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (fotos.isNotEmpty) ...[
              SizedBox(
                height: 84,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: fotos.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (context, i) => InkWell(
                    key: ValueKey('foto-${fotos[i].id}'),
                    onTap: () => fotoZeigen(context, modell, fotos[i]),
                    child: FotoBild(
                      datei: modell.fotoDatei(fotos[i].id),
                      breite: 112,
                      hoehe: 84,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ],
            if (schonDa) ...[
              _ImPlaner(anzahl: imPlaner),
              const SizedBox(height: 10),
            ],
            OutlinedButton.icon(
              key: const ValueKey('foto-produktion'),
              onPressed: schonDa ? null : aufnehmen,
              icon: const Icon(Icons.photo_camera_outlined),
              label: Text(
                schonDa
                    ? 'Foto schon im Programm'
                    : fotos.isEmpty
                        ? 'Foto aufnehmen'
                        : 'Weiteres Foto aufnehmen',
              ),
            ),
            if (schonDa)
              TextButton(
                key: const ValueKey('foto-trotzdem'),
                onPressed: aufnehmen,
                child: const Text('Trotzdem ein neues Foto machen'),
              ),
          ],
        );
      },
    );
  }
}

/// Zeigt ein Foto groß.
Future<void> fotoZeigen(
  BuildContext context,
  ErfassungsModell modell,
  ErfasstesFoto foto,
) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _FotoSeite(modell: modell, foto: foto),
      ),
    );

/// Ein Foto groß — zum Hineinzoomen, mit Zuschneiden und Löschen.
class _FotoSeite extends StatefulWidget {
  const _FotoSeite({required this.modell, required this.foto});

  final ErfassungsModell modell;
  final ErfasstesFoto foto;

  @override
  State<_FotoSeite> createState() => _FotoSeiteState();
}

class _FotoSeiteState extends State<_FotoSeite> {
  ErfassungsModell get _modell => widget.modell;

  /// Nach dem Zuschneiden der neue Stand — mit der neuen Größe.
  ErfasstesFoto get _foto => _modell.stand.fotos[widget.foto.id] ?? widget.foto;

  /// Zählt hoch, wenn das Bild neu ist: So lädt die Ansicht die Datei neu.
  int _fassung = 0;

  Future<void> _loeschen() async {
    final ok = await nachfragen(
      context,
      titel: 'Foto löschen?',
      text: 'Das Foto wird vom Handy gelöscht.',
      ja: 'Löschen',
      gefaehrlich: true,
    );
    if (!ok) return;
    await _modell.fotoLoeschen(_foto.id);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _zuschneiden() async {
    final datei = _modell.fotoDatei(_foto.id);
    if (datei == null) return;
    final antwort = await Navigator.of(context).push<ZuschneidenAntwort>(
      MaterialPageRoute<ZuschneidenAntwort>(
        builder: (_) => ZuschneidenSeite(bild: FileImage(datei)),
      ),
    );
    final z = antwort?.zuschnitt;
    if (z == null || z.unveraendert) return;
    try {
      await _modell.fotoZuschneiden(_foto.id, z);
    } on FotoFehler catch (e) {
      if (mounted) melde(context, e.meldung);
      return;
    }
    // Dieselbe Datei, neues Bild: Die zwischengespeicherten Bilder —
    // auch die kleinen in den Kacheln — gelten nicht mehr.
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    if (!mounted) return;
    setState(() => _fassung++);
    melde(context, 'Foto zugeschnitten.');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final f = theme.colorScheme;
    final foto = _foto;
    final datei = _modell.fotoDatei(foto.id);
    return Scaffold(
      appBar: AppBar(
        title: Text(fotoTitel(foto)),
        actions: [
          if (datei != null)
            IconButton(
              key: const ValueKey('foto-zuschneiden'),
              tooltip: 'Zuschneiden',
              onPressed: _zuschneiden,
              icon: const Icon(Icons.crop),
            ),
          IconButton(
            key: const ValueKey('foto-loeschen'),
            tooltip: 'Foto löschen',
            onPressed: _loeschen,
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: datei == null
                  ? const Icon(Icons.broken_image_outlined, size: 48)
                  : InteractiveViewer(
                      key: ValueKey('foto-gross-$_fassung'),
                      maxScale: 6,
                      child: Image.file(
                        datei,
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => const Icon(
                          Icons.broken_image_outlined,
                          size: 48,
                        ),
                      ),
                    ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                [
                  '${datumText(foto.aufgenommenAm)}, '
                      '${uhrzeit(foto.aufgenommenAm)} Uhr',
                  if ((foto.kuerzel ?? '').isNotEmpty) foto.kuerzel!,
                  groesseText(foto.groesse),
                ].join(' · '),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: f.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Der Bereich „Fotos": oben der Knopf fürs Musterfoto, darunter die
/// Musterfotos und die Fotos aus der Produktion als Raster — das neueste
/// zuerst. Antippen zeigt ein Foto groß.
class FotosAnsicht extends StatelessWidget {
  const FotosAnsicht({super.key, required this.modell});

  final ErfassungsModell modell;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: modell,
      builder: (context, _) {
        final theme = Theme.of(context);
        final f = theme.colorScheme;
        final stand = modell.stand;
        final muster = stand.musterfotos;
        final produktion = [
          for (final x in stand.fotoListe)
            if (x.art == FotoArt.produktion) x,
        ];
        Widget raster(List<ErfasstesFoto> fotos) => GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 8,
              childAspectRatio: 0.78,
              children: [
                for (final x in fotos) _FotoKachel(modell: modell, foto: x),
              ],
            );
        return ListView(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 32),
          children: [
            FilledButton.icon(
              key: const ValueKey('foto-muster'),
              onPressed: () => musterfotoAufnehmen(context, modell),
              icon: const Icon(Icons.photo_camera_outlined),
              label: const Text('Musterfoto aufnehmen'),
            ),
            if (stand.fotos.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 28),
                child: Text(
                  'Noch keine Fotos. Fotos aus der Produktion nimmst du beim '
                  'Erfassen oder an der Kette eines Artikels auf.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: f.onSurfaceVariant,
                  ),
                ),
              ),
            if (muster.isNotEmpty) ...[
              Abschnitt('Musterfotos', zusatz: '${muster.length}'),
              raster(muster),
            ],
            if (produktion.isNotEmpty) ...[
              Abschnitt('Aus der Produktion', zusatz: '${produktion.length}'),
              raster(produktion),
            ],
          ],
        );
      },
    );
  }
}

/// Alle Fotos als eigene Seite.
class FotosSeite extends StatelessWidget {
  const FotosSeite({super.key, required this.modell});

  final ErfassungsModell modell;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Fotos')),
        body: SafeArea(child: FotosAnsicht(modell: modell)),
      );
}

/// Ein Foto im Raster: das Bild, darunter wozu es gehört und wann.
class _FotoKachel extends StatelessWidget {
  const _FotoKachel({required this.modell, required this.foto});

  final ErfassungsModell modell;
  final ErfasstesFoto foto;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final f = theme.colorScheme;
    return InkWell(
      key: ValueKey('fotozeile-${foto.id}'),
      borderRadius: Masse.eckenKlein,
      onTap: () => fotoZeigen(context, modell, foto),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, c) => FotoBild(
                datei: modell.fotoDatei(foto.id),
                breite: c.maxWidth,
                hoehe: c.maxHeight,
              ),
            ),
          ),
          const SizedBox(height: 5),
          Text(
            switch (foto.art) {
              FotoArt.produktion => foto.artikel ?? 'Produktion',
              FotoArt.muster => (foto.bezeichnung ?? '').isEmpty
                  ? 'Musterfoto'
                  : foto.bezeichnung!,
            },
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          Text(
            '${tagKurz(foto.aufgenommenAm)} ${uhrzeit(foto.aufgenommenAm)}',
            maxLines: 1,
            style: theme.textTheme.bodySmall?.copyWith(
              color: f.onSurfaceVariant,
              fontSize: 11.5,
            ),
          ),
        ],
      ),
    );
  }
}

/// „Im Programm ist schon ein Foto" — mit Haken.
class _ImPlaner extends StatelessWidget {
  const _ImPlaner({required this.anzahl});

  final int anzahl;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ok = Farben.von(context).ok;
    return Row(
      key: const ValueKey('foto-im-planer'),
      children: [
        Icon(Icons.check_circle, size: 20, color: ok),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            anzahl == 1
                ? 'Im Programm ist schon ein Foto von diesem Artikel.'
                : 'Im Programm sind schon $anzahl Fotos von diesem Artikel.',
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}
