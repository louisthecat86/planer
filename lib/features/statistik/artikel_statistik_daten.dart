import '../../core/utils/datum.dart';
import '../erfassung/einmessung.dart';
import '../whiteboard/whiteboard_provider.dart' show kLetzteProduktionen;
import 'statistik_daten.dart';
import 'statistik_ueberblick_daten.dart';

// ═══════════════════════════════════════════════════════════════════════
// Statistik eines Artikels
//
// Aus den Daten, die die Statistik für ihren Zeitraum ohnehin lädt — auf
// einen Artikel gefiltert, nichts gespeichert. Kopfzahlen, Planung gegen
// Wirklichkeit, Verläufe, Plan gegen Ist und was an den Erfassungen
// auffällt. Gezählt wird nach denselben Regeln wie in der übrigen
// Statistik und in der Planung.
//
// Bewusst ohne Flutter: Die Rechnungen lassen sich so prüfen.
// ═══════════════════════════════════════════════════════════════════════

/// Ab so vielen Werten gilt ein Mittelwert als belastbar.
const int kArtikelGenugWerte = 5;

/// So viele Produktionen zeigen die Verläufe je Produktion höchstens —
/// die neuesten.
const int kArtikelVerlaufMax = 20;

/// So viele der neuesten Produktionen zeigen, wohin die Ausbeute gerade
/// geht.
const int kArtikelJuengste = 3;

/// Ab so vielen Prozentpunkten weicht die jüngste Ausbeute spürbar von
/// der ab, mit der die Planung rechnet.
const double kAusbeuteAbweichung = 0.02;

/// Ab diesem Anteil weicht die gemessene Leistung spürbar von der
/// hinterlegten ab.
const double kLeistungAbweichung = 0.2;

/// Ein Wert mit Spanne und Anzahl.
class ArtikelWert {
  const ArtikelWert({
    required this.mittel,
    required this.min,
    required this.max,
    required this.anzahl,
  });

  /// Aus [werte] — null ohne Werte.
  static ArtikelWert? aus(Iterable<double> werte) {
    var n = 0;
    var summe = 0.0;
    var lo = double.infinity;
    var hi = double.negativeInfinity;
    for (final w in werte) {
      if (!w.isFinite) continue;
      n++;
      summe += w;
      if (w < lo) lo = w;
      if (w > hi) hi = w;
    }
    if (n == 0) return null;
    return ArtikelWert(mittel: summe / n, min: lo, max: hi, anzahl: n);
  }

  final double mittel;
  final double min;
  final double max;
  final int anzahl;

  bool get belastbar => anzahl >= kArtikelGenugWerte;
}

/// Eine Produktion im Verlauf.
typedef ArtikelPunkt = ({DateTime datum, double wert});

/// Die Statistik eines Artikels im Zeitraum der Statistik.
class ArtikelStatistik {
  const ArtikelStatistik({
    required this.artikel,
    required this.spanne,
    required this.produktionen,
    required this.produktionsTage,
    required this.rohKg,
    required this.fertigKg,
    this.rohKgGeplant = 0,
    this.geplant = const [],
    required this.planIst,
    required this.mengeJeMonat,
    this.ausbeute,
    this.ausbeutePlanung,
    this.ausbeuteJuengst,
    this.leistung,
    this.leistungsMessung,
    this.nachlauf,
    this.abstandTage,
    this.unplausibel = 0,
    this.ohneZeit = 0,
    this.karten = 0,
    this.einmessung = EinmessStand.leer,
  });

  final StatistikArtikel artikel;
  final StatistikSpanne spanne;

  /// Erfasste Produktionen des Artikels im Zeitraum, die älteste zuerst.
  final List<ErfassteProduktion> produktionen;

  /// Tage mit mindestens einer Produktion.
  final int produktionsTage;
  /// Rohware — bei eingemessenen Produktionen ohne Wiegen die geplante.
  final double rohKg;
  final double fertigKg;

  /// Davon geplant, nicht gewogen ([ErfassteProduktion.kgGeplant]).
  final double rohKgGeplant;

  /// Abgehakte Produktionen ohne Erfassung, eingemessen
  /// ([StatistikDaten.geplantProduziert]) — nur für Mengen und Tage.
  final List<ErfassteProduktion> geplant;

  /// Ausbeute (Fertigware je Rohware, 0…1) über die Produktionen mit
  /// plausiblem Verlust.
  final ArtikelWert? ausbeute;

