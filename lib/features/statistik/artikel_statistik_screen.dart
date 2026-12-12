import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/abteilungen.dart';
import '../../core/providers/database_provider.dart';
import '../../core/services/prozesskette_service.dart';
import '../../core/theme/app_stil.dart';
import '../../core/ui/bausteine.dart';
import '../../core/utils/datum.dart';
import '../../core/utils/fehler_text.dart';
import '../../core/utils/format.dart';
import '../../core/utils/zeit.dart';
import '../erfassung/einmess_bereich.dart';
import '../erfassung/teile_ansicht.dart';
import '../erfassung/teile_auswertung.dart';
import '../whiteboard/whiteboard_provider.dart' show kLetzteProduktionen;
import 'artikel_statistik_daten.dart';
import 'kurz_gesagt.dart';
import 'statistik_daten.dart';
import 'statistik_ueberblick_daten.dart';

/// Die Statistik eines Artikels — im Zeitraum, der in der Statistik
/// gewählt war. Nur lesen; „Stammdaten öffnen" führt zum Pflegen.
class ArtikelStatistikScreen extends ConsumerWidget {
  const ArtikelStatistikScreen({
    super.key,
    required this.productId,
    required this.zeitraum,
    this.vonStammdaten = false,
  });

  final String productId;
  final StatistikZeitraum zeitraum;

  /// Aus den Stammdaten geöffnet — „Stammdaten öffnen" führt dann zurück.
  final bool vonStammdaten;

  Future<void> _stammdaten(BuildContext context, WidgetRef ref) async {
    if (vonStammdaten) {
      context.pop();
      return;
    }
    await context.pushNamed(
      'articleDetail',
      pathParameters: {'productId': productId},
      queryParameters: {'von': 'statistik'},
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
          return _Inhalt(stat: s, zeitraum: zeitraum);
        },
      ),
    );
  }
}

class _Inhalt extends StatelessWidget {
  const _Inhalt({required this.stat, required this.zeitraum});

  final ArtikelStatistik stat;
  final StatistikZeitraum zeitraum;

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
        // Erst in Worten, was man wissen muss — dann die Zahlen.
        _Steckbrief(stat: s),
        const SizedBox(height: 12),
        _AuffaelligBereich(stat: s),
        const SizedBox(height: 12),
        _Kopfzahlen(stat: s),
        const SizedBox(height: 12),
        EinmessBereich(
          stand: s.einmessung,
          productId: s.artikel.id,
          nachAenderung: (c) => c.invalidate(statistikProvider(zeitraum)),
        ),
        const SizedBox(height: 12),
        _PlanungBereich(stat: s, zeitraum: zeitraum),
        const SizedBox(height: 12),
        _PlanIstBereich(stat: s),
        _TeileStatistik(
          productId: s.artikel.id,
          von: sp.von,
          bisExkl: sp.bisExkl,
        ),
        ..._diagramme(context, s),
      ],
    );
  }
}

/// Der Steckbrief: in wenigen Sätzen, was man über den Artikel wissen
/// muss.
class _Steckbrief extends ConsumerWidget {
  const _Steckbrief({required this.stat});

  final ArtikelStatistik stat;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final teile =
        ref.watch(teileAuswertungProvider(stat.artikel.id)).valueOrNull;
    final saetze = steckbrief(stat, teile: teile);
    if (saetze.isEmpty) return const SizedBox.shrink();
    return KurzGesagt(
      saetze,
      key: const ValueKey('artikel-steckbrief'),
      titel: 'Steckbrief',
    );
  }
}

/// Die Teile der Produktion — nur bei Artikeln, die in Teilen laufen.
class _TeileStatistik extends ConsumerWidget {
  const _TeileStatistik({
    required this.productId,
    required this.von,
    required this.bisExkl,
  });

