import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/abteilungen.dart';
import '../../core/constants/linien_ende.dart';
import '../../core/database/database.dart';
import '../../core/providers/database_provider.dart';
import '../../core/providers/daten_waechter.dart';
import '../../core/services/erledigt_service.dart';
import '../../core/services/reihenfolge_regeln.dart';
import '../../core/services/tagesaufgaben_service.dart';
import '../../core/services/week_snapshot_service.dart'
    show
        ArchivAufgabe,
        ArchivKarte,
        ArchivKettenNachbar,
        ArchivKettenSchritt,
        ArchivPlan,
        ArchivSpur,
        SnapshotZusatzzeit;
import '../../core/utils/datum.dart';
import '../../core/utils/kalenderwoche.dart';

/// Standard-Kapazität pro Abteilung und Tag in Minuten (10 h), wenn für die
/// Abteilung kein abweichender Wert gepflegt ist.
const double kStandardKapazitaetMinuten = 600;

/// Auslastungs-Status einer Abteilung an einem Tag — steuert die Ampelfarbe
/// auf dem Board.
///
/// - [frei]: unter 75 % belegt ? es passt noch was rein (grau).
/// - [gut]: 75–100 % belegt ? gut gefüllt (grün).
/// - [ueberbucht]: über 100 % ? mehr geplant als Kapazität (rot).
enum CapacityStatus { frei, gut, ueberbucht }

/// Gemeinsame Auslastungs-Rechnung für Wochenzelle und Tages-Spur.
mixin _Auslastung {
  List<BoardTask> get tasks;
  double get kapazitaetMinuten;

  /// Rüst-, Reinigungs- und sonstige Nebenzeiten dieser Spur an diesem Tag.
  /// Sie blockieren dieselbe Anlage wie die Produktion und zählen deshalb
  /// voll in die Belegung.
  List<Zusatzzeit> get zusatzzeiten => const [];

  /// Reine Produktionszeit der Aufträge.
  double get produktionsMinuten =>
      tasks.fold(0, (summe, t) => summe + t.dauerMinuten);

  /// Summe der Nebenzeiten (Rüsten, Reinigen, Sonstiges).
  double get zusatzMinuten =>
      zusatzzeiten.fold(0, (summe, z) => summe + z.minuten);

  /// Nachlauf des letzten Artikels an der Bratstraße — die Zeit, in der
  /// die Anlage steht, bis die Ware verpackt ist und gereinigt werden
  /// kann. null: kein Auftrag, keine Bratstraße oder noch nie erfasst.
  double? get nachlaufLetzter => null;

  double get nachlaufMinuten => nachlaufLetzter ?? 0;

  /// Was die Anlage belegt, ohne den Nachlauf — für den Reinigungsbeginn.
  double get belegtOhneNachlauf => produktionsMinuten + zusatzMinuten;

  double get belegtMinuten => belegtOhneNachlauf + nachlaufMinuten;

  /// Verbleibende freie Minuten (negativ bei Überbuchung).
  double get freiMinuten => kapazitaetMinuten - belegtMinuten;

  /// Belegungsgrad 0..n (1.0 = voll).
  double get auslastung =>
      kapazitaetMinuten > 0 ? belegtMinuten / kapazitaetMinuten : 0;

  CapacityStatus get status {
    if (belegtMinuten > kapazitaetMinuten) return CapacityStatus.ueberbucht;
    if (kapazitaetMinuten > 0 && auslastung >= 0.75) {
      return CapacityStatus.gut;
    }
    return CapacityStatus.frei;
  }
}

/// Eine Auftragskarte auf dem Board (eine Zeile aus `production_tasks`,
/// angereichert um den Produktnamen für die Anzeige).
class BoardTask {
  const BoardTask({
    required this.id,
    required this.productId,
    required this.productName,
    this.artikelnummer = '',
    required this.abteilung,
    required this.datum,
    required this.startZeit,
    required this.dauerMinuten,
    required this.mengeKg,
    required this.sortierung,
    required this.status,
    required this.mitgliederIds,
    this.parentTaskId,
    this.maschineId,
    this.erledigt,
    String? kettenId,
    required this.spurId,
    this.abschnitt,
    this.abschnitte = 0,
    this.abschnittErfassen = true,
    this.abschnittName,
    this.vorAbschnitt,
  }) : kettenId = kettenId ?? parentTaskId ?? id;

  /// Name des Abschnitts („Braten") — null ohne oder ohne Namen.
  final String? abschnittName;

  /// Liegt ein früherer Abschnitt derselben Produktion an einem späteren
  /// Tag, dessen Nummer — die Karte warnt dann. null, wenn die
  /// Reihenfolge stimmt.
  final int? vorAbschnitt;

  /// Bei Artikeln mit Zwischenabschluss: der Abschnitt der Produktion, zu
  /// dem die Karte gehört (1, 2, …) — jeder ist eine eigene Karte und
  /// lässt sich für sich verschieben. null ohne Abschnitte.
  final int? abschnitt;

  /// Wie viele Abschnitte die Produktion hat — 0 ohne.
  final int abschnitte;

  /// Wird ihr Abschnitt erfasst? Sonst steht er nur im Board.
  final bool abschnittErfassen;

  /// „2/3" — null ohne Abschnitte.
  String? get abschnittText =>
      abschnitt == null || abschnitte < 2 ? null : '$abschnitt/$abschnitte';

  /// Gehört die Karte zu einem Abschnitt nach dem ersten?
  bool get folgeschritt => (abschnitt ?? 1) > 1;

  final String id;
  final String productId;
  final String productName;

  /// Artikelnummer — im Board wichtig, weil Bezeichnungen sich ähneln
  /// („BIO - Rinderpatties …" vs. „BIO - Rindercevapcici …").
  final String artikelnummer;
  final Abteilung abteilung;

  /// Tag des Auftrags, normalisiert auf 00:00 Uhr.
  final DateTime datum;

  /// Geplante Startzeit als "HH:MM" oder null (Tag ohne feste Uhrzeit).
  final String? startZeit;

  final double dauerMinuten;
  final double mengeKg;

  /// Anlage, auf der der Auftrag läuft (null = keine/unbekannt).
  final String? maschineId;

  /// Spur, in der die Karte im Board steht (wie [BoardSpur.id]): die Spur
  /// ihrer Anlage — oder die Sammelspur ihrer Abteilung, wenn die Anlage
  /// dort keine eigene Spur hat, etwa weil sie aus einer anderen Abteilung
  /// stammt. Beim Verschieben zählt diese Spur, nicht die Anlage: Bleibt
  /// ein Auftrag in seiner Spur, behält er seine Anlage.
  final String spurId;

  /// Verkettung: der Vorgänger in der Produktion (die durch mehrere
  /// Abteilungen läuft). `null` = dieser Auftrag IST die Wurzel.
  final String? parentTaskId;

  /// Stabile Kennung der Auftragskette: die ID ihrer Wurzel. Alle Karten
  /// einer Produktion liefern denselben Wert und bekommen dadurch dieselbe
  /// Akzentfarbe und dieselben Kettenmarker.
  ///
  /// Früher stand hier `parentTaskId ?? id`. Weil jeder Schritt auf seinen
  /// VORGÄNGER zeigt, nicht auf die Wurzel, bekam ab dem dritten Schritt
  /// jede Karte eine eigene Kette — andere Farbe, keine Marker. Die Wurzel
  /// ermittelt jetzt das Laden des Boards; ohne sie bleibt der alte Wert.
  final String kettenId;

  /// Manuelle Reihenfolge innerhalb der Abteilung an einem Tag.
  final int sortierung;

  /// 'geplant' | 'in_arbeit' | 'fertig' (storniert wird gar nicht geladen).
  final String status;

  /// IDs aller zusammengefassten Tasks (gleiches Produkt + Abteilung + Tag).
  /// Bei einem einzelnen Task = [id]. Verschieben/Sortieren wirkt auf alle.
  final List<String> mitgliederIds;

  /// Ob und warum die Karte erledigt ist — null = offen. Eine gebündelte
  /// Karte ist erledigt, wenn es alle ihre Aufträge sind.
  final Erledigt? erledigt;
}

