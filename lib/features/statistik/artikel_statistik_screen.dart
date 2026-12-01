import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/ui/bausteine.dart';
import '../../core/utils/datum.dart';
import '../../core/utils/fehler_text.dart';
import '../../core/utils/format.dart';
import '../../core/utils/zeit.dart';
import '../whiteboard/whiteboard_provider.dart' show kLetzteProduktionen;
import 'artikel_statistik_daten.dart';
import 'statistik_daten.dart';
import 'statistik_diagramme.dart';
import 'statistik_ueberblick_daten.dart';

/// Die Statistik eines Artikels — im Zeitraum, der in der Statistik
/// gewählt war. Nur lesen; „Stammdaten öffnen" führt zum Pflegen.
class ArtikelStatistikScreen extends ConsumerWidget {
  const ArtikelStatistikScreen({
    super.key,
    required this.productId,
    required this.zeitraum,
  });

  final String productId;
  final StatistikZeitraum zeitraum;

  Future<void> _stammdaten(BuildContext context, WidgetRef ref) async {
    await context.pushNamed(
      'articleDetail',
      pathParameters: {'productId': productId},
    );
    // Dort lassen sich Stammdaten pflegen — die ändern die Zahlen.
    ref.invalidate(statistikProvider(zeitraum));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(statistikProvider(zeitraum));
    final stat = async.valueOrNull == null
        ? null
        : werteArtikelAus(async.valueOrNull!, productId);
    final a = stat?.artikel;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          a == null
              ? 'Artikelstatistik'
              : 'Statistik · ${a.artikelnummer} ${a.bezeichnung}',
        ),
        actions: [
          TextButton.icon(
            key: const ValueKey('artikelstatistik-stammdaten'),
            icon: const Icon(Icons.inventory_2_outlined),
            label: const Text('Stammdaten öffnen'),
            onPressed: () => _stammdaten(context, ref),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: async.when(
        skipLoadingOnReload: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Padding(
          padding: const EdgeInsets.all(16),
          child: HinweisBox(
            fehlerText(e),
            art: StatusArt.fehler,
            auswaehlbar: true,
          ),
        ),
        data: (_) {
          final s = stat;
          if (s == null) {
            return const LeerHinweis(
              'Diesen Artikel gibt es nicht mehr.',
              icon: Icons.inventory_2_outlined,
            );
          }
          return _Inhalt(stat: s);
        },
      ),
    );
  }
}

class _Inhalt extends StatelessWidget {
  const _Inhalt({required this.stat});

  final ArtikelStatistik stat;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final grau = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final s = stat;
    final sp = s.spanne;
    final zeitraumText = '${sp.zeitraum.label} · ${Format.datum(sp.von)} bis '
        '${Format.datum(tagPlus(sp.bisExkl, -1))}';
    if (s.leer) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(zeitraumText, style: grau),
          const SizedBox(height: 24),
          const LeerHinweis(
            'Im gewählten Zeitraum ist der Artikel weder geplant noch '
            'erfasst. In der Statistik einen längeren Zeitraum wählen.',
            icon: Icons.query_stats_outlined,
          ),
        ],
      );
    }
    return ListView(
      key: const ValueKey('artikelstatistik'),
      padding: const EdgeInsets.all(16),
      children: [
        Text(zeitraumText, style: grau),
        const SizedBox(height: 10),
        _Kopfzahlen(stat: s),
        const SizedBox(height: 12),
        _PlanungBereich(stat: s),
        if (s.ausbeuteVerlauf.isNotEmpty) ...[
          const SizedBox(height: 12),
          Bereich(
            titel: 'Ausbeute je Produktion',
            icon: Icons.percent,
            untertitel: s.ausbeutePlanung == null
                ? null
                : 'gestrichelt: womit die Planung rechnet',
            child: StatistikSaeulen(
              saeulen: [
                for (final p in s.ausbeuteVerlauf)
                  Saeule(
                    label: Format.datumKurz(p.datum),
                    wert: p.wert * 100,
                    farbe: theme.colorScheme.primary,
                    hinweis: '${Format.tagKurz(p.datum)}: '
                        '${Format.prozent(p.wert)}',
                  ),
              ],
              achsenText: (w) => '${w.round()} %',
              festesMax: 100,
              linie: s.ausbeutePlanung == null
                  ? null
                  : s.ausbeutePlanung!.mittel * 100,
            ),
          ),
        ],
        if (s.leistungVerlauf.isNotEmpty) ...[
          const SizedBox(height: 12),
          Bereich(
            titel: 'Leistung je Produktion',
            icon: Icons.speed,
            untertitel: s.artikel.leistungKgH == null
                ? 'kg Rohware je Stunde an der Bratstraße'
                : 'kg Rohware je Stunde — gestrichelt: hinterlegt',
            child: StatistikSaeulen(
              saeulen: [
                for (final p in s.leistungVerlauf)
                  Saeule(
                    label: Format.datumKurz(p.datum),
                    wert: p.wert,
                    farbe: theme.colorScheme.tertiary,
                    hinweis: '${Format.tagKurz(p.datum)}: '
                        '${Format.zahl(p.wert, nachkomma: 0)} kg/h',
                  ),
              ],
              achsenText: (w) => '${w.round()}',
              linie: s.artikel.leistungKgH,
            ),
          ),
        ],
        if (s.mengeJeMonat.length > 1) ...[
          const SizedBox(height: 12),
          Bereich(
            titel: 'Rohware je Monat',
            icon: Icons.bar_chart,
            child: StatistikSaeulen(
              saeulen: [
                for (final m in s.mengeJeMonat)
                  Saeule(
                    label: _monat(m.monat),
                    wert: m.rohKg,
                    farbe: theme.colorScheme.secondary,
                    hinweis: '${_monat(m.monat)}: ${Format.kg(m.rohKg)}',
                  ),
              ],
              achsenText: Format.kg,
            ),
          ),
        ],
        const SizedBox(height: 12),
        _PlanIstBereich(stat: s),
        const SizedBox(height: 12),
        _AuffaelligBereich(stat: s),
      ],
    );
  }
}