  final String productId;
  final DateTime von;
  final DateTime bisExkl;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(teileAuswertungProvider(productId)).valueOrNull;
    if (t == null || t.leer) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: TeileBereich(
        auswertung: t,
        ausfuehrlich: true,
        von: von,
        bisExkl: bisExkl,
      ),
    );
  }
}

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
    String spanne(ArtikelWert w, String Function(double) f) {
      final n = w.anzahl == 1 ? '1 Produktion' : '${w.anzahl} Produktionen';
      return f(w.min) == f(w.max) ? n : '$n · ${f(w.min)} bis ${f(w.max)}';
    }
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
          unter: s.rohKgGeplant > 0
              ? 'davon ${Format.kg(s.rohKgGeplant)} geplant, nicht gewogen'
              : s.fertigKg > 0
                  ? 'Fertigware ${Format.kg(s.fertigKg)}'
                  : null,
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
class _PlanungBereich extends ConsumerWidget {
  const _PlanungBereich({required this.stat, required this.zeitraum});

  final ArtikelStatistik stat;
  final StatistikZeitraum zeitraum;

  /// Übernimmt die gemessene Leistung als Leistungsdaten der Bratstraße —
  /// nach Rückfrage.
  Future<void> _leistungAnpassen(BuildContext context, WidgetRef ref) async {
    final s = stat;
    final m = s.leistungsMessung;
    final soll = s.artikel.leistungKgH;
    if (m == null || soll == null) return;
    final neu = m.mengeKg / m.minuten * 60;
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Leistung anpassen?'),
        content: SizedBox(
          width: 460,
          child: Text(
            'Die Leistungsdaten der Bratstraße gehen von '
            '${Format.zahl(soll, nachkomma: 0)} auf '
            '${Format.zahl(neu, nachkomma: 0)} kg/h.\n\n'
            'Hinterlegt wird: ${Format.kg(m.mengeKg)} Rohware in '
            '${Zeit.kurz(m.minuten)} — der Schnitt aus ${m.anzahl} '
            'erfassten Produktionen. Die Planung rechnet ab jetzt damit; '
            'schon geplante Karten bleiben, wie sie sind.\n\n'
            'Ändern lässt es sich jederzeit in den Stammdaten.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            key: const ValueKey('leistung-anpassen-ok'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Anpassen'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final db = ref.read(databaseProvider);
    try {
      final schritte = await ProzesskettenService.schritte(db, s.artikel.id);
      final brat = schritte
          .where((x) => x.abteilung == Abteilung.bratstrasse.dbValue)
          .firstOrNull;
      if (brat == null) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Der Artikel hat keinen Schritt an der Bratstraße.'),
          ),
        );
        return;
      }
      await ProzesskettenService.setzeLeistungsdaten(
        db,
        productId: s.artikel.id,
        stepId: brat.id,
        mengeKg: m.mengeKg,
        minuten: m.minuten,
      );
      ref.invalidate(statistikProvider(zeitraum));
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Leistung angepasst: ${Format.zahl(neu, nachkomma: 0)} kg/h.',
          ),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Nicht gespeichert: ${fehlerText(e)}')),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
          '${Format.prozent(planung.mittel)} '
          '${planung.anzahl == 1 ? '(aus der einen erfassten Produktion)' : '(Ø der letzten ${planung.anzahl} Produktionen, höchstens $kLetzteProduktionen)'}.';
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
          '${ist.anzahl == 1 ? '1 Produktion' : '${ist.anzahl} Produktionen'}'
          '. Die Planung nimmt die Zeiten der '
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
      final anpassbar = s.leistungAnpassbar;
      final n = ist.anzahl;
      final basis = 'Leistung: hinterlegt ${Format.zahl(soll, nachkomma: 0)} '
          'kg/h, gemessen Ø ${Format.zahl(ist.mittel, nachkomma: 0)} kg/h '
          'aus ${n == 1 ? '1 Produktion' : '$n Produktionen'}'
          '${abw == null ? '' : ' (${abw >= 0 ? '+' : '−'}'
              '${Format.prozent(abw.abs(), nachkomma: 0)})'}';
      zeilen.add(
        HinweisBox(
          !weit
              ? '$basis — passt.'
              : anpassbar
                  ? '$basis. Mit der gemessenen Leistung rechnet die '
                      'Planung genauer.'
                  : '$basis. Für eine Anpassung sind das noch zu wenige '
                      'Messungen — ab $kArtikelGenugWerte lässt sie sich '
                      'übernehmen.',
          art: !weit
              ? StatusArt.ok
              : anpassbar
                  ? StatusArt.warnung
                  : StatusArt.info,
          aktion: anpassbar
              ? FilledButton.tonal(
                  key: const ValueKey('leistung-anpassen'),
                  onPressed: () => _leistungAnpassen(context, ref),
                  child: const Text('Anpassen'),
                )
              : null,
        ),
      );
    }

    final aus = s.ausbeute;
    if (aus != null && !aus.belastbar) {
      zeilen.add(
        HinweisBox(
          '${aus.anzahl == 1 ? 'Erst 1 Produktion' : 'Erst ${aus.anzahl} '
              'Produktionen'} mit Ausbeute — die Mittelwerte sind noch '
          'unsicher. Ab $kArtikelGenugWerte werden sie belastbar.',
          art: StatusArt.info,
        ),
      );
    }

    return StatistikBereich(
      titel: 'Planung und Wirklichkeit',
      icon: Icons.compare_arrows,
      begriffe: const ['Ausbeute', 'Leistung', 'Leistungsdaten'],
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
    final kurz = kurzPlanIst(pi);
    return StatistikBereich(
      titel: 'Plan gegen Ist',
      icon: Icons.rule,
      kurz: kurz,
      begriffe: const ['Mengentreue', 'Zeittreue'],
      zuklappbar: kurz.isNotEmpty,
      anfangsZu: kurz.isNotEmpty,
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
    return StatistikBereich(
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

// ═══════════════════════════════════════════════════════════════════════
// Verläufe
// ═══════════════════════════════════════════════════════════════════════

/// Ab dieser Breite stehen zwei Diagramme nebeneinander.
const double _zweiSpaltenAb = 900;

/// Die Verläufe — je zwei nebeneinander, wo Platz ist.
List<Widget> _diagramme(BuildContext context, ArtikelStatistik s) {
  final theme = Theme.of(context);
  final planung = s.ausbeutePlanung;
  final soll = s.artikel.leistungKgH;
  final leistung = s.leistung;
  final karten = <Widget>[
    if (s.ausbeuteVerlauf.isNotEmpty)
      StatistikBereich(
        titel: 'Ausbeute je Produktion',
        icon: Icons.percent,
        untertitel: planung == null
            ? null
            : 'Linie: womit die Planung rechnet, Fläche: ±2 Punkte',
        kurz: _kurzVerlauf(
          s.ausbeuteVerlauf,
          bezug: planung?.mittel,
          band: kAusbeuteAbweichung,
          text: (w) => Format.prozent(w),
          bezugName: 'die Planung',
        ),
        begriffe: const ['Ausbeute'],
        zuklappbar: true,
        child: _Verlauf(
          punkte: [
            for (final p in s.ausbeuteVerlauf)
              (datum: p.datum, wert: p.wert * 100),
          ],
          farbe: theme.colorScheme.primary,
          bezug: planung == null ? null : planung.mittel * 100,
          band: kAusbeuteAbweichung * 100,
          obenHoechstens: 100,
          wertText: (w) => '${Format.zahl(w, nachkomma: 1)} %',
          achsenText: (w) => '${w.round()} %',
        ),
      ),
    if (s.leistungVerlauf.isNotEmpty)
      StatistikBereich(
        titel: 'Leistung je Produktion',
        icon: Icons.speed,
        untertitel: soll != null
            ? 'kg Rohware/h — Linie: hinterlegt, Fläche: ±20 %'
            : 'kg Rohware/h — Linie: Ø gemessen, Fläche: ±20 %',
        kurz: _kurzVerlauf(
          s.leistungVerlauf,
          bezug: soll ?? leistung?.mittel,
          band: (soll ?? leistung?.mittel ?? 0) * kLeistungAbweichung,
          text: (w) => '${Format.zahl(w, nachkomma: 0)} kg/h',
          bezugName: soll != null ? 'die Leistungsdaten' : 'der Schnitt',
        ),
        begriffe: const ['Leistung', 'Leistungsdaten'],
        zuklappbar: true,
        child: _Verlauf(
          punkte: s.leistungVerlauf,
          farbe: theme.colorScheme.tertiary,
          bezug: soll ?? leistung?.mittel,
          band: (soll ?? leistung?.mittel ?? 0) * kLeistungAbweichung,
          wertText: (w) => '${Format.zahl(w, nachkomma: 0)} kg/h',
          achsenText: (w) => Format.zahl(w, nachkomma: 0),
        ),
      ),
    if (s.mengeVerlauf.isNotEmpty)
      StatistikBereich(
        titel: 'Rohware je Produktion',
        icon: Icons.scale_outlined,
        untertitel: 'Linie: Ø je Produktion',
        kurz: _kurzVerlauf(
          s.mengeVerlauf,
          bezug: s.mengeVerlauf.fold<double>(0, (x, p) => x + p.wert) /
              s.mengeVerlauf.length,
          text: Format.kg,
          bezugName: 'der Schnitt',
        ),
        zuklappbar: true,
        child: _Verlauf(
          punkte: s.mengeVerlauf,
          farbe: theme.colorScheme.secondary,
          bezug: s.mengeVerlauf
                  .fold<double>(0, (x, p) => x + p.wert) /
              s.mengeVerlauf.length,
          abNull: true,
          wertText: Format.kg,
          achsenText: Format.kg,
        ),
      ),
    // Monate erst, wenn es mehrere gibt — sonst sagt es nichts.
    if (s.mengeJeMonat.length >= 3)
      StatistikBereich(
        titel: 'Rohware je Monat',
        icon: Icons.bar_chart,
        kurz: _kurzMonate(s.mengeJeMonat),
        zuklappbar: true,
        child: _Verlauf(
          punkte: [
            for (final m in s.mengeJeMonat) (datum: m.monat, wert: m.rohKg),
          ],
          farbe: theme.colorScheme.secondary,
          abNull: true,
          monate: true,
          wertText: Format.kg,
          achsenText: Format.kg,
        ),
      ),
  ];
  if (karten.isEmpty) return const [];
  return [
    const SizedBox(height: 12),
    LayoutBuilder(
      builder: (context, c) {
        final zwei = c.maxWidth >= _zweiSpaltenAb;
        if (!zwei) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, k) in karten.indexed) ...[
                if (i > 0) const SizedBox(height: 12),
                k,
              ],
            ],
          );
        }
        final breite = (c.maxWidth - 12) / 2;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final (i, k) in karten.indexed)
              SizedBox(
                // Eine einzelne letzte Karte nimmt die ganze Breite.
                width: i == karten.length - 1 && karten.length.isOdd
                    ? c.maxWidth
                    : breite,
                child: k,
              ),
          ],
        );
      },
    ),
  ];
}

