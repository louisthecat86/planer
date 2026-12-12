import 'package:flutter/material.dart';

import '../../core/theme/app_stil.dart';
import '../../core/ui/bausteine.dart';
import '../../core/utils/format.dart';
import '../../core/utils/zeit.dart';
import '../erfassung/teile_auswertung.dart';
import 'artikel_statistik_daten.dart';
import 'statistik_daten.dart';
import 'statistik_ueberblick_daten.dart';

// ═══════════════════════════════════════════════════════════════════════
// Statistik in Worten
//
// „Kurz gesagt": zwei, drei Sätze je Bereich, nach festen Regeln aus den
// Zahlen gebildet — keine KI. Dazu ein Steckbrief je Artikel, die
// Erklärungen der Fachbegriffe und ein Bereich, der sich zuklappen lässt
// und zugeklappt nur seine Sätze zeigt.
//
// Ohne Flutter-Bezug bis zu den Widgets am Ende: Die Sätze lassen sich
// so prüfen.
// ═══════════════════════════════════════════════════════════════════════

String _artikel(StatistikArtikel a) => a.bezeichnung;

String _prozent(double anteil) => Format.prozent(anteil, nachkomma: 0);

String _punkte(double anteil) {
  final p = (anteil * 100).abs();
  final text = Format.zahl(p, nachkomma: p < 10 ? 1 : 0);
  return '$text ${p == 1 ? 'Punkt' : 'Punkte'}';
}

/// Kapazität: wie voll, wo es eng wird.
List<String> kurzAuslastung(AuslastungsAuswertung a) {
  if (a.leer) return const [];
  final s = <String>[
    'Die Anlagen waren im Schnitt zu ${_prozent(a.auslastung)} '
        'ausgelastet${a.auslastung > 1 ? ' — mehr geplant, als Zeit da war' : ''}.',
  ];
  final e = a.engpass;
  if (e != null) {
    s.add(
      'Am vollsten war ${e.name} mit ${_prozent(e.auslastung)}'
      '${e.ueberbuchteTage > 0 ? ', an ${e.ueberbuchteTage} '
          '${e.ueberbuchteTage == 1 ? 'Tag' : 'Tagen'} überbucht' : ''}.',
    );
  }
  if (a.ueberbuchteTage == 0) {
    s.add('An keinem Tag war eine Anlage überbucht.');
  } else if (e == null) {
    s.add(
      'An ${a.ueberbuchteTage} von ${a.planungstage} Planungstagen war '
      'mindestens eine Anlage überbucht.',
    );
  }
  return s;
}

/// Wohin die Zeit geht.
List<String> kurzZeit(ZeitAuswertung a) {
  final g = a.gesamt;
  if (g.summe <= 0) return const [];
  final neben = g.neben / g.summe;
  final groesste = <(String, double)>[
    ('Rüsten', g.ruesten),
    ('Reinigen', g.reinigen),
    ('Sonstiges', g.sonstiges),
    ('Nachlauf', g.nachlauf),
  ]..sort((x, y) => y.$2.compareTo(x.$2));
  return [
    'Von ${Zeit.lang(g.summe)} geplanter Zeit waren ${_prozent(1 - neben)} '
        'Produktion und ${_prozent(neben)} Nebenzeiten.',
    if (g.neben > 0 && groesste.first.$2 > 0)
      'Die größte Nebenzeit war ${groesste.first.$1} mit '
          '${Zeit.lang(groesste.first.$2)}.',
  ];
}

/// Planerfüllung.
List<String> kurzErfuellung(ErfuellungsAuswertung a) {
  final g = a.gesamt;
  if (g.karten == 0) return const [];
  final s = <String>[
    '${g.erledigt} von ${g.karten} geplanten Produktionen sind erledigt '
        '(${_prozent(g.anteilErledigt)}).',
  ];
  if (g.offen > 0) {
    s.add(
      '${g.offen} ${g.offen == 1 ? 'ist' : 'sind'} weder erfasst noch '
      'abgehakt — vermutlich nicht gelaufen oder vergessen.',
    );
  }
  if (g.abgehakt > 0) {
    s.add(
      '${g.abgehakt} nur abgehakt, ohne Erfassung — für sie fehlen '
      'Ausbeute und Zeiten.',
    );
  }
  return s;
}

