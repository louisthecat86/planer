import 'dart:convert';
import 'dart:math' as math;

import 'package:drift/drift.dart';

import '../../core/database/database.dart';
import '../../core/services/produktion_erfassen_service.dart';
import '../../core/utils/datum.dart';
import '../../core/utils/format.dart';
import '../whiteboard/whiteboard_provider.dart'
    show produktionsMinutenVon, verlustAnteilVon;

// ═══════════════════════════════════════════════════════════════════════
// Einmessen
//
// Ein Artikel wird so lange voll erfasst, bis seine Werte stehen: Die
// letzten [kEinmessenAnzahl] brauchbaren Erfassungen (Rohware, Ausbeute
// und Zeit) streuen bei der Leistung um höchstens [kEinmessenStreuung]
// (Variationskoeffizient) UND bei der Ausbeute um höchstens
// [kEinmessenAusbeuteStreuung] Prozentpunkte (Standardabweichung). Dann
// ist er eingemessen —
// seine Produktionen müssen nicht mehr erfasst werden.
//
// Damit die Werte nicht unbemerkt veralten, zieht das Programm
// Stichproben: zufällig etwa jede [kStichprobeJede]. Produktion, spätestens
// die [kStichprobeSpaetestens]. ohne volle Erfassung. Eine Stichprobe ist
// Pflicht wie eine Produktion im Einmessen. Weicht eine volle Erfassung bei
// der Leistung um mehr als [kStichprobeAbweichung] oder bei der Ausbeute um
// mehr als [kStichprobeAusbeutePunkte] von den eingemessenen Werten ab,
// wird der Artikel neu eingemessen — diese Erfassung ist die erste der
// neuen Reihe.
//
// Nichts davon wird gespeichert: Der Stand ergibt sich jedes Mal aus der
// Historie. Gespeichert ist nur, ab wann ein Artikel von Hand neu
// eingemessen wird ([kEinmessenNeuAbSchluessel]).
//
// EINE Regel für alle Stellen: Eine Produktion ist zu erfassen
// ([EinmessLage.pflicht]), wenn ihr Artikel im Einmessen ist oder sie
// eine Stichprobe ist.
//
// Bewusst ohne Flutter: Die Regeln lassen sich so prüfen.
// ═══════════════════════════════════════════════════════════════════════

/// So viele brauchbare Erfassungen braucht das Einmessen.
const int kEinmessenAnzahl = 10;

/// So weit darf die Leistung dieser Erfassungen höchstens streuen
/// (Standardabweichung je Mittelwert).
const double kEinmessenStreuung = 0.10;

/// So weit darf die Ausbeute dieser Erfassungen höchstens streuen — als
/// Standardabweichung in Prozentpunkten (0,025 = 2,5 Punkte). Passend zur
/// Stichprobe ([kStichprobeAusbeutePunkte]): Bei dieser Streuung liegen
/// normale Werte fast immer innerhalb von ±5 Punkten.
const double kEinmessenAusbeuteStreuung = 0.025;

/// Ab dieser Abweichung von der eingemessenen Leistung (und bei
/// Kurz-Erfassungen von der erwarteten Dauer) wird neu eingemessen —
/// relativ.
const double kStichprobeAbweichung = 0.20;

/// Ab so vielen Prozentpunkten Abweichung von der eingemessenen Ausbeute
/// wird neu eingemessen — absolut: 80 % → unter 75 %. Relativ wären
/// 20 % bei der Ausbeute viel zu grob.
const double kStichprobeAusbeutePunkte = 0.05;

/// So viele der letzten Kurz-Erfassungen zeigt der Stand mit ihrer Dauer
/// gegen die erwartete.
const int kDauerPruefungenMax = 8;

/// Eine Kurz-Erfassung, an der eingemessenen Leistung gemessen.
typedef DauerPruefung = ({
  DateTime datum,
  double istMinuten,
  double sollMinuten,
});

/// Etwa jede so vielte Produktion eines eingemessenen Artikels ist eine
/// Stichprobe — zufällig.
const int kStichprobeJede = 12;

/// Spätestens die so vielte Produktion ohne volle Erfassung ist eine
/// Stichprobe.
const int kStichprobeSpaetestens = 20;

/// Unter diesem Schlüssel steht in `app_settings`, ab welchem Tag ein
/// Artikel neu eingemessen wird (JSON: Artikel-ID → „JJJJ-MM-TT").
/// Erfassungen davor zählen fürs Einmessen nicht mehr.
const String kEinmessenNeuAbSchluessel = 'einmessen_neu_ab';

