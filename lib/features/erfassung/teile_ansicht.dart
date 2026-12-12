import 'package:flutter/material.dart';

import '../../core/constants/abteilungen.dart';
import '../../core/constants/linien_ende.dart';
import '../../core/theme/app_stil.dart';
import '../../core/ui/bausteine.dart';
import '../../core/utils/format.dart';
import '../../core/utils/zeit.dart';
import '../statistik/kurz_gesagt.dart' show BegriffInfo;
import 'teile_auswertung.dart';

// Anzeige der Teile einer Produktion: die Kennzahlen je Teil (Artikel und
// Artikelstatistik), der Verlauf (Artikelstatistik) und die Teile einer
// einzelnen Produktion (aufgeklappt in „Vergangene Produktionen").

/// „Teil 2 · Braten" — der Name ist der erste Prozessschritt, sonst die
/// Abteilung.
String teilTitel(Abschnitt a) {
  var name = a.name;
  if (name == null && a.schritte.isNotEmpty) {
    for (final abt in Abteilung.values) {
      if (abt.dbValue == a.schritte.first.abteilung) name = abt.anzeigeName;
    }
  }
  return name == null ? 'Teil ${a.nummer}' : 'Teil ${a.nummer} · $name';
}

String _min(num? m) => m == null ? '—' : Zeit.lang(m.toDouble());

String _kgh(double? k) => k == null ? '—' : '${Format.menge(k)} kg/h';

/// Ende Teil n bzw. Ende VPK — kurz für Spalten.
String _bisText(Abschnitt a) => a.letzter ? 'bis VPK' : 'bis Ende';

const List<FontFeature> _ziffern = [FontFeature.tabularFigures()];

/// Die Kennzahlen je Teil — im Artikel unter „Produktion" und, mit
/// [ausfuehrlich], in der Artikelstatistik samt Verlauf.
class TeileBereich extends StatelessWidget {
  const TeileBereich({
    super.key,
    required this.auswertung,
    this.ausfuehrlich = false,
    this.von,
    this.bisExkl,
  });

  final TeileAuswertung auswertung;

  /// Mit Plan gegen Ist und dem Verlauf der Produktionen.
  final bool ausfuehrlich;

  /// Der Zeitraum des Verlaufs — ohne: alle Produktionen.
  final DateTime? von;
  final DateTime? bisExkl;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final grau = theme.colorScheme.onSurfaceVariant;
    final a = auswertung;
    final klein = theme.textTheme.bodySmall?.copyWith(color: grau);

    final gesamt = [
      if (a.durchlaufMinuten != null)
        'Ø Durchlaufzeit ${_min(a.durchlaufMinuten)}',
      if (a.anlagenMinuten != null)
        'davon an den Anlagen ${_min(a.anlagenMinuten)}',
      if (a.wartezeitMinuten != null)
        'Ø Wartezeit zwischen den Teilen ${_min(a.wartezeitMinuten)}',
    ];

    return Bereich(
      key: const ValueKey('teile-bereich'),
      titel: 'Teile der Produktion',
      icon: Icons.account_tree_outlined,
      untertitel: [
        '${a.abschnitte.length} Teile',
        '${a.vollstaendig} vollständig',
        if (a.offen > 0) '${a.offen} offen',
      ].join(' · '),
      innenAbstand: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      aktionen: const [
        BegriffInfo(['Leistung', 'Durchlaufzeit', 'Wartezeit']),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: _KennzahlTabelle(
              auswertung: a,
              mitPlan: ausfuehrlich,
            ),
          ),
          const SizedBox(height: 8),
          if (gesamt.isNotEmpty)
            Text(
              '${gesamt.join(' · ')} — Ø der letzten vollständigen '
              'Produktionen (erster Start bis Ende VPK).',
              key: const ValueKey('teile-gesamt'),
              style: theme.textTheme.bodyMedium,
            )
          else
            Text(
              'Durchlauf- und Wartezeit stehen hier, sobald eine '
              'Produktion mit allen Teilen erfasst ist.',
              style: klein,
            ),
          const SizedBox(height: 4),
          Text(
            'Je Teil: Ø der letzten Produktionen, die ihn gemessen haben. '
            'Auflegen = Start bis Ende Auflegen, danach = bis Ende des '
            'Teils bzw. Ende VPK. Leistung in kg Rohware je Stunde '
            'Auflegen. Teile nach Leistungsdaten werden nicht gemessen.',
            style: klein,
          ),
          if (ausfuehrlich) ...[
            const SizedBox(height: 14),
            _Zeitstrahlen(auswertung: a),
            const SizedBox(height: 14),
            _Verlauf(auswertung: a, von: von, bisExkl: bisExkl),
          ],
        ],
      ),
    );
  }
}