/// Ausbeute und Verlust — mit [vorher] im Vergleich zum Zeitraum davor.
List<String> kurzAusbeute(AusbeuteAuswertung a, {AusbeuteAuswertung? vorher}) {
  final aus = a.mittlereAusbeute;
  if (aus == null) return const [];
  final v = vorher?.mittlereAusbeute;
  final d = v == null ? null : aus - v;
  final s = <String>[
    'Von 100 kg Rohware wurden im Schnitt ${Format.zahl(aus * 100)} kg '
        'Fertigware (Ausbeute ${Format.prozent(aus)})'
        '${d == null || d.abs() < 0.005 ? '' : ' — ${_punkte(d)} '
            '${d > 0 ? 'besser' : 'schlechter'} als im Zeitraum davor'}.',
    'Insgesamt gingen ${Format.kg(a.verlustKg)} beim Garen verloren.',
  ];
  if (a.spannen.isNotEmpty) {
    final x = a.spannen.first;
    if (x.spanne >= 0.03) {
      s.add(
        'Am unruhigsten: ${_artikel(x.artikel)} — zwischen '
        '${_prozent(x.min)} und ${_prozent(x.max)} Ausbeute.',
      );
    }
  }
  final fehlt = a.ohneAusbeute + a.unplausibel;
  if (fehlt > 0) {
    s.add(
      'Bei $fehlt von ${a.produktionen} Produktionen fehlt die Fertigware '
      'oder sie ist unplausibel — sie zählen nicht mit.',
    );
  }
  return s;
}

/// Leistung.
List<String> kurzLeistung(LeistungsAuswertung a) {
  final k = a.kgProStunde;
  if (k == null) return const [];
  final s = <String>[
    'Im Schnitt wurden ${Format.menge(k)} kg Rohware je Stunde aufgelegt '
        '(${Zeit.lang(a.minuten)} Produktionszeit).',
  ];
  if (a.zeitverbraucher.isNotEmpty) {
    final z = a.zeitverbraucher.first;
    s.add(
      'Die meiste Zeit brauchte ${_artikel(z.artikel)} '
      '(${Zeit.lang(z.minuten)}).',
    );
  }
  if (a.abweichend > 0 && a.abweichungen.isNotEmpty) {
    final x = a.abweichungen.first;
    final abw = x.abweichung ?? 0;
    s.add(
      '${a.abweichend} von ${a.verglichen} Artikeln laufen deutlich anders '
      'als hinterlegt — am stärksten ${_artikel(x.artikel)} '
      '(${_prozent(abw.abs())} ${abw > 0 ? 'schneller' : 'langsamer'}). '
      'Dort sollten die Leistungsdaten angepasst werden.',
    );
  } else if (a.verglichen > 0) {
    s.add('Die hinterlegten Leistungsdaten passen zur Wirklichkeit.');
  }
  if (a.ohneZeit > 0) {
    s.add('${a.ohneZeit} Produktionen ohne Zeit zählen nicht mit.');
  }
  return s;
}

/// Nachlauf.
List<String> kurzNachlauf(NachlaufAuswertung a) {
  final m = a.median;
  if (m == null) return const [];
  return [
    'Nach dem letzten Auflegen dauert es typischerweise ${Zeit.lang(m)}, '
        'bis alles verpackt ist.',
    if (a.artikel.isNotEmpty)
      'Am längsten bei ${_artikel(a.artikel.first.artikel)} '
          '(${Zeit.lang(a.artikel.first.median)}) — ein guter Kandidat, '
          'um ihn nicht als letzten Artikel vor dem Reinigen zu planen.',
  ];
}

/// Produktmix.
List<String> kurzMix(ProduktmixAuswertung a) {
  if (a.kgGesamt <= 0) return const [];
  final s = <String>[
    '${Format.kg(a.kgGesamt)} Rohware in ${a.produktionen} Produktionen '
        'von ${a.artikelAnzahl} Artikeln.',
  ];
  final g = [
    for (final x in a.gruppen)
      if (!x.uebrige && !x.ohneGruppe) x,
  ];
  if (g.isNotEmpty) {
    s.add(
      'Größte Gruppe: ${g.first.name} mit '
      '${_prozent(g.first.kg / a.kgGesamt)} der Rohware.',
    );
  }
  if (a.topArtikel.isNotEmpty) {
    final t = a.topArtikel.first;
    s.add(
      'Größter Artikel: ${_artikel(t.artikel)} '
      '(${_prozent(t.kg / a.kgGesamt)}).',
    );
  }
  return s;
}