/// „Kurz gesagt" zu einem Verlauf: die letzte Produktion gegen [bezug],
/// wie viele außerhalb von [band] lagen.
List<String> _kurzVerlauf(
  List<ArtikelPunkt> punkte, {
  required double? bezug,
  required String Function(double) text,
  required String bezugName,
  double? band,
}) {
  if (punkte.isEmpty) return const [];
  final letzte = punkte.last;
  final b = bezug;
  final saetze = <String>[];
  if (b == null) {
    saetze.add(
      'Zuletzt ${text(letzte.wert)} am ${Format.datumKurz(letzte.datum)}.',
    );
    return saetze;
  }
  final bnd = band;
  final draussen = bnd == null
      ? 0
      : punkte.where((p) => (p.wert - b).abs() > bnd).length;
  final letzteDraussen = bnd != null && (letzte.wert - b).abs() > bnd;
  saetze.add(
    'Zuletzt ${text(letzte.wert)} am ${Format.datumKurz(letzte.datum)} — '
    '${letzteDraussen ? (letzte.wert > b ? 'deutlich über' : 'deutlich unter') : 'nah an'} '
    '$bezugName (${text(b)}).',
  );
  if (bnd != null) {
    saetze.add(
      draussen == 0
          ? 'Alle ${punkte.length} Produktionen lagen im üblichen Rahmen.'
          : '$draussen von ${punkte.length} Produktionen lagen außerhalb '
              'des üblichen Rahmens (rot markiert).',
    );
  }
  return saetze;
}