/// Je Teil eine Zeile: Erfassung, Messungen, Ø Leistung, Ø Auflegen,
/// Ø danach — mit [mitPlan] auch Plan gegen Ist.
class _KennzahlTabelle extends StatelessWidget {
  const _KennzahlTabelle({required this.auswertung, required this.mitPlan});

  final TeileAuswertung auswertung;
  final bool mitPlan;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final f = AppFarben.von(context);
    final grau = theme.colorScheme.onSurfaceVariant;
    final kopf = TextStyle(
      fontSize: 11.5,
      fontWeight: FontWeight.w600,
      color: grau,
    );
    final zahl = theme.textTheme.bodyMedium?.copyWith(
      fontFeatures: _ziffern,
    );

    Widget zelle(String text, {TextStyle? stil, bool rechts = true}) =>
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          child: Text(
            text,
            textAlign: rechts ? TextAlign.right : TextAlign.left,
            style: stil ?? zahl,
          ),
        );

    final zeilen = <TableRow>[
      TableRow(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: theme.colorScheme.outline)),
        ),
        children: [
          zelle('Teil', stil: kopf, rechts: false),
          zelle('Erfassung', stil: kopf, rechts: false),
          zelle('Ø Leistung', stil: kopf),
          zelle('Ø Auflegen', stil: kopf),
          zelle('Ø danach', stil: kopf),
          if (mitPlan) zelle('Plan → Ist', stil: kopf),
          zelle('aus', stil: kopf),
        ],
      ),
    ];
    for (final t in auswertung.teile) {
      final a = t.abschnitt;
      final app = a.erfassen;
      final abw = t.abweichung;
      zeilen.add(
        TableRow(
          key: ValueKey('teil-zeile-${a.nummer}'),
          children: [
            zelle(
              teilTitel(a),
              stil: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: app ? null : grau,
              ),
              rechts: false,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              child: Align(
                alignment: Alignment.centerLeft,
                child: StatusMarke(
                  app
                      ? (a.letzter ? 'App · mit Fertigware' : 'App')
                      : 'Leistungsdaten',
                  art: app ? StatusArt.info : StatusArt.neutral,
                  icon: app ? Icons.smartphone : Icons.bar_chart,
                ),
              ),
            ),
            zelle(
              app
                  ? _kgh(t.kgProStunde)
                  : '${_kgh(t.leistungsdatenKgProStunde)} (hinterlegt)',
              stil: app ? null : zahl?.copyWith(color: grau),
            ),
            zelle(app ? _min(t.auflegenMinuten) : '—'),
            zelle(
              app && t.nachlaufMinuten != null
                  ? '${_min(t.nachlaufMinuten)} ${_bisText(a)}'
                  : '—',
            ),
            if (mitPlan)
              zelle(
                t.planMinuten == null
                    ? '—'
                    : '${_min(t.planMinuten)} → ${_min(t.istMinuten)}'
                        '${abw == null ? '' : ' (${abw >= 0 ? '+' : ''}'
                            '${Format.prozent(abw, nachkomma: 0)})'}',
                stil: abw != null && abw.abs() > 0.2
                    ? zahl?.copyWith(color: f.warnung)
                    : null,
              ),
            zelle(app ? '${t.messungen}' : 'nicht gemessen'),
          ],
        ),
      );
    }
    return Table(
      defaultColumnWidth: const IntrinsicColumnWidth(),
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: zeilen,
    );
  }
}

/// Der Verlauf: je Produktion die Zeiten ihrer Teile, Wartezeit und
/// Durchlauf — so sieht man, ob ein Teil langsamer wird.
class _Verlauf extends StatelessWidget {
  const _Verlauf({required this.auswertung, this.von, this.bisExkl});