/// Stammdaten.
List<String> kurzPflege(PflegeAuswertung a) {
  if (a.artikel == 0) return const [];
  final offen = a.artikel - a.vollstaendig;
  return [
    if (offen == 0)
      'Alle ${a.artikel} Artikel sind vollständig gepflegt.'
    else
      '$offen von ${a.artikel} Artikeln fehlt noch etwas in den '
          'Stammdaten — je mehr gepflegt ist, desto genauer plant das '
          'Programm.',
  ];
}

/// Plan gegen Ist.
List<String> kurzPlanIst(PlanIstAuswertung a) {
  if (a.produktionen == 0) return const [];
  final s = <String>[];
  final m = a.mengentreue;
  if (m != null) {
    s.add(
      'Bei ${_prozent(m)} der Produktionen stimmte die Rohware mit dem Plan '
      'überein (± ${_prozent(kMengenBand)}).',
    );
  }
  final z = a.zeittreue;
  if (z != null) {
    s.add(
      'Die geplante Dauer an der Bratstraße traf bei ${_prozent(z)} zu '
      '(± ${_prozent(kZeitBand)})'
      '${a.zuLang > 0 ? ', ${a.zuLang} dauerten deutlich länger' : ''}.',
    );
  }
  if (a.ungeplant > 0) {
    s.add(
      '${a.ungeplant} Produktionen liefen ohne Karte im Board.',
    );
  }
  return s;
}

/// Der Steckbrief eines Artikels: in wenigen Sätzen, was man über ihn
/// wissen muss — mit [teile], wenn er in Teilen läuft.
List<String> steckbrief(ArtikelStatistik s, {TeileAuswertung? teile}) {
  final saetze = <String>[];
  if (s.produktionen.isEmpty && s.geplant.isEmpty) {
    if (s.karten > 0) {
      saetze.add(
        'Im Zeitraum ${s.karten == 1 ? 'einmal' : '${s.karten}-mal'} '
        'geplant, aber noch nicht erfasst.',
      );
    }
    return saetze;
  }
  final n = s.produktionsTage;
  final abstand = s.abstandTage;
  final mittel = n > 0 ? s.rohKg / n : 0.0;
  saetze.add(
    [
      'Lief an $n ${n == 1 ? 'Tag' : 'Tagen'}',
      if (abstand != null && abstand >= 1)
        ', etwa alle ${_abstand(abstand)}',
      if (mittel > 0) ', im Schnitt ${Format.kg(mittel)} Rohware',
      '.',
    ].join(),
  );

  final a = s.ausbeute;
  if (a != null) {
    final plan = s.ausbeutePlanung;
    final ruhig = a.max - a.min < 0.03;
    saetze.add(
      [
        'Ausbeute ${ruhig ? 'stabil bei' : 'im Schnitt'} '
            '${Format.prozent(a.mittel)}',
        if (!ruhig)
          ' (zwischen ${_prozent(a.min)} und ${_prozent(a.max)})',
        if (plan != null && (plan.mittel - a.mittel).abs() >= 0.005)
          ', die Planung rechnet mit ${Format.prozent(plan.mittel)}',
        '.',
      ].join(),
    );
  }
  final drift = s.ausbeuteDrift;
  if (drift != null) {
    saetze.add(
      'Die letzten Produktionen lagen ${_punkte(drift)} '
      '${drift > 0 ? 'besser' : 'schlechter'} als der Schnitt.',
    );
  }

  final l = s.leistung;
  final t = teile;
  if (t != null && !t.leer) {
    final zeiten = [
      for (final k in t.teile)
        if (k.abschnitt.erfassen && k.auflegenMinuten != null)
          '${k.abschnitt.name ?? 'Teil ${k.abschnitt.nummer}'} '
              '~${Zeit.lang(k.auflegenMinuten)}',
    ];
    if (zeiten.isNotEmpty) {
      saetze.add('Läuft in Teilen: ${zeiten.join(', ')}.');
    }
    final d = t.durchlaufMinuten;
    final w = t.wartezeitMinuten;
    if (d != null) {
      saetze.add(
        'Vom ersten Start bis Ende VPK vergehen im Schnitt ${Zeit.lang(d)}'
        '${w != null ? ', davon ${Zeit.lang(w)} Warten zwischen den Teilen' : ''}.',
      );
    }
  } else if (l != null) {
    saetze.add('Leistung im Schnitt ${Format.menge(l.mittel)} kg/h.');
  }
  final abw = s.leistungAbweichung;
  if (abw != null && abw.abs() >= kLeistungAbweichung) {
    saetze.add(
      'Läuft ${_prozent(abw.abs())} ${abw > 0 ? 'schneller' : 'langsamer'} '
      'als in den Leistungsdaten hinterlegt — die sollten angepasst werden.',
    );
  }

  final z = s.planIst.zeittreue;
  final m = s.planIst.mengentreue;
  if (z != null || m != null) {
    saetze.add(
      [
        'Plan gegen Ist: ',
        if (m != null) 'Menge ${_treue(m)}',
        if (m != null && z != null) ', ',
        if (z != null) 'Dauer ${_treue(z)}',
        '.',
      ].join(),
    );
  }
  final probleme = s.unplausibel + s.ohneZeit;
  if (probleme > 0) {
    saetze.add(
      '$probleme ${probleme == 1 ? 'Erfassung ist' : 'Erfassungen sind'} '
      'unvollständig oder unplausibel.',
    );
  }
  return saetze;
}

