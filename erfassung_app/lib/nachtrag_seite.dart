import 'package:erfassung_format/erfassung_format.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'bausteine.dart';
import 'modell.dart';
import 'stil.dart';

/// Die Fertigware einer Produktion nachtragen, die im Planer schon erfasst
/// ist ([ErfassungsArt.fertigwareNachtragen]) — etwa am Folgetag nach dem
/// Kochen im Beutel und Auszeichnen. Nur die Menge; alles andere steht im
/// Planer. [vorhanden]: ein Nachtrag hier am Handy zum Ändern.
class NachtragSeite extends StatefulWidget {
  const NachtragSeite({
    super.key,
    required this.modell,
    required this.geplant,
    this.vorhanden,
  });

  final ErfassungsModell modell;
  final PaketProduktion geplant;
  final ErfassteProduktion? vorhanden;

  @override
  State<NachtragSeite> createState() => _NachtragSeiteState();
}

class _NachtragSeiteState extends State<NachtragSeite> {
  PaketProduktion get _plan => widget.geplant;

  late final _fertig = TextEditingController(
    text: widget.vorhanden?.fertigKg == null
        ? ''
        : zahlText(widget.vorhanden!.fertigKg!),
  );
  late final _bemerkung = TextEditingController(
    text: widget.vorhanden?.bemerkung ?? '',
  );
  late final _kuerzel = TextEditingController(
    text: widget.vorhanden?.kuerzel ?? widget.modell.stand.kuerzel,
  );

  String? _fehler;

  @override
  void dispose() {
    _fertig.dispose();
    _bemerkung.dispose();
    _kuerzel.dispose();
    super.dispose();
  }

  String? _leerZuNull(String s) => s.trim().isEmpty ? null : s.trim();

  Future<void> _speichern() async {
    final fertig = rechneAus(_fertig.text);
    final roh = _plan.rohKg;
    final fehler = fertig == null || fertig <= 0
        ? 'Bitte die Fertigware (kg) eintragen.'
        : roh > 0 && fertig > roh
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
    await widget.modell.produktionErfassen(
      ErfassteProduktion(
        produktionId: _plan.id,
        artikelId: _plan.artikelId,
        artikel: _plan.artikel,
        datum: _plan.datum,
        rohKg: roh,
        fertigKg: fertig,
        kuerzel: kuerzel,
        bemerkung: _leerZuNull(_bemerkung.text),
        erfasstAm: DateTime.now(),
        nurFertigware: true,
      ),
    );
    if (!mounted) return;
    Navigator.of(context).pop();
    melde(context, 'Fertigware nachgetragen: ${_plan.artikel}');
  }

  Future<void> _loeschen() async {
    final alt = widget.vorhanden;
    if (alt == null) return;
    final ok = await nachfragen(
      context,
      titel: 'Nachtrag löschen?',
      text: 'Die Fertigware von „${alt.artikel}" wird vom Handy gelöscht — '
          'die Produktion steht wieder unter „Fertigware nachtragen".',
      ja: 'Löschen',
      gefaehrlich: true,
    );
    if (!ok) return;
    await widget.modell.produktionLoeschen(alt.produktionId);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final f = theme.colorScheme;
    final roh = _plan.rohKg;
    final fertig = rechneAus(_fertig.text);
    final ausbeute =
        fertig != null && fertig > 0 && roh > 0 ? fertig / roh : null;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Fertigware nachtragen'),
        actions: [
          if (widget.vorhanden != null)
            IconButton(
              tooltip: 'Nachtrag löschen',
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
            Text(
              'Produziert ${tagKurz(_plan.datum)} · '
              '${zahlText(roh)} kg Rohware erfasst',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: f.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            Flaeche(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Text(
                  'Rohware und Zeiten sind im Planer schon erfasst. Hier '
                  'nur die ausgezeichnete Menge eintragen — erst mit ihr '
                  'zählt die Ausbeute.',
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              key: const ValueKey('nachtrag-fertig'),
              controller: _fertig,
              autofocus: widget.vorhanden == null,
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
                    ? null
                    : 'Ausbeute ${zahlText(ausbeute * 100)} %',
              ),
              onChanged: (_) => setState(() => _fehler = null),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _bemerkung,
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
                key: const ValueKey('nachtrag-fehler'),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: f.error,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 20),
            FilledButton.icon(
              key: const ValueKey('nachtrag-speichern'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(Masse.tippHoehe),
              ),
              onPressed: _speichern,
              icon: const Icon(Icons.check),
              label: const Text('Fertigware nachtragen'),
            ),
          ],
        ),
      ),
    );
  }
}
