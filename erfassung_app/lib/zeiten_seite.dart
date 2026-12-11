import 'package:erfassung_format/erfassung_format.dart';
import 'package:flutter/material.dart';

import 'artikel_seite.dart';
import 'bausteine.dart';
import 'erfassen_seite.dart';
import 'modell.dart';
import 'stand.dart';
import 'stil.dart';

/// Die Kurz-Erfassung einer Produktion, deren Artikel eingemessen ist
/// ([ErfassungsArt.nurZeiten]): nur Start, Ende Auflegen und Ende VPK —
/// keine Mengen. Die Rohware kennt der Planer aus dem Plan.
///
/// Weicht die Menge stark vom Plan ab, führt „Doch voll erfassen" ins
/// volle Formular. [vorhanden] ist eine frühere Kurz-Erfassung zum Ändern.
/// Wie im vollen Formular bleibt Eingetragenes beim Zurückgehen erhalten.
class ZeitenSeite extends StatefulWidget {
  const ZeitenSeite({
    super.key,
    required this.modell,
    required this.geplant,
    this.vorhanden,
    this.fertigMelden = false,
  });

  final ErfassungsModell modell;
  final PaketProduktion geplant;
  final ErfassteProduktion? vorhanden;

  /// Von „Aufgelegt": Ist noch kein Ende eingetragen, steht dort die
  /// Uhrzeit des Handys.
  final bool fertigMelden;

  @override
  State<ZeitenSeite> createState() => _ZeitenSeiteState();
}

class _ZeitenSeiteState extends State<ZeitenSeite> with WidgetsBindingObserver {
  PaketProduktion get _plan => widget.geplant;
  late final ErfassteProduktion? _alt = widget.vorhanden;

  /// Was zu dieser Produktion zwischengespeichert ist — beim Ändern einer
  /// fertigen Erfassung nichts.
  late final ProduktionsEntwurf? _entwurf =
      _alt != null ? null : widget.modell.stand.entwuerfe[_plan.id];

  late final _start = TextEditingController(
    text: _entwurf?.start ?? _alt?.start ?? '',
  );
  late final _ende = TextEditingController(
    text: _entwurf?.ende ?? _alt?.ende ?? '',
  );
  late final _endeVpk = TextEditingController(
    text: _entwurf?.endeVpk ?? _alt?.endeVpk ?? '',
  );
  late final _bemerkung = TextEditingController(
    text: _entwurf?.bemerkung ?? _alt?.bemerkung ?? '',
  );
  late final _kuerzel = TextEditingController(
    text: _alt?.kuerzel ?? widget.modell.stand.kuerzel,
  );

  /// Der Tag, an dem wirklich produziert wird.
  late final DateTime _datum = _entwurf?.datum ?? _alt?.datum ?? _plan.datum;

  /// Erfasst, gelöscht oder ins volle Formular: Danach wird hier nichts
  /// mehr zwischengespeichert.
  bool _erledigt = false;