/// So oft in Folge muss die Dauer einer Kurz-Erfassung um mehr als
/// [kStichprobeAbweichung] von der erwarteten abweichen, bis neu
/// eingemessen wird.
const int kDauerAbweichungFolge = 2;

/// Eine Kurz-Erfassung (nur Zeiten): wie lange die Produktion von Start
/// bis „Aufgelegt fertig" dauerte und wie viel Rohware für sie geplant
/// war. Erwartet sind geplante Rohware ÷ eingemessene Leistung.
typedef ZeitMessung = ({DateTime datum, double minuten, double rohKgPlan});

/// Schlüssel für die geplante Rohware eines Artikels an einem Tag.
String einmessPlanSchluessel(String productId, DateTime tag) =>
    '$productId|${tag.year}-${tag.month}-${tag.day}';

/// Die Kurz-Erfassung als [ZeitMessung] — null, wenn sie keine ist, ihr
/// eine Zeit fehlt oder für den Tag keine Rohware geplant war.
ZeitMessung? zeitMessungAus(
  ProductionHistoryData h,
  Map<String, double> planRohKg,
) {
  if (h.deletedAt != null || h.quelle != kQuelleNurZeiten) return null;
  final roh = h.kgRohware;
  if (roh != null && roh > 0) return null;
  final minuten =
      ProduktionErfassenService.produktionszeitMinuten(h.startzeit, h.endzeit);
  if (minuten == null || minuten <= 0) return null;
  final tag = tagOhneZeit(h.datum);
  final plan = planRohKg[einmessPlanSchluessel(h.productId, tag)];
  if (plan == null || !plan.isFinite || plan <= 0) return null;
  return (datum: tag, minuten: minuten, rohKgPlan: plan);
}

/// Eine brauchbare Erfassung: Leistung (kg Rohware je Stunde) und
/// Ausbeute (Fertigware je Rohware, 0…1).
typedef EinmessWert = ({DateTime datum, double kgProStunde, double ausbeute});

/// Die Erfassung als [EinmessWert] — null, wenn ihr Rohware, eine
/// plausible Ausbeute oder die Zeit fehlt. Nach denselben Regeln wie die
/// Planung ([verlustAnteilVon], [produktionsMinutenVon]).
EinmessWert? einmessWertAus(ProductionHistoryData h) {
  if (h.deletedAt != null) return null;
  final roh = h.kgRohware;
  if (roh == null || !roh.isFinite || roh <= 0) return null;
  final verlust = verlustAnteilVon(h);
  if (verlust == null) return null;
  final minuten = produktionsMinutenVon(h, roh);
  if (minuten == null || !minuten.isFinite || minuten <= 0) return null;
  return (
    datum: tagOhneZeit(h.datum),
    kgProStunde: roh / minuten * 60,
    ausbeute: 1 - verlust,
  );
}

/// Wo ein Artikel beim Einmessen steht.
class EinmessStand {
  const EinmessStand({
    required this.eingemessen,
    required this.anzahl,
    this.seit,
    this.leistungKgH,
    this.ausbeute,
    this.streuungLeistung,
    this.streuungAusbeute,
    this.stichproben = 0,
    this.letzteVolle,
    this.abweichungAm,
    this.abweichungDurchDauer = false,
    this.neuAb,
    this.dauerPruefungen = const [],
  });

  /// Noch keine brauchbare Erfassung.
  static const leer = EinmessStand(eingemessen: false, anzahl: 0);

  final bool eingemessen;

  /// Brauchbare Erfassungen der laufenden Reihe, höchstens
  /// [kEinmessenAnzahl] — eingemessen: die der Reihe, die gereicht hat.
  final int anzahl;

  /// Eingemessen seit — die letzte Erfassung der Reihe, die gereicht hat.
  final DateTime? seit;

  /// Ø Leistung und Ø Ausbeute der Reihe.
  final double? leistungKgH;
  final double? ausbeute;

  /// Wie weit die Leistung der Reihe streut — je Mittelwert (0…1).
  final double? streuungLeistung;

  /// Wie weit die Ausbeute der Reihe streut — Standardabweichung als
  /// Anteil (0,01 = 1 Prozentpunkt).
  final double? streuungAusbeute;