/// Eine Kapazitäts-SPUR im Board.
///
/// Bisher war jede Abteilung genau eine Zeile mit 8 h Kapazität. Das ist
/// falsch, sobald in einer Abteilung mehrere Anlagen ECHT PARALLEL laufen:
/// In der Verpackung arbeiten Multivac, Tiefzieher und Kleinbeutel-Anlage
/// gleichzeitig — mit einer gemeinsamen 8-h-Spur wäre der Tag rechnerisch
/// dreifach überbucht, obwohl real alles passt.
///
/// Deshalb ist die planbare Ressource jetzt die ANLAGE (sofern sie als
/// [Machine.istPlanungsressource] markiert ist). Abteilungen ohne solche
/// Anlagen behalten ihre gemeinsame Spur (maschineId == null).
class BoardSpur {
  const BoardSpur({
    required this.abteilung,
    required this.kapazitaetMinuten,
    this.maschineId,
    this.maschineName,
    this.eignungHinweis,
  });

  final Abteilung abteilung;

  /// null = Sammelspur der Abteilung (keine Anlagen-Auftrennung).
  final String? maschineId;
  final String? maschineName;

  /// Informativer Hinweis („nur Aufschnitt / Weberslicer") — kein Verbot.
  final String? eignungHinweis;

  final double kapazitaetMinuten;

  /// Eindeutige Kennung der Spur.
  String get id => '${abteilung.dbValue}|${maschineId ?? ''}';

  /// Beschriftung der Zeile.
  String get anzeigeName => maschineName ?? abteilung.anzeigeName;

  /// Ist dies eine Anlagen-Spur (statt einer Abteilungs-Sammelspur)?
  bool get istAnlage => maschineId != null;
}

/// Eine Zelle im Wochenboard: eine Spur an einem Tag.
class BoardCell with _Auslastung {
  BoardCell({
    required this.spur,
    required this.tag,
    required this.tasks,
    required this.kapazitaetMinuten,
    this.zusatzzeiten = const [],
    this.nachlaufLetzter,
  });

  final BoardSpur spur;
  final DateTime tag;

  Abteilung get abteilung => spur.abteilung;

  @override
  final List<BoardTask> tasks;
  @override
  final double kapazitaetMinuten;
  @override
  final List<Zusatzzeit> zusatzzeiten;
  @override
  final double? nachlaufLetzter;
}

/// Ein Schritt einer Auftragskette, der AUSSERHALB der aktuell gezeigten
/// Woche liegt — Basis für die Kettenmarker.
class KettenSchritt {
  const KettenSchritt({
    required this.abteilung,
    required this.datum,
    required this.kw,
  });

  final Abteilung abteilung;

  /// Tag des Schritts, 00:00 Uhr.
  final DateTime datum;

  /// ISO-Kalenderwoche des Schritts.
  final int kw;
}

/// Kettenmarker für eine Auftragskette: die nächstgelegene Vor- bzw.
/// Folgestufe, die außerhalb der aktuell gezeigten Woche liegt. Damit man
/// bei wochenübergreifenden Produktionen (z.B. KW29 schneiden → KW30
/// Bratstraße) den Zusammenhang nicht verliert.
class KettenNachbar {
  const KettenNachbar({this.vorher, this.nachher});

  /// Letzter Schritt der Kette VOR dieser Woche (null = keiner).
  final KettenSchritt? vorher;

  /// Erster Schritt der Kette NACH dieser Woche (null = keiner).
  final KettenSchritt? nachher;

  bool get hatNachbarn => vorher != null || nachher != null;
}

/// Das komplette Wochenboard (Abteilungen × Mo–Fr).
class WeekBoard {
  WeekBoard({
    required this.wochenStart,
    required this.tage,
    required this.spuren,
    required this.cells,
    this.kettenNachbarn = const {},
    this.amWochenende = const [],
  });

  /// Aufträge, die auf Samstag oder Sonntag dieser Woche liegen — das
  /// Board zeigt diese Tage nicht. Etwa aus der Zeit, als ein Aufteilen
  /// vom Freitag aus noch auf den Samstag fiel.
  final List<BoardTask> amWochenende;

  /// Montag der Woche, 00:00 Uhr.
  final DateTime wochenStart;

  /// Die angezeigten Tage (Mo–Fr).
  final List<DateTime> tage;

  /// Alle Spuren als Zeilen (Anlagen-Spuren bzw. Abteilungs-Sammelspuren).
  final List<BoardSpur> spuren;

  /// Zellen, indiziert über [_cellKey].
  final Map<String, BoardCell> cells;

  /// Kettenmarker je kettenId: Vor-/Folgestufen außerhalb dieser Woche.
  final Map<String, KettenNachbar> kettenNachbarn;

  /// Kettenmarker für einen Task (über seine [BoardTask.kettenId]).
  KettenNachbar? nachbarnFuer(BoardTask task) => kettenNachbarn[task.kettenId];

  /// Zelle für eine Spur an einem Tag.
  BoardCell cellFor(BoardSpur spur, DateTime tag) {
    final tagNorm = DateTime(tag.year, tag.month, tag.day);
    return cells[_cellKey(spur, tagNorm)] ??
        BoardCell(
          spur: spur,
          tag: tagNorm,
          tasks: const [],
          kapazitaetMinuten: spur.kapazitaetMinuten,
        );
  }
}

/// Eine Abteilungs-Spur in der Tagesübersicht.
class DayLane with _Auslastung {
  DayLane({
    required this.spur,
    required this.tasks,
    required this.kapazitaetMinuten,
    this.zusatzzeiten = const [],
    this.nachlaufLetzter,
  });

  final BoardSpur spur;

  Abteilung get abteilung => spur.abteilung;

  @override
  final List<BoardTask> tasks;
  @override
  final double kapazitaetMinuten;
  @override
  final List<Zusatzzeit> zusatzzeiten;
  @override
  final double? nachlaufLetzter;
}

/// Die komplette Tagesübersicht (alle Abteilungen für einen Tag).
class DayBoard {
  DayBoard({required this.tag, required this.lanes});

  /// Der Tag, 00:00 Uhr.
  final DateTime tag;

  /// Eine Spur pro Abteilung.
  final List<DayLane> lanes;
}

// ---------------------------------------------------------------------------
// Provider
// ---------------------------------------------------------------------------

/// Höchstzahl an IDs, die in EINE `IN (...)`-Abfrage gepackt werden.
///
/// SQLite begrenzt die Anzahl der Platzhalter je Statement. Drift setzt für
/// jede ID einen eigenen Platzhalter, und `_ladeKettenNachbarn` fragt die
/// Liste sogar zweimal ab (`id IN (...) OR parent_task_id IN (...)`) — die
/// Platzhalter zählen also doppelt. Bei einer vollen Woche mit vielen
/// Auftragsketten lief das auf das Limit zu; dann wirft nicht die Abfrage
/// eine hübsche Meldung, sondern das Wochenboard lädt gar nicht mehr.
///
/// 400 ist bewusst konservativ: klein genug für jede SQLite-Version, die
/// diese App antrifft, groß genug, dass im Alltag ein einziger Block reicht.
const int _kIdBlockGroesse = 400;

/// Zerlegt eine ID-Menge in Blöcke von höchstens [_kIdBlockGroesse].
Iterable<List<String>> _idBloecke(Iterable<String> ids) sync* {
  final liste = ids.toList();
  for (var i = 0; i < liste.length; i += _kIdBlockGroesse) {
    final ende = i + _kIdBlockGroesse;
    yield liste.sublist(i, ende > liste.length ? liste.length : ende);
  }
}

/// Tagesschlüssel für die Zuordnung von Nebenzeiten (ohne Uhrzeit).
String _tagKey(DateTime d) =>
    DateTime(d.year, d.month, d.day).toIso8601String();

