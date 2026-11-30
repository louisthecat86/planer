import '../../core/utils/datum.dart';
import '../../core/utils/format.dart';
import '../../core/utils/zeit.dart';
import '../statistik/statistik_daten.dart'
    show ErfassteProduktion, StatistikArtikel;
import '../statistik/statistik_ueberblick_daten.dart';
import 'assistent_antworten.dart';
import 'assistent_fragen.dart' show zeitraumText;

// ═══════════════════════════════════════════════════════════════════════
// Assistent: aus der Historie lernen
//
// Aus den erfassten Produktionen der Rhythmus je Artikel — wie oft, wie
// viel, in welchem Abstand. Daraus: welche Artikel regelmäßig laufen,
// welche auf Vorrat sollten, und wo Plan und Ist auseinanderliegen.
//
// Bewusst ohne Flutter: Die Rechnungen lassen sich so prüfen.
// ═══════════════════════════════════════════════════════════════════════

/// Ab so vielen Produktionstagen im Zeitraum läuft ein Artikel
/// regelmäßig.
const int kRegelmaessigAb = 3;

/// So viele Tage voraus zählt eine Produktion als „bald fällig", wenn das
/// Lager unbekannt ist.
const int kFaelligVorlauf = 7;

/// Ab so vielen Abweichungen außerhalb des Bands liegt ein Artikel
/// „wiederholt daneben".
const int kWiederholtAb = 2;

/// Der Rhythmus eines Artikels im Zeitraum.
class ArtikelRhythmus {
  const ArtikelRhythmus({
    required this.productId,
    required this.artikelnummer,
    required this.bezeichnung,
    required this.produktionen,
    required this.mengeKg,
    required this.zuletzt,
    this.abstandTage,
  });

  final String productId;
  final String artikelnummer;
  final String bezeichnung;

  /// Tage mit mindestens einer erfassten Produktion.
  final int produktionen;

  /// Summe Fertigware — wo sie fehlt, die Rohware.
  final double mengeKg;

  /// Letzter Produktionstag.
  final DateTime zuletzt;

  /// Typischer Abstand zwischen zwei Produktionstagen (Median) — null bei
  /// nur einer Produktion.
  final double? abstandTage;

  double get jeProduktionKg => produktionen == 0 ? 0 : mengeKg / produktionen;

  bool get regelmaessig => produktionen >= kRegelmaessigAb;
}

double _median(List<double> werte) {
  final s = [...werte]..sort();
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
}

/// Kalendertage von [a] bis [b] — in UTC, damit die Zeitumstellung keinen
/// Tag verschluckt.
int _tageZwischen(DateTime a, DateTime b) =>
    DateTime.utc(b.year, b.month, b.day)
        .difference(DateTime.utc(a.year, a.month, a.day))
        .inDays;

/// Der Rhythmus je Artikel aus [produktionen] von [von] bis vor
/// [bisExkl] — die meisten Produktionstage zuerst.
List<ArtikelRhythmus> rhythmusAus(
  List<ErfassteProduktion> produktionen,
  Map<String, StatistikArtikel> artikel, {
  required DateTime von,
  required DateTime bisExkl,
}) {
  final tage = <String, Set<DateTime>>{};
  final menge = <String, double>{};
  for (final p in produktionen) {
    final d = tagOhneZeit(p.datum);
    if (d.isBefore(von) || !d.isBefore(bisExkl)) continue;
    if (!artikel.containsKey(p.productId)) continue;
    (tage[p.productId] ??= <DateTime>{}).add(d);
    final fertig = p.kgFertigware;
    final roh = p.kgRohware;
    final kg = fertig != null && fertig.isFinite && fertig > 0
        ? fertig
        : roh != null && roh.isFinite && roh > 0
            ? roh
            : 0.0;
    menge[p.productId] = (menge[p.productId] ?? 0) + kg;
  }
  final liste = <ArtikelRhythmus>[];
  for (final MapEntry(key: id, value: tageSet) in tage.entries) {
    final a = artikel[id]!;
    final sortiert = tageSet.toList()..sort();
    final abstaende = [
      for (var i = 1; i < sortiert.length; i++)
        _tageZwischen(sortiert[i - 1], sortiert[i]).toDouble(),
    ];
    liste.add(
      ArtikelRhythmus(
        productId: id,
        artikelnummer: a.artikelnummer,
        bezeichnung: a.bezeichnung,
        produktionen: sortiert.length,
        mengeKg: menge[id] ?? 0,
        zuletzt: sortiert.last,
        abstandTage: abstaende.isEmpty ? null : _median(abstaende),
      ),
    );
  }
  liste.sort((a, b) {
    final n = b.produktionen.compareTo(a.produktionen);
    if (n != 0) return n;
    final m = b.mengeKg.compareTo(a.mengeKg);
    if (m != 0) return m;
    return a.artikelnummer.compareTo(b.artikelnummer);
  });
  return liste;
}