  /// Volle Erfassungen seit dem Einmessen, die zu den Werten passten.
  final int stichproben;

  /// Die letzte brauchbare Erfassung.
  final DateTime? letzteVolle;

  /// Wann zuletzt eine Erfassung so weit abwich, dass neu eingemessen wird
  /// — null, wenn das nie geschah.
  final DateTime? abweichungAm;

  /// Die Abweichung kam von Kurz-Erfassungen: Die Dauer lag
  /// [kDauerAbweichungFolge]-mal in Folge daneben.
  final bool abweichungDurchDauer;

  /// Ab diesem Tag wird von Hand oder nach einer Freigabe neu eingemessen
  /// — Erfassungen davor zählen nicht. null: nie.
  final DateTime? neuAb;

  /// Die letzten [kDauerPruefungenMax] Kurz-Erfassungen, die an der
  /// eingemessenen Leistung gemessen wurden — die älteste zuerst. Ein Trend
  /// ist so zu sehen, bevor [kDauerAbweichungFolge]-mal in Folge auslöst.
  final List<DauerPruefung> dauerPruefungen;

  /// Derselbe Stand mit [neuAb].
  EinmessStand mitNeuAb(DateTime? tag) => EinmessStand(
        eingemessen: eingemessen,
        anzahl: anzahl,
        seit: seit,
        leistungKgH: leistungKgH,
        ausbeute: ausbeute,
        streuungLeistung: streuungLeistung,
        streuungAusbeute: streuungAusbeute,
        stichproben: stichproben,
        letzteVolle: letzteVolle,
        abweichungAm: abweichungAm,
        abweichungDurchDauer: abweichungDurchDauer,
        neuAb: tag,
        dauerPruefungen: dauerPruefungen,
      );

  /// Wie viele brauchbare Erfassungen noch fehlen.
  int get fehlen => math.max(0, kEinmessenAnzahl - anzahl);

  /// Genug Erfassungen, aber sie streuen zu sehr.
  bool get streutZuSehr => !eingemessen && anzahl >= kEinmessenAnzahl;

  /// „Einmessen 4/10", „Eingemessen".
  String get kurztext =>
      eingemessen ? 'Eingemessen' : 'Einmessen $anzahl/$kEinmessenAnzahl';
}

/// Standardabweichung je Mittelwert — unendlich ohne positiven Mittelwert.
double streuungVon(List<double> werte) {
  if (werte.isEmpty) return double.infinity;
  final mittel = werte.reduce((a, b) => a + b) / werte.length;
  if (!mittel.isFinite || mittel <= 0) return double.infinity;
  var q = 0.0;
  for (final w in werte) {
    q += (w - mittel) * (w - mittel);
  }
  return math.sqrt(q / werte.length) / mittel;
}

/// Standardabweichung — unendlich ohne Werte.
double standardabweichungVon(List<double> werte) {
  if (werte.isEmpty) return double.infinity;
  final mittel = werte.reduce((a, b) => a + b) / werte.length;
  var q = 0.0;
  for (final w in werte) {
    q += (w - mittel) * (w - mittel);
  }
  return math.sqrt(q / werte.length);
}

double _mittel(List<double> werte) =>
    werte.reduce((a, b) => a + b) / werte.length;

bool _weichtAb(double wert, double soll) =>
    soll <= 0 || (wert / soll - 1).abs() > kStichprobeAbweichung;

List<DauerPruefung> _letztePruefungen(List<DauerPruefung> alle) =>
    alle.length <= kDauerPruefungenMax
        ? alle
        : alle.sublist(alle.length - kDauerPruefungenMax);

