import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/ui/bausteine.dart';
import '../../core/utils/datum.dart';
import '../../core/utils/fehler_text.dart';
import '../../core/utils/format.dart';
import '../bedarf/bedarf_screen.dart' show heuteProvider;
import '../statistik/statistik_ueberblick_daten.dart' show Ampel;
import 'assistent_antworten.dart';
import 'assistent_dienst.dart';
import 'assistent_fragen.dart';

/// Der Assistent: links die Fragen und ein Suchfeld, rechts die Antwort.
///
/// Keine KI — ein fester Katalog von Fragen, jede mit einer Rechnung aus
/// den Daten des Planers. Er ändert nichts; die Antwort zeigt, wohin man
/// zum Handeln geht.
class AssistentScreen extends ConsumerStatefulWidget {
  const AssistentScreen({super.key});

  @override
  ConsumerState<AssistentScreen> createState() => _AssistentScreenState();
}

class _AssistentScreenState extends ConsumerState<AssistentScreen> {
  final _suche = TextEditingController();
  AssistentFrage? _frage;
  DateTime? _tag;
  int _tage = kAssistentStandardTage;

  /// Unter dieser Breite stehen Fragen und Antwort untereinander.
  static const double _schmalUnter = 900;

  @override
  void dispose() {
    _suche.dispose();
    super.dispose();
  }

  /// Wählt [frage] — mit Tag und Zeitraum aus der Suche, sonst den
  /// bisherigen Tag oder den nächsten Arbeitstag und den bisherigen
  /// Zeitraum, wenn er zur Frage passt, sonst ihren Standard.
  void _waehle(AssistentFrage frage, {DateTime? tag, int? tage}) {
    final heute = ref.read(heuteProvider);
    setState(() {
      _frage = frage;
      _tag = tag ?? _tag ?? naechsterArbeitstag(heute);
      _tage = tage ??
          (frage.tageAuswahl.contains(_tage) ? _tage : frage.standardTage);
    });
  }

  void _suchen(String text) {
    final treffer = erkenneFragen(text, heute: ref.read(heuteProvider));
    if (treffer.isEmpty) return;
    final t = treffer.first;
    _waehle(t.frage, tag: t.tag, tage: t.tage);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Assistent')),
      body: LayoutBuilder(
        builder: (context, c) {
          final fragen = _FragenListe(
            suche: _suche,
            gewaehlt: _frage,
            onSuche: (_) => setState(() {}),
            onSuchen: _suchen,
            onWaehle: (t) => _waehle(t.frage, tag: t.tag, tage: t.tage),
          );
          final antwort = _AntwortBereich(
            frage: _frage,
            tag: _tag,
            tage: _tage,
            onTag: (t) => setState(() => _tag = t),
            onTage: (n) => setState(() => _tage = n),
          );
          if (c.maxWidth < _schmalUnter) {
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [fragen, const SizedBox(height: 16), antwort],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 380,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 8, 16),
                  children: [fragen],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(8, 16, 16, 16),
                  children: [antwort],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Das Suchfeld und darunter die Fragen — alle nach Gruppen oder, mit
/// Suchtext, die passenden.
class _FragenListe extends ConsumerWidget {
  const _FragenListe({
    required this.suche,
    required this.gewaehlt,
    required this.onSuche,
    required this.onSuchen,
    required this.onWaehle,
  });

  final TextEditingController suche;
  final AssistentFrage? gewaehlt;
  final ValueChanged<String> onSuche;
  final ValueChanged<String> onSuchen;
  final ValueChanged<FrageTreffer> onWaehle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final grau = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final text = suche.text.trim();
    final treffer = text.isEmpty
        ? const <FrageTreffer>[]
        : erkenneFragen(text, heute: ref.watch(heuteProvider));

    Widget eintrag(FrageTreffer t, {String? titel}) => Card(
          key: ValueKey('assistent-frage-${t.frage.name}'),
          margin: const EdgeInsets.only(bottom: 6),
          color: t.frage == gewaehlt
              ? theme.colorScheme.primaryContainer
              : null,
          child: ListTile(
            dense: true,
            title: Text(titel ?? t.frage.titel),
            subtitle: Text(t.frage.erklaerung, style: grau),
            onTap: () => onWaehle(t),
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const ValueKey('assistent-suche'),
          controller: suche,
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            labelText: 'Frage oder Stichwort',
            hintText: 'etwa „Was geht am Freitag noch?"',
            suffixIcon: text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Leeren',
                    icon: const Icon(Icons.clear),
                    onPressed: () {
                      suche.clear();
                      onSuche('');
                    },
                  ),
          ),
          onChanged: onSuche,
          onSubmitted: onSuchen,
        ),
        const SizedBox(height: 12),
        if (text.isNotEmpty) ...[
          Text(
            treffer.isEmpty
                ? 'Dazu kenne ich keine Frage — unten alle Fragen.'
                : 'Passende Fragen — Enter wählt die erste:',
            style: grau,
          ),
          const SizedBox(height: 6),
          for (final t in treffer)
            eintrag(
              t,
              titel: frageText(t.frage, tag: t.anfrage.tag, tage: t.tage),
            ),
          if (treffer.isNotEmpty) const SizedBox(height: 12),
        ],
        if (text.isEmpty || treffer.isEmpty)
          for (final g in AssistentGruppe.values) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 6),
              child: Text(
                g.label.toUpperCase(),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  letterSpacing: 0.6,
                ),
              ),
            ),
            for (final f in AssistentFrage.values)
              if (f.gruppe == g) eintrag(FrageTreffer(frage: f, punkte: 0)),
          ],
      ],
    );
  }
}

