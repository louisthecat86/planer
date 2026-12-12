import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/druck/druck_fenster.dart';
import '../../core/providers/database_provider.dart';
import '../../core/providers/daten_waechter.dart';
import '../../core/ui/bausteine.dart';
import '../../core/utils/datum.dart';
import '../../core/utils/fehler_text.dart';
import '../../core/utils/format.dart';
import '../../core/utils/kalenderwoche.dart';
import '../articles/article_detail_providers.dart'
    show productionHistoryProvider;
import '../articles/production_entry_dialog.dart';
import '../bedarf/bedarf_screen.dart' show heuteProvider;
import 'einmessung.dart';
import 'erfassung_druck.dart';
import 'fertigware_offen.dart';
import 'geplante_produktion.dart';

// ---------------------------------------------------------------------------
// Modell + Provider
// ---------------------------------------------------------------------------

/// Die zu erfassende Woche (Montag). Standard: aktuelle Woche.
final erfassungWocheProvider = StateProvider<DateTime>((ref) {
  final now = DateTime.now();
  return tagPlus(now, -(now.weekday - 1));
});

/// Alle geplanten Produktionen (Ketten-Wurzeln) der gewählten Woche,
/// gruppiert nach Wochentag (Mo–Fr). Nur die WURZEL jeder Kette zählt —
/// eine Produktion wird einmal erfasst, nicht je Abteilungsschritt.
final erfassungWocheDatenProvider = FutureProvider<
    Map<DateTime, List<GeplanteProduktion>>>((ref) async {
  final db = ref.watch(databaseProvider);
  // Hält sich selbst aktuell — siehe daten_waechter.dart.
  neuLadenBeiAenderung(ref, db);
  final montag = ref.watch(erfassungWocheProvider);
  return geplanteProduktionenLaden(db, montag, tagPlus(montag, 5));
});

/// Teilabgeschlossene Produktionen: Der Folgeschritt nach dem
/// Zwischenabschluss fehlt noch (fertigware_offen.dart).
final offeneFertigwareProvider =
    FutureProvider.autoDispose<List<OffeneFertigware>>((ref) async {
  final db = ref.watch(databaseProvider);
  neuLadenBeiAenderung(
    ref,
    db,
    tabellen: [db.productionHistory, db.products, db.productSteps],
  );
  return offeneFertigwareLaden(db, heute: ref.watch(heuteProvider));
});

// ---------------------------------------------------------------------------
// Screen
// ---------------------------------------------------------------------------

const _wochentage = ['Montag', 'Dienstag', 'Mittwoch', 'Donnerstag', 'Freitag'];

class ProduktionErfassungScreen extends ConsumerStatefulWidget {
  const ProduktionErfassungScreen({super.key});

  @override
  ConsumerState<ProduktionErfassungScreen> createState() =>
      _ProduktionErfassungScreenState();
}