/// „11/26".
String _monat(DateTime m) =>
    '${m.month.toString().padLeft(2, '0')}/${(m.year % 100).toString().padLeft(2, '0')}';

/// Kopfzahlen in Kacheln.
class _Kopfzahlen extends StatelessWidget {
  const _Kopfzahlen({required this.stat});

  final ArtikelStatistik stat;

  @override
  Widget build(BuildContext context) {
    final s = stat;
    final aus = s.ausbeute;
    final leist = s.leistung;
    final nach = s.nachlauf;
    final abstand = s.abstandTage;
    final zuletzt = s.zuletzt;
    String spanne(ArtikelWert w, String Function(double) f) =>
        '${w.anzahl}× · ${f(w.min)} bis ${f(w.max)}';
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        _Zahl(
          titel: 'Produktionen',
          wert: '${s.produktionsTage}',
          unter: zuletzt == null
              ? '${s.karten} im Board, nichts erfasst'
              : 'zuletzt ${Format.tagKurz(zuletzt)}',
        ),
        _Zahl(
          titel: 'Rohware',
          wert: Format.kg(s.rohKg),
          unter: s.fertigKg > 0 ? 'Fertigware ${Format.kg(s.fertigKg)}' : null,
        ),
        _Zahl(
          titel: 'Ø Ausbeute',
          wert: aus == null ? '—' : Format.prozent(aus.mittel),
          unter: aus == null ? 'nicht erfasst' : spanne(aus, Format.prozent),
        ),
        _Zahl(
          titel: 'Ø Leistung',
          wert: leist == null
              ? '—'
              : '${Format.zahl(leist.mittel, nachkomma: 0)} kg/h',
          unter: leist == null
              ? 'ohne Zeit erfasst'
              : spanne(leist, (x) => Format.zahl(x, nachkomma: 0)),
        ),
        _Zahl(
          titel: 'Ø Nachlauf',
          wert: nach == null ? '—' : Zeit.lang(nach.mittel),
          unter: nach == null
              ? 'bis Verpackung'
              : spanne(nach, Zeit.kurz),
        ),
        _Zahl(
          titel: 'Rhythmus',
          wert: abstand == null ? '—' : _rhythmus(abstand),
          unter: 'typischer Abstand',
        ),
      ],
    );
  }
}

String _rhythmus(double tage) {
  final t = tage.round();
  if (t <= 1) return 'täglich';
  if (t == 7) return 'wöchentlich';
  if (t % 7 == 0) return 'alle ${t ~/ 7} Wochen';
  return 'alle $t Tage';
}

class _Zahl extends StatelessWidget {
  const _Zahl({required this.titel, required this.wert, this.unter});

