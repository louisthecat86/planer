import '../../core/utils/datum.dart';
import '../../core/utils/format.dart';

// ═══════════════════════════════════════════════════════════════════════
// Assistent: die Fragen
//
// Der Assistent ist keine KI. Er kennt einen festen Katalog von Fragen;
// zu jeder gehört eine Rechnung mit den Daten des Planers und eine
// Antwort in Sätzen (assistent_antworten.dart). Ein Suchfeld erkennt aus
// Stichworten, welche Frage gemeint ist, und liest Tag und Zeitraum mit
// heraus — „Was geht am Freitag noch?" führt zu [AssistentFrage.tagNochFrei]
// für den nächsten Freitag.
//
// Bewusst ohne Flutter: Die Erkennung lässt sich so prüfen.
// ═══════════════════════════════════════════════════════════════════════

/// Die Gruppen der Fragenliste.
enum AssistentGruppe {
  auftragsbestand('Auftragsbestand und Lieferung'),
  tag('Einen Tag planen');

  const AssistentGruppe(this.label);
  final String label;
}

/// Eine Frage des Katalogs.
enum AssistentFrage {
  ungedeckt(
    gruppe: AssistentGruppe.auftragsbestand,
    titel: 'Was ist in den nächsten Tagen nicht gedeckt?',
    erklaerung: 'Je Artikel, was bis zum Versand weder im Lager liegt noch '
        'rechtzeitig eingeplant ist — aus dem zuletzt eingelesenen '
        'Auftragsbestand.',
    mitTagen: true,
    stichworte: [
      'gedeckt',
      'ungedeckt',
      'fehlt',
      'fehlen',
      'fehlmenge',
      'offen',
      'auftragsbestand',
      'auftraege',
      'bestellt',
    ],
  ),
  lieferfaehigkeit(
    gruppe: AssistentGruppe.auftragsbestand,
    titel: 'Wie ist unsere Lieferfähigkeit?',
    erklaerung: 'Wie viel der Auftragsmenge rechtzeitig gedeckt ist und '
        'welche Versandtage gefährdet sind.',
    mitTagen: true,
    stichworte: [
      'lieferfaehig',
      'lieferfaehigkeit',
      'liefern',
      'gefaehrdet',
      'versand',
      'versandtag',
      'puenktlich',
      'rechtzeitig',
      'ampel',
    ],
  ),
  planungPruefen(
    gruppe: AssistentGruppe.auftragsbestand,
    titel: 'Passt meine Planung noch zum Auftragsbestand?',
    erklaerung: 'Planung an Aufträgen, die inzwischen weniger, verschoben, '
        'ausgeliefert oder entfallen sind.',
    stichworte: [
      'passt',
      'stimmt',
      'geaendert',
      'aenderung',
      'storniert',
      'verschoben',
      'entfallen',
      'weniger',
      'pruefen',
      'konflikt',
    ],
  ),
  tagNochFrei(
    gruppe: AssistentGruppe.tag,
    titel: 'Was kann ich an einem Tag noch produzieren?',
    erklaerung: 'Der Planungsvorschlag für genau diesen Tag: was aus den '
        'offenen Bedarfen noch an die Bratstraße passt, nach Dringlichkeit '
        'und in der Reihenfolge der Regeln.',
    mitTag: true,
    stichworte: [
      'noch',
      'produzieren',
      'herstellen',
      'frei',
      'platz',
      'passt',
      'zusaetzlich',
      'auffuellen',
      'reinnehmen',
      'geht',
    ],
  ),
  tagPlanen(
    gruppe: AssistentGruppe.tag,
    titel: 'Wie plane ich einen Tag am besten?',
    erklaerung: 'Die Reihenfolge je Anlage nach den Regeln — Allergene, Bio, '
        'roh und gegart, Temperatur — neben der jetzigen, und wo davor '
        'gereinigt werden muss.',
    mitTag: true,
    stichworte: [
      'reihenfolge',
      'planen',
      'plane',
      'planung',
      'ablauf',
      'besten',
      'optimal',
      'sortieren',
      'reinigen',
      'reinigung',
    ],
  ),
  tagAuslastung(
    gruppe: AssistentGruppe.tag,
    titel: 'Ist ein Tag überbucht, und wo hakt es?',
    erklaerung: 'Die Auslastung je Anlage und Abteilung, was über der '
        'Kapazität liegt und wo die Reihenfolge eine Reinigung erzwingt.',
    mitTag: true,
    stichworte: [
      'ueberbucht',
      'voll',
      'auslastung',
      'ausgelastet',
      'kapazitaet',
      'hakt',
      'eng',
      'zuviel',
      'schaffen',
      'problem',
    ],
  );