class _ProduktionErfassungScreenState
    extends ConsumerState<ProduktionErfassungScreen> {
  /// Das Druckfenster ist offen oder wird gerade geöffnet.
  bool _druckLaeuft = false;

  @override
  void initState() {
    super.initState();
    // Beim Öffnen frische Daten ziehen — so erscheinen Produktionen, die
    // gerade erst in der Planung angelegt wurden, sofort, ohne dass man
    // erst die Woche wechseln muss.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.invalidate(erfassungWocheDatenProvider);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final montag = ref.watch(erfassungWocheProvider);
    final async = ref.watch(erfassungWocheDatenProvider);
    final heute = ref.watch(heuteProvider);
    final offen = ref.watch(offeneFertigwareProvider).valueOrNull ?? const [];
    final kw = isoKalenderwoche(montag);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Produktionserfassung'),
        actions: [
          IconButton(
            icon: const Icon(Icons.print),
            tooltip: 'Erfassungsliste drucken',
            onPressed: () => _drucken(montag),
          ),
          // Was an der Anlage mit der App „Planer Erfassung" erfasst wurde,
          // kommt hier herein — der einzige Weg dorthin.
          if (MediaQuery.sizeOf(context).width < 720)
            IconButton(
              icon: const Icon(Icons.phone_android),
              tooltip: 'Vom Handy einlesen',
              onPressed: () => context.pushNamed('handy'),
            )
          else
            TextButton.icon(
              onPressed: () => context.pushNamed('handy'),
              icon: const Icon(Icons.phone_android, size: 18),
              label: const Text('Vom Handy einlesen'),
            ),
          const SizedBox(width: 8),
        ],
        // Die Woche als eigene Leiste unter dem Titel: links und rechts
        // blättern, in der Mitte die Kalenderwoche.
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(48),
          child: Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: theme.colorScheme.outline),
              ),
            ),
            child: Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.chevron_left),
                  tooltip: 'Vorige Woche',
                  onPressed: () => ref
                      .read(erfassungWocheProvider.notifier)
                      .state = tagPlus(montag, -7),
                ),
                Expanded(
                  child: Text(
                    'KW $kw · ab ${_datum(montag)}',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.chevron_right),
                  tooltip: 'Nächste Woche',
                  onPressed: () => ref
                      .read(erfassungWocheProvider.notifier)
                      .state = tagPlus(montag, 7),
                ),
              ],
            ),
          ),
        ),
      ),
      body: async.when(
        // Beim Neuladen bleibt der Stand stehen.
        skipLoadingOnReload: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ListView(
          padding: const EdgeInsets.all(14),
          children: [
            HinweisBox(
              'Fehler: ${fehlerText(e)}',
              art: StatusArt.fehler,
              auswaehlbar: true,
            ),
          ],
        ),
        data: (gruppen) {
          if (gruppen.isEmpty && offen.isEmpty) {
            // ConstrainedBox hat keinen const-Konstruktor — deshalb steht
            // `const` erst innen.
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: const LeerHinweis(
                  'Für diese Woche ist nichts geplant. Sobald im Wochenplan '
                  'Produktionen stehen, erscheinen sie hier zum Erfassen der '
                  'Ist-Daten.',
                  icon: Icons.fact_check_outlined,
                ),
              ),
            );
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
            children: [
              if (offen.isNotEmpty) ...[
                _FertigwareNachtragen(offen: offen),
                const SizedBox(height: 12),
              ],
              for (var i = 0; i < 5; i++)
                ..._tagAbschnitt(
                  tagPlus(montag, i),
                  _wochentage[i],
                  gruppen[tagPlus(montag, i)] ?? const [],
                  heute,
                ),
            ],
          );
        },
      ),
    );
  }

  /// Ein Tag als Bereich — leer, wenn an dem Tag nichts zu erfassen ist.
  List<Widget> _tagAbschnitt(
    DateTime tag,
    String name,
    List<GeplanteProduktion> produktionen,
    DateTime heute,
  ) {
    if (produktionen.isEmpty) return const [];
    // Zu erfassen zuerst; was durch das Einmessen erledigt ist, darunter.
    final offen = [
      for (final p in produktionen)
        if (p.pflicht) p,
    ];
    final eingemessen = [
      for (final p in produktionen)
        if (!p.pflicht) p,
    ];
    final n = offen.length;
    final e = eingemessen.length;

    return [
      Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Bereich(
          titel: '$name, ${_tagMonat(tag)}',
          untertitel: [
            if (n > 0) '$n zu erfassen',
            if (e > 0) '$e durch Einmessen erledigt',
          ].join(' · '),
          aktionen: [
            // Was zu erfassen ist, ist noch nicht erfasst. Liegt der Tag
            // schon zurück, ist das nachzuholen.
            if (n == 0)
              const StatusMarke('nichts zu erfassen', art: StatusArt.ok)
            else if (tag.isBefore(heute))
              const StatusMarke('noch nicht erfasst', art: StatusArt.warnung)
            else if (tag == heute)
              const StatusMarke('heute', art: StatusArt.info),
            const SizedBox(width: 6),
          ],
          innenAbstand: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, prod) in [...offen, ...eingemessen].indexed)
                _ProduktionZeile(
                  prod: prod,
                  erste: i == 0,
                  onErfassen: () => _erfassen(prod),
                ),
            ],
          ),
        ),
      ),
    ];
  }

  /// Öffnet das Druckfenster mit der Erfassungsliste der Woche: die
  /// geplanten Produktionen mit Spalten, in die die Ist-Werte von Hand
  /// kommen.
  Future<void> _drucken(DateTime montag) async {
    // Ein Doppelklick öffnete sonst zwei Fenster.
    if (_druckLaeuft) return;
    _druckLaeuft = true;
    final messenger = ScaffoldMessenger.of(context);
    try {
      // Auf die Liste kommt nur, was zu erfassen ist.
      final gruppen = {
        for (final e in (await ref.read(erfassungWocheDatenProvider.future))
            .entries)
          if (e.value.where((p) => p.pflicht).toList() case final liste
              when liste.isNotEmpty)
            e.key: liste,
      };
      if (!mounted) return;
      await druckFensterOeffnen(
        context,
        erfassungDruckAuftrag(montag: montag, gruppen: gruppen),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 8),
          content: Text(
            'Die Erfassungsliste ließ sich nicht drucken. (${fehlerText(e)})',
          ),
        ),
      );
    } finally {
      _druckLaeuft = false;
    }
  }

  Future<void> _erfassen(GeplanteProduktion prod) async {
    // Dasselbe Formular wie im Artikel. Vorgeschlagen werden die geplante
    // ROHWARE — die Menge der ersten Abteilung, mit allen Teilen — und die
    // geplante Fleischeinwaage; die Fertigmenge wird erst nach dem Wiegen
    // eingetragen.
    final erfasst = await ProductionEntryDialog.show(
      context,
      prod.task.productId,
      vorschlagRohKg: prod.rohKg,
      vorschlagFleischKg: prod.fleischKg,
      vorschlagDatum: prod.task.datum,
      vorschlagStart: prod.task.startZeit,
    );
    if (erfasst) {
      ref.invalidate(erfassungWocheDatenProvider);
      ref.invalidate(productionHistoryProvider(prod.task.productId));
    }
  }
}