  /// Womit die Planung rechnet: Ø der letzten [kLetzteProduktionen]
  /// Produktionen mit Verlust, wie die Planung die Ausbeute bildet.
  final ArtikelWert? ausbeutePlanung;

  /// Die letzten [kArtikelJuengste] Produktionen mit Verlust.
  final ArtikelWert? ausbeuteJuengst;

  /// kg Rohware je Stunde an der Bratstraße.
  final ArtikelWert? leistung;

  /// Ø Rohware und Ø Zeit der Produktionen mit beidem — so, wie
  /// Leistungsdaten hinterlegt werden („Menge X kg in Zeit Y").
  final ({double mengeKg, double minuten, int anzahl})? leistungsMessung;

  /// Nachlauf bis Verpackung in Minuten.
  final ArtikelWert? nachlauf;

  /// Typischer Abstand zwischen zwei Produktionstagen (Median) — null bei
  /// weniger als zwei Tagen.
  final double? abstandTage;

  /// Erfassungen mit Ausbeute-Angaben, die nicht plausibel sind.
  final int unplausibel;

  /// Erfassungen mit Rohware, aber ohne Zeit.
  final int ohneZeit;

  /// Karten des Artikels im Board im Zeitraum (je Kette eine).
  final int karten;

  final PlanIstAuswertung planIst;

  /// Wo der Artikel beim Einmessen steht — aus der ganzen Historie.
  final EinmessStand einmessung;

  /// Rohware je Monat, der älteste zuerst — auch Monate ohne Produktion
  /// zwischen der ersten und der letzten.
  final List<({DateTime monat, double rohKg})> mengeJeMonat;

  bool get leer => produktionen.isEmpty && karten == 0;

  DateTime? get zuletzt => produktionen.isEmpty ? null : produktionen.last.datum;

  /// Ausbeute je Produktion, die neuesten [kArtikelVerlaufMax].
  List<ArtikelPunkt> get ausbeuteVerlauf => _letzte([
        for (final p in produktionen)
          if (p.verlust case final v?) (datum: p.datum, wert: 1 - v),
      ]);

  /// kg/h je Produktion, die neuesten [kArtikelVerlaufMax].
  List<ArtikelPunkt> get leistungVerlauf => _letzte([
        for (final p in produktionen)
          if (p.kgProStunde case final k?) (datum: p.datum, wert: k),
      ]);

  /// Rohware je Produktion, die neuesten [kArtikelVerlaufMax] — bei
  /// eingemessenen ohne Wiegen die geplante.
  List<ArtikelPunkt> get mengeVerlauf => _letzte(
        [
          for (final p in [...produktionen, ...geplant])
            if (p.kgMenge case final r?) (datum: p.datum, wert: r),
        ]..sort((a, b) => a.datum.compareTo(b.datum)),
      );

  /// Die jüngste Ausbeute liegt spürbar neben der, mit der die Planung
  /// rechnet — positiv: besser.
  double? get ausbeuteDrift {
    final p = ausbeutePlanung;
    final j = ausbeuteJuengst;
    if (p == null || j == null || p.anzahl <= j.anzahl) return null;
    final d = j.mittel - p.mittel;
    return d.abs() >= kAusbeuteAbweichung ? d : null;
  }

  /// Gemessene gegen hinterlegte Leistung, als Anteil — positiv: schneller
  /// als hinterlegt. null ohne beides.
  double? get leistungAbweichung {
    final soll = artikel.leistungKgH;
    final ist = leistung;
    if (soll == null || soll <= 0 || ist == null) return null;
    return ist.mittel / soll - 1;
  }

  /// Die hinterlegte Leistung weicht spürbar ab, und es gibt genug
  /// Messungen, um sie zu übernehmen.
  bool get leistungAnpassbar {
    final abw = leistungAbweichung;
    final m = leistungsMessung;
    return abw != null &&
        abw.abs() >= kLeistungAbweichung &&
        m != null &&
        m.anzahl >= kArtikelGenugWerte;
  }
}

List<ArtikelPunkt> _letzte(List<ArtikelPunkt> liste) =>
    liste.length <= kArtikelVerlaufMax
        ? liste
        : liste.sublist(liste.length - kArtikelVerlaufMax);

double _median(List<double> werte) {
  final s = [...werte]..sort();
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
}

int _tageZwischen(DateTime a, DateTime b) => DateTime.utc(b.year, b.month, b.day)
    .difference(DateTime.utc(a.year, a.month, a.day))
    .inDays;