/// Der Stand aus den brauchbaren Erfassungen [werte] eines Artikels —
/// und seinen Kurz-Erfassungen [zeiten].
///
/// Geht alles der Reihe nach durch: Im Einmessen zählen die letzten
/// [kEinmessenAnzahl] Erfassungen; streuen sie wenig genug, ist der
/// Artikel eingemessen — mit ihren Mittelwerten. Jede spätere volle
/// Erfassung wird an diesen Werten gemessen: Weicht die Leistung um mehr
/// als [kStichprobeAbweichung] oder die Ausbeute um mehr als
/// [kStichprobeAusbeutePunkte] ab, beginnt mit ihr eine neue Reihe. Weicht die
/// Dauer von Kurz-Erfassungen [kDauerAbweichungFolge]-mal in Folge so weit
/// von der erwarteten ab, beginnt eine leere Reihe. Kurz-Erfassungen im
/// Einmessen zählen nicht.
EinmessStand einmessStandAus(
  Iterable<EinmessWert> werte, {
  Iterable<ZeitMessung> zeiten = const [],
}) {
  final volle = [...werte];
  if (volle.isEmpty) return EinmessStand.leer;
  // Alles nach Tag; am selben Tag die volle Erfassung zuerst.
  final folge = <(DateTime, EinmessWert?, ZeitMessung?)>[
    for (final w in volle) (w.datum, w, null),
    for (final z in zeiten) (z.datum, null, z),
  ]..sort((a, b) {
      final d = a.$1.compareTo(b.$1);
      if (d != 0) return d;
      return (a.$2 == null ? 1 : 0).compareTo(b.$2 == null ? 1 : 0);
    });

  var reihe = <EinmessWert>[];
  EinmessStand? fest;
  var stichproben = 0;
  var dauerDaneben = 0;
  DateTime? abweichung;
  var durchDauer = false;
  DateTime? letzteVolle;
  final pruefungen = <DauerPruefung>[];

  for (final (datum, w, z) in folge) {
    final f = fest;
    if (z != null) {
      // Kurz-Erfassung: nur bei eingemessenen Artikeln ein Signal.
      if (f == null) continue;
      final soll = z.rohKgPlan / f.leistungKgH! * 60;
      pruefungen.add((datum: datum, istMinuten: z.minuten, sollMinuten: soll));
      if (!_weichtAb(z.minuten, soll)) {
        dauerDaneben = 0;
        continue;
      }
      if (++dauerDaneben < kDauerAbweichungFolge) continue;
      fest = null;
      stichproben = 0;
      dauerDaneben = 0;
      abweichung = datum;
      durchDauer = true;
      reihe = [];
      continue;
    }
    if (w == null) continue;
    letzteVolle = w.datum;
    if (f != null) {
      if (_weichtAb(w.kgProStunde, f.leistungKgH!) ||
          (w.ausbeute - f.ausbeute!).abs() > kStichprobeAusbeutePunkte) {
        fest = null;
        stichproben = 0;
        abweichung = w.datum;
        durchDauer = false;
        reihe = [w];
      } else {
        stichproben++;
      }
      dauerDaneben = 0;
      continue;
    }
    reihe.add(w);
    if (reihe.length > kEinmessenAnzahl) reihe.removeAt(0);
    if (reihe.length < kEinmessenAnzahl) continue;
    final leistung = [for (final r in reihe) r.kgProStunde];
    final ausbeute = [for (final r in reihe) r.ausbeute];
    final sl = streuungVon(leistung);
    final sa = standardabweichungVon(ausbeute);
    if (sl <= kEinmessenStreuung && sa <= kEinmessenAusbeuteStreuung) {
      dauerDaneben = 0;
      fest = EinmessStand(
        eingemessen: true,
        anzahl: reihe.length,
        seit: w.datum,
        leistungKgH: _mittel(leistung),
        ausbeute: _mittel(ausbeute),
        streuungLeistung: sl,
        streuungAusbeute: sa,
      );
    }
  }

  final f = fest;
  if (f != null) {
    return EinmessStand(
      eingemessen: true,
      anzahl: f.anzahl,
      seit: f.seit,
      leistungKgH: f.leistungKgH,
      ausbeute: f.ausbeute,
      streuungLeistung: f.streuungLeistung,
      streuungAusbeute: f.streuungAusbeute,
      stichproben: stichproben,
      letzteVolle: letzteVolle,
      abweichungAm: abweichung,
      abweichungDurchDauer: durchDauer,
      dauerPruefungen: _letztePruefungen(pruefungen),
    );
  }
  final leistung = [for (final r in reihe) r.kgProStunde];
  final ausbeute = [for (final r in reihe) r.ausbeute];
  return EinmessStand(
    eingemessen: false,
    anzahl: reihe.length,
    leistungKgH: reihe.isEmpty ? null : _mittel(leistung),
    ausbeute: reihe.isEmpty ? null : _mittel(ausbeute),
    streuungLeistung: reihe.length > 1 ? streuungVon(leistung) : null,
    streuungAusbeute:
        reihe.length > 1 ? standardabweichungVon(ausbeute) : null,
    letzteVolle: letzteVolle,
    abweichungAm: abweichung,
    abweichungDurchDauer: durchDauer,
    dauerPruefungen: _letztePruefungen(pruefungen),
  );
}

