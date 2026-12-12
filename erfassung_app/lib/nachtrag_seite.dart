import 'package:erfassung_format/erfassung_format.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'artikel_seite.dart';
import 'bausteine.dart';
import 'erfassen_seite.dart';
import 'modell.dart';
import 'stand.dart';
import 'stil.dart';

/// Den Folgeschritt einer Produktion mit Zwischenabschluss erfassen: Start
/// Auflegen, Ende Auflegen, Ende VPK und die Fertigware. Abschnitt 1 (die
/// Linie mit Rohware und Fleischeinwaage) ist schon erfasst — oder wird es
/// mit demselben Ergebnis.
///
/// Zwei Wege führen her:
/// - [ErfassungsArt.folgeschritt]: die Karte am Tag, an dem der
///   Folgeschritt im Board steht.
/// - [ErfassungsArt.fertigwareNachtragen]: eine im Planer schon
///   teilabgeschlossene Produktion, deren Folgeschritt nicht als Karte im
///   Paket steht.
///
/// [vorhanden]: eine Erfassung hier am Handy zum Ändern. Wie in den anderen
/// Formularen bleibt Eingetragenes beim Zurückgehen erhalten.
class FolgeSeite extends StatefulWidget {
  const FolgeSeite({
    super.key,
    required this.modell,
    required this.geplant,
    this.vorhanden,
    this.fertigMelden = false,
  });

  final ErfassungsModell modell;
  final PaketProduktion geplant;
  final ErfassteProduktion? vorhanden;

  /// Von „Fertig": Ist noch kein Ende eingetragen, steht dort die Uhrzeit
  /// des Handys.
  final bool fertigMelden;

  @override
  State<FolgeSeite> createState() => _FolgeSeiteState();
}

class _FolgeSeiteState extends State<FolgeSeite> with WidgetsBindingObserver {
  PaketProduktion get _plan => widget.geplant;
  late final ErfassteProduktion? _alt = widget.vorhanden;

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
  late final _fertig = TextEditingController(
    text: _entwurf?.fertig ??
        (_alt?.fertigKg == null ? '' : zahlText(_alt!.fertigKg!)),
  );
  late final _bemerkung = TextEditingController(
    text: _entwurf?.bemerkung ?? _alt?.bemerkung ?? '',
  );
  late final _kuerzel = TextEditingController(
    text: _alt?.kuerzel ?? widget.modell.stand.kuerzel,
  );

  /// Der Tag des Folgeschritts: beim Folgeschritt der geplante, beim
  /// Nachtrag heute.
  late final DateTime _tag = _entwurf?.datum ??
      _alt?.folgeTag ??
      (_plan.folgeschritt ? _plan.datum : _heute());

  static DateTime _heute() {
    final j = DateTime.now();
    return DateTime(j.year, j.month, j.day);
  }

  bool _erledigt = false;
  String? _fehler;

  /// Der Abschnitt — aus einem Paket von vor den Nummern der bisherige
  /// Folgeschritt (2).
  int get _abschnitt => _plan.abschnitt ?? 2;