String _abstand(double tage) {
  if (tage < 1.5) return 'jeden Tag';
  if (tage < 6) return '${Format.zahl(tage)} Tage';
  final wochen = tage / 7;
  if (wochen < 1.5) return 'Woche';
  return '${Format.zahl(wochen)} Wochen';
}

String _treue(double anteil) {
  if (anteil >= kTreueGut) return 'meist richtig (${_prozent(anteil)})';
  if (anteil >= kTreueWarnung) return 'oft richtig (${_prozent(anteil)})';
  return 'selten richtig (${_prozent(anteil)})';
}

// ── Fachbegriffe ──────────────────────────────────────────────────────

/// Die Fachbegriffe der Statistik in einem Satz — für das ⓘ.
const Map<String, String> kBegriffe = {
  'Ausbeute': 'Wie viel Fertigware aus der Rohware wird: 88 % heißt, aus '
      '100 kg Rohware werden 88 kg Fertigware.',
  'Garverlust': 'Was beim Garen verloren geht — das Gegenstück zur '
      'Ausbeute: 12 % Verlust heißt 88 % Ausbeute.',
  'Leistung': 'Wie viel Rohware je Stunde aufgelegt wird (kg/h), gemessen '
      'von Start bis Ende Auflegen.',
  'Leistungsdaten': 'Die im Artikel hinterlegte Leistung je Abteilung '
      '(„100 kg in 20 min"). Damit plant das Programm, solange nichts '
      'gemessen ist.',
  'Nachlauf': 'Wie lange es nach dem letzten Auflegen noch dauert, bis '
      'alles verpackt ist. Beim letzten Artikel des Tages wartet so lange '
      'die Reinigung.',
  'Auslastung': 'Wie viel der verfügbaren Zeit einer Anlage verplant ist. '
      'Über 100 % ist mehr geplant, als Zeit da ist.',
  'Engpass': 'Die am stärksten ausgelastete Anlage — sie bestimmt, wie '
      'viel insgesamt geht.',
  'Nebenzeiten': 'Rüsten, Reinigen, Sonstiges und Nachlauf — Zeit, in der '
      'die Anlage belegt ist, aber nichts produziert.',
  'Planerfüllung': 'Wie viele der geplanten Produktionen erledigt sind — '
      'erfasst oder im Board abgehakt.',
  'Mengentreue': 'Wie oft die erfasste Rohware zur geplanten passte '
      '(± 10 %).',
  'Zeittreue': 'Wie oft die gemessene Dauer an der Bratstraße zur '
      'geplanten passte (± 20 %).',
  'Produktmix': 'Wie sich die Rohware auf Produktgruppen und Artikel '
      'verteilt.',
  'Durchlaufzeit': 'Bei Produktionen in Teilen: vom ersten Start bis Ende '
      'VPK, mit allen Wartezeiten dazwischen.',
  'Wartezeit': 'Bei Produktionen in Teilen: die Zeit zwischen dem Ende '
      'eines Teils und dem Start des nächsten.',
  'Einmessen': 'Ein Artikel ist eingemessen, wenn seine letzten 10 '
      'Erfassungen ruhig genug sind — danach reichen Stichproben.',
};