/// Der Stand eines Artikels aus seiner Historie — Erfassungen vor [neuAb]
/// zählen nicht.
EinmessStand einmessStandAusHistorie(
  Iterable<ProductionHistoryData> historie, {
  DateTime? neuAb,
  Map<String, double> planRohKg = const {},
}) {
  final ab = neuAb == null ? null : tagOhneZeit(neuAb);
  bool zaehlt(DateTime d) => ab == null || !d.isBefore(ab);
  final stand = einmessStandAus(
    [
      for (final h in historie)
        if (einmessWertAus(h) case final w? when zaehlt(w.datum)) w,
    ],
    zeiten: [
      for (final h in historie)
        if (zeitMessungAus(h, planRohKg) case final z? when zaehlt(z.datum))
          z,
    ],
  );
  return ab == null ? stand : stand.mitNeuAb(ab);
}

/// Eine stabile Zahl aus [text] (FNV-1a, 32 Bit) — auf jedem Gerät und
/// bei jedem Start dieselbe, anders als `hashCode`.
int stabilerHash(String text) {
  var h = 0x811c9dc5;
  for (final c in utf8.encode(text)) {
    h ^= c;
    h = (h * 0x01000193) & 0xffffffff;
  }
  return h;
}

/// Ob die Produktion [taskId] zufällig als Stichprobe gezogen ist — etwa
/// jede [kStichprobeJede]., für dieselbe Produktion immer gleich.
bool zufallsStichprobe(String taskId) =>
    stabilerHash('stichprobe:$taskId') % kStichprobeJede == 0;

/// Einmess-Stand aller Artikel und welche Produktion zu erfassen ist.
class EinmessLage {
  const EinmessLage({
    this.staende = const {},
    this.folge = const {},
  });

  /// Je Artikel der Stand. Fehlt ein Artikel: noch keine brauchbare
  /// Erfassung.
  final Map<String, EinmessStand> staende;

  /// Je eingemessenem Artikel die Produktionen (Ketten-Wurzeln) nach
  /// seiner letzten vollen Erfassung, in Reihenfolge — für „spätestens
  /// die [kStichprobeSpaetestens].".
  final Map<String, List<String>> folge;

  EinmessStand standVon(String productId) =>
      staende[productId] ?? EinmessStand.leer;

  bool eingemessen(String productId) => standVon(productId).eingemessen;

  /// Die Produktion [taskId] von [productId] ist eine Stichprobe — nur bei
  /// eingemessenen Artikeln.
  bool stichprobe(String taskId, String productId) {
    if (!eingemessen(productId)) return false;
    if (zufallsStichprobe(taskId)) return true;
    final i = folge[productId]?.indexOf(taskId) ?? -1;
    return i >= 0 && (i + 1) % kStichprobeSpaetestens == 0;
  }

  /// Die Produktion ist zu erfassen: Ihr Artikel ist im Einmessen, oder sie
  /// ist eine Stichprobe.
  bool pflicht(String taskId, String productId) =>
      !eingemessen(productId) || stichprobe(taskId, productId);
}

/// Die Lage aus der Historie, den Ketten-Wurzeln (für die Reihenfolge der
/// Stichproben) und den Tagen, ab denen von Hand neu eingemessen wird.
EinmessLage einmessLageAus({
  required Iterable<ProductionHistoryData> historie,
  Iterable<ProductionTask> wurzeln = const [],
  Map<String, DateTime> neuAb = const {},
  Map<String, double> planRohKg = const {},
}) {
  final jeArtikel = <String, List<ProductionHistoryData>>{};
  for (final h in historie) {
    if (h.deletedAt != null) continue;
    (jeArtikel[h.productId] ??= []).add(h);
  }
  final staende = {
    for (final e in jeArtikel.entries)
      e.key: einmessStandAusHistorie(
        e.value,
        neuAb: neuAb[e.key],
        planRohKg: planRohKg,
      ),
  };

  return EinmessLage(staende: staende, folge: _folgeAus(staende, wurzeln));
}

