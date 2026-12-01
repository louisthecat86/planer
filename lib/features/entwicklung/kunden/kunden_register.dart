import 'package:flutter/material.dart';

import '../projekte/projekt_checkliste.dart';
import 'kunden_ansicht.dart';
import 'kunden_modell.dart';

/// Die Kundenordner als Register: oben die Buchstaben zum Aufschlagen,
/// darunter die Ordner nach Buchstaben gruppiert. Buchstaben ohne Kunden
/// sind blass. „Alle" zeigt alles; der Ordner ohne Kunden steht dann am
/// Ende.
class KundenRegister extends StatefulWidget {
  const KundenRegister({
    super.key,
    required this.ordner,
    required this.heute,
    this.aktivitaet = const {},
    this.checklisten,
    this.immerOffen = false,
  });

  final List<KundenOrdner> ordner;
  final DateTime heute;
  final Map<String, DateTime> aktivitaet;
  final Map<String, ProjektCheckStand>? checklisten;

  /// Alle Ordner aufgeklappt — etwa bei einer Suche.
  final bool immerOffen;

  @override
  State<KundenRegister> createState() => _KundenRegisterState();
}

class _KundenRegisterState extends State<KundenRegister> {
  /// Das aufgeschlagene Register — null: alle.
  String? _buchstabe;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final farben = theme.colorScheme;
    final jeBuchstabe = <String, List<KundenOrdner>>{};
    final ohne = <KundenOrdner>[];
    for (final o in widget.ordner) {
      final b = kundenBuchstabe(o.name);
      if (b == null) {
        ohne.add(o);
      } else {
        (jeBuchstabe[b] ??= []).add(o);
      }
    }
    // Ein Buchstabe, der nach einem Filter leer ist, schlägt nichts mehr
    // auf — dann wieder alle.
    final gewaehlt =
        jeBuchstabe.containsKey(_buchstabe) ? _buchstabe : null;

    Widget knopf(String label, String? b, {required bool aktiv}) {
      final an = gewaehlt == b;
      return SizedBox(
        height: 30,
        child: TextButton(
          key: ValueKey(b == null ? 'register-alle' : 'register-$b'),
          style: TextButton.styleFrom(
            minimumSize: Size(b == null ? 48 : 30, 30),
            padding: const EdgeInsets.symmetric(horizontal: 6),
            backgroundColor: an ? farben.primaryContainer : null,
            foregroundColor: an
                ? farben.onPrimaryContainer
                : aktiv
                    ? farben.onSurface
                    : farben.onSurfaceVariant.withValues(alpha: 0.45),
            textStyle: theme.textTheme.labelLarge?.copyWith(
              fontWeight: an ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
          onPressed: aktiv ? () => setState(() => _buchstabe = b) : null,
          child: Text(label),
        ),
      );
    }

    final gruppen = [
      for (final b in kRegisterBuchstaben)
        if (jeBuchstabe[b] case final liste?
            when gewaehlt == null || gewaehlt == b)
          (b, liste),
    ];

    Widget ordnerListe(List<KundenOrdner> liste) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, o) in liste.indexed) ...[
              if (i > 0) const SizedBox(height: 8),
              KundenOrdnerKachel(
                ordner: o,
                heute: widget.heute,
                aktivitaet: widget.aktivitaet,
                checklisten: widget.checklisten,
                immerOffen: widget.immerOffen,
              ),
            ],
          ],
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 2,
          runSpacing: 2,
          children: [
            knopf('Alle', null, aktiv: true),
            for (final b in kRegisterBuchstaben)
              knopf(b, b, aktiv: jeBuchstabe.containsKey(b)),
          ],
        ),
        const SizedBox(height: 8),
        for (final (b, liste) in gruppen) ...[
          Padding(
            key: ValueKey('register-kopf-$b'),
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 6),
            child: Row(
              children: [
                Text(
                  b,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: farben.primary,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(child: Divider(color: farben.outlineVariant)),
              ],
            ),
          ),
          ordnerListe(liste),
        ],
        if (gewaehlt == null && ohne.isNotEmpty) ...[
          const SizedBox(height: 16),
          ordnerListe(ohne),
        ],
      ],
    );
  }
}