String _abstandText(double? tage) {
  if (tage == null) return '—';
  final t = tage.round();
  if (t <= 1) return 'täglich';
  if (t % 7 == 0) return t == 7 ? 'wöchentlich' : 'alle ${t ~/ 7} Wochen';
  return 'alle $t Tage';
}

(List<T>, String?) _gekuerzt<T>(List<T> liste, String was) {
  if (liste.length <= kAntwortZeilenMax) return (liste, null);
  return (
    liste.take(kAntwortZeilenMax).toList(),
    'Die Tabelle zeigt die ersten $kAntwortZeilenMax von ${liste.length} '
        '$was.',
  );
}

const AntwortAktion _zurStatistik = AntwortAktion('Zur Statistik', 'statistik');

// ═══════════════════════════════════════════════════════════════════════
// C1: Welche Artikel laufen regelmäßig?
// ═══════════════════════════════════════════════════════════════════════

AssistentAntwort antwortRegelmaessig(
  List<ArtikelRhythmus> rhythmus, {
  required int tage,
}) {
  final zeitraum = zeitraumText(tage);
  final soGerechnet = [
    'Erfasste Produktionen der letzten $zeitraum (Produktionserfassung '
        'und Handy), je Artikel und Tag einmal gezählt.',
    'Regelmäßig: an mindestens $kRegelmaessigAb Tagen produziert.',
    'Menge: Fertigware, wo sie erfasst ist, sonst die Rohware.',
    'Rhythmus: der typische Abstand zwischen zwei Produktionstagen '
        '(Median) — Ausreißer wie Urlaub zählen so kaum.',
  ];
  final regel = [
    for (final r in rhythmus)
      if (r.regelmaessig) r,
  ];
  if (rhythmus.isEmpty) {
    return AssistentAntwort(
      kernsatz: 'In den letzten $zeitraum ist keine Produktion erfasst.',
      hinweise: const [
        'Der Rhythmus kommt aus der Produktionserfassung — ohne erfasste '
            'Produktionen gibt es nichts auszuwerten.',
      ],
      soGerechnet: soGerechnet,
      aktionen: const [
        AntwortAktion('Zur Produktionserfassung', 'erfassung'),
      ],
    );
  }
  final (zeilen, mehr) = _gekuerzt(regel, 'Artikeln');
  final gesamt = rhythmus.fold<double>(0, (s, r) => s + r.mengeKg);
  final regelKg = regel.fold<double>(0, (s, r) => s + r.mengeKg);
  return AssistentAntwort(
    kernsatz: regel.isEmpty
        ? 'In den letzten $zeitraum lief kein Artikel an mindestens '
            '$kRegelmaessigAb Tagen.'
        : '${regel.length} von ${rhythmus.length} Artikeln liefen in den '
            'letzten $zeitraum regelmäßig — zusammen '
            '${gesamt > 0 ? Format.prozent(regelKg / gesamt, nachkomma: 0) : '—'} '
            'der Menge.',
    ampel: Ampel.neutral,
    tabelle: regel.isEmpty
        ? null
        : AntwortTabelle(
            spalten: const [
              'Artikel',
              'Bezeichnung',
              'Tage',
              'Menge',
              'Je Produktion',
              'Rhythmus',
              'Zuletzt',
            ],
            rechts: const {2, 3, 4},
            zeilen: [
              for (final r in zeilen)
                [
                  r.artikelnummer,
                  r.bezeichnung,
                  '${r.produktionen}',
                  Format.kg(r.mengeKg),
                  Format.kg(r.jeProduktionKg),
                  _abstandText(r.abstandTage),
                  Format.tagKurz(r.zuletzt),
                ],
            ],
          ),
    hinweise: [if (mehr != null) mehr],
    soGerechnet: soGerechnet,
    aktionen: const [_zurStatistik],
  );
}

// ═══════════════════════════════════════════════════════════════════════
// C2: Was sollte auf Vorrat produziert werden?
// ═══════════════════════════════════════════════════════════════════════