Map<String, List<String>> _folgeAus(
  Map<String, EinmessStand> staende,
  Iterable<ProductionTask> wurzeln,
) {
  final jeArtikel = <String, List<ProductionTask>>{};
  for (final t in wurzeln) {
    if (t.parentTaskId != null || t.deletedAt != null) continue;
    if (t.status == 'storniert') continue;
    final s = staende[t.productId];
    final letzte = s?.letzteVolle;
    if (s == null || !s.eingemessen || letzte == null) continue;
    if (!tagOhneZeit(t.datum).isAfter(letzte)) continue;
    (jeArtikel[t.productId] ??= []).add(t);
  }
  final folge = <String, List<String>>{};
  for (final e in jeArtikel.entries) {
    e.value.sort((a, b) {
      final d = a.datum.compareTo(b.datum);
      return d != 0 ? d : a.id.compareTo(b.id);
    });
    folge[e.key] = [for (final t in e.value) t.id];
  }
  return folge;
}

/// Liest, ab wann Artikel von Hand neu eingemessen werden — Unlesbares
/// fällt weg.
Map<String, DateTime> einmessenNeuAbAusText(String? text) {
  if (text == null || text.isEmpty) return const {};
  try {
    final roh = jsonDecode(text);
    if (roh is! Map) return const {};
    return {
      for (final e in roh.entries)
        if (e.key is String && e.value is String)
          if (DateTime.tryParse(e.value as String) case final d?)
            e.key as String: tagOhneZeit(d),
    };
  } on FormatException {
    return const {};
  }
}

Future<Map<String, DateTime>> einmessenNeuAbLaden(AppDatabase db) async {
  final zeile = await (db.select(db.appSettings)
        ..where((s) => s.key.equals(kEinmessenNeuAbSchluessel)))
      .getSingleOrNull();
  return einmessenNeuAbAusText(zeile?.value);
}

String _tagText(DateTime d) => '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// [productId] wird ab [ab] neu eingemessen: Erfassungen davor zählen
/// fürs Einmessen nicht mehr. null nimmt das zurück. Gibt den vorigen Tag
/// zurück — für „Rückgängig".
///
/// Von Hand („Neu einmessen") und bei jeder neuen Freigabe aus der
/// Produktentwicklung.
Future<DateTime?> neuEinmessenSetzen(
  AppDatabase db,
  String productId,
  DateTime? ab,
) async {
  final alle = {...await einmessenNeuAbLaden(db)};
  final vorher = alle[productId];
  if (ab == null) {
    alle.remove(productId);
  } else {
    alle[productId] = tagOhneZeit(ab);
  }
  await db.into(db.appSettings).insertOnConflictUpdate(
        AppSettingsCompanion.insert(
          key: kEinmessenNeuAbSchluessel,
          value: jsonEncode({
            for (final e in alle.entries) e.key: _tagText(e.value),
          }),
          updatedAt: Value(DateTime.now()),
        ),
      );
  return vorher;
}

/// Die geplante Rohware je Artikel und Tag der Kurz-Erfassungen in
/// [historie] — aus den Ketten-Wurzeln, die erste Abteilung mit allen
/// Teilen, wie in der Produktionserfassung.
Future<Map<String, double>> _planRohKgLaden(
  AppDatabase db,
  List<ProductionHistoryData> historie,
) =>
    planRohKgLaden(db, [
      for (final h in historie)
        if (h.deletedAt == null &&
            h.quelle == kQuelleNurZeiten &&
            (h.kgRohware == null || h.kgRohware! <= 0))
          (h.productId, h.datum),
    ]);