/// Ein kleines ⓘ: Darüberfahren oder Antippen erklärt [begriffe].
class BegriffInfo extends StatelessWidget {
  const BegriffInfo(this.begriffe, {super.key});

  final List<String> begriffe;

  String get _text => [
        for (final b in begriffe)
          if (kBegriffe[b] case final t?) '$b: $t',
      ].join('\n\n');

  @override
  Widget build(BuildContext context) {
    final text = _text;
    if (text.isEmpty) return const SizedBox.shrink();
    return Tooltip(
      message: text,
      preferBelow: true,
      child: IconButton(
        key: ValueKey('begriffe-${begriffe.join('-')}'),
        icon: const Icon(Icons.info_outline, size: 18),
        visualDensity: VisualDensity.compact,
        onPressed: () => showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Was bedeutet das?'),
            content: SizedBox(
              width: 440,
              child: Text(text),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('OK'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// „Kurz gesagt": die Sätze eines Bereichs, hervorgehoben über den Zahlen.
class KurzGesagt extends StatelessWidget {
  const KurzGesagt(this.saetze, {super.key, this.titel = 'Kurz gesagt'});

  final List<String> saetze;
  final String titel;

  @override
  Widget build(BuildContext context) {
    if (saetze.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final f = AppFarben.von(context);
    return Container(
      key: const ValueKey('kurz-gesagt'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: f.infoFlaeche,
        borderRadius: AppMasse.ecken,
        border: Border(left: BorderSide(color: f.info, width: 3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            titel,
            style: theme.textTheme.labelMedium?.copyWith(
              color: f.info,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            saetze.join(' '),
            style: theme.textTheme.bodyMedium?.copyWith(height: 1.4),
          ),
        ],
      ),
    );
  }
}

/// Ein Bereich der Statistik: oben „Kurz gesagt", rechts das ⓘ für die
/// Fachbegriffe, auf Wunsch zuklappbar — zugeklappt bleiben nur die Sätze.
class StatistikBereich extends StatefulWidget {
  const StatistikBereich({
    super.key,
    required this.titel,
    required this.child,
    this.icon,
    this.untertitel,
    this.aktionen = const <Widget>[],
    this.innenAbstand = const EdgeInsets.fromLTRB(12, 6, 12, 10),
    this.kurz = const <String>[],
    this.begriffe = const <String>[],
    this.zuklappbar = false,
    this.anfangsZu = false,
  });

  final String titel;
  final Widget child;
  final IconData? icon;
  final String? untertitel;
  final List<Widget> aktionen;
  final EdgeInsetsGeometry innenAbstand;

  /// Die Sätze für „Kurz gesagt" — leer: keine.
  final List<String> kurz;

  /// Fachbegriffe, die das ⓘ erklärt.
  final List<String> begriffe;

  final bool zuklappbar;
  final bool anfangsZu;

  @override
  State<StatistikBereich> createState() => _StatistikBereichState();
}

class _StatistikBereichState extends State<StatistikBereich> {
  late bool _zu = widget.zuklappbar && widget.anfangsZu;

  @override
  Widget build(BuildContext context) {
    final w = widget;
    return Bereich(
      titel: w.titel,
      icon: w.icon,
      untertitel: w.untertitel,
      innenAbstand: w.innenAbstand,
      aktionen: [
        ...w.aktionen,
        if (w.begriffe.isNotEmpty) BegriffInfo(w.begriffe),
        if (w.zuklappbar)
          IconButton(
            key: ValueKey('bereich-klappen-${w.titel}'),
            tooltip: _zu ? 'Aufklappen' : 'Zuklappen',
            visualDensity: VisualDensity.compact,
            icon: Icon(_zu ? Icons.expand_more : Icons.expand_less),
            onPressed: () => setState(() => _zu = !_zu),
          ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (w.kurz.isNotEmpty) ...[
            const SizedBox(height: 4),
            KurzGesagt(w.kurz),
            if (!_zu) const SizedBox(height: 12),
          ],
          if (!_zu) w.child,
        ],
      ),
    );
  }
}