  /// Nur der letzte Abschnitt trägt die Fertigware.
  bool get _mitFertigware => !_plan.fertigwareFolgt;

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
    for (final c in [_start, _ende, _endeVpk, _fertig, _bemerkung, _kuerzel]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _zwischenspeichern() async {
    if (_erledigt || _alt != null) return;
    await widget.modell.entwurfMerken(
      ProduktionsEntwurf(
        produktionId: _plan.id,
        artikelId: _plan.artikelId,
        artikel: _plan.artikel,
        datum: _tag,
        geaendertAm: DateTime.now(),
        fertig: _fertig.text.trim(),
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
    // Die Fertigware gehört nur zum letzten Abschnitt.
    final fertigText = _mitFertigware ? _fertig.text.trim() : '';
    final fertig = fertigText.isEmpty ? null : rechneAus(fertigText);
    final roh = _plan.rohKg;
    final fehler = falsch
        ? 'Bitte die Uhrzeit wie 6:30 oder 0630 eintragen.'
        : fertigText.isNotEmpty && (fertig == null || fertig <= 0)
            ? 'Die Fertigware ist keine Zahl — bitte prüfen.'
            : start == null || ende == null
                ? 'Start und Ende Auflegen gehören dazu.'
                : fertig != null && roh > 0 && fertig > roh
                    ? 'Mehr Fertigware als Rohware geht nicht — bitte prüfen.'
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
        // Beim Nachtrag der Tag der Produktion, beim Folgeschritt seiner.
        datum: _plan.folgeschritt ? _tag : _plan.datum,
        rohKg: roh,
        fertigKg: fertig,
        start: start,
        ende: ende,
        endeVpk: endeVpk,
        kuerzel: kuerzel,
        bemerkung: _leerZuNull(_bemerkung.text),
        erfasstAm: DateTime.now(),
        nurFertigware: !_plan.folgeschritt,
        folgeschritt: _plan.folgeschritt,
        kettenId: _plan.kettenId,
        folgeTag: _tag,
        abschnitt: _abschnitt,
      ),
    );
    if (!mounted) return;
    Navigator.of(context).pop();
    melde(context, 'Teil $_abschnitt erfasst: ${_plan.artikel}');
  }

  Future<void> _loeschen() async {
    final alt = _alt;
    if (alt == null) return;
    final ok = await nachfragen(
      context,
      titel: 'Teil löschen?',
      text: 'Teil $_abschnitt von „${alt.artikel}" wird vom Handy '
          'gelöscht.',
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
    final artikel = widget.modell.stand.paket?.artikelMit(_plan.artikelId);
    final roh = _plan.rohKg;
    final fertig = rechneAus(_fertig.text);
    final ausbeute =
        fertig != null && fertig > 0 && roh > 0 ? fertig / roh : null;
    final dauer = dauerMinuten(_start.text, _ende.text);
    final bisVpk = dauerMinuten(_start.text, _endeVpk.text);
    final unter = [
      tagKurz(_tag),
      '${zahlText(roh)} kg Rohware',
      if (_plan.nachtragen) 'produziert ${tagKurz(_plan.datum)}',
    ].join(' · ');

    return PopScope(
      onPopInvokedWithResult: (weg, _) {
        if (weg) _zwischenspeichern();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            _alt == null
                ? 'Teil $_abschnitt erfassen'
                : 'Teil $_abschnitt ändern',
          ),
          actions: [
            if (_alt != null)
              IconButton(
                tooltip: 'Teil löschen',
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
                  Marke(_plan.abschnittTitel, farbe: f.primary),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      unter,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: f.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
              // Eingestellt wird die Anlage auch im Folgeschritt — darum
              // ganz oben, wie in den anderen Formularen.
              if (artikel != null) ...[
                const SizedBox(height: 12),
                MaschinenKnopf(
                  modell: widget.modell,
                  artikel: artikel,
                  abschnitt: _abschnitt,
                ),
              ],
              const SizedBox(height: 12),
              Flaeche(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Text(
                    _mitFertigware
                        ? 'Rohware und Fleischeinwaage sind schon erfasst. '
                            'Hier die Zeiten des letzten Teils und die '
                            'Fertigware — erst mit ihr zählt die Ausbeute.'
                        : 'Rohware und Fleischeinwaage sind schon erfasst. '
                            'Hier nur die Zeiten dieses Teils — die '
                            'Fertigware kommt im letzten.',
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
                      label: 'Start Auflegen',
                      kennung: 'FolgeStart',
                      plan: _plan.start,
                      onChanged: () => setState(() => _fehler = null),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ZeitFeld(
                      controller: _ende,
                      label: 'Ende Auflegen',
                      kennung: 'FolgeEnde',
                      onChanged: () => setState(() => _fehler = null),
                    ),
                  ),
                ],
              ),
              // Gestartet, noch nicht fertig: wann es nach der Erfahrung
              // dieses Teils fertig ist.
              if (zeitAus(_start.text) != null &&
                  zeitAus(_ende.text) == null) ...[
                const SizedBox(height: 10),
                Builder(
                  builder: (context) {
                    final p = widget.modell.stand.prognose(
                      artikelId: _plan.artikelId,
                      kg: _plan.rohKg,
                      start: _start.text,
                      teil: _abschnitt,
                      bisText: _plan.linienEndeText,
                    );
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          p.minuten == null
                              ? Icons.help_outline
                              : Icons.timer_outlined,
                          size: 20,
                          color: p.minuten == null
                              ? f.onSurfaceVariant
                              : Farben.von(context).warnung,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            p.text,
                            key: const ValueKey('folge-prognose'),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: f.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ],
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: ZeitFeld(
                      controller: _endeVpk,
                      label: _plan.linienEndeText,
                      kennung: 'FolgeVpk',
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
                          if (bisVpk != null)
                            'bis Ende ${dauerText(bisVpk)}',
                          if (dauer == null && bisVpk == null)
                            _mitFertigware
                                ? 'Nach Ende VPK ist die Produktion fertig.'
                                : '${_plan.linienEndeText} ist freiwillig.',
                        ].join('\n'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: f.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (_mitFertigware) ...[
              const SizedBox(height: 16),
              TextField(
                key: const ValueKey('folge-fertig'),
                controller: _fertig,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[\d.,+\-*/ ]')),
                ],
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
                decoration: InputDecoration(
                  labelText: 'Fertigware (kg)',
                  helperText: ausbeute == null
                      ? 'Erst mit ihr zählt die Ausbeute.'
                      : 'Ausbeute ${zahlText(ausbeute * 100)} %',
                ),
                onChanged: (_) => setState(() => _fehler = null),
              ),
              ],
              const SizedBox(height: 12),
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
                  key: const ValueKey('folge-fehler'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: f.error,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(height: 20),
              FilledButton.icon(
                key: const ValueKey('folge-speichern'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(Masse.tippHoehe),
                ),
                onPressed: _speichern,
                icon: const Icon(Icons.check),
                label: Text('Teil $_abschnitt erfassen'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
