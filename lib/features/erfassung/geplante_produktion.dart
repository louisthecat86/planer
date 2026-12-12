import 'package:drift/drift.dart';

import '../../core/constants/linien_ende.dart';
import '../../core/database/database.dart';
import '../../core/services/erledigt_service.dart';
import '../../core/utils/datum.dart';
import 'einmessung.dart';

/// Eine geplante Produktion (Ketten-Wurzel) für die Erfassung — in der
/// Übersicht der Woche und auf der Erfassungsliste zum Drucken.
///
/// Bewusst ohne Flutter-Abhängigkeit: Die Liste zum Drucken entsteht
/// daraus ohne Oberfläche.
class GeplanteProduktion {
  const GeplanteProduktion({
    required this.task,
    required this.artikelName,
    required this.artikelNummer,
    this.rohwareKg,
    this.einmessung = EinmessStand.leer,
    this.stichprobe = false,
    this.wurzel,
    this.abschnitt,
  });

  /// Der Auftrag, an dem die Erfassung hängt: die Wurzel der Kette — bei
  /// Artikeln mit Abschnitten der erste Auftrag ihres ersten erfassten
  /// Abschnitts.
  final ProductionTask task;

  /// Die Wurzel der Kette, wenn sie nicht [task] ist — sie trägt Fertig-
  /// und Fleischmenge.
  final ProductionTask? wurzel;

  /// Der erste erfasste Abschnitt — null ohne Abschnitte.
  final int? abschnitt;
  final String artikelName;
  final String artikelNummer;

  /// Die Rohware der Produktion mit allen Teilen, wenn ihr erster Schritt
  /// auf Tage verteilt ist — null: die Menge der Wurzel.
  final double? rohwareKg;

  /// Wo der Artikel beim Einmessen steht.
  final EinmessStand einmessung;

  /// Der Artikel ist eingemessen, und diese Produktion ist als Stichprobe
  /// gezogen.
  final bool stichprobe;

  /// Zu erfassen: Der Artikel ist im Einmessen, oder die Produktion ist
  /// eine Stichprobe ([EinmessLage.pflicht]). Sonst ist sie durch das
  /// Einmessen erledigt — erfassen darf man sie trotzdem.
  bool get pflicht => !einmessung.eingemessen || stichprobe;

  /// Die geplante Rohware.
  double get rohKg => rohwareKg ?? task.mengeKg;

  /// Die geplante Fertigware — null, wenn die Produktion ohne sie geplant
  /// wurde (dann steht dort 0).
  double? get fertigKg {
    final f = (wurzel ?? task).fertigMengeKg;
    return f != null && f > 0 ? f : null;
  }

  /// Die geplante Fleischeinwaage — null, wenn keine geplant ist.
  double? get fleischKg {
    final f = (wurzel ?? task).fleischMengeKg;
    return f != null && f > 0 ? f : null;
  }

  /// Die Menge, die die Übersicht zeigt: die geplante Fertigware, ohne sie
  /// die Rohware.
  double get mengeKg => fertigKg ?? rohKg;
}