/// „Kurz gesagt" zur Rohware je Monat.
List<String> _kurzMonate(List<({DateTime monat, double rohKg})> monate) {
  if (monate.isEmpty) return const [];
  final max = monate.reduce((a, b) => b.rohKg > a.rohKg ? b : a);
  String m(DateTime d) => '${Format.monate[d.month - 1]} ${d.year}';
  return [
    'Am meisten Rohware im ${m(max.monat)}: ${Format.kg(max.rohKg)}.',
  ];
}

/// Ein Verlauf als Linie mit Punkten — die Achse auf die Werte gezoomt,
/// damit kleine Unterschiede sichtbar werden. Mit [bezug] eine
/// gestrichelte Linie, mit [band] eine Fläche ± um sie.
class _Verlauf extends StatelessWidget {
  const _Verlauf({
    required this.punkte,
    required this.farbe,
    required this.wertText,
    required this.achsenText,
    this.bezug,
    this.band,
    this.obenHoechstens,
    this.abNull = false,
    this.monate = false,
  });

  final List<ArtikelPunkt> punkte;
  final Color farbe;
  final String Function(double) wertText;
  final String Function(double) achsenText;
  final double? bezug;
  final double? band;

  /// Die Achse geht nie darüber — etwa 100 %.
  final double? obenHoechstens;