  final String titel;
  final String wert;
  final String? unter;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final grau = theme.colorScheme.onSurfaceVariant;
    final u = unter;
    return SizedBox(
      width: 190,
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                titel,
                style: theme.textTheme.labelMedium?.copyWith(color: grau),
              ),
              const SizedBox(height: 4),
              Text(
                wert,
                style: theme.textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
              if (u != null) ...[
                const SizedBox(height: 2),
                Text(
                  u,
                  style: theme.textTheme.bodySmall?.copyWith(color: grau),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Womit die Planung rechnet — und was gemessen ist.
class _PlanungBereich extends StatelessWidget {
  const _PlanungBereich({required this.stat});

  final ArtikelStatistik stat;

  @override
  Widget build(BuildContext context) {
    final s = stat;
    final planung = s.ausbeutePlanung;
    final juengst = s.ausbeuteJuengst;
    final drift = s.ausbeuteDrift;
    final soll = s.artikel.leistungKgH;
    final ist = s.leistung;
    final abw = s.leistungAbweichung;
    final zeilen = <Widget>[];

    if (planung == null) {
      zeilen.add(
        const HinweisBox(
          'Ausbeute: Ohne erfasste Fertigware rechnet die Planung ohne '
          'Verlust — oder mit dem, was im Planen-Fenster eingetragen wird.',
          art: StatusArt.warnung,
        ),
      );
    } else {
      final text = 'Ausbeute: Die Planung rechnet mit '
          '${Format.prozent(planung.mittel)} (Ø der letzten '
          '${planung.anzahl} von höchstens $kLetzteProduktionen '
          'Produktionen).';
      zeilen.add(
        HinweisBox(
          drift == null || juengst == null
              ? text
              : '$text Die letzten ${juengst.anzahl} lagen bei '
                  '${Format.prozent(juengst.mittel)} — '
                  '${drift > 0 ? 'besser' : 'schlechter'} um '
                  '${Format.zahl(drift.abs() * 100, nachkomma: 1)} Punkte.',
          art: drift == null
              ? StatusArt.ok
              : drift > 0
                  ? StatusArt.info
                  : StatusArt.warnung,
        ),
      );
    }

    if (soll == null && ist == null) {
      zeilen.add(
        const HinweisBox(
          'Leistung: weder Leistungsdaten hinterlegt noch Produktionen mit '
          'Zeit erfasst — die Planung setzt einen Platzhalter an.',
          art: StatusArt.warnung,
        ),
      );
    } else if (soll == null) {
      zeilen.add(
        HinweisBox(
          'Leistung: keine Leistungsdaten hinterlegt — gemessen sind '
          'Ø ${Format.zahl(ist!.mittel, nachkomma: 0)} kg/h aus '
          '${ist.anzahl} Produktionen. Die Planung nimmt die Zeiten der '
          'erfassten Produktionen.',
          art: StatusArt.info,
        ),
      );
    } else if (ist == null) {
      zeilen.add(
        HinweisBox(
          'Leistung: hinterlegt sind ${Format.zahl(soll, nachkomma: 0)} '
          'kg/h — gemessen ist noch nichts (keine Produktion mit Zeit).',
          art: StatusArt.info,
        ),
      );
    } else {
      final weit = abw != null && abw.abs() >= kLeistungAbweichung;
      zeilen.add(
        HinweisBox(
          'Leistung: hinterlegt ${Format.zahl(soll, nachkomma: 0)} kg/h, '
          'gemessen Ø ${Format.zahl(ist.mittel, nachkomma: 0)} kg/h aus '
          '${ist.anzahl} Produktionen'
          '${abw == null ? '' : ' (${abw >= 0 ? '+' : '−'}'
              '${Format.prozent(abw.abs(), nachkomma: 0)})'}'
          '${weit ? ' — die Leistungsdaten im Artikel anpassen, dann '
              'rechnet die Planung genauer.' : '.'}',
          art: weit ? StatusArt.warnung : StatusArt.ok,
        ),
      );
    }

    final aus = s.ausbeute;
    if (aus != null && !aus.belastbar) {
      zeilen.add(
        HinweisBox(
          'Erst ${aus.anzahl} Produktionen mit Ausbeute — die Mittelwerte '
          'sind noch unsicher. Ab $kArtikelGenugWerte werden sie '
          'belastbar.',
          art: StatusArt.info,
        ),
      );
    }

    return Bereich(
      titel: 'Planung und Wirklichkeit',
      icon: Icons.compare_arrows,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, z) in zeilen.indexed) ...[
            if (i > 0) const SizedBox(height: 8),
            z,
          ],
        ],
      ),
    );
  }
}