/// Lädt Rüst-/Reinigungszeiten im Zeitraum und gruppiert sie nach
/// „<spurId>|<tag>". Gelöschte Einträge bleiben außen vor.
Future<Map<String, List<Zusatzzeit>>> _ladeZusatzzeiten(
  AppDatabase db, {
  required DateTime vonTag,
  required DateTime bisTag,
}) async {
  final von = DateTime(vonTag.year, vonTag.month, vonTag.day);
  final bis = DateTime(bisTag.year, bisTag.month, bisTag.day, 23, 59, 59);
  final zeilen = await (db.select(db.zusatzzeiten)
        ..where((z) => z.deletedAt.isNull())
        ..where((z) => z.datum.isBetweenValues(von, bis)))
      .get();
  final map = <String, List<Zusatzzeit>>{};
  for (final z in zeilen) {
    (map['${z.spurId}|${_tagKey(z.datum)}'] ??= []).add(z);
  }
  return map;
}

/// Wochenboard für die Woche, in die [anyDayInWeek] fällt.
///
/// Reagiert automatisch auf Kapazitäts-Änderungen (watch auf den Capacity-
/// Provider). Nach Task-Mutationen (verschieben, anlegen, löschen) muss der
/// Provider invalidiert werden:
/// `ref.invalidate(weekBoardProvider(anyDayInWeek))`.
///
/// `autoDispose`, weil der Schlüssel der Montag der jeweiligen Woche ist:
/// Ohne das bliebe jede einmal geöffnete Woche für die restliche Laufzeit
/// der App im Speicher. Beim Durchblättern eines Jahres kommen so über 50
/// vollständige Wochenboards samt Aufträgen und Spuren zusammen.
///
/// Verlassen und Zurückkehren lädt die Woche neu — das ist hier sogar
/// erwünscht: So sieht man immer den aktuellen Stand und nicht das, was
/// beim ersten Besuch galt.
final weekBoardProvider =
    FutureProvider.autoDispose.family<WeekBoard, DateTime>((ref, anyDayInWeek) {
  final db = ref.watch(databaseProvider);
  // Hält sich selbst aktuell — siehe daten_waechter.dart.
  neuLadenBeiAenderung(ref, db);
  return ladeWochenboard(db, anyDayInWeek);
});

/// Lädt das Wochenboard für die Woche, in die [anyDayInWeek] fällt — genau
/// so, wie das Board es zeigt.
///
/// Ohne Provider, damit auch das Archivieren es nutzen kann: Es friert
/// diesen Stand als Wochenplan ein ([archivPlanAusBoard]).
/// Typischer Nachlauf je Artikel — aus allen erfassten Produktionen mit
/// Ende Auflegen und Ende VPK.
Future<Map<String, (double, int)>> _ladeNachlauf(AppDatabase db) async {
  final historie = await (db.select(db.productionHistory)
        ..where((h) => h.deletedAt.isNull())
        ..where((h) => h.endeVpk.isNotNull()))
      .get();
  return nachlaufAusHistorie(historie);
}

/// Der Nachlauf des letzten Auftrags in [tasks] (schon in Reihenfolge) —
/// nur an der Bratstraße: Dort wird aufgelegt, und dort steht die Anlage,
/// bis die Ware verpackt ist.
double? _nachlaufLetzter(
  BoardSpur spur,
  List<BoardTask> tasks,
  Map<String, (double, int)> nachlauf,
) {
  if (spur.abteilung != Abteilung.bratstrasse || tasks.isEmpty) return null;
  return nachlauf[tasks.last.productId]?.$1;
}

/// Die Regeln aller Artikel für die Reihenfolge im Board — Merkmale,
/// Bratstraßen-Parameter und Nachlauf ([ladeArtikelRegeln]).
final artikelRegelnProvider =
    FutureProvider.autoDispose<Map<String, ArtikelRegel>>((ref) {
  final db = ref.watch(databaseProvider);
  neuLadenBeiAenderung(
    ref,
    db,
    tabellen: [
      db.products,
      db.productSteps,
      db.productStepParameters,
      db.productionHistory,
    ],
  );
  return ladeArtikelRegeln(db);
});

/// Wann je Abteilung gereinigt wird — die Bratstraße hat immer eine
/// Vorgabe ([ladeReinigungsVorgaben]).
final reinigungsVorgabenProvider =
    FutureProvider.autoDispose<Map<Abteilung, ReinigungsVorgabe>>((ref) {
  final db = ref.watch(databaseProvider);
  neuLadenBeiAenderung(ref, db, tabellen: [db.appSettings]);
  return ladeReinigungsVorgaben(db);
});

Future<WeekBoard> ladeWochenboard(
  AppDatabase db,
  DateTime anyDayInWeek,
) async {
  final wochenStart = _montag(anyDayInWeek);
  // Über die Tageszahl, nicht per Duration — sonst verrutscht das Ende der
  // Woche am Wochenende der Zeitumstellung um eine Stunde.
  final tage = List.generate(5, (i) => tagPlus(wochenStart, i));
  final wochenEndeExkl = tagPlus(wochenStart, 7);

  final planungsAnlagen = await _ladePlanungsAnlagen(db);
  final alleTasks = await _ladeBoardTasks(
    db,
    wochenStart,
    wochenEndeExkl,
    anlagenSpuren: _anlagenSpuren(planungsAnlagen),
    fuerAnzeige: true,
  );

  // Kettenmarker: Vor-/Folgestufen derselben Auftragskette, die außerhalb
  // dieser Woche liegen (wochenübergreifende Produktionen).
  final kettenNachbarn = await _ladeKettenNachbarn(
    db,
    wochenStart: wochenStart,
    wochenEndeExkl: wochenEndeExkl,
    kettenIds: alleTasks.map((t) => t.kettenId).toSet(),
  );

  // Abteilungen, in denen Aufträge OHNE gültige Anlagen-Spur liegen —
  // nur für die wird zusätzlich eine Sammelspur gezeigt.
  final ohneAnlage = _abteilungenOhneAnlagenSpur(alleTasks);

  final abteilungskapazitaeten = await ladeAbteilungskapazitaeten(db);
  final spuren = _baueSpuren(
    planungsAnlagen,
    ohneAnlage,
    abteilungskapazitaeten: abteilungskapazitaeten,
  );

  // Tasks den Spuren zuordnen.
  final tasksProZelle = <String, List<BoardTask>>{};
  for (final task in alleTasks) {
    final key = '${task.spurId}|${task.datum.toIso8601String()}';
    (tasksProZelle[key] ??= []).add(task);
  }
  for (final liste in tasksProZelle.values) {
    _sortiereTasks(liste);
  }

  // Nebenzeiten (Rüsten/Reinigen) der Woche laden und den Zellen zuordnen.
  final zusatzProZelle = await _ladeZusatzzeiten(
    db,
    vonTag: tage.first,
    bisTag: tage.last,
  );
  final nachlauf = await _ladeNachlauf(db);

  final cells = <String, BoardCell>{};
  for (final spur in spuren) {
    for (final tag in tage) {
      final key = _cellKey(spur, tag);
      final tasks = tasksProZelle[key] ?? const <BoardTask>[];
      cells[key] = BoardCell(
        spur: spur,
        tag: tag,
        tasks: tasks,
        zusatzzeiten: zusatzProZelle['${spur.id}|${_tagKey(tag)}'] ?? const [],
        kapazitaetMinuten: spur.kapazitaetMinuten,
        nachlaufLetzter: _nachlaufLetzter(spur, tasks, nachlauf),
      );
    }
  }

  return WeekBoard(
    wochenStart: wochenStart,
    tage: tage,
    spuren: spuren,
    cells: cells,
    kettenNachbarn: kettenNachbarn,
    amWochenende: [
      for (final t in alleTasks)
        if (istWochenende(t.datum)) t,
    ],
  );
}