  const AssistentFrage({
    required this.gruppe,
    required this.titel,
    required this.erklaerung,
    required this.stichworte,
    this.mitTag = false,
    this.mitTagen = false,
  });

  final AssistentGruppe gruppe;
  final String titel;
  final String erklaerung;

  /// Wörter, an denen die Suche die Frage erkennt — klein, ohne Umlaute
  /// (siehe [normalisiere]).
  final List<String> stichworte;

  /// Die Frage gilt für einen Tag.
  final bool mitTag;

  /// Die Frage gilt für die nächsten Tage (Zeitraum in Tagen).
  final bool mitTagen;
}

/// So viele Tage zählen ohne Angabe: eine Woche.
const int kAssistentStandardTage = 7;

/// Zeiträume zur Auswahl.
const List<int> kAssistentTageAuswahl = [3, 7, 14];

/// Eine Frage mit ihren Angaben — der Schlüssel der Antwort.
typedef AssistentAnfrage = ({AssistentFrage frage, DateTime? tag, int? tage});

/// Die Frage [frage] mit Tag und Zeitraum als Text: „Was kann ich am
/// Fr 04.12. noch produzieren?".
String frageText(AssistentFrage frage, {DateTime? tag, int? tage}) {
  final n = tage ?? kAssistentStandardTage;
  final t = tag;
  return switch (frage) {
    AssistentFrage.ungedeckt => 'Was ist in den nächsten $n Tagen nicht '
        'gedeckt?',
    AssistentFrage.lieferfaehigkeit =>
      'Wie ist unsere Lieferfähigkeit in den nächsten $n Tagen?',
    AssistentFrage.planungPruefen => frage.titel,
    AssistentFrage.tagNochFrei => t == null
        ? frage.titel
        : 'Was kann ich am ${Format.tagKurz(t)} noch produzieren?',
    AssistentFrage.tagPlanen => t == null
        ? frage.titel
        : 'Wie plane ich den ${Format.tagKurz(t)} am besten?',
    AssistentFrage.tagAuslastung => t == null
        ? frage.titel
        : 'Ist der ${Format.tagKurz(t)} überbucht, und wo hakt es?',
  };
}

/// Der nächste Arbeitstag (Montag bis Freitag) ab [heute] — heute selbst,
/// wenn [mitHeute] und heute ein Arbeitstag ist.
DateTime naechsterArbeitstag(DateTime heute, {bool mitHeute = false}) {
  var tag = tagOhneZeit(heute);
  if (!mitHeute) tag = tagPlus(tag, 1);
  while (tag.weekday == DateTime.saturday || tag.weekday == DateTime.sunday) {
    tag = tagPlus(tag, 1);
  }
  return tag;
}

/// Die nächsten [anzahl] Arbeitstage ab [heute] (heute eingeschlossen) —
/// zur Auswahl des Tags.
List<DateTime> arbeitstageAb(DateTime heute, {int anzahl = 6}) {
  final tage = <DateTime>[];
  var tag = naechsterArbeitstag(heute, mitHeute: true);
  while (tage.length < anzahl) {
    tage.add(tag);
    tag = naechsterArbeitstag(tag);
  }
  return tage;
}

// ═══════════════════════════════════════════════════════════════════════
// Erkennung
// ═══════════════════════════════════════════════════════════════════════

/// Eine erkannte Frage samt dem, was aus dem Text herausgelesen wurde.
class FrageTreffer {
  const FrageTreffer({
    required this.frage,
    required this.punkte,
    this.tag,
    this.tage,
  });

  final AssistentFrage frage;

  /// Wie gut der Text passt — mehr ist besser.
  final int punkte;

  /// Aus dem Text gelesen: „Freitag", „morgen", „4.12." — null ohne.
  final DateTime? tag;

  /// Aus dem Text gelesen: „14 Tage", „2 Wochen" — null ohne.
  final int? tage;

  AssistentAnfrage get anfrage => (
        frage: frage,
        tag: frage.mitTag ? tag : null,
        tage: frage.mitTagen ? tage : null,
      );
}