  /// Die Achse beginnt bei 0 — für Mengen.
  final bool abNull;

  /// Beschriftung „11/26" statt „26.11.".
  final bool monate;

  static const double _hoehe = 190;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final farben = theme.colorScheme;
    final achse = TextStyle(
      fontSize: 11,
      color: farben.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final b = bezug;
    final bnd = band;

    // Achse: Werte, Bezug und Band, mit etwas Luft.
    var lo = double.infinity;
    var hi = double.negativeInfinity;
    for (final p in punkte) {
      lo = math.min(lo, p.wert);
      hi = math.max(hi, p.wert);
    }
    if (b != null) {
      lo = math.min(lo, b - (bnd ?? 0));
      hi = math.max(hi, b + (bnd ?? 0));
    }
    final luft = math.max((hi - lo) * 0.25, hi.abs() * 0.02 + 0.5);
    var minY = abNull ? 0.0 : lo - luft;
    var maxY = hi + luft;
    if (!abNull && minY < 0) minY = 0;
    final oben = obenHoechstens;
    if (oben != null && maxY > oben) maxY = oben;
    if (maxY <= minY) maxY = minY + 1;
    final schritt = _schritt(maxY - minY);
    minY = (minY / schritt).floor() * schritt;
    maxY = (maxY / schritt).ceil() * schritt;
    if (oben != null && maxY > oben) maxY = oben;

    final n = punkte.length;
    bool draussen(double y) =>
        b != null && bnd != null && bnd > 0 && (y - b).abs() > bnd;
    String abstand(double y) {
      if (b == null) return '';
      final d = y - b;
      final teil = '${d >= 0 ? '+' : '−'}${wertText(d.abs())} zur Linie';
      return draussen(y) ? '\n$teil · außerhalb des Üblichen' : '\n$teil';
    }

    String label(int i) {
      final d = punkte[i].datum;
      return monate
          ? '${d.month.toString().padLeft(2, '0')}/'
              '${(d.year % 100).toString().padLeft(2, '0')}'
          : Format.datumKurz(d);
    }

    final chart = SizedBox(
      height: _hoehe,
      child: LayoutBuilder(
        builder: (context, c) {
          const links = 52.0;
          final flaeche = math.max(c.maxWidth - links, 1.0);
          final jede = math.max(1, (n * 48 / flaeche).ceil());
          return Padding(
            padding: const EdgeInsets.only(top: 10, right: 12),
            child: LineChart(
              LineChartData(
                minX: n == 1 ? -1 : -0.4,
                maxX: n == 1 ? 1 : n - 0.6,
                minY: minY,
                maxY: maxY,
                lineBarsData: [
                  LineChartBarData(
                    spots: [
                      for (var i = 0; i < n; i++)
                        FlSpot(i.toDouble(), punkte[i].wert),
                    ],
                    color: farbe,
                    barWidth: 2,
                    dotData: FlDotData(
                      getDotPainter: (spot, prozent, linie, index) {
                        // Außerhalb des Üblichen: rot gefüllt. Die letzte
                        // Produktion: größer und gefüllt.
                        if (draussen(spot.y)) {
                          return FlDotCirclePainter(
                            radius: index == n - 1 ? 5.5 : 4.5,
                            color: farben.error,
                            strokeWidth: 2,
                            strokeColor: farben.surface,
                          );
                        }
                        if (index == n - 1) {
                          return FlDotCirclePainter(
                            radius: 5.5,
                            color: farbe,
                            strokeWidth: 2,
                            strokeColor: farben.surface,
                          );
                        }
                        return FlDotCirclePainter(
                          radius: 3.5,
                          color: farben.surface,
                          strokeWidth: 2,
                          strokeColor: farbe,
                        );
                      },
                    ),
                    belowBarData: BarAreaData(
                      show: true,
                      color: farbe.withValues(alpha: 0.08),
                      cutOffY: minY,
                      applyCutOffY: true,
                    ),
                  ),
                ],
                rangeAnnotations: RangeAnnotations(
                  horizontalRangeAnnotations: [
                    if (b != null && bnd != null)
                      HorizontalRangeAnnotation(
                        y1: b - bnd,
                        y2: math.min(b + bnd, maxY),
                        color: farben.primary.withValues(alpha: 0.06),
                      ),
                  ],
                ),
                extraLinesData: ExtraLinesData(
                  horizontalLines: [
                    if (b != null)
                      HorizontalLine(
                        y: b,
                        color: farben.onSurfaceVariant,
                        strokeWidth: 1,
                        dashArray: const [4, 3],
                      ),
                  ],
                ),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(),
                  rightTitles: const AxisTitles(),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: links,
                      interval: schritt,
                      getTitlesWidget: (wert, meta) => SideTitleWidget(
                        meta: meta,
                        fitInside: SideTitleFitInsideData.fromTitleMeta(meta),
                        child: Text(achsenText(wert), style: achse),
                      ),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 24,
                      interval: 1,
                      getTitlesWidget: (wert, meta) {
                        final i = wert.round();
                        if ((wert - i).abs() > 0.01 ||
                            i < 0 ||
                            i >= n ||
                            (n - 1 - i) % jede != 0) {
                          return const SizedBox.shrink();
                        }
                        return SideTitleWidget(
                          meta: meta,
                          space: 6,
                          child: Text(label(i), style: achse),
                        );
                      },
                    ),
                  ),
                ),
                gridData: FlGridData(
                  drawVerticalLine: false,
                  horizontalInterval: schritt,
                  getDrawingHorizontalLine: (_) => FlLine(
                    color: farben.outlineVariant,
                    strokeWidth: 1,
                  ),
                ),
                borderData: FlBorderData(
                  show: true,
                  border: Border(bottom: BorderSide(color: farben.outline)),
                ),
                lineTouchData: LineTouchData(
                  touchTooltipData: LineTouchTooltipData(
                    getTooltipColor: (_) => farben.inverseSurface,
                    tooltipBorderRadius: AppMasse.ecken,
                    fitInsideHorizontally: true,
                    fitInsideVertically: true,
                    getTooltipItems: (spots) => [
                      for (final t in spots)
                        LineTooltipItem(
                          '${label(t.x.round())}\n${wertText(t.y)}'
                          '${abstand(t.y)}',
                          TextStyle(
                            color: farben.onInverseSurface,
                            fontSize: 12,
                            height: 1.35,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              duration: const Duration(milliseconds: 250),
            ),
          );
        },
      ),
    );
    final grau = farben.onSurfaceVariant;
    Widget punkt(Color c) => Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(shape: BoxShape.circle, color: c),
        );
    final legende = TextStyle(fontSize: 11, color: grau);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        chart,
        const SizedBox(height: 6),
        Wrap(
          spacing: 14,
          runSpacing: 4,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                punkt(farbe),
                const SizedBox(width: 4),
                Text('zuletzt', style: legende),
              ],
            ),
            if (b != null && bnd != null && bnd > 0)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  punkt(farben.error),
                  const SizedBox(width: 4),
                  Text('außerhalb des Üblichen', style: legende),
                ],
              ),
            if (b != null)
              Text('- - Linie: Vergleichswert', style: legende),
            Text('Punkt antippen: Tag und Wert', style: legende),
          ],
        ),
      ],
    );
  }
}

/// Eine runde Teilung für etwa vier Abschnitte über [spanne].
double _schritt(double spanne) {
  if (!(spanne > 0)) return 1;
  final roh = spanne / 4;
  final potenz =
      math.pow(10, (math.log(roh) / math.ln10).floor()).toDouble();
  for (final f in const [1.0, 2.0, 2.5, 5.0]) {
    if (roh <= f * potenz) return f * potenz;
  }
  return 10 * potenz;
}