/// Tagesübersicht für [datum] — eine Spur pro Abteilung, Tasks nach Startzeit
/// sortiert. Funktioniert für jeden Wochentag (nicht auf Mo–Fr beschränkt).
///
/// `autoDispose` aus demselben Grund wie beim Wochenboard — hier sogar
/// dringlicher, weil je aufgerufenem Tag ein eigener Eintrag entsteht.
final dayBoardProvider =
    FutureProvider.autoDispose.family<DayBoard, DateTime>((ref, datum) async {
  final db = ref.watch(databaseProvider);
  // Hält sich selbst aktuell — siehe daten_waechter.dart.
  neuLadenBeiAenderung(ref, db);

  final tag = DateTime(datum.year, datum.month, datum.day);
  final naechsterTag = tagPlus(tag, 1);

  final planungsAnlagen = await _ladePlanungsAnlagen(db);
  final alleTasks = await _ladeBoardTasks(
    db,
    tag,
    naechsterTag,
    anlagenSpuren: _anlagenSpuren(planungsAnlagen),
    fuerAnzeige: true,
  );
  final ohneAnlage = _abteilungenOhneAnlagenSpur(alleTasks);

  final abteilungskapazitaeten = await ladeAbteilungskapazitaeten(db);
  final spuren = _baueSpuren(
    planungsAnlagen,
    ohneAnlage,
    abteilungskapazitaeten: abteilungskapazitaeten,
  );

  final tasksProSpur = <String, List<BoardTask>>{};
  for (final task in alleTasks) {
    (tasksProSpur[task.spurId] ??= []).add(task);
  }

  final zusatzProSpur = await _ladeZusatzzeiten(db, vonTag: tag, bisTag: tag);
  final nachlauf = await _ladeNachlauf(db);

  final lanes = <DayLane>[];
  for (final spur in spuren) {
    final liste = tasksProSpur[spur.id] ?? <BoardTask>[];
    _sortiereTasks(liste);
    lanes.add(
      DayLane(
        spur: spur,
        tasks: liste,
        zusatzzeiten: zusatzProSpur['${spur.id}|${_tagKey(tag)}'] ?? const [],
        kapazitaetMinuten: spur.kapazitaetMinuten,
        nachlaufLetzter: _nachlaufLetzter(spur, liste, nachlauf),
      ),
    );
  }

  return DayBoard(tag: tag, lanes: lanes);
});

/// Sonstige Aufgaben der Woche, in die [anyDayInWeek] fällt — je
/// Abteilung und Tag in ihrer Reihenfolge. Lädt Montag bis Sonntag, damit
/// auch die Tagesansicht am Wochenende ihre Einträge findet.
///
/// Eigener Provider statt eines Teils des Wochenboards: Ein Haken an einer
/// Aufgabe lädt so nur die Aufgaben neu, nicht das ganze Board.
final tagesaufgabenProvider = FutureProvider.autoDispose
    .family<Map<AufgabenZelle, List<Tagesaufgabe>>, DateTime>(
        (ref, anyDayInWeek) {
  final db = ref.watch(databaseProvider);
  // Hält sich selbst aktuell — siehe daten_waechter.dart.
  neuLadenBeiAenderung(ref, db);
  final montag = _montag(anyDayInWeek);
  return TagesaufgabenService.fuerZeitraum(
    db,
    von: montag,
    bisExkl: tagPlus(montag, 7),
  );
});

// ---------------------------------------------------------------------------
// Interne Helfer
// ---------------------------------------------------------------------------

/// Lädt alle nicht-stornierten, nicht gelöschten Tasks im Zeitraum
/// [startInkl] (inklusive) bis [endeExkl] (exklusive) und reichert sie mit
/// dem Produktnamen an.
///
/// [anlagenSpuren]: die Anlagen-Spuren (siehe [_anlagenSpuren]) — daraus
/// die Spur jeder Karte.
///
/// [fuerAnzeige]: zusätzlich die Wurzel jeder Kette (für Farbe und
/// Kettenmarker) und den Erledigt-Stand bestimmen. Nur das Board braucht
/// das — die Kapazitätsrechnung spart sich die Abfragen.
Future<List<BoardTask>> _ladeBoardTasks(
  AppDatabase db,
  DateTime startInkl,
  DateTime endeExkl, {
  required Set<String> anlagenSpuren,
  bool fuerAnzeige = false,
}) async {
  final rows = await (db.select(db.productionTasks)
        ..where((t) => t.deletedAt.isNull())
        ..where((t) => t.datum.isBiggerOrEqualValue(startInkl))
        ..where((t) => t.datum.isSmallerThanValue(endeExkl))
        ..where((t) => t.status.isNotIn(const ['storniert'])))
      .get();
  if (rows.isEmpty) return const [];

  final productIds = rows.map((t) => t.productId).toSet();
  final produkte = <Product>[];
  for (final block in _idBloecke(productIds)) {
    produkte.addAll(
      await (db.select(db.products)..where((p) => p.id.isIn(block))).get(),
    );
  }
  final nameById = {
    for (final p in produkte) p.id: p.artikelbezeichnung,
  };
  final nrById = {
    for (final p in produkte) p.id: p.artikelnummer,
  };

  final wurzelVon = fuerAnzeige
      ? await ErledigtService.wurzeln(db, rows)
      : const <String, ProductionTask>{};
  final erledigtStand = fuerAnzeige
      ? await ErledigtService.stand(db, rows, wurzelVon: wurzelVon)
      : const <String, Erledigt>{};
  // Ketten mit Folgeschritt — auch wenn er außerhalb des Zeitraums liegt.
  final abschnitte = fuerAnzeige
      ? await ErledigtService.abschnitteJeArtikel(
          db,
          {for (final t in rows) t.productId},
        )
      : const <String, List<Abschnitt>>{};
  int? abschnittVon(ProductionTask t) {
    final a = abschnitte[t.productId];
    if (a == null) return null;
    // Aus der Zeit vor den Abschnitten: der Folgeschritt ist Abschnitt 2,
    // alles andere Abschnitt 1.
    final nr = t.abschnitt ?? ((t.folgeschritt ?? false) ? 2 : 1);
    if (nr < 1) return 1;
    return nr > a.length ? a.length : nr;
  }

  // Reihenfolge der Abschnitte: Liegt ein früherer Abschnitt derselben
  // Produktion an einem späteren Tag? Jeder Abschnitt wandert für sich,
  // da kann das passieren — die Karte warnt dann, verhindert wird nichts.
  final vorAbschnittVon = <String, int>{};
  final mitAbschnitten = {
    for (final e in abschnitte.entries)
      if (e.value.length > 1) e.key,
  };
  if (mitAbschnitten.isNotEmpty) {
    final umfeld = <ProductionTask>[];
    for (final block in _idBloecke(mitAbschnitten)) {
      umfeld.addAll(
        await (db.select(db.productionTasks)
              ..where((t) => t.deletedAt.isNull())
              ..where((t) => t.productId.isIn(block))
              ..where(
                (t) => t.datum.isBiggerOrEqualValue(tagPlus(startInkl, -60)),
              )
              ..where((t) => t.datum.isSmallerThanValue(tagPlus(endeExkl, 60)))
              ..where((t) => t.status.isNotIn(const ['storniert'])))
            .get(),
      );
    }
    final wurzelUmfeld = await ErledigtService.wurzeln(db, umfeld);
    // Je Kette und Abschnitt der späteste Tag.
    final spaetester = <String, Map<int, DateTime>>{};
    for (final t in umfeld) {
      final nr = abschnittVon(t);
      if (nr == null) continue;
      final kette = wurzelUmfeld[t.id]?.id ?? t.id;
      final tag = DateTime(t.datum.year, t.datum.month, t.datum.day);
      final m = spaetester[kette] ??= <int, DateTime>{};
      final alt = m[nr];
      if (alt == null || tag.isAfter(alt)) m[nr] = tag;
    }
    for (final t in rows) {
      final nr = abschnittVon(t);
      if (nr == null || nr < 2) continue;
      final m = spaetester[wurzelVon[t.id]?.id ?? t.id];
      if (m == null) continue;
      final tag = DateTime(t.datum.year, t.datum.month, t.datum.day);
      for (var j = nr - 1; j >= 1; j--) {
        final d = m[j];
        if (d != null && d.isAfter(tag)) {
          vorAbschnittVon[t.id] = j;
          break;
        }
      }
    }
  }

  final perRow = <BoardTask>[];
  for (final t in rows) {
    final abteilung = _abteilungOf(t.abteilung);
    if (abteilung == null) continue; // unbekannte Abteilung überspringen
    perRow.add(
      BoardTask(
        id: t.id,
        parentTaskId: t.parentTaskId,
        maschineId: t.maschineId,
        productId: t.productId,
        productName: nameById[t.productId] ?? 'Unbekannt',
        artikelnummer: nrById[t.productId] ?? '',
        abteilung: abteilung,
        datum: DateTime(t.datum.year, t.datum.month, t.datum.day),
        startZeit: t.startZeit,
        dauerMinuten: t.geplanteDauerMinuten,
        mengeKg: t.mengeKg,
        sortierung: t.sortierung,
        status: t.status,
        mitgliederIds: [t.id],
        erledigt: erledigtStand[t.id],
        kettenId: wurzelVon[t.id]?.id,
        spurId: _spurKey(abteilung.dbValue, t.maschineId, anlagenSpuren),
        abschnitt: abschnittVon(t),
        abschnitte: abschnitte[t.productId]?.length ?? 0,
        abschnittErfassen: switch (abschnittVon(t)) {
          final nr? => abschnitte[t.productId]![nr - 1].erfassen,
          null => true,
        },
        abschnittName: switch (abschnittVon(t)) {
          final nr? => abschnitte[t.productId]![nr - 1].name,
          null => null,
        },
        vorAbschnitt: vorAbschnittVon[t.id],
      ),
    );
  }

  // Die Teile EINER Produktion in derselben Abteilung am selben Tag zu
  // einem Feld bündeln (Dauer summiert, Menge repräsentativ) — etwa aus
  // einer alten Planung mit einem Auftrag je Schritt. Zwei Produktionen
  // desselben Artikels am selben Tag bleiben zwei Karten: Sonst stand nur
  // eine da, und wer sie löschte, sah plötzlich die zweite. Ebenso bleibt
  // der Folgeschritt eine eigene Karte, auch in derselben Abteilung.
  final gruppen = <String, List<BoardTask>>{};
  for (final bt in perRow) {
    final key = '${bt.productId}|${bt.kettenId}|${bt.abteilung.dbValue}'
        '|${bt.datum.toIso8601String()}|${bt.abschnitt}';
    (gruppen[key] ??= []).add(bt);
  }

  final result = <BoardTask>[];
  for (final g in gruppen.values) {
    if (g.length == 1) {
      result.add(g.first);
      continue;
    }
    var dauer = 0.0;
    var menge = 0.0;
    var sortierung = g.first.sortierung;
    String? start;
    for (final t in g) {
      dauer += t.dauerMinuten;
      if (t.mengeKg > menge) menge = t.mengeKg; // repräsentativ, nicht addieren
      if (t.sortierung < sortierung) sortierung = t.sortierung;
      if (t.startZeit != null &&
          (start == null || t.startZeit!.compareTo(start) < 0)) {
        start = t.startZeit;
      }
    }
    result.add(
      BoardTask(
        id: g.first.id,
        parentTaskId: g.first.parentTaskId,
        maschineId: g.first.maschineId,
        productId: g.first.productId,
        productName: g.first.productName,
        artikelnummer: g.first.artikelnummer,
        abteilung: g.first.abteilung,
        datum: g.first.datum,
        startZeit: start,
        dauerMinuten: dauer,
        mengeKg: menge,
        sortierung: sortierung,
        status: g.first.status,
        mitgliederIds: [for (final t in g) t.id],
        erledigt: _erledigtGebuendelt(g),
        kettenId: g.first.kettenId,
        spurId: g.first.spurId,
        abschnitt: g.first.abschnitt,
        abschnitte: g.first.abschnitte,
        abschnittErfassen: g.first.abschnittErfassen,
        abschnittName: g.first.abschnittName,
        vorAbschnitt: [
          for (final t in g)
            if (t.vorAbschnitt != null) t.vorAbschnitt,
        ].firstOrNull,
      ),
    );
  }
  return result;
}