/// Ein Vorschlag für Vorrat.
class _VorratsPosten {
  const _VorratsPosten({
    required this.r,
    required this.faellig,
    this.lagerKg,
    this.reichtBis,
    required this.vorschlagKg,
  });

  final ArtikelRhythmus r;
  final DateTime faellig;
  final double? lagerKg;
  final DateTime? reichtBis;
  final double vorschlagKg;
}

/// C2: Regelmäßige Artikel, deren nächste Produktion im Rhythmus fällig
/// wird und deren Lager nicht so lange reicht.
///
/// [lagerKg]: Lager je Artikelnummer aus dem letzten Auftragsbestand —
/// fehlt ein Artikel, ist sein Lager unbekannt. [haltbarkeitTage] und
/// [naechsteProduktion] je productId.
AssistentAntwort antwortVorrat(
  List<ArtikelRhythmus> rhythmus, {
  required DateTime heute,
  required int tage,
  required Map<String, double> lagerKg,
  DateTime? berichtTag,
  required Map<String, int?> haltbarkeitTage,
  required Map<String, DateTime> naechsteProduktion,
}) {
  final h = tagOhneZeit(heute);
  final zeitraum = zeitraumText(tage);
  final posten = <_VorratsPosten>[];
  var eingeplant = 0;
  final zuKurz = <String>[];
  for (final r in rhythmus) {
    final abstand = r.abstandTage;
    if (!r.regelmaessig || abstand == null) continue;
    final schritt = abstand.round() < 1 ? 1 : abstand.round();
    final faellig = tagPlus(r.zuletzt, schritt);
    final geplant = naechsteProduktion[r.productId];
    // Schon eingeplant, bevor der Rhythmus fällig wird (oder bald danach):
    // nichts zu tun.
    if (geplant != null &&
        !geplant.isAfter(tagPlus(faellig.isBefore(h) ? h : faellig, 7))) {
      eingeplant++;
      continue;
    }
    final verbrauchJeTag = r.mengeKg / tage;
    final lager = lagerKg[r.artikelnummer];
    final DateTime? reichtBis;
    final bool vorschlagen;
    if (lager != null && verbrauchJeTag > 0) {
      final reicht = (lager / verbrauchJeTag).floor();
      final ab = berichtTag == null ? h : tagOhneZeit(berichtTag);
      final bis = tagPlus(ab, reicht);
      reichtBis = bis;
      // Das Lager reicht nicht so lange, wie es bis zur nächsten
      // Produktion im Rhythmus dauert — dann jetzt nachproduzieren.
      vorschlagen = bis.isBefore(tagPlus(h, schritt));
    } else {
      reichtBis = null;
      vorschlagen = !faellig.isAfter(tagPlus(h, kFaelligVorlauf));
    }
    if (!vorschlagen) continue;
    final halt = haltbarkeitTage[r.productId];
    if (halt != null && halt > 0 && halt < schritt) {
      zuKurz.add('${r.artikelnummer} ${r.bezeichnung} (hält $halt Tage, '
          'Rhythmus ${_abstandText(abstand)})');
      continue;
    }
    posten.add(
      _VorratsPosten(
        r: r,
        faellig: faellig,
        lagerKg: lager,
        reichtBis: reichtBis,
        vorschlagKg: r.jeProduktionKg,
      ),
    );
  }
  posten.sort((a, b) {
    final x = a.reichtBis ?? a.faellig;
    final y = b.reichtBis ?? b.faellig;
    final t = x.compareTo(y);
    if (t != 0) return t;
    return b.r.mengeKg.compareTo(a.r.mengeKg);
  });

  final soGerechnet = [
    'Rhythmus und Menge aus den erfassten Produktionen der letzten '
        '$zeitraum — nur Artikel, die an mindestens $kRegelmaessigAb Tagen '
        'liefen.',
    'Fällig: letzter Produktionstag plus der typische Abstand.',
    'Lager aus dem zuletzt eingelesenen Auftragsbestand'
        '${berichtTag == null ? '' : ' (Bericht vom ${Format.datum(berichtTag)})'}. '
        'Verbrauch je Tag: die produzierte Menge im Zeitraum geteilt durch '
        'seine Tage — was produziert wurde, ging im Mittel auch raus.',
    'Vorschlag, wenn das Lager nicht bis zur nächsten Produktion im '
        'Rhythmus reicht; ohne bekanntes Lager, wenn die Produktion in den '
        'nächsten $kFaelligVorlauf Tagen fällig ist oder überfällig.',
    'Nicht vorgeschlagen: was schon im Board eingeplant ist und was '
        'kürzer hält als der Rhythmus.',
    'Menge: die übliche Menge je Produktion.',
  ];
  final hinweise = <String>[
    if (eingeplant > 0)
      '$eingeplant regelmäßige ${eingeplant == 1 ? 'Artikel ist' : 'Artikel '
          'sind'} schon eingeplant und stehen deshalb nicht in der Liste.',
    if (zuKurz.isNotEmpty)
      'Nicht auf Vorrat, weil sie kürzer halten als ihr Rhythmus: '
          '${zuKurz.join('; ')}.',
  ];
  const aktionen = [
    AntwortAktion('Zum Planungsvorschlag', 'planungsvorschlag'),
    AntwortAktion('Zum Planungsboard', 'board'),
  ];
  if (!rhythmus.any((r) => r.regelmaessig)) {
    return AssistentAntwort(
      kernsatz: 'In den letzten $zeitraum lief kein Artikel regelmäßig — '
          'es gibt keinen Rhythmus, aus dem sich Vorrat ableiten ließe.',
      soGerechnet: soGerechnet,
    );
  }
  if (posten.isEmpty) {
    return AssistentAntwort(
      kernsatz: 'Gerade muss nichts auf Vorrat — die regelmäßigen Artikel '
          'sind eingeplant oder ihr Lager reicht bis zur nächsten '
          'Produktion im Rhythmus.',
      ampel: Ampel.gut,
      hinweise: hinweise,
      soGerechnet: soGerechnet,
      aktionen: aktionen,
    );
  }
  final (zeilen, mehr) = _gekuerzt(posten, 'Artikeln');
  final summe = posten.fold<double>(0, (s, p) => s + p.vorschlagKg);
  final n = posten.length;
  return AssistentAntwort(
    kernsatz: '$n ${n == 1 ? 'Artikel sollte' : 'Artikel sollten'} '
        'perspektivisch nachproduziert werden — zusammen etwa '
        '${Format.kg(summe)} in der üblichen Menge je Produktion.',
    ampel: Ampel.warnung,
    tabelle: AntwortTabelle(
      spalten: const [
        'Artikel',
        'Bezeichnung',
        'Rhythmus',
        'Zuletzt',
        'Fällig',
        'Lager',
        'Reicht bis',
        'Vorschlag',
      ],
      rechts: const {5, 7},
      zeilen: [
        for (final p in zeilen)
          [
            p.r.artikelnummer,
            p.r.bezeichnung,
            _abstandText(p.r.abstandTage),
            Format.tagKurz(p.r.zuletzt),
            p.faellig.isBefore(h)
                ? 'überfällig seit ${Format.tagKurz(p.faellig)}'
                : Format.tagKurz(p.faellig),
            p.lagerKg == null ? 'unbekannt' : Format.kg(p.lagerKg!),
            p.reichtBis == null ? '—' : Format.tagKurz(p.reichtBis!),
            Format.kg(p.vorschlagKg),
          ],
      ],
    ),
    hinweise: [
      ...hinweise,
      if (mehr != null) mehr,
      'Das ist ein Vorschlag aus dem Rhythmus, kein Auftrag — Absatz, '
          'Aktionen und Saison kennt der Planer nicht.',
    ],
    soGerechnet: soGerechnet,
    aktionen: aktionen,
  );
}