/// Die geplante Rohware je Artikel und Tag ([einmessPlanSchluessel]) für
/// [tage] — aus den Ketten-Wurzeln, die erste Abteilung mit allen Teilen,
/// wie in der Produktionserfassung. Für Kurz-Erfassungen und abgehakte
/// Produktionen eingemessener Artikel: gewogen wurde dort nichts.
Future<Map<String, double>> planRohKgLaden(
  AppDatabase db,
  Iterable<(String, DateTime)> tage,
) async {
  final liste = tage.toList();
  if (liste.isEmpty) return const {};
  final schluesselMenge = {
    for (final (id, d) in liste) einmessPlanSchluessel(id, d),
  };
  final von = liste
      .map((e) => tagOhneZeit(e.$2))
      .reduce((a, b) => a.isBefore(b) ? a : b);
  final bis = liste
      .map((e) => tagOhneZeit(e.$2))
      .reduce((a, b) => a.isAfter(b) ? a : b);
  final wurzeln = await (db.select(db.productionTasks)
        ..where((t) => t.deletedAt.isNull())
        ..where((t) => t.parentTaskId.isNull())
        ..where((t) => t.status.isNotIn(const ['storniert']))
        ..where((t) => t.productId.isIn({for (final (id, _) in liste) id}))
        ..where((t) => t.datum.isBiggerOrEqualValue(von))
        ..where((t) => t.datum.isSmallerThanValue(tagPlus(bis, 1))))
      .get();
  final rohware = <String, double>{};
  final abteilung = <String, String>{};
  final schluessel = <String, String>{};
  for (final t in wurzeln) {
    final k = einmessPlanSchluessel(t.productId, t.datum);
    if (!schluesselMenge.contains(k)) continue;
    rohware[t.id] = t.mengeKg;
    abteilung[t.id] = t.abteilung;
    schluessel[t.id] = k;
  }
  if (rohware.isEmpty) return const {};
  // Ist der erste Schritt auf Tage verteilt, hängen die übrigen Teile als
  // Kinder derselben Abteilung an der Wurzel.
  final teile = await (db.select(db.productionTasks)
        ..where((t) => t.parentTaskId.isIn(rohware.keys))
        ..where((t) => t.deletedAt.isNull())
        ..where((t) => t.status.isNotIn(const ['storniert'])))
      .get();
  for (final teil in teile) {
    final w = teil.parentTaskId!;
    if (teil.abteilung == abteilung[w]) rohware[w] = rohware[w]! + teil.mengeKg;
  }
  final plan = <String, double>{};
  for (final e in rohware.entries) {
    final k = schluessel[e.key]!;
    plan[k] = (plan[k] ?? 0) + e.value;
  }
  return plan;
}

/// Der Stand von [productId] aus der Datenbank — wie in [einmessLageLaden].
/// Wer die Historie des Artikels schon geladen hat, gibt sie mit
/// [historie] mit.
Future<EinmessStand> einmessStandLaden(
  AppDatabase db,
  String productId, {
  List<ProductionHistoryData>? historie,
}) async {
  final eigene = historie ??
      await (db.select(db.productionHistory)
            ..where((h) => h.productId.equals(productId))
            ..where((h) => h.deletedAt.isNull()))
          .get();
  final neuAb = await einmessenNeuAbLaden(db);
  return einmessStandAusHistorie(
    eigene,
    neuAb: neuAb[productId],
    planRohKg: await _planRohKgLaden(db, eigene),
  );
}

/// Die Lage aus der Datenbank. Wer die ganze Historie schon geladen hat,
/// gibt sie mit [historie] mit.
Future<EinmessLage> einmessLageLaden(
  AppDatabase db, {
  List<ProductionHistoryData>? historie,
}) async {
  final alle = historie ??
      await (db.select(db.productionHistory)
            ..where((h) => h.deletedAt.isNull()))
          .get();
  final neuAb = await einmessenNeuAbLaden(db);
  final ohneFolge = einmessLageAus(
    historie: alle,
    neuAb: neuAb,
    planRohKg: await _planRohKgLaden(db, alle),
  );

  // Für die Reihenfolge der Stichproben: die Wurzeln der eingemessenen
  // Artikel nach ihrer letzten vollen Erfassung.
  final eingemessen = [
    for (final e in ohneFolge.staende.entries)
      if (e.value.eingemessen && e.value.letzteVolle != null) e,
  ];
  if (eingemessen.isEmpty) return ohneFolge;
  final ab = eingemessen
      .map((e) => e.value.letzteVolle!)
      .reduce((a, b) => a.isBefore(b) ? a : b);
  final wurzeln = await (db.select(db.productionTasks)
        ..where((t) => t.deletedAt.isNull())
        ..where((t) => t.parentTaskId.isNull())
        ..where((t) => t.status.isNotIn(const ['storniert']))
        ..where((t) => t.productId.isIn([for (final e in eingemessen) e.key]))
        ..where((t) => t.datum.isBiggerThanValue(ab)))
      .get();
  return EinmessLage(
    staende: ohneFolge.staende,
    folge: _folgeAus(ohneFolge.staende, wurzeln),
  );
}

String _punkte(double? anteil) {
  if (anteil == null) return '—';
  // Auf eine Nachkommastelle — 0,0200000001 ist „2".
  final zehntel = (anteil * 1000).round();
  final text = zehntel % 10 == 0
      ? '${zehntel ~/ 10}'
      : '${zehntel ~/ 10},${zehntel % 10}';
  return '$text Prozentpunkte';
}