/// Erledigt-Stand einer gebündelten Karte: erfasst, wenn alle ihre
/// Aufträge erfasst sind; abgehakt, wenn alle erledigt sind und
/// mindestens einer davon nur abgehakt — den Haken kann man dann noch
/// zurücknehmen. Sonst offen.
Erledigt? _erledigtGebuendelt(List<BoardTask> gruppe) {
  if (gruppe.every((t) => t.erledigt == Erledigt.erfasst)) {
    return Erledigt.erfasst;
  }
  if (gruppe.every((t) => t.erledigt != null)) return Erledigt.abgehakt;
  return null;
}

/// Sortiert Tasks innerhalb einer Zelle/Spur: zuerst nach der manuellen
/// [BoardTask.sortierung], dann nach Startzeit (Tasks ohne Startzeit hinten),
/// zuletzt nach Dauer absteigend.
void _sortiereTasks(List<BoardTask> tasks) {
  tasks.sort((a, b) {
    final sort = a.sortierung.compareTo(b.sortierung);
    if (sort != 0) return sort;

    final sa = a.startZeit;
    final sb = b.startZeit;
    if (sa != null && sb != null) {
      final cmp = sa.compareTo(sb);
      if (cmp != 0) return cmp;
    } else if (sa != null) {
      return -1;
    } else if (sb != null) {
      return 1;
    }
    return b.dauerMinuten.compareTo(a.dauerMinuten);
  });
}

/// Abteilung aus dem dbValue, oder null bei unbekanntem Wert.
Abteilung? _abteilungOf(String dbValue) {
  try {
    return Abteilung.fromDbValue(dbValue);
  } catch (_) {
    return null;
  }
}

/// Sammelt je Auftragskette den nächstgelegenen Schritt VOR und NACH der
/// aktuell gezeigten Woche. [kettenIds] sind die Wurzeln der Ketten (siehe
/// [BoardTask.kettenId]); von ihnen aus werden alle Schritte geladen —
/// Ebene für Ebene abwärts über `parentTaskId`, auch außerhalb des
/// Wochenfensters.
///
/// Jeder Schritt zeigt auf seinen Vorgänger, nicht auf die Wurzel. Früher
/// wurde nur eine Ebene geladen: Ab dem dritten Schritt fehlten die Marker.
/// Gelöschte Schritte zählen beim Durchlaufen mit — ein gelöschter
/// Zwischenschritt trennt die Kette nicht —, als Marker aber nicht.
Future<Map<String, KettenNachbar>> _ladeKettenNachbarn(
  AppDatabase db, {
  required DateTime wochenStart,
  required DateTime wochenEndeExkl,
  required Set<String> kettenIds,
}) async {
  if (kettenIds.isEmpty) return const {};

  // Schritt-ID → Wurzel seiner Kette, dazu die Zeilen selbst.
  final wurzelVon = {for (final id in kettenIds) id: id};
  final jeId = <String, ProductionTask>{};
  for (final block in _idBloecke(kettenIds)) {
    final wurzeln = await (db.select(db.productionTasks)
          ..where((t) => t.id.isIn(block)))
        .get();
    for (final w in wurzeln) {
      jeId[w.id] = w;
    }
  }
  var ebene = kettenIds;
  // Sicherung gegen Kreise in den Daten — echte Ketten sind kurz.
  for (var tiefe = 0; ebene.isNotEmpty && tiefe < 20; tiefe++) {
    final naechste = <String>{};
    for (final block in _idBloecke(ebene)) {
      final kinder = await (db.select(db.productionTasks)
            ..where((t) => t.parentTaskId.isIn(block)))
          .get();
      for (final k in kinder) {
        final wurzel = wurzelVon[k.parentTaskId];
        if (wurzel == null || wurzelVon.containsKey(k.id)) continue;
        wurzelVon[k.id] = wurzel;
        jeId[k.id] = k;
        naechste.add(k.id);
      }
    }
    ebene = naechste;
  }
  final rows =
      jeId.values.where((t) => t.deletedAt == null && t.status != 'storniert');

  final vorher = <String, ({Abteilung abteilung, DateTime datum})>{};
  final nachher = <String, ({Abteilung abteilung, DateTime datum})>{};
  for (final t in rows) {
    final abt = _abteilungOf(t.abteilung);
    if (abt == null) continue;
    final tag = DateTime(t.datum.year, t.datum.month, t.datum.day);
    final ketten = wurzelVon[t.id];
    if (ketten == null) continue;
    if (tag.isBefore(wochenStart)) {
      final cur = vorher[ketten];
      if (cur == null || tag.isAfter(cur.datum)) {
        vorher[ketten] = (abteilung: abt, datum: tag);
      }
    } else if (!tag.isBefore(wochenEndeExkl)) {
      final cur = nachher[ketten];
      if (cur == null || tag.isBefore(cur.datum)) {
        nachher[ketten] = (abteilung: abt, datum: tag);
      }
    }
  }

  final result = <String, KettenNachbar>{};
  for (final ketten in kettenIds) {
    final v = vorher[ketten];
    final na = nachher[ketten];
    if (v == null && na == null) continue;
    result[ketten] = KettenNachbar(
      vorher: v == null
          ? null
          : KettenSchritt(
              abteilung: v.abteilung,
              datum: v.datum,
              kw: isoKalenderwoche(v.datum),
            ),
      nachher: na == null
          ? null
          : KettenSchritt(
              abteilung: na.abteilung,
              datum: na.datum,
              kw: isoKalenderwoche(na.datum),
            ),
    );
  }
  return result;
}