/// Eine geplante Produktion als Zeile im Bereich ihres Tages. Antippen
/// öffnet das Formular zum Erfassen.
class _ProduktionZeile extends StatelessWidget {
  const _ProduktionZeile({
    required this.prod,
    required this.erste,
    required this.onErfassen,
  });

  final GeplanteProduktion prod;

  /// Erste Zeile des Tages: ohne Linie darüber — dort steht schon die des
  /// Kopfes.
  final bool erste;
  final VoidCallback onErfassen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final farben = theme.colorScheme;
    final zahlen = theme.textTheme.bodyMedium?.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final pflicht = prod.pflicht;
    final einmessung = prod.einmessung;

    // Material statt Farbe am Container: Die Hover- und Tipp-Welle des
    // InkWell malt auf das nächste Material.
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onErfassen,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.fromLTRB(12, 4, 8, 4),
          decoration: BoxDecoration(
            border: erste
                ? null
                : Border(
                    top: BorderSide(color: farben.outlineVariant),
                  ),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 78,
                child: Text(
                  prod.artikelNummer,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: zahlen?.copyWith(
                    color: farben.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  prod.artikelName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: pflicht ? null : farben.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: _EinmessMarke(prod: prod),
                ),
              ),
              const SizedBox(width: 12),
              Text(
                '${Format.kg(prod.mengeKg)} geplant',
                style: zahlen?.copyWith(color: farben.onSurfaceVariant),
              ),
              const SizedBox(width: 16),
              if (pflicht)
                FilledButton.tonalIcon(
                  onPressed: onErfassen,
                  icon: const Icon(Icons.edit_note, size: 18),
                  label: const Text('Erfassen'),
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                )
              else
                Tooltip(
                  message: 'Eingemessen seit '
                      '${einmessung.seit == null ? '—' : _datum(einmessung.seit!)}'
                      ' — erfassen ist freiwillig.',
                  child: TextButton.icon(
                    onPressed: onErfassen,
                    icon: const Icon(Icons.edit_note, size: 18),
                    label: const Text('Erfassen'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Teilabgeschlossene Produktionen — oben über der Woche, egal welche
/// Woche gewählt ist: Der Folgeschritt läuft oft erst am Folgetag.
class _FertigwareNachtragen extends ConsumerWidget {
  const _FertigwareNachtragen({required this.offen});

  final List<OffeneFertigware> offen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final grau = theme.colorScheme.onSurfaceVariant;
    final zahlen = theme.textTheme.bodyMedium?.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    Future<void> nachtragen(OffeneFertigware o) async {
      final geaendert = await ProductionEntryDialog.show(
        context,
        o.eintrag.productId,
        existing: o.eintrag,
      );
      if (geaendert) {
        ref
          ..invalidate(offeneFertigwareProvider)
          ..invalidate(productionHistoryProvider(o.eintrag.productId));
      }
    }

    return Bereich(
      key: const ValueKey('fertigware-nachtragen'),
      titel: 'Teil offen',
      icon: Icons.subdirectory_arrow_right,
      untertitel: '${offen.length} '
          '${offen.length == 1 ? 'Produktion' : 'Produktionen'} '
          'teilabgeschlossen — erst mit der Fertigware zählt die Ausbeute',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final o in offen)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  SizedBox(
                    width: 90,
                    child: Text(_datum(o.eintrag.datum), style: zahlen),
                  ),
                  SizedBox(
                    width: 64,
                    child: Text(
                      o.artikelNummer,
                      style: zahlen?.copyWith(color: grau),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      o.artikelName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    '${Format.kg(o.eintrag.kgRohware ?? 0)} Rohware · '
                    'Teil ${o.abschnitt.nummer} fehlt',
                    style: zahlen?.copyWith(color: grau),
                  ),
                  const SizedBox(width: 12),
                  FilledButton.tonalIcon(
                    key: ValueKey('nachtragen-${o.eintrag.id}'),
                    onPressed: () => nachtragen(o),
                    icon: const Icon(Icons.edit_note, size: 18),
                    label: Text('Teil ${o.abschnitt.nummer} erfassen'),
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Wo die Produktion beim Einmessen steht: „Einmessen 4/10",
/// „Stichprobe" oder „eingemessen".
class _EinmessMarke extends StatelessWidget {
  const _EinmessMarke({required this.prod});

  final GeplanteProduktion prod;

  @override
  Widget build(BuildContext context) {
    final e = prod.einmessung;
    if (prod.stichprobe) {
      return const StatusMarke(
        'Stichprobe',
        art: StatusArt.info,
        icon: Icons.casino_outlined,
        hinweis: 'Der Artikel ist eingemessen. Diese Produktion ist als '
            'Stichprobe gezogen und bitte voll zu erfassen — so bleibt '
            'sichtbar, ob die Werte noch stimmen.',
      );
    }
    if (e.eingemessen) {
      return const StatusMarke(
        'eingemessen',
        art: StatusArt.ok,
        icon: Icons.check,
        hinweis: 'Leistung und Ausbeute stehen. Diese Produktion muss nicht '
            'erfasst werden.',
      );
    }
    return StatusMarke(
      e.kurztext,
      hinweis: e.streutZuSehr
          ? 'Die letzten $kEinmessenAnzahl Erfassungen streuen noch zu '
              'sehr — weiter voll erfassen.'
          : 'Noch ${e.fehlen} volle Erfassungen (Rohware, Fertigware, Zeit), '
              'bis der Artikel eingemessen ist.',
    );
  }
}

// ---------------------------------------------------------------------------
// Formatierung
// ---------------------------------------------------------------------------

String _zwei(int n) => n.toString().padLeft(2, '0');

/// „14.10."
String _tagMonat(DateTime d) => '${_zwei(d.day)}.${_zwei(d.month)}.';

/// „12.10.2026"
String _datum(DateTime d) => '${_tagMonat(d)}${d.year}';