/// Die geplanten Produktionen (Ketten-Wurzeln) von [von] bis vor
/// [bisExkl], die noch nicht erfasst sind — je Tag, nach Artikelname.
/// Auch die eingemessener Artikel, die keine Stichprobe sind: Sie tragen
/// [GeplanteProduktion.pflicht] == false.
/// Nur die WURZEL jeder Kette zählt: Eine Produktion wird einmal erfasst,
/// nicht je Abteilungsschritt.
///
/// Dieselbe Liste zeigt die Produktionserfassung und nimmt das Paket für
/// die Handy-Erfassung mit.
Future<Map<DateTime, List<GeplanteProduktion>>> geplanteProduktionenLaden(
  AppDatabase db,
  DateTime von,
  DateTime bisExkl,
) async {
  // Nur Ketten-Wurzeln: sie tragen die Fertigmenge und stehen für die
  // gesamte Produktion.
  final tasks = [
    ...await (db.select(db.productionTasks)
          ..where((t) => t.deletedAt.isNull())
          ..where((t) => t.parentTaskId.isNull())
          ..where((t) => t.datum.isBiggerOrEqualValue(von))
          ..where((t) => t.datum.isSmallerThanValue(bisExkl))
          ..where((t) => t.status.isNotIn(const ['storniert'])))
        .get(),
  ];

  // Artikel mit Abschnitten: Die Erfassung hängt am ersten erfassten
  // Abschnitt, sein Tag ist der Tag der Produktion — nicht der der Wurzel
  // (etwa wenn am Vortag gekuttert wird).
  final abschnitte = await abschnitteAllerArtikelFuerErfassung(db);
  final mitAnker = <ProductionTask>[];
  final wurzelZu = <String, ProductionTask>{};
  final abschnittVon = <String, int>{};
  if (abschnitte.isNotEmpty) {
    // Wurzeln (auch außerhalb des Zeitraums) der Anker im Zeitraum — und
    // die Anker der Wurzeln im Zeitraum.
    final kandidaten = await (db.select(db.productionTasks)
          ..where((t) => t.deletedAt.isNull())
          ..where((t) => t.abschnitt.isNotNull())
          ..where((t) => t.productId.isIn(abschnitte.keys))
          ..where(
            (t) => t.datum.isBiggerOrEqualValue(tagPlus(von, -60)),
          )
          ..where((t) => t.datum.isSmallerThanValue(tagPlus(bisExkl, 60)))
          ..where((t) => t.status.isNotIn(const ['storniert'])))
        .get();
    final wurzelVon = await ErledigtService.wurzeln(db, kandidaten);
    final anker = await ErledigtService.erfassungsAnker(
      db,
      {
        for (final w in wurzelVon.values) w.id: w,
        for (final t in tasks) t.id: t,
      },
      abschnitte,
    );
    final ankerIds = {for (final a in anker.values) a.id};
    // Wurzeln mit eigenem Anker fallen weg — für sie steht der Anker.
    tasks.removeWhere(
      (t) => anker.containsKey(t.id) && anker[t.id]!.id != t.id,
    );
    for (final MapEntry(key: wurzelId, value: a) in anker.entries) {
      if (a.datum.isBefore(von) || !a.datum.isBefore(bisExkl)) continue;
      final w = [
        ...wurzelVon.values,
        ...tasks,
      ].where((x) => x.id == wurzelId).firstOrNull;
      if (w != null && w.id != a.id) wurzelZu[a.id] = w;
      abschnittVon[a.id] = a.abschnitt ?? 1;
      mitAnker.add(a);
    }
    for (final t in tasks) {
      if (abschnitte[t.productId] case final a?
          when !ankerIds.contains(t.id)) {
        abschnittVon[t.id] = ersterErfassterAbschnitt(a) ?? 1;
      }
    }
  }
  tasks.addAll(mitAnker.where((a) => !tasks.any((t) => t.id == a.id)));

  if (tasks.isEmpty) return {};

  // Ist der erste Schritt auf Tage verteilt, hängen die übrigen Teile als
  // Kinder derselben Abteilung an der Wurzel — die Rohware ist ihre Summe.
  final rohware = {for (final t in tasks) t.id: t.mengeKg};
  final abteilung = {for (final t in tasks) t.id: t.abteilung};
  // Der nächste Abschnitt in derselben Abteilung ist kein Teil.
  final abschnittDes = {for (final t in tasks) t.id: t.abschnitt};
  final teile = await (db.select(db.productionTasks)
        ..where((t) => t.parentTaskId.isIn(rohware.keys))
        ..where((t) => t.deletedAt.isNull())
        ..where((t) => t.status.isNotIn(const ['storniert'])))
      .get();
  for (final teil in teile) {
    final wurzel = teil.parentTaskId!;
    if (teil.abteilung == abteilung[wurzel] &&
        teil.abschnitt == abschnittDes[wurzel]) {
      rohware[wurzel] = rohware[wurzel]! + teil.mengeKg;
    }
  }

  final produkte =
      await (db.select(db.products)..where((p) => p.deletedAt.isNull())).get();
  final byId = {for (final p in produkte) p.id: p};

  // Die ganze Historie: fürs Einmessen — und für den „erfasst"-Hinweis:
  // welche (Artikel, Tag)-Kombinationen haben bereits eine Historienzeile?
  final historie = await (db.select(db.productionHistory)
        ..where((h) => h.deletedAt.isNull()))
      .get();
  final einmessung = await einmessLageLaden(db, historie: historie);
  String schluessel(String productId, DateTime d) =>
      '$productId|${d.year}-${d.month}-${d.day}';
  final erfassteKeys = {
    for (final h in historie)
      if (!h.datum.isBefore(von) && h.datum.isBefore(bisExkl))
        schluessel(h.productId, h.datum),
  };

  final gruppen = <DateTime, List<GeplanteProduktion>>{};
  for (final t in tasks) {
    final tag = DateTime(t.datum.year, t.datum.month, t.datum.day);
    // Sobald für diesen Artikel an diesem Tag eine Historie erfasst wurde,
    // gilt die Produktion als erledigt und verschwindet aus der Liste.
    if (erfassteKeys.contains(schluessel(t.productId, tag))) continue;
    final p = byId[t.productId];
    gruppen.putIfAbsent(tag, () => []).add(
          GeplanteProduktion(
            task: t,
            artikelName: p?.artikelbezeichnung ?? 'Unbekannt',
            artikelNummer: p?.artikelnummer ?? '—',
            rohwareKg: rohware[t.id],
            einmessung: einmessung.standVon(t.productId),
            stichprobe: einmessung.stichprobe(t.id, t.productId),
            wurzel: wurzelZu[t.id],
            abschnitt: abschnittVon[t.id],
          ),
        );
  }

  // Innerhalb eines Tages nach Artikelname sortieren.
  for (final liste in gruppen.values) {
    liste.sort((a, b) => a.artikelName.compareTo(b.artikelName));
  }
  return gruppen;
}

/// Die Abschnitte aller Artikel mit Zwischenabschluss — wie
/// `abschnitteAllerArtikel` in fertigware_offen.dart, hier ohne dessen
/// Abhängigkeiten.
Future<Map<String, List<Abschnitt>>> abschnitteAllerArtikelFuerErfassung(
  AppDatabase db,
) async {
  final markiert = await (db.select(db.productSteps)
        ..where((s) => s.deletedAt.isNull())
        ..where((s) => s.abschnittOhneErfassung.equals(true)))
      .get();
  final kandidaten = {for (final s in markiert) s.productId};
  if (kandidaten.isEmpty) return const {};
  return ErledigtService.abschnitteJeArtikel(db, kandidaten);
}