  String? _fehler;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.fertigMelden && _alt == null) {
      if (_ende.text.trim().isEmpty) {
        _ende.text = uhrzeit(DateTime.now());
      } else if (_endeVpk.text.trim().isEmpty) {
        _endeVpk.text = uhrzeit(DateTime.now());
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _zwischenspeichern();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    for (final c in [_start, _ende, _endeVpk, _bemerkung, _kuerzel]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Hält die Zeiten fest, ohne zu erfassen — Mengen aus einem früheren
  /// Entwurf bleiben stehen.
  Future<void> _zwischenspeichern() async {
    if (_erledigt || _alt != null) return;
    final alt = widget.modell.stand.entwuerfe[_plan.id];
    await widget.modell.entwurfMerken(
      ProduktionsEntwurf(
        produktionId: _plan.id,
        artikelId: _plan.artikelId,
        artikel: _plan.artikel,
        datum: _datum,
        geaendertAm: DateTime.now(),
        roh: alt?.roh ?? '',
        fleisch: alt?.fleisch ?? '',
        fertig: alt?.fertig ?? '',
        start: _start.text.trim(),
        ende: _ende.text.trim(),
        endeVpk: _endeVpk.text.trim(),
        bemerkung: _bemerkung.text.trim(),
      ),
    );
  }

  String? _leerZuNull(String s) => s.trim().isEmpty ? null : s.trim();

  Future<void> _speichern() async {
    var falsch = false;
    String? lies(TextEditingController c) {
      if (c.text.trim().isEmpty) return null;
      final z = zeitAus(c.text);
      if (z == null) falsch = true;
      return z;
    }

    final start = lies(_start);
    final ende = lies(_ende);
    final endeVpk = lies(_endeVpk);
    final fehler = falsch
        ? 'Bitte die Uhrzeit wie 6:30 oder 0630 eintragen.'
        : start == null || ende == null
            ? 'Start und Ende Auflegen gehören dazu.'
            : null;
    if (fehler != null) {
      setState(() => _fehler = fehler);
      return;
    }
    final kuerzel = _leerZuNull(_kuerzel.text);
    if (kuerzel != null && kuerzel != widget.modell.stand.kuerzel) {
      await widget.modell.kuerzelSetzen(kuerzel);
    }
    _erledigt = true;
    await widget.modell.produktionErfassen(
      ErfassteProduktion(
        produktionId: _plan.id,
        artikelId: _plan.artikelId,
        artikel: _plan.artikel,
        datum: _datum,
        // Die geplante — gewogen wurde nichts (siehe nurZeiten).
        rohKg: _plan.rohKg,
        start: start,
        ende: ende,
        endeVpk: endeVpk,
        kuerzel: kuerzel,
        bemerkung: _leerZuNull(_bemerkung.text),
        erfasstAm: DateTime.now(),
        nurZeiten: true,
      ),
    );
    if (!mounted) return;
    Navigator.of(context).pop();
    melde(context, 'Zeiten erfasst: ${_plan.artikel}');
  }

  /// Ins volle Formular — die Zeiten nimmt es mit.
  Future<void> _vollErfassen() async {
    await _zwischenspeichern();
    _erledigt = true;
    if (!mounted) return;
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => ErfassenSeite(
          modell: widget.modell,
          geplant: _plan,
          vorhanden: _alt,
        ),
      ),
    );
  }

  Future<void> _loeschen() async {
    final alt = _alt;
    if (alt == null) return;
    final ok = await nachfragen(
      context,
      titel: 'Erfassung löschen?',
      text: 'Die Zeiten von „${alt.artikel}" werden vom Handy gelöscht.',
      ja: 'Löschen',
      gefaehrlich: true,
    );
    if (!ok) return;
    _erledigt = true;
    await widget.modell.produktionLoeschen(alt.produktionId);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final f = theme.colorScheme;
    final farben = Farben.von(context);
    final artikel = widget.modell.stand.paket?.artikelMit(_plan.artikelId);
    final dauer = dauerMinuten(_start.text, _ende.text);
    final bisVpk = dauerMinuten(_start.text, _endeVpk.text);

    return PopScope(
      onPopInvokedWithResult: (weg, _) {
        if (weg) _zwischenspeichern();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_alt == null ? 'Zeiten erfassen' : 'Zeiten ändern'),
          actions: [
            if (_alt != null)
              IconButton(
                tooltip: 'Erfassung löschen',
                onPressed: _loeschen,
                icon: const Icon(Icons.delete_outline),
              ),
          ],
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
            children: [
              Text(
                _plan.artikel,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  height: 1.25,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Marke('nur Zeiten', farbe: farben.eingemessen),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      '${tagKurz(_datum)} · geplant '
                      '${zahlText(_plan.rohKg)} kg Rohware',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: f.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
              // Eingestellt wird die Anlage auch bei eingemessenen
              // Artikeln — darum ganz oben, wie im vollen Formular.
              if (artikel != null) ...[
                const SizedBox(height: 12),
                MaschinenKnopf(
                  modell: widget.modell,
                  artikel: artikel,
                  teil: KettenTeil.abschnitt1,
                ),
              ],
              const SizedBox(height: 12),
              Flaeche(
                hintergrund: farben.eingemessenFlaeche,
                farbe: farben.eingemessen,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Text(
                    'Der Artikel ist eingemessen — die Mengen kennt der '
                    'Planer aus dem Plan. Hier reichen die Zeiten.',
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: ZeitFeld(
                      controller: _start,
                      label: 'Start',
                      kennung: 'Start',
                      plan: _plan.start,
                      onChanged: () => setState(() => _fehler = null),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ZeitFeld(
                      controller: _ende,
                      label: 'Ende Auflegen',
                      kennung: 'Ende',
                      onChanged: () => setState(() => _fehler = null),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: ZeitFeld(
                      controller: _endeVpk,
                      label: _plan.linienEndeText,
                      kennung: 'EndeVpk',
                      onChanged: () => setState(() => _fehler = null),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        [
                          if (dauer != null) 'Dauer ${dauerText(dauer)}',
                          if (bisVpk != null) 'bis VPK ${dauerText(bisVpk)}',
                          if (dauer == null && bisVpk == null)
                            '${_plan.linienEndeText} ist freiwillig.',
                        ].join('\n'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: f.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _bemerkung,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: 'Bemerkung'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _kuerzel,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(labelText: 'Kürzel'),
              ),
              if (_fehler case final text?) ...[
                const SizedBox(height: 12),
                Text(
                  text,
                  key: const ValueKey('zeiten-fehler'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: f.error,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(height: 20),
              FilledButton.icon(
                key: const ValueKey('zeiten-speichern'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(Masse.tippHoehe),
                ),
                onPressed: _speichern,
                icon: const Icon(Icons.check),
                label: const Text('Zeiten erfassen'),
              ),
              const SizedBox(height: 10),
              TextButton(
                key: const ValueKey('doch-voll'),
                onPressed: _vollErfassen,
                child: const Text('Menge weicht stark ab? Doch voll erfassen'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
