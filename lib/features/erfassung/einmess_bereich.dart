import 'package:flutter/material.dart';

import '../../core/theme/app_stil.dart';
import '../../core/ui/bausteine.dart';
import 'einmessung.dart';

/// Wo der Artikel beim Einmessen steht — mit Fortschritt, solange er
/// eingemessen wird.
class EinmessBereich extends StatelessWidget {
  const EinmessBereich({super.key, required this.stand});

  final EinmessStand stand;

  @override
  Widget build(BuildContext context) {
    final s = stand;
    final art = s.eingemessen
        ? StatusArt.ok
        : s.streutZuSehr || s.abweichungAm != null
            ? StatusArt.warnung
            : StatusArt.info;
    return Bereich(
      key: const ValueKey('einmessung'),
      titel: 'Einmessung',
      icon: Icons.straighten,
      aktionen: [StatusMarke(s.kurztext, art: art)],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!s.eingemessen) ...[
            ClipRRect(
              borderRadius: AppMasse.eckenKlein,
              child: LinearProgressIndicator(
                value: s.anzahl / kEinmessenAnzahl,
                minHeight: 6,
              ),
            ),
            const SizedBox(height: 8),
          ],
          Text(einmessText(s)),
        ],
      ),
    );
  }
}