/// Montag der Woche von [d], normalisiert auf 00:00 Uhr.
DateTime _montag(DateTime d) => tagPlus(d, -(d.weekday - 1));

/// Eindeutiger Schlüssel einer Wochenboard-Zelle.
String _cellKey(BoardSpur spur, DateTime tag) {
  final tagNorm = DateTime(tag.year, tag.month, tag.day);
  return '${spur.id}|${tagNorm.toIso8601String()}';
}

/// Kennungen aller Anlagen-Spuren („<abteilung>|<maschineId>") — wie
/// [BoardSpur.id]. Eine Anlage hat ihre Spur in ihrer Stammabteilung.
Set<String> _anlagenSpuren(List<Machine> planungsAnlagen) => {
      for (final m in planungsAnlagen) '${m.abteilung}|${m.id}',
    };

/// Abteilungen, in denen Aufträge ohne eigene Anlagen-Spur liegen — sie
/// brauchen zusätzlich eine Sammelspur.
Set<String> _abteilungenOhneAnlagenSpur(List<BoardTask> tasks) => {
      for (final t in tasks)
        if (t.spurId == '${t.abteilung.dbValue}|') t.abteilung.dbValue,
    };

/// Die Spur eines Auftrags der Abteilung [abteilung] (dbValue) auf der
/// Anlage [maschineId].
///
/// Hat die Anlage in SEINER Abteilung eine eigene Kapazitätsspur, zählt er
/// dort. Sonst fällt er in die Sammelspur seiner Abteilung — so geht kein
/// Auftrag verloren: nicht, wenn die Anlage fehlt oder gelöscht wurde, und
/// nicht, wenn sie aus einer anderen Abteilung stammt (der Rollenschneider
/// der Zerlegung, der bei einem Artikel an der Bratstraße arbeitet).
/// Früher landete ein solcher Auftrag auf einer Spur, die es nicht gab —
/// und verschwand aus dem Board.
String _spurKey(
  String abteilung,
  String? maschineId,
  Set<String> anlagenSpuren,
) {
  final key = '$abteilung|$maschineId';
  if (maschineId != null && anlagenSpuren.contains(key)) return key;
  return '$abteilung|';
}

/// Baut die Spuren-Liste: je Abteilung entweder Anlagen-Spuren (wenn dort
/// Anlagen als Planungsressource markiert sind) oder eine Sammelspur.
List<BoardSpur> _baueSpuren(
  List<Machine> planungsAnlagen,
  Set<String> abteilungenMitTasksOhneAnlage, {
  Map<String, double> abteilungskapazitaeten = const {},
}) {
  final anlagenJeAbteilung = <String, List<Machine>>{};
  for (final m in planungsAnlagen) {
    (anlagenJeAbteilung[m.abteilung] ??= []).add(m);
  }

  final spuren = <BoardSpur>[];
  for (final abteilung in Abteilung.values) {
    final anlagen = anlagenJeAbteilung[abteilung.dbValue] ?? const <Machine>[];

    if (anlagen.isEmpty) {
      // Klassisch: eine Spur für die ganze Abteilung.
      spuren.add(
        BoardSpur(
          abteilung: abteilung,
          // Standardkapazität für Abteilungen ohne eigene Anlagen-Spur.
          kapazitaetMinuten: abteilungskapazitaeten[abteilung.dbValue] ??
              kStandardKapazitaetMinuten,
        ),
      );
      continue;
    }

    // Eine Spur je Anlage — mit EIGENER Tageskapazität.
    for (final m in anlagen..sort((a, b) => a.name.compareTo(b.name))) {
      spuren.add(
        BoardSpur(
          abteilung: abteilung,
          maschineId: m.id,
          maschineName: m.name,
          eignungHinweis: m.eignungHinweis,
          kapazitaetMinuten: abteilungskapazitaeten[abteilung.dbValue] ??
              m.kapazitaetMinutenProTag,
        ),
      );
    }

    // Zusätzlich eine Sammelspur — aber nur, wenn dort wirklich Aufträge
    // ohne (gültige) Anlage liegen. Sonst bliebe eine leere Zeile stehen.
    if (abteilungenMitTasksOhneAnlage.contains(abteilung.dbValue)) {
      spuren.add(
        BoardSpur(
          abteilung: abteilung,
          // Standardkapazität für Aufträge ohne gültige Anlagen-Zuordnung.
          kapazitaetMinuten: abteilungskapazitaeten[abteilung.dbValue] ??
              kStandardKapazitaetMinuten,
        ),
      );
    }
  }
  return spuren;
}

/// Tageskapazität je Abteilung in Minuten, für die Woche um [wochenStart].
///
/// Seit Migration v9 ist die planbare Ressource die ANLAGE, nicht die
/// Abteilung: In der Verpackung laufen Multivac, Tiefzieher und
/// Kleinbeutel-Anlage echt parallel. Eine Abteilung hat deshalb so viel
/// Tageskapazität, wie ihre Spuren zusammen hergeben — bei drei Anlagen à
/// 540 Minuten also 1.620 statt 540.
///
/// Rechnet man wie früher mit EINER Abteilungskapazität, meldet die
/// Auswertung dauerhaft Überbuchung, obwohl real alles passt.
///
/// Die Spuren kommen aus derselben [_baueSpuren]-Funktion wie im Board.
/// Damit kann die Auswertung gar nicht erst von der Planung abweichen —
/// zwei getrennte Rechenwege wären genau die Stelle, an der so etwas
/// wieder auseinanderläuft.
Future<Map<String, double>> tageskapazitaetJeAbteilung(
  AppDatabase db, {
  required DateTime wochenStart,
}) async {
  final start = _montag(wochenStart);
  final endeExkl = tagPlus(start, 7);

  final planungsAnlagen = await _ladePlanungsAnlagen(db);
  final tasks = await _ladeBoardTasks(
    db,
    start,
    endeExkl,
    anlagenSpuren: _anlagenSpuren(planungsAnlagen),
  );
  final abteilungskapazitaeten = await ladeAbteilungskapazitaeten(db);

  // Abteilungen, in denen Aufträge ohne gültige Anlagen-Spur liegen —
  // für sie zeigt das Board zusätzlich eine Sammelspur, die genauso
  // mitzählt.
  final ohneAnlage = _abteilungenOhneAnlagenSpur(tasks);

  final ergebnis = <String, double>{};
  for (final spur in _baueSpuren(
    planungsAnlagen,
    ohneAnlage,
    abteilungskapazitaeten: abteilungskapazitaeten,
  )) {
    final key = spur.abteilung.dbValue;
    ergebnis[key] = (ergebnis[key] ?? 0) + spur.kapazitaetMinuten;
  }

  // Sicherheitsnetz: Jede Abteilung soll einen Wert haben, auch wenn für
  // sie ausnahmsweise keine Spur entstanden ist. Sonst käme in der
  // Auswertung eine Division durch null heraus und die Zeile stünde
  // kommentarlos auf 0 %.
  for (final a in Abteilung.values) {
    ergebnis.putIfAbsent(a.dbValue, () => kStandardKapazitaetMinuten);
  }
  return ergebnis;
}