// ═══════════════════════════════════════════════════════════════════════
// C4: Wo weichen Plan und Ist am stärksten ab?
// ═══════════════════════════════════════════════════════════════════════

String _abweichung(double? a) {
  if (a == null) return '—';
  final p = Format.prozent(a.abs(), nachkomma: 0);
  return a >= 0 ? '+$p' : '−$p';
}

/// C4: aus der Auswertung Plan gegen Ist der Statistik.
AssistentAntwort antwortPlanIst(PlanIstAuswertung pi, {required int tage}) {
  final zeitraum = zeitraumText(tage);
  final soGerechnet = [
    'Jede erfasste Produktion der letzten $zeitraum neben ihren Karten im '
        'Board — zugeordnet über Artikel und Tag, wie in der Statistik.',
    'Rohware: Plan an der Wurzel der Kette gegen die erfasste Rohware, im '
        'Band bei ±${Format.prozent(kMengenBand, nachkomma: 0)}.',
    'Dauer: geplante Dauer an der Bratstraße gegen die erfasste '
        'Produktionszeit, im Band bei '
        '±${Format.prozent(kZeitBand, nachkomma: 0)}.',
    'Wiederholt daneben: mindestens $kWiederholtAb Produktionen außerhalb '
        'des Bands.',
  ];
  if (pi.produktionen == 0) {
    return AssistentAntwort(
      kernsatz: 'In den letzten $zeitraum ist keine Produktion erfasst.',
      soGerechnet: soGerechnet,
      aktionen: const [
        AntwortAktion('Zur Produktionserfassung', 'erfassung'),
      ],
    );
  }
  final menge = pi.mengentreue;
  final zeit = pi.zeittreue;
  final teile = [
    if (menge != null)
      '${Format.prozent(menge, nachkomma: 0)} bei der Rohware im Band',
    if (zeit != null)
      '${Format.prozent(zeit, nachkomma: 0)} bei der Dauer im Band',
  ];
  final kern = StringBuffer(
    'Von ${pi.produktionen} erfassten Produktionen der letzten $zeitraum '
    'lagen ${teile.isEmpty ? 'keine mit Plan und Ist zum Vergleich' : teile.join(', ')}',
  );
  if (pi.ungeplant > 0) {
    kern.write(' — ${pi.ungeplant} ohne Karte im Board');
  }
  kern.write('.');

  // Artikel, die wiederholt daneben liegen — mit der mittleren Abweichung.
  final daneben = <String, List<PlanIstPaar>>{};
  for (final p in pi.paare) {
    if (p.ueberBand > 0) (daneben[p.artikel.id] ??= []).add(p);
  }
  final wiederholt = [
    for (final e in daneben.entries)
      if (e.value.length >= kWiederholtAb) e.value,
  ]..sort((a, b) => b.length.compareTo(a.length));
  String? mittel(List<PlanIstPaar> liste, double? Function(PlanIstPaar) f) {
    final w = [
      for (final p in liste)
        if (f(p) case final x?) x,
    ];
    if (w.isEmpty) return null;
    return _abweichung(w.fold<double>(0, (s, x) => s + x) / w.length);
  }

  final abw = pi.abweichungen;
  final ampel = menge == null && zeit == null
      ? Ampel.neutral
      : ((menge ?? 1) >= 0.8 && (zeit ?? 1) >= 0.8)
          ? Ampel.gut
          : ((menge ?? 1) >= 0.6 && (zeit ?? 1) >= 0.6)
              ? Ampel.warnung
              : Ampel.kritisch;
  return AssistentAntwort(
    kernsatz: kern.toString(),
    ampel: ampel,
    tabelle: abw.isEmpty
        ? null
        : AntwortTabelle(
            spalten: const [
              'Tag',
              'Artikel',
              'Bezeichnung',
              'Rohware Plan',
              'Ist',
              'Abw.',
              'Dauer Plan',
              'Ist',
              'Abw.',
            ],
            rechts: const {3, 4, 5, 6, 7, 8},
            zeilen: [
              for (final p in abw)
                [
                  Format.tagKurz(p.datum),
                  p.artikel.artikelnummer,
                  p.artikel.bezeichnung,
                  p.planKg == null ? '—' : Format.kg(p.planKg!),
                  p.istKg == null ? '—' : Format.kg(p.istKg!),
                  _abweichung(p.mengeAbweichung),
                  Zeit.kurz(p.planMinuten),
                  Zeit.kurz(p.istMinuten),
                  _abweichung(p.zeitAbweichung),
                ],
            ],
          ),
    hinweise: [
      for (final liste in wiederholt.take(5))
        'Wiederholt daneben: ${liste.first.artikel.artikelnummer} '
            '${liste.first.artikel.bezeichnung} — ${liste.length}× außerhalb '
            'des Bands'
            '${[
          if (mittel(liste, (p) => p.mengeAbweichung) case final m?)
            'Rohware im Mittel $m',
          if (mittel(liste, (p) => p.zeitAbweichung) case final z?)
            'Dauer im Mittel $z',
        ].map((t) => ', $t').join()}. Leistungsdaten oder Ausbeute im '
            'Artikel prüfen.',
      if (abw.length >= kPlanIstListe)
        'Die Tabelle zeigt die $kPlanIstListe größten Abweichungen.',
    ],
    soGerechnet: soGerechnet,
    aktionen: const [
      AntwortAktion(
        'Plan gegen Ist in der Statistik',
        'statistik',
        query: {'thema': 'planIst'},
      ),
    ],
  );
}