String _abweichung(double? a) {
  if (a == null) return '—';
  final p = Format.prozent(a.abs(), nachkomma: 0);
  return a >= 0 ? '+$p' : '−$p';
}

/// Plan gegen Ist dieses Artikels.
class _PlanIstBereich extends StatelessWidget {
  const _PlanIstBereich({required this.stat});

  final ArtikelStatistik stat;

  @override
  Widget build(BuildContext context) {
    final pi = stat.planIst;
    final menge = pi.mengentreue;
    final zeit = pi.zeittreue;
    final abw = pi.abweichungen;
    final satz = pi.produktionen == 0
        ? 'Keine erfasste Produktion zum Vergleich.'
        : [
            if (menge != null)
              'Rohware im Band (±${Format.prozent(kMengenBand, nachkomma: 0)})'
                  ': ${Format.prozent(menge, nachkomma: 0)}',
            if (zeit != null)
              'Dauer im Band (±${Format.prozent(kZeitBand, nachkomma: 0)})'
                  ': ${Format.prozent(zeit, nachkomma: 0)}',
            if (pi.ungeplant > 0) '${pi.ungeplant} ohne Karte im Board',
            if (menge == null && zeit == null)
              'Zu den Erfassungen fehlen Plan oder Ist',
          ].join(' · ');
    return Bereich(
      titel: 'Plan gegen Ist',
      icon: Icons.rule,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(satz),
          if (abw.isNotEmpty) ...[
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                headingRowHeight: 34,
                dataRowMinHeight: 30,
                dataRowMaxHeight: 40,
                columnSpacing: 20,
                columns: const [
                  DataColumn(label: Text('Tag')),
                  DataColumn(label: Text('Rohware Plan'), numeric: true),
                  DataColumn(label: Text('Ist'), numeric: true),
                  DataColumn(label: Text('Abw.'), numeric: true),
                  DataColumn(label: Text('Dauer Plan'), numeric: true),
                  DataColumn(label: Text('Ist'), numeric: true),
                  DataColumn(label: Text('Abw.'), numeric: true),
                ],
                rows: [
                  for (final p in abw)
                    DataRow(
                      cells: [
                        DataCell(Text(Format.tagKurz(p.datum))),
                        DataCell(
                          Text(p.planKg == null ? '—' : Format.kg(p.planKg!)),
                        ),
                        DataCell(
                          Text(p.istKg == null ? '—' : Format.kg(p.istKg!)),
                        ),
                        DataCell(Text(_abweichung(p.mengeAbweichung))),
                        DataCell(Text(Zeit.kurz(p.planMinuten))),
                        DataCell(Text(Zeit.kurz(p.istMinuten))),
                        DataCell(Text(_abweichung(p.zeitAbweichung))),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Was an Stammdaten und Erfassungen fehlt oder nicht stimmt.
class _AuffaelligBereich extends StatelessWidget {
  const _AuffaelligBereich({required this.stat});

  final ArtikelStatistik stat;

  @override
  Widget build(BuildContext context) {
    final s = stat;
    final punkte = <(String, StatusArt)>[
      for (final l in s.artikel.luecken)
        ('${l.titel}: ${l.folge}', StatusArt.warnung),
      if (s.unplausibel > 0)
        (
          '${s.unplausibel} ${s.unplausibel == 1 ? 'Erfassung hat' : 'Erfassungen haben'} '
              'eine Ausbeute, die nicht stimmen kann (kein oder voller '
              'Verlust) — sie zählt nirgends mit. In der Erfassung '
              'prüfen.',
          StatusArt.warnung,
        ),
      if (s.ohneZeit > 0)
        (
          '${s.ohneZeit} ${s.ohneZeit == 1 ? 'Erfassung hat' : 'Erfassungen haben'} '
              'Rohware, aber keine Zeit — für Leistung und Dauer fehlen '
              'sie.',
          StatusArt.info,
        ),
    ];
    return Bereich(
      titel: 'Auffälligkeiten',
      icon: Icons.fact_check_outlined,
      child: punkte.isEmpty
          ? const HinweisBox(
              'Nichts auffällig — Stammdaten vollständig, Erfassungen '
              'plausibel.',
              art: StatusArt.ok,
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, (text, art)) in punkte.indexed) ...[
                  if (i > 0) const SizedBox(height: 8),
                  HinweisBox(text, art: art),
                ],
              ],
            ),
    );
  }
}