const _kapazitaetKeyPrefix = 'kapazitaet_abteilung_';

/// Liefert die gepflegten Kapazitäten der Sammelspuren je Abteilung.
Future<Map<String, double>> ladeAbteilungskapazitaeten(AppDatabase db) async {
  final rows = await (db.select(db.appSettings)
        ..where((s) => s.key.like('$_kapazitaetKeyPrefix%')))
      .get();
  return {
    for (final row in rows)
      row.key.substring(_kapazitaetKeyPrefix.length):
          double.tryParse(row.value.replaceAll(',', '.')) ??
              kStandardKapazitaetMinuten,
  };
}

/// Speichert eine Abteilungskapazität in Minuten.
Future<void> speichereAbteilungskapazitaet(
  AppDatabase db,
  String abteilung,
  double minuten,
) async {
  final key = '$_kapazitaetKeyPrefix$abteilung';
  await db.into(db.appSettings).insertOnConflictUpdate(
        AppSettingsCompanion.insert(
          key: key,
          value: minuten.toString(),
        ),
      );
}

/// Lädt alle Anlagen, die eine eigene Kapazitätsspur bekommen.
Future<List<Machine>> _ladePlanungsAnlagen(AppDatabase db) async {
  return (db.select(db.machines)
        ..where((m) => m.deletedAt.isNull())
        ..where((m) => m.istPlanungsressource.equals(true)))
      .get();
}

// ---------------------------------------------------------------------------
// Statistik: die Belegung über einen längeren Zeitraum
// ---------------------------------------------------------------------------

/// Die Belegung EINER Spur an EINEM Werktag — das, was im Board in einer
/// Zelle steht, als Zahlen.
class SpurTagBelegung {
  const SpurTagBelegung({
    required this.spur,
    required this.tag,
    required this.produktionsMinuten,
    this.zusatzMinuten = const {},
    this.nachlaufMinuten = 0,
  });

  final BoardSpur spur;

  /// Der Werktag, 00:00 Uhr.
  final DateTime tag;

  /// Geplante Produktionszeit der Aufträge in dieser Zelle.
  final double produktionsMinuten;

  /// Nebenzeiten je Art: `ruesten`, `reinigen`, `sonstiges`.
  final Map<String, double> zusatzMinuten;

  double get zusatzSumme =>
      zusatzMinuten.values.fold(0.0, (summe, m) => summe + m);

  /// Nachlauf des letzten Artikels an der Bratstraße — wie im Board.
  final double nachlaufMinuten;

  double get belegtMinuten =>
      produktionsMinuten + zusatzSumme + nachlaufMinuten;

  double get kapazitaetMinuten => spur.kapazitaetMinuten;

  /// Mehr belegt als Kapazität — dieselbe Regel wie die rote Ampel im Board.
  bool get ueberbucht => belegtMinuten > kapazitaetMinuten;
}

/// Die Belegung aller Spuren an allen Werktagen (Mo–Fr) ab [von] bis vor
/// [bisExkl], Woche für Woche so, wie das Board sie zeigt: dieselben
/// Spuren — die Sammelspur einer Abteilung nur in Wochen, in denen sie
/// gebraucht wird —, dieselben gebündelten Aufträge, dieselben
/// Nebenzeiten. Nebenzeiten an einer Spur, die es in der Woche nicht gibt,
/// zeigt auch das Board nicht; sie fehlen hier ebenso.
///
/// Die Kapazität ist die heutige: Frühere Kapazitäten speichert die App
/// nicht. Wer eine Anlage hinzunimmt, sieht die vergangenen Wochen also mit
/// der neuen Kapazität.
///
/// Bewusst über dieselben Helfer wie das Board ([_ladeBoardTasks],
/// [_baueSpuren]) — eine zweite Rechnung liefe irgendwann auseinander.
Future<List<SpurTagBelegung>> belegungImZeitraum(
  AppDatabase db, {
  required DateTime von,
  required DateTime bisExkl,
}) async {
  final start = _montag(von);
  final ende = tagOhneZeit(bisExkl);
  if (!start.isBefore(ende)) return const [];

  final planungsAnlagen = await _ladePlanungsAnlagen(db);
  final tasks = await _ladeBoardTasks(
    db,
    start,
    ende,
    anlagenSpuren: _anlagenSpuren(planungsAnlagen),
  );
  final abteilungskapazitaeten = await ladeAbteilungskapazitaeten(db);
  final zusatzProZelle = await _ladeZusatzzeiten(
    db,
    vonTag: start,
    bisTag: tagPlus(ende, -1),
  );

  // Aufträge je Woche (für die Sammelspuren) und Minuten je Zelle.
  final tasksJeWoche = <DateTime, List<BoardTask>>{};
  final minutenJeZelle = <String, double>{};
  final tasksJeZelle = <String, List<BoardTask>>{};
  for (final t in tasks) {
    (tasksJeWoche[_montag(t.datum)] ??= []).add(t);
    final key = '${t.spurId}|${_tagKey(t.datum)}';
    minutenJeZelle[key] = (minutenJeZelle[key] ?? 0) + t.dauerMinuten;
    (tasksJeZelle[key] ??= []).add(t);
  }
  for (final liste in tasksJeZelle.values) {
    _sortiereTasks(liste);
  }
  final nachlauf = await _ladeNachlauf(db);

  final ergebnis = <SpurTagBelegung>[];
  for (var montag = start; montag.isBefore(ende); montag = tagPlus(montag, 7)) {
    final spuren = _baueSpuren(
      planungsAnlagen,
      _abteilungenOhneAnlagenSpur(tasksJeWoche[montag] ?? const []),
      abteilungskapazitaeten: abteilungskapazitaeten,
    );
    for (var i = 0; i < 5; i++) {
      final tag = tagPlus(montag, i);
      if (!tag.isBefore(ende)) break;
      for (final spur in spuren) {
        final key = '${spur.id}|${_tagKey(tag)}';
        final zusatz = <String, double>{};
        for (final z in zusatzProZelle[key] ?? const <Zusatzzeit>[]) {
          // Unbekannte Arten zählen wie im Board als „Sonstiges".
          final art = switch (z.art) {
            'ruesten' || 'reinigen' => z.art,
            _ => 'sonstiges',
          };
          zusatz[art] = (zusatz[art] ?? 0) + z.minuten;
        }
        ergebnis.add(
          SpurTagBelegung(
            spur: spur,
            tag: tag,
            produktionsMinuten: minutenJeZelle[key] ?? 0,
            zusatzMinuten: zusatz,
            nachlaufMinuten: _nachlaufLetzter(
                  spur,
                  tasksJeZelle[key] ?? const [],
                  nachlauf,
                ) ??
                0,
          ),
        );
      }
    }
  }
  return ergebnis;
}

/// Die Karten des Boards von [von] bis vor [bisExkl] — gebündelt wie im
/// Board und mit ihrem Erledigt-Stand, auch an Wochenenden. Für die
/// Planerfüllung der Statistik: Sie zählt genau die Karten, die man im
/// Board abhakt.
Future<List<BoardTask>> kartenImZeitraum(
  AppDatabase db, {
  required DateTime von,
  required DateTime bisExkl,
}) async {
  final start = tagOhneZeit(von);
  final ende = tagOhneZeit(bisExkl);
  if (!start.isBefore(ende)) return const [];
  final planungsAnlagen = await _ladePlanungsAnlagen(db);
  return _ladeBoardTasks(
    db,
    start,
    ende,
    anlagenSpuren: _anlagenSpuren(planungsAnlagen),
    fuerAnzeige: true,
  );
}

// ---------------------------------------------------------------------------
// Archiv: das Board einfrieren und wieder aufbauen
// ---------------------------------------------------------------------------

