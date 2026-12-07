import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/database_provider.dart';
import '../../core/providers/daten_waechter.dart';
import '../../core/theme/app_stil.dart';
import '../../core/ui/bausteine.dart';
import '../../core/ui/fehler_anzeige.dart';
import '../../core/ui/rueckgaengig.dart';
import '../../core/utils/format.dart';
import 'einmessung.dart';

/// Wo jeder Artikel beim Einmessen steht und welche Produktion zu erfassen
/// ist — fürs Board. Lädt neu, sobald sich Historie, Planung oder der Tag
/// zum Neu-Einmessen ändern.
final einmessLageProvider =
    FutureProvider.autoDispose<EinmessLage>((ref) async {
  final db = ref.watch(databaseProvider);
  neuLadenBeiAenderung(
    ref,
    db,
    tabellen: [db.productionHistory, db.productionTasks, db.appSettings],
  );
  return einmessLageLaden(db);
});

/// Wo der Artikel beim Einmessen steht — mit Fortschritt, solange er
/// eingemessen wird. Mit [productId] gibt es „Neu einmessen";
/// [nachAenderung] lädt danach die Ansicht neu.
class EinmessBereich extends ConsumerWidget {
  const EinmessBereich({
    super.key,
    required this.stand,
    this.productId,
    this.nachAenderung,
  });

  final EinmessStand stand;
  final String? productId;
  /// Bekommt den Container statt des `ref`: „Rückgängig" kann kommen,
  /// wenn die Ansicht schon zu ist.
  final void Function(ProviderContainer container)? nachAenderung;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = stand;
    final art = s.eingemessen
        ? StatusArt.ok
        : s.streutZuSehr || s.abweichungAm != null
            ? StatusArt.warnung
            : StatusArt.info;
    final id = productId;
    // Neu einmessen hat nur Sinn, wenn schon etwas zählt.
    final neuMoeglich = id != null && s.anzahl > 0;
    return Bereich(
      key: const ValueKey('einmessung'),
      titel: 'Einmessung',
      icon: Icons.straighten,
      aktionen: [
        if (neuMoeglich)
          Tooltip(
            message: 'Ab heute zählen nur noch neue Erfassungen — etwa nach '
                'einem Umbau der Anlage oder einer geänderten Rezeptur.',
            child: TextButton(
              key: const ValueKey('neu-einmessen'),
              onPressed: () => _neuEinmessen(context, ref, id),
              child: const Text('Neu einmessen'),
            ),
          ),
        StatusMarke(s.kurztext, art: art),
      ],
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
          if (s.dauerPruefungen.isNotEmpty) ...[
            const SizedBox(height: 12),
            _DauerPruefungen(pruefungen: s.dauerPruefungen),
          ],
        ],
      ),
    );
  }

  /// Ohne Rückfrage — wer sich verklickt hat, nimmt es unten zurück.
  Future<void> _neuEinmessen(
    BuildContext context,
    WidgetRef ref,
    String id,
  ) async {
    final db = ref.read(databaseProvider);
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    try {
      final vorher = await neuEinmessenSetzen(db, id, DateTime.now());
      nachAenderung?.call(container);
      geloeschtMelden(
        messenger,
        text: 'Der Artikel wird ab heute neu eingemessen.',
        zurueck: () async {
          await neuEinmessenSetzen(db, id, vorher);
          nachAenderung?.call(container);
        },
      );
    } catch (e) {
      fehlerMelden(e, wobei: 'Neu einmessen fehlgeschlagen');
    }
  }
}

/// Die letzten Kurz-Erfassungen: Dauer gegen erwartet (geplante Rohware ÷
/// eingemessene Leistung). Ein Trend ist so zu sehen, bevor
/// [kDauerAbweichungFolge]-mal in Folge neu einmessen lässt.
class _DauerPruefungen extends StatelessWidget {
  const _DauerPruefungen({required this.pruefungen});

  final List<DauerPruefung> pruefungen;

  static String _hm(double minuten) {
    final m = minuten.round();
    return '${m ~/ 60}:${(m % 60).toString().padLeft(2, '0')} h';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final grau = theme.colorScheme.onSurfaceVariant;
    final warnung = AppFarben.von(context).warnung;
    final zahlen = theme.textTheme.bodySmall?.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Column(
      key: const ValueKey('dauer-pruefungen'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Kurz-Erfassungen: Dauer gegen erwartet',
          style: theme.textTheme.labelLarge,
        ),
        const SizedBox(height: 4),
        for (final d in pruefungen.reversed)
          Builder(
            builder: (context) {
              final abw = d.sollMinuten <= 0
                  ? 0.0
                  : d.istMinuten / d.sollMinuten - 1;
              final daneben = abw.abs() > kStichprobeAbweichung;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    SizedBox(
                      width: 82,
                      child: Text(Format.datum(d.datum), style: zahlen),
                    ),
                    Expanded(
                      child: Text(
                        '${_hm(d.istMinuten)} statt ${_hm(d.sollMinuten)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: zahlen?.copyWith(color: grau),
                      ),
                    ),
                    Text(
                      '${abw >= 0 ? '+' : '−'}'
                      '${Format.prozent(abw.abs(), nachkomma: 0)}',
                      style: zahlen?.copyWith(
                        color: daneben ? warnung : grau,
                        fontWeight: daneben ? FontWeight.w700 : null,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        Text(
          'Über ${Format.prozent(kStichprobeAbweichung, nachkomma: 0)} ist '
          'hervorgehoben; $kDauerAbweichungFolge-mal in Folge lässt neu '
          'einmessen.',
          style: theme.textTheme.bodySmall?.copyWith(color: grau),
        ),
      ],
    );
  }
}