/// Rechts: die gewählte Frage mit ihren Angaben und die Antwort.
class _AntwortBereich extends ConsumerWidget {
  const _AntwortBereich({
    required this.frage,
    required this.tag,
    required this.tage,
    required this.onTag,
    required this.onTage,
  });

  final AssistentFrage? frage;
  final DateTime? tag;
  final int tage;
  final ValueChanged<DateTime> onTag;
  final ValueChanged<int> onTage;

  Future<void> _tagWaehlen(BuildContext context, DateTime heute) async {
    final gewaehlt = await showDatePicker(
      context: context,
      initialDate: tag ?? heute,
      firstDate: tagPlus(heute, -60),
      lastDate: tagPlus(heute, 365),
    );
    if (gewaehlt != null) onTag(tagOhneZeit(gewaehlt));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = frage;
    if (f == null) {
      return const Padding(
        padding: EdgeInsets.only(top: 48),
        child: LeerHinweis(
          'Links eine Frage wählen — oder oben eintippen, was du wissen '
          'willst.',
          icon: Icons.support_agent_outlined,
        ),
      );
    }
    final theme = Theme.of(context);
    final heute = ref.watch(heuteProvider);
    final t = tag;
    final anfrage = (
      frage: f,
      tag: f.mitTag ? t : null,
      tage: f.mitTagen ? tage : null,
    );
    final tagesAuswahl = arbeitstageAb(heute);
    final antwort = ref.watch(assistentAntwortProvider(anfrage));

    return Bereich(
      titel: frageText(f, tag: anfrage.tag, tage: anfrage.tage),
      icon: Icons.support_agent_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            f.erklaerung,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (f.mitTag) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final d in tagesAuswahl)
                  ChoiceChip(
                    label: Text(
                      d == tagOhneZeit(heute)
                          ? 'Heute'
                          : Format.tagKurz(d),
                    ),
                    selected: t != null && tagOhneZeit(t) == d,
                    onSelected: (_) => onTag(d),
                  ),
                if (t != null && !tagesAuswahl.contains(tagOhneZeit(t)))
                  ChoiceChip(
                    label: Text(Format.tagKurz(t)),
                    selected: true,
                    onSelected: (_) {},
                  ),
                IconButton(
                  tooltip: 'Anderen Tag wählen',
                  icon: const Icon(Icons.calendar_month_outlined),
                  onPressed: () => _tagWaehlen(context, heute),
                ),
              ],
            ),
          ],
          if (f.mitTagen) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              children: [
                for (final n in f.tageAuswahl)
                  ChoiceChip(
                    label: Text(zeitraumText(n)),
                    selected: tage == n,
                    onSelected: (_) => onTage(n),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          antwort.when(
            skipLoadingOnReload: true,
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: LinearProgressIndicator(),
            ),
            error: (e, _) => HinweisBox(
              fehlerText(e),
              art: StatusArt.fehler,
              auswaehlbar: true,
            ),
            data: (a) => _AntwortAnsicht(antwort: a),
          ),
        ],
      ),
    );
  }
}

StatusArt _statusArt(Ampel a) => switch (a) {
      Ampel.gut => StatusArt.ok,
      Ampel.warnung => StatusArt.warnung,
      Ampel.kritisch => StatusArt.fehler,
      Ampel.neutral => StatusArt.info,
    };

/// Eine Antwort: Satz, Tabelle, Hinweise, wie gerechnet wurde, Wege.
class _AntwortAnsicht extends StatelessWidget {
  const _AntwortAnsicht({required this.antwort});

  final AssistentAntwort antwort;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final grau = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final a = antwort;
    final tabelle = a.tabelle;
    return Column(
      key: const ValueKey('assistent-antwort'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HinweisBox(
          a.kernsatz,
          art: _statusArt(a.ampel),
          auswaehlbar: true,
          gross: true,
        ),
        if (tabelle != null) ...[
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              headingRowHeight: 36,
              dataRowMinHeight: 32,
              dataRowMaxHeight: 56,
              columnSpacing: 20,
              columns: [
                for (final (i, s) in tabelle.spalten.indexed)
                  DataColumn(
                    label: Text(s),
                    numeric: tabelle.rechts.contains(i),
                  ),
              ],
              rows: [
                for (final z in tabelle.zeilen)
                  DataRow(
                    cells: [
                      for (final zelle in z)
                        DataCell(
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 320),
                            child: Text(zelle),
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ],
        for (final h in a.hinweise) ...[
          const SizedBox(height: 8),
          HinweisBox(h, art: StatusArt.warnung),
        ],
        if (a.aktionen.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final x in a.aktionen)
                OutlinedButton.icon(
                  icon: const Icon(Icons.arrow_forward, size: 18),
                  label: Text(x.label),
                  onPressed: () =>
                      context.goNamed(x.route, queryParameters: x.query),
                ),
            ],
          ),
        ],
        if (a.soGerechnet.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('So gerechnet', style: theme.textTheme.labelLarge),
          const SizedBox(height: 4),
          for (final s in a.soGerechnet)
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Text('• $s', style: grau),
            ),
        ],
      ],
    );
  }
}