/// Friert [board] mit den sonstigen [aufgaben] der Woche als [ArchivPlan]
/// ein — so, wie das Board es gerade zeigt: dieselben Spuren, dieselben
/// gebündelten Karten in derselben Reihenfolge, Ketten und Haken.
ArchivPlan archivPlanAusBoard(
  WeekBoard board,
  Map<AufgabenZelle, List<Tagesaufgabe>> aufgaben,
) {
  final karten = <ArchivKarte>[];
  for (final spur in board.spuren) {
    for (final tag in board.tage) {
      for (final t in board.cellFor(spur, tag).tasks) {
        karten.add(
          ArchivKarte(
            spurId: spur.id,
            abteilung: t.abteilung.dbValue,
            datum: DateTime(tag.year, tag.month, tag.day),
            productId: t.productId,
            productName: t.productName,
            artikelnummer: t.artikelnummer,
            startZeit: t.startZeit,
            dauerMinuten: t.dauerMinuten,
            mengeKg: t.mengeKg,
            sortierung: t.sortierung,
            status: t.status,
            kettenId: t.kettenId,
            erledigt: t.erledigt,
            auftraege: t.mitgliederIds.length,
          ),
        );
      }
    }
  }

  // Nur die Aufgaben der gezeigten Tage — das Board zeigt Mo–Fr.
  final tage = {for (final t in board.tage) tagOhneZeit(t)};
  final archivAufgaben = <ArchivAufgabe>[
    for (final liste in aufgaben.values)
      for (final a in liste)
        if (tage.contains(tagOhneZeit(a.datum)))
          ArchivAufgabe(
            abteilung: a.abteilung,
            datum: tagOhneZeit(a.datum),
            inhalt: a.inhalt,
            erledigt: a.erledigt,
          ),
  ];

  // Kettenmarker nur für die Ketten, deren Karten im Plan stehen.
  final ketten = {for (final k in karten) k.kettenId};
  final nachbarn = <String, ArchivKettenNachbar>{};
  for (final e in board.kettenNachbarn.entries) {
    if (!ketten.contains(e.key) || !e.value.hatNachbarn) continue;
    nachbarn[e.key] = ArchivKettenNachbar(
      vorher: _alsArchivSchritt(e.value.vorher),
      nachher: _alsArchivSchritt(e.value.nachher),
    );
  }

  return ArchivPlan(
    tage: [for (final t in board.tage) tagOhneZeit(t)],
    spuren: [
      for (final s in board.spuren)
        ArchivSpur(
          abteilung: s.abteilung.dbValue,
          maschineId: s.maschineId,
          maschineName: s.maschineName,
          eignungHinweis: s.eignungHinweis,
          kapazitaetMinuten: s.kapazitaetMinuten,
        ),
    ],
    karten: karten,
    aufgaben: archivAufgaben,
    kettenNachbarn: nachbarn,
  );
}

ArchivKettenSchritt? _alsArchivSchritt(KettenSchritt? s) => s == null
    ? null
    : ArchivKettenSchritt(
        abteilung: s.abteilung.dbValue,
        datum: s.datum,
        kw: s.kw,
      );

/// Die sonstigen Aufgaben eines archivierten [plan] — so, wie der Druck
/// des Plans sie braucht. [stand] ist der Zeitpunkt des Archivierens.
Map<AufgabenZelle, List<Tagesaufgabe>> aufgabenAusArchiv(
  ArchivPlan plan, {
  required DateTime stand,
}) {
  final ergebnis = <AufgabenZelle, List<Tagesaufgabe>>{};
  for (final (i, a) in plan.aufgaben.indexed) {
    final tag = tagOhneZeit(a.datum);
    (ergebnis[(a.abteilung, tag)] ??= []).add(
      Tagesaufgabe(
        id: 'archiv-aufgabe-$i',
        datum: tag,
        abteilung: a.abteilung,
        inhalt: a.inhalt,
        erledigt: a.erledigt,
        sortierung: i,
        createdAt: stand,
        updatedAt: stand,
      ),
    );
  }
  return ergebnis;
}

/// Baut aus einem archivierten [plan] wieder ein [WeekBoard] — für die
/// Ansicht „Wochenplan" im Archiv.
///
/// Die Nebenzeiten kommen aus dem Snapshot selbst ([zusatzzeiten]); sie
/// zählen wie im Board in die Auslastung. [stand] ist der Zeitpunkt des
/// Archivierens. Spuren und Karten einer Abteilung, die es nicht mehr
/// gibt, fallen weg, statt die Ansicht zu verhindern.
WeekBoard wochenboardAusArchiv(
  ArchivPlan plan, {
  required DateTime stand,
  List<SnapshotZusatzzeit> zusatzzeiten = const [],
}) {
  Abteilung? abteilung(String dbValue) {
    try {
      return Abteilung.fromDbValue(dbValue);
    } catch (_) {
      return null;
    }
  }

  KettenSchritt? schritt(ArchivKettenSchritt? s) {
    if (s == null) return null;
    final abt = abteilung(s.abteilung);
    if (abt == null) return null;
    return KettenSchritt(abteilung: abt, datum: s.datum, kw: s.kw);
  }

  final spuren = <BoardSpur>[];
  for (final s in plan.spuren) {
    final abt = abteilung(s.abteilung);
    if (abt == null) continue;
    spuren.add(
      BoardSpur(
        abteilung: abt,
        kapazitaetMinuten: s.kapazitaetMinuten,
        maschineId: s.maschineId,
        maschineName: s.maschineName,
        eignungHinweis: s.eignungHinweis,
      ),
    );
  }
  final tage = [for (final t in plan.tage) tagOhneZeit(t)];

  // Schlüssel wie [_cellKey]: „<spurId>|<Tag>".
  final tasksProZelle = <String, List<BoardTask>>{};
  for (var i = 0; i < plan.karten.length; i++) {
    final k = plan.karten[i];
    final abt = abteilung(k.abteilung);
    if (abt == null) continue;
    final tag = tagOhneZeit(k.datum);
    final id = 'archiv-$i';
    (tasksProZelle['${k.spurId}|${tag.toIso8601String()}'] ??= []).add(
      BoardTask(
        id: id,
        productId: k.productId,
        productName: k.productName,
        artikelnummer: k.artikelnummer,
        abteilung: abt,
        datum: tag,
        startZeit: k.startZeit,
        dauerMinuten: k.dauerMinuten,
        mengeKg: k.mengeKg,
        sortierung: k.sortierung,
        status: k.status,
        mitgliederIds: [id],
        erledigt: k.erledigt,
        kettenId: k.kettenId.isEmpty ? null : k.kettenId,
        spurId: k.spurId,
      ),
    );
  }

  final zusatzProZelle = <String, List<Zusatzzeit>>{};
  for (var i = 0; i < zusatzzeiten.length; i++) {
    final z = zusatzzeiten[i];
    final tag = tagOhneZeit(z.datum);
    (zusatzProZelle['${z.spurId}|${tag.toIso8601String()}'] ??= []).add(
      Zusatzzeit(
        id: 'archiv-$i',
        datum: tag,
        spurId: z.spurId,
        art: z.art,
        minuten: z.minuten,
        notiz: z.notiz,
        createdAt: stand,
        updatedAt: stand,
      ),
    );
  }

  final cells = <String, BoardCell>{};
  for (final spur in spuren) {
    for (final tag in tage) {
      final key = _cellKey(spur, tag);
      cells[key] = BoardCell(
        spur: spur,
        tag: tag,
        tasks: tasksProZelle[key] ?? const [],
        zusatzzeiten: zusatzProZelle[key] ?? const [],
        kapazitaetMinuten: spur.kapazitaetMinuten,
      );
    }
  }

  final nachbarn = <String, KettenNachbar>{};
  for (final e in plan.kettenNachbarn.entries) {
    final n = KettenNachbar(
      vorher: schritt(e.value.vorher),
      nachher: schritt(e.value.nachher),
    );
    if (n.hatNachbarn) nachbarn[e.key] = n;
  }

  return WeekBoard(
    wochenStart: _montag(tage.isEmpty ? stand : tage.first),
    tage: tage,
    spuren: spuren,
    cells: cells,
    kettenNachbarn: nachbarn,
  );
}