  final TeileAuswertung auswertung;
  final DateTime? von;
  final DateTime? bisExkl;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final grau = theme.colorScheme.onSurfaceVariant;
    final erfasste = [
      for (final a in auswertung.abschnitte)
        if (a.erfassen) a,
    ];
    final produktionen = [
      for (final p in auswertung.produktionen)
        if (p.teile.isNotEmpty &&
            (von == null || !p.eintrag.datum.isBefore(von!)) &&
            (bisExkl == null || p.eintrag.datum.isBefore(bisExkl!)))
          p,
    ];
    final kopf = TextStyle(
      fontSize: 11.5,
      fontWeight: FontWeight.w600,
      color: grau,
    );
    final zahl = theme.textTheme.bodyMedium?.copyWith(
      fontFeatures: _ziffern,
    );
    Widget zelle(String text, {TextStyle? stil, bool rechts = true}) =>
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Text(
            text,
            textAlign: rechts ? TextAlign.right : TextAlign.left,
            style: stil ?? zahl,
          ),
        );

    if (produktionen.isEmpty) {
      return Text(
        'Im Zeitraum ist keine Produktion mit Teilen erfasst.',
        style: theme.textTheme.bodySmall?.copyWith(color: grau),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Verlauf · ${produktionen.length} Produktionen, neueste zuerst',
          style: theme.textTheme.titleSmall,
        ),
        const SizedBox(height: 6),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Table(
            key: const ValueKey('teile-verlauf'),
            defaultColumnWidth: const IntrinsicColumnWidth(),
            children: [
              TableRow(
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: theme.colorScheme.outline),
                  ),
                ),
                children: [
                  zelle('Datum', stil: kopf, rechts: false),
                  for (final a in erfasste) zelle(teilTitel(a), stil: kopf),
                  zelle('Wartezeit', stil: kopf),
                  zelle('Durchlauf', stil: kopf),
                ],
              ),
              for (final p in produktionen)
                TableRow(
                  children: [
                    zelle(Format.datum(p.eintrag.datum), rechts: false),
                    for (final a in erfasste)
                      zelle(_teilKurz(p, a)),
                    zelle(_min(p.wartezeitMinuten)),
                    zelle(
                      p.fertig ? _min(p.durchlaufMinuten) : 'offen',
                      stil: p.fertig ? null : zahl?.copyWith(color: grau),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// „1 h · 2.000 kg/h · +34 min" — Auflegen, Leistung, danach.
  static String _teilKurz(ProduktionTeile p, Abschnitt a) {
    final t = p.teil(a.nummer);
    if (t == null) return '—';
    return [
      _min(t.auflegenMinuten),
      if (t.kgProStunde(p.rohKg) case final k?) _kgh(k),
      if (t.nachlaufMinuten case final m?) '+${_min(m)}',
    ].join(' · ');
  }
}

/// Die Teile einer Produktion — aufgeklappt unter ihrer Zeile in
/// „Vergangene Produktionen": je Teil Tag, Zeiten, Auflegen, danach und
/// Leistung, Teile nach Leistungsdaten grau, darunter Durchlauf und
/// Wartezeit.
class TeileDerProduktion extends StatelessWidget {
  const TeileDerProduktion({
    super.key,
    required this.produktion,
    required this.abschnitte,
  });

  final ProduktionTeile produktion;
  final List<Abschnitt> abschnitte;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final f = AppFarben.von(context);
    final grau = theme.colorScheme.onSurfaceVariant;
    final p = produktion;
    final zahl = theme.textTheme.bodySmall?.copyWith(
      fontFeatures: _ziffern,
    );

    final zeilen = <Widget>[];
    for (final a in abschnitte) {
      final t = p.teil(a.nummer);
      final String text;
      if (!a.erfassen) {
        text = 'nach Leistungsdaten — nicht erfasst';
      } else if (t == null) {
        text = 'noch nicht erfasst';
      } else {
        text = [
          Format.tagKurz(t.tag),
          '${t.start ?? '—'} – ${t.ende ?? '—'}',
          if (t.bis != null)
            '${a.letzter ? 'Ende VPK' : 'Ende'} ${t.bis}',
          'Auflegen ${_min(t.auflegenMinuten)}',
          if (t.nachlaufMinuten case final m?) 'danach ${_min(m)}',
          if (t.kgProStunde(p.rohKg) case final k?) _kgh(k),
        ].join(' · ');
      }
      final offen = a.erfassen && t == null;
      zeilen.add(
        Padding(
          key: ValueKey('produktion-teil-${a.nummer}'),
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                !a.erfassen
                    ? Icons.bar_chart
                    : offen
                        ? Icons.radio_button_unchecked
                        : Icons.check_circle_outline,
                size: 15,
                color: !a.erfassen
                    ? grau
                    : offen
                        ? f.warnung
                        : f.ok,
              ),
              const SizedBox(width: 6),
              SizedBox(
                width: 170,
                child: Text(
                  teilTitel(a),
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: a.erfassen ? null : grau,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  text,
                  style: zahl?.copyWith(
                    color: a.erfassen && !offen ? null : grau,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    final strahl = p.durchlaufMinuten == null
        ? null
        : TeileZeitstrahl(produktion: p, abschnitte: abschnitte);
    final gesamt = [
      if (p.durchlaufMinuten case final m?) 'Durchlauf ${_min(m)}',
      if (p.anlagenMinuten case final m?) 'an den Anlagen ${_min(m)}',
      if (p.wartezeitMinuten case final m?) 'Wartezeit ${_min(m)}',
    ];
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
      decoration: BoxDecoration(
        color: f.leiste,
        borderRadius: AppMasse.ecken,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...zeilen,
          if (gesamt.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              gesamt.join(' · '),
              key: const ValueKey('produktion-teile-gesamt'),
              style: zahl?.copyWith(fontWeight: FontWeight.w700),
            ),
          ],
          if (strahl != null) ...[
            const SizedBox(height: 6),
            strahl,
          ],
        ],
      ),
    );
  }
}

/// Eine Produktion als Zeitstrahl: je erfasstem Teil ein farbiger
/// Abschnitt (Start bis Ende), dazwischen grau das Warten — so sieht man,
/// wo die Zeit hängt. Mit [masstab] (Minuten für die ganze Breite) lassen
/// sich mehrere Strahlen vergleichen.
class TeileZeitstrahl extends StatelessWidget {
  const TeileZeitstrahl({
    super.key,
    required this.produktion,
    required this.abschnitte,
    this.masstab,
  });

  final ProduktionTeile produktion;
  final List<Abschnitt> abschnitte;
  final double? masstab;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final f = AppFarben.von(context);
    final p = produktion;
    final gesamt = p.durchlaufMinuten;
    if (gesamt == null || gesamt <= 0) return const SizedBox.shrink();
    final farben = [f.info, theme.colorScheme.tertiary, f.ok, f.warnung];

    // Stücke: Teil, Warten, Teil, …
    final stuecke = <(String, int, Color?)>[];
    for (var i = 0; i < p.teile.length; i++) {
      final t = p.teile[i];
      if (i > 0) {
        final a = p.teile[i - 1].bisZeitpunkt;
        final b = t.von;
        if (a != null && b != null && b.isAfter(a)) {
          stuecke.add(('Warten', b.difference(a).inMinutes, null));
        }
      }
      final m = t.gesamtMinuten ?? 0;
      Abschnitt? abschnitt;
      for (final a in abschnitte) {
        if (a.nummer == t.nummer) abschnitt = a;
      }
      final name =
          abschnitt == null ? 'Teil ${t.nummer}' : teilTitel(abschnitt);
      stuecke.add((name, m, farben[i % farben.length]));
    }
    final summe = stuecke.fold<int>(0, (s, x) => s + x.$2);
    if (summe <= 0) return const SizedBox.shrink();
    final anteil = masstab == null
        ? 1.0
        : (gesamt / masstab!).clamp(0.05, 1.0).toDouble();

    return Align(
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: anteil,
        child: ClipRRect(
          borderRadius: AppMasse.ecken,
          child: SizedBox(
            height: 22,
            child: Row(
              key: const ValueKey('teile-zeitstrahl'),
              children: [
                for (final (name, m, farbe) in stuecke)
                  if (m > 0)
                    Expanded(
                      flex: m,
                      child: Tooltip(
                        message: '$name: ${_min(m)}',
                        child: Container(
                          color: farbe ?? theme.colorScheme.surfaceContainerHighest,
                          alignment: Alignment.center,
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Text(
                            farbe == null ? 'Warten ${_min(m)}' : _min(m),
                            maxLines: 1,
                            overflow: TextOverflow.clip,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: farbe == null
                                  ? theme.colorScheme.onSurfaceVariant
                                  : Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Die Zeitstrahlen der letzten vollständigen Produktionen — auf einen
/// Maßstab, damit man sie vergleichen kann.
class _Zeitstrahlen extends StatelessWidget {
  const _Zeitstrahlen({required this.auswertung});

  final TeileAuswertung auswertung;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final grau = theme.colorScheme.onSurfaceVariant;
    final liste = [
      for (final p in auswertung.produktionen)
        if (p.durchlaufMinuten != null) p,
    ].take(6).toList();
    if (liste.isEmpty) return const SizedBox.shrink();
    final masstab = liste
        .map((p) => p.durchlaufMinuten!.toDouble())
        .reduce((a, b) => a > b ? a : b);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Wo die Zeit hängt · die letzten ${liste.length} vollständigen '
          'Produktionen',
          style: theme.textTheme.titleSmall,
        ),
        const SizedBox(height: 2),
        Text(
          'Farbig: die Teile an ihren Anlagen, grau: Warten dazwischen. '
          'Gleicher Maßstab — längere Balken dauerten länger.',
          style: theme.textTheme.bodySmall?.copyWith(color: grau),
        ),
        const SizedBox(height: 8),
        for (final p in liste)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              children: [
                SizedBox(
                  width: 92,
                  child: Text(
                    Format.datum(p.eintrag.datum),
                    style: theme.textTheme.bodySmall,
                  ),
                ),
                Expanded(
                  child: TeileZeitstrahl(
                    produktion: p,
                    abschnitte: auswertung.abschnitte,
                    masstab: masstab,
                  ),
                ),
                SizedBox(
                  width: 92,
                  child: Text(
                    _min(p.durchlaufMinuten),
                    textAlign: TextAlign.right,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