/// Klein, ohne Umlaute und ß, Satzzeichen als Leerzeichen.
String normalisiere(String text) => text
    .toLowerCase()
    .replaceAll('ä', 'ae')
    .replaceAll('ö', 'oe')
    .replaceAll('ü', 'ue')
    .replaceAll('ß', 'ss')
    .replaceAll(RegExp(r'[^a-z0-9.]+'), ' ')
    .trim();

const List<String> _wochentage = [
  'montag',
  'dienstag',
  'mittwoch',
  'donnerstag',
  'freitag',
  'samstag',
  'sonntag',
];

/// Der Tag, den [text] nennt — „heute", „morgen", „übermorgen", ein
/// Wochentag (der nächste, heute eingeschlossen; mit „nächste Woche" eine
/// Woche später) oder ein Datum „4.12." / „04.12.2026". null ohne.
DateTime? tagAusText(String text, DateTime heute) {
  final t = normalisiere(text);
  final h = tagOhneZeit(heute);
  final datum =
      RegExp(r'(?:^|\s)(\d{1,2})\.(\d{1,2})\.(\d{4})?').firstMatch(t);
  if (datum != null) {
    final d = int.parse(datum.group(1)!);
    final m = int.parse(datum.group(2)!);
    final j = datum.group(3);
    if (d >= 1 && d <= 31 && m >= 1 && m <= 12) {
      var ergebnis = DateTime(j == null ? h.year : int.parse(j), m, d);
      // Ohne Jahr: ein Datum, das schon vorbei ist, meint das nächste Jahr.
      if (j == null && ergebnis.isBefore(h)) {
        ergebnis = DateTime(h.year + 1, m, d);
      }
      return ergebnis;
    }
  }
  final woerter = t.replaceAll('.', ' ').split(' ').toSet();
  if (woerter.contains('uebermorgen')) return tagPlus(h, 2);
  if (woerter.contains('morgen')) return tagPlus(h, 1);
  if (woerter.contains('heute')) return h;
  for (final (i, name) in _wochentage.indexed) {
    if (!woerter.contains(name)) continue;
    var abstand = (i + 1 - h.weekday) % 7;
    if (t.contains('naechste woche') || t.contains('naechsten woche')) {
      abstand += 7;
    }
    return tagPlus(h, abstand);
  }
  return null;
}

/// Der Zeitraum in Tagen, den [text] nennt — „10 Tage", „2 Wochen",
/// „Woche". null ohne. Höchstens 60 Tage.
int? tageAusText(String text) {
  final t = normalisiere(text);
  final tage = RegExp(r'(\d+)\s*tag').firstMatch(t);
  if (tage != null) return int.parse(tage.group(1)!).clamp(1, 60);
  final wochen = RegExp(r'(\d+)\s*woche').firstMatch(t);
  if (wochen != null) return (int.parse(wochen.group(1)!) * 7).clamp(1, 60);
  if (RegExp(r'\bwoche').hasMatch(t) && !t.contains('naechste')) {
    return kAssistentStandardTage;
  }
  return null;
}

/// Die Fragen, die zu [text] passen — die beste zuerst. Leer, wenn kein
/// Stichwort passt.
///
/// Je Stichwort gibt es einen Punkt. Nennt der Text einen Tag, zählen die
/// Fragen zu einem Tag einen Punkt mehr — „Was geht am Freitag?" ist eine
/// Frage zu einem Tag, nicht zum Auftragsbestand.
List<FrageTreffer> erkenneFragen(String text, {required DateTime heute}) {
  final t = normalisiere(text);
  if (t.isEmpty) return const [];
  final woerter = t.replaceAll('.', ' ').split(' ');
  final tag = tagAusText(text, heute);
  final tage = tageAusText(text);
  final treffer = <FrageTreffer>[];
  for (final f in AssistentFrage.values) {
    var punkte = 0;
    for (final s in f.stichworte) {
      if (woerter.any((w) => w.startsWith(s))) punkte++;
    }
    if (punkte == 0) continue;
    if (tag != null && f.mitTag) punkte++;
    if (tage != null && f.mitTagen) punkte++;
    treffer.add(FrageTreffer(frage: f, punkte: punkte, tag: tag, tage: tage));
  }
  treffer.sort((a, b) {
    final p = b.punkte.compareTo(a.punkte);
    if (p != 0) return p;
    return a.frage.index.compareTo(b.frage.index);
  });
  return treffer;
}
