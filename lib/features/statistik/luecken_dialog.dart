import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../articles/artikel_luecken.dart';
import 'statistik_daten.dart' show StatistikArtikel;

/// Zeigt die Artikel mit Lücken in den Stammdaten — je Artikel, was fehlt
/// und was daraus für die Planung folgt. Ein Klick öffnet die Stammdaten
/// zum Schließen der Lücke; danach ruft [nachAenderung] zum Neuladen.
Future<void> zeigeLueckenArtikel(
  BuildContext context,
  List<StatistikArtikel> artikel, {
  VoidCallback? nachAenderung,
}) async {
  final router = GoRouter.of(context);
  final liste = [...artikel]
    ..sort((a, b) => a.artikelnummer.compareTo(b.artikelnummer));
  final gewaehlt = await showDialog<String>(
    context: context,
    builder: (context) {
      final theme = Theme.of(context);
      final grau = theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      );
      return AlertDialog(
        title: Text(
          liste.length == 1
              ? 'Ein aktiver Artikel mit Lücken'
              : '${liste.length} aktive Artikel mit Lücken',
        ),
        content: SizedBox(
          width: 620,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
              Text(
                'Aktiv: im Zeitraum der Auswertung produziert oder geplant. '
                'Ein Klick öffnet die Stammdaten — dort die Lücke schließen.',
                style: grau,
              ),
              const SizedBox(height: 8),
              for (final a in liste)
                Card(
                  key: ValueKey('luecke-${a.id}'),
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    title: Text('${a.artikelnummer} · ${a.bezeichnung}'),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final l in ArtikelLuecke.values)
                          if (a.luecken.contains(l))
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text.rich(
                                TextSpan(
                                  children: [
                                    TextSpan(
                                      text: l.titel,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    TextSpan(text: ' — ${l.folge}'),
                                  ],
                                ),
                                style: grau,
                              ),
                            ),
                      ],
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.pop(context, a.id),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Schließen'),
          ),
        ],
      );
    },
  );
  if (gewaehlt == null) return;
  await router.pushNamed(
    'articleDetail',
    pathParameters: {'productId': gewaehlt},
  );
  nachAenderung?.call();
}