/// Die Statistik von [productId] aus [daten] — null, wenn der Artikel
/// nicht bekannt ist.
ArtikelStatistik? werteArtikelAus(StatistikDaten daten, String productId) {
  final artikel = daten.artikel[productId];
  if (artikel == null) return null;
  final prod = [
    for (final p in daten.produktionen)
      if (p.productId == productId) p,
  ]..sort((a, b) => a.datum.compareTo(b.datum));
  final karten = [
    for (final k in daten.karten)
      if (k.productId == productId) k,
  ];
  final geplant = [
    for (final p in daten.geplantProduziert)
      if (p.productId == productId) p,
  ];

  var roh = 0.0;
  var rohGeplant = 0.0;
  var fertig = 0.0;
  var messKg = 0.0;
  var messMinuten = 0.0;
  var messAnzahl = 0;
  var unplausibel = 0;
  var ohneZeit = 0;
  final tage = <DateTime>{};
  final monate = <DateTime, double>{};
  for (final p in [...prod, ...geplant]) {
    tage.add(tagOhneZeit(p.datum));
    // Für Mengen: bei eingemessenen ohne Wiegen die geplante Rohware.
    if (p.kgMenge case final kg?) {
      roh += kg;
      if (p.mengeGeplant) rohGeplant += kg;
      final m = DateTime(p.datum.year, p.datum.month);
      monate[m] = (monate[m] ?? 0) + kg;
    }
    final r = p.kgRohware;
    if (r != null && r.isFinite && r > 0) {
      final min = p.minuten;
      if (min == null) {
        ohneZeit++;
      } else if (min > 0) {
        messKg += r;
        messMinuten += min;
        messAnzahl++;
      }
    }
    final f = p.kgFertigware;
    if (f != null && f.isFinite && f > 0) fertig += f;
    if (p.ausbeuteAngegeben && p.verlust == null) unplausibel++;
  }

  // Monate lückenlos von der ersten bis zur letzten Produktion.
  final mengeJeMonat = <({DateTime monat, double rohKg})>[];
  if (monate.isNotEmpty) {
    final keys = monate.keys.toList()..sort();
    var m = keys.first;
    while (!m.isAfter(keys.last)) {
      mengeJeMonat.add((monat: m, rohKg: monate[m] ?? 0));
      m = DateTime(m.year, m.month + 1);
    }
  }

  final verluste = [
    for (final p in prod)
      if (p.verlust case final v?) v,
  ];
  final neuesteZuerst = verluste.reversed.toList();
  ArtikelWert? ausbeuteDerLetzten(int n) => ArtikelWert.aus(
        neuesteZuerst.take(n).map((v) => 1 - v),
      );

  final sortierteTage = tage.toList()..sort();
  final abstaende = [
    for (var i = 1; i < sortierteTage.length; i++)
      _tageZwischen(sortierteTage[i - 1], sortierteTage[i]).toDouble(),
  ];

  return ArtikelStatistik(
    artikel: artikel,
    spanne: daten.spanne,
    produktionen: prod,
    produktionsTage: tage.length,
    rohKg: roh,
    rohKgGeplant: rohGeplant,
    geplant: geplant,
    fertigKg: fertig,
    ausbeute: ArtikelWert.aus(verluste.map((v) => 1 - v)),
    ausbeutePlanung: ausbeuteDerLetzten(kLetzteProduktionen),
    ausbeuteJuengst: ausbeuteDerLetzten(kArtikelJuengste),
    leistung: ArtikelWert.aus([
      for (final p in prod)
        if (p.kgProStunde case final k?) k,
    ]),
    leistungsMessung: messAnzahl == 0
        ? null
        : (
            mengeKg: messKg / messAnzahl,
            minuten: messMinuten / messAnzahl,
            anzahl: messAnzahl,
          ),
    nachlauf: ArtikelWert.aus([
      for (final p in prod)
        if (p.nachlaufMinuten case final n?) n,
    ]),
    abstandTage: abstaende.isEmpty ? null : _median(abstaende),
    unplausibel: unplausibel,
    ohneZeit: ohneZeit,
    karten: karten.where((k) => k.wurzel).length,
    planIst: wertePlanIstAus(karten, prod, {productId: artikel}, daten.spanne),
    mengeJeMonat: mengeJeMonat,
    einmessung: daten.einmessung.standVon(productId),
  );
}