/// Was der Stand bedeutet, in einem Absatz — für den Artikel und seine
/// Statistik.
String einmessText(EinmessStand s) {
  String p(double? a) => a == null ? '—' : Format.prozent(a, nachkomma: 0);
  final grenze = 'bei der Leistung höchstens ${p(kEinmessenStreuung)}, '
      'bei der Ausbeute höchstens ${_punkte(kEinmessenAusbeuteStreuung)}';
  final neu = s.neuAb == null
      ? ''
      : ' Seit ${Format.datum(s.neuAb!)} wird neu eingemessen — ältere '
          'Erfassungen zählen nicht mehr.';
  final abweichung = s.abweichungAm == null
      ? ''
      : s.abweichungDurchDauer
          ? ' Am ${Format.datum(s.abweichungAm!)} wich die Dauer zum '
              '$kDauerAbweichungFolge. Mal in Folge um mehr als '
              '${p(kStichprobeAbweichung)} von der erwarteten ab — seitdem '
              'wird neu eingemessen.'
          : ' Am ${Format.datum(s.abweichungAm!)} wich eine Erfassung ab '
              '(Leistung um mehr als ${p(kStichprobeAbweichung)} oder '
              'Ausbeute um mehr als ${_punkte(kStichprobeAusbeutePunkte)}) — '
              'seitdem wird neu eingemessen.';
  if (s.eingemessen) {
    final n = s.stichproben;
    return [
      'Eingemessen seit ${Format.datum(s.seit!)}: '
          '${Format.zahl(s.leistungKgH!)} kg/h, Ausbeute ${p(s.ausbeute)}.',
      'Die $kEinmessenAnzahl Erfassungen streuen um '
          '${p(s.streuungLeistung)} (Leistung) und '
          '${_punkte(s.streuungAusbeute)} (Ausbeute) — erlaubt sind '
          '$grenze.',
      'Zu erfassen sind nur noch Stichproben — zufällig etwa jede '
          '$kStichprobeJede. Produktion, spätestens die '
          '$kStichprobeSpaetestens. Neu eingemessen wird, wenn eine volle '
          'Erfassung bei der Leistung um mehr als '
          '${p(kStichprobeAbweichung)} oder bei der Ausbeute um mehr als '
          '${_punkte(kStichprobeAusbeutePunkte)} abweicht.',
      'Sonst reichen auf dem Handy „Gestartet" und „Aufgelegt fertig"; weicht '
          'die Dauer $kDauerAbweichungFolge-mal in Folge um mehr als '
          '${p(kStichprobeAbweichung)} ab, wird neu eingemessen.',
      if (n == 1) 'Seitdem passte 1 Erfassung zu den Werten.',
      if (n > 1) 'Seitdem passten $n Erfassungen zu den Werten.',
      if (s.abweichungAm case final am?)
        'Zuvor neu eingemessen nach einer Abweichung am '
            '${Format.datum(am)}.',
    ].join(' ');
  }
  if (s.anzahl == 0) {
    final seit =
        s.abweichungAm != null || s.neuAb != null ? ' seit dem Neu-Einmessen' : '';
    return 'Noch keine volle Erfassung$seit (Rohware, Fertigware und Zeit). '
        'Nach '
        '$kEinmessenAnzahl Erfassungen, die wenig streuen ($grenze), ist '
        'der Artikel eingemessen und muss nur noch als Stichprobe erfasst '
        'werden.$abweichung$neu';
  }
  if (s.streutZuSehr) {
    return 'Die letzten $kEinmessenAnzahl Erfassungen streuen zu sehr: '
        'Leistung ${p(s.streuungLeistung)}, Ausbeute '
        '${_punkte(s.streuungAusbeute)} — erlaubt sind $grenze. Weiter voll '
        'erfassen; sobald $kEinmessenAnzahl Erfassungen in Folge ruhig '
        'genug sind, ist der Artikel eingemessen.$abweichung$neu';
  }
  return 'Einmessen: ${s.anzahl} von $kEinmessenAnzahl vollen Erfassungen '
      '(Rohware, Fertigware und Zeit). Noch ${s.fehlen}, dann ist der '
      'Artikel eingemessen, wenn die Werte wenig genug streuen '
      '($grenze).$abweichung$neu';
}
