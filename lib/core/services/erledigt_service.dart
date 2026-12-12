import 'package:drift/drift.dart';

import '../constants/linien_ende.dart';
import '../database/database.dart';
import '../utils/datum.dart';

/// Warum ein Auftrag als erledigt gilt.
enum Erledigt {
  /// Von Hand abgehakt — im Board oder in der Tagesansicht.
  abgehakt,

  /// Die Produktion ist erfasst. Das macht alle Schritte ihrer Kette
  /// erledigt, ohne dass jemand etwas abhaken muss — die Karten des
  /// Folgeschritts (hinter dem Zwischenabschluss) erst, wenn auch er
  /// erfasst ist.
  erfasst,
}

/// Abhaken von Aufträgen und die Frage, welche Aufträge erledigt sind.
///
/// Erledigt ist ein Auftrag auf zwei Wegen:
/// - **Von Hand abgehakt**: Status `fertig` am Auftrag. Jeder Schritt
///   einer Kette für sich — die Zerlegung ist vielleicht am Montag
///   fertig, die Bratstraße erst am Dienstag.
/// - **Produktion erfasst**: Dann ist die ganze Kette erledigt. Zugeordnet
///   wird wie in der Produktionserfassung und im Auftragsbestand — über
///   den Artikel und den Tag der Wurzel der Kette. Das ist der Tag, den
///   die Produktionserfassung beim Erfassen vorschlägt.
///
/// „Erfasst" wird nicht gespeichert, sondern bei jedem Laden aus der
/// Historie bestimmt. Wird eine Erfassung gelöscht oder umdatiert, stimmt
/// die Anzeige deshalb sofort wieder — ohne zweiten Stand, der aus dem
/// Tritt geraten könnte.
class ErledigtService {
  const ErledigtService._();

  /// Status eines abgehakten Auftrags. Der Wert ist in der Tabelle seit
  /// jeher vorgesehen (`geplant`, `in_arbeit`, `fertig`, `storniert`).
  static const String statusErledigt = 'fertig';

  /// Status eines offenen Auftrags.
  static const String statusOffen = 'geplant';

  /// Hakt die Aufträge [taskIds] ab — oder nimmt den Haken zurück.
  ///
  /// Stornierte Aufträge bleiben, wie sie sind: Ein Haken soll keinen
  /// stornierten Auftrag wieder ins Board holen.
  static Future<void> abhaken(
    AppDatabase db,
    Iterable<String> taskIds, {
    required bool erledigt,
  }) async {
    final ids = taskIds.toSet();
    if (ids.isEmpty) return;
    final jetzt = DateTime.now();
    await db.transaction(() async {
      for (final block in _bloecke(ids)) {
        await (db.update(db.productionTasks)
              ..where((t) => t.id.isIn(block))
              ..where((t) => t.status.isNotIn(const ['storniert'])))
            .write(
          ProductionTasksCompanion(
            status: Value(erledigt ? statusErledigt : statusOffen),
            updatedAt: Value(jetzt),
          ),
        );
      }
    });
  }

  /// Je Auftrag aus [auftraege] die Wurzel seiner Kette — den Auftrag
  /// selbst, wenn er keinen Vorgänger hat.
  ///
  /// Ketten sind verkettete Listen: Jeder Schritt zeigt über
  /// `parentTaskId` auf seinen Vorgänger. Fehlende Vorgänger werden Ebene
  /// für Ebene nachgeladen — auch gelöschte und stornierte. Wird im Board
  /// nur die Zerlegung gelöscht, bleibt sie trotzdem die Wurzel; so
  /// rechnet auch der Auftragsbestand.
  static Future<Map<String, ProductionTask>> wurzeln(
    AppDatabase db,
    Iterable<ProductionTask> auftraege,
  ) async {
    final liste = auftraege.toList();
    final bekannt = {for (final t in liste) t.id: t};

    Set<String> fehlendeVorgaenger(Iterable<ProductionTask> tasks) => {
          for (final t in tasks)
            if (t.parentTaskId case final p? when !bekannt.containsKey(p)) p,
        };

    var fehlend = fehlendeVorgaenger(liste);
    // Sicherung gegen Kreise in den Daten — echte Ketten sind kurz.
    for (var tiefe = 0; fehlend.isNotEmpty && tiefe < 20; tiefe++) {
      final geladen = <ProductionTask>[];
      for (final block in _bloecke(fehlend)) {
        geladen.addAll(
          await (db.select(db.productionTasks)
                ..where((t) => t.id.isIn(block)))
              .get(),
        );
      }
      for (final t in geladen) {
        bekannt[t.id] = t;
      }
      fehlend = fehlendeVorgaenger(geladen);
    }

    final ergebnis = <String, ProductionTask>{};
    for (final start in liste) {
      var aktuell = start;
      final weg = <String>{start.id};
      while (true) {
        final elternId = aktuell.parentTaskId;
        final eltern = elternId == null ? null : bekannt[elternId];
        // Kein Vorgänger (mehr) oder ein Kreis: Hier ist die Wurzel.
        if (eltern == null || !weg.add(eltern.id)) break;
        aktuell = eltern;
      }
      ergebnis[start.id] = aktuell;
    }
    return ergebnis;
  }

  /// Die Abschnitte je Artikel aus [artikelIds] — nur die mit
  /// Zwischenabschluss.
  static Future<Map<String, List<Abschnitt>>> abschnitteJeArtikel(
    AppDatabase db,
    Iterable<String> artikelIds,
  ) async {
    final schritte = <ProductStep>[];
    for (final block in _bloecke(artikelIds.toSet())) {
      schritte.addAll(
        await (db.select(db.productSteps)
              ..where((s) => s.deletedAt.isNull())
              ..where((s) => s.productId.isIn(block)))
            .get(),
      );
    }
    final jeArtikel = <String, List<ProductStep>>{};
    for (final s in schritte) {
      (jeArtikel[s.productId] ??= []).add(s);
    }
    return {
      for (final MapEntry(:key, :value) in jeArtikel.entries)
        if (abschnitteVon(value) case final a when a.length > 1) key: a,
    };
  }

  /// Der Auftrag, an dem die Erfassung einer Kette hängt — je Wurzel aus
  /// [wurzelIds]: bei Artikeln mit Abschnitten der früheste Auftrag des
  /// ersten erfassten Abschnitts. Fehlt er (oder gibt es keine
  /// Abschnitte), steht die Wurzel nicht in der Map — dann gilt sie
  /// selbst. Sein Tag ist der Tag der Produktion.
  static Future<Map<String, ProductionTask>> erfassungsAnker(
    AppDatabase db,
    Map<String, ProductionTask> wurzelnNachId,
    Map<String, List<Abschnitt>> abschnitte,
  ) async {
    final artikel = {
      for (final w in wurzelnNachId.values)
        if (abschnitte.containsKey(w.productId)) w.productId,
    };
    if (artikel.isEmpty) return const {};
    final mitAbschnitt = <ProductionTask>[];
    for (final block in _bloecke(artikel)) {
      mitAbschnitt.addAll(
        await (db.select(db.productionTasks)
              ..where((t) => t.deletedAt.isNull())
              ..where((t) => t.abschnitt.isNotNull())
              ..where((t) => t.productId.isIn(block))
              ..where((t) => t.status.isNotIn(const ['storniert'])))
            .get(),
      );
    }
    if (mitAbschnitt.isEmpty) return const {};
    final wurzelVon = await wurzeln(db, mitAbschnitt);
    final anker = <String, ProductionTask>{};
    for (final t in mitAbschnitt) {
      final w = wurzelVon[t.id];
      if (w == null || !wurzelnNachId.containsKey(w.id)) continue;
      final erster = ersterErfassterAbschnitt(abschnitte[t.productId]!);
      // Der erste Abschnitt hat oft keine Nummer (aus der Zeit vor den
      // Abschnitten) — dann zählt die Wurzel.
      if (erster == null || erster == 1 || t.abschnitt != erster) continue;
      final bisher = anker[w.id];
      if (bisher == null || t.datum.isBefore(bisher.datum)) anker[w.id] = t;
    }
    return anker;
  }

  /// Die IDs der Aufträge aus [auftraege], deren Produktion erfasst ist:
  /// Für den Artikel gibt es am Tag der Produktion eine Erfassung — am Tag
  /// der Wurzel ihrer Kette, bei Artikeln mit Abschnitten am Tag ihres
  /// ersten erfassten Abschnitts ([erfassungsAnker]).
  ///
  /// Bei Abschnitten zählt jeder für sich: Bis zum ersten erfassten
  /// erledigt ihn die Erfassung, einen weiteren erst seine eigene
  /// ([abschnittErledigt]).
  ///
  /// [wurzelVon]: schon ermittelte Wurzeln (siehe [wurzeln]) — spart das
  /// zweite Hochlaufen, wenn der Aufrufer sie ohnehin braucht.
  static Future<Set<String>> erfassteAuftraege(
    AppDatabase db,
    Iterable<ProductionTask> auftraege, {
    Map<String, ProductionTask>? wurzelVon,
  }) async {
    final liste = auftraege.toList();
    if (liste.isEmpty) return <String>{};
    final wurzelVonAuftrag = wurzelVon ?? await wurzeln(db, liste);
    final wurzelnNachId = {
      for (final w in wurzelVonAuftrag.values) w.id: w,
    };
    final abschnitte = await abschnitteJeArtikel(
      db,
      {for (final w in wurzelnNachId.values) w.productId},
    );
    final anker = await erfassungsAnker(db, wurzelnNachId, abschnitte);
    DateTime tagVon(ProductionTask w) =>
        tagOhneZeit((anker[w.id] ?? w).datum);

    DateTime? von;
    DateTime? bis;
    final produkte = <String>{};
    for (final w in wurzelnNachId.values) {
      final tag = tagVon(w);
      if (von == null || tag.isBefore(von)) von = tag;
      if (bis == null || tag.isAfter(bis)) bis = tag;
      produkte.add(w.productId);
    }
    if (von == null || bis == null) return <String>{};
    final abTag = von;
    final bisExkl = tagPlus(bis, 1);

    final zeileVon = <String, ProductionHistoryData>{};
    for (final block in _bloecke(produkte)) {
      final zeilen = await (db.select(db.productionHistory)
            ..where((h) => h.deletedAt.isNull())
            ..where((h) => h.productId.isIn(block))
            ..where((h) => h.datum.isBiggerOrEqualValue(abTag))
            ..where((h) => h.datum.isSmallerThanValue(bisExkl)))
          .get();
      for (final h in zeilen) {
        zeileVon.putIfAbsent(_schluessel(h.productId, h.datum), () => h);
      }
    }

    final erfasst = <String>{};
    for (final t in liste) {
      final w = wurzelVonAuftrag[t.id];
      if (w == null) continue;
      final h = zeileVon[_schluessel(w.productId, tagVon(w))];
      if (h == null) continue;
      final a = abschnitte[t.productId];
      // Aus der Zeit vor den Abschnitten: der Folgeschritt ist Abschnitt 2.
      final nr = t.abschnitt ?? ((t.folgeschritt ?? false) ? 2 : null);
      if (a == null || nr == null || nr < 1 || nr > a.length) {
        erfasst.add(t.id);
        continue;
      }
      if (abschnittErledigt(h, a[nr - 1], a)) erfasst.add(t.id);
    }
    return erfasst;
  }

  /// Je Auftrag aus [auftraege], ob und warum er erledigt ist. Offene
  /// Aufträge fehlen in der Map.
  ///
  /// Ist die Produktion erfasst, zählt das vor dem Haken: Den nimmt man
  /// dann nicht mehr zurück, die Erfassung entscheidet.
  static Future<Map<String, Erledigt>> stand(
    AppDatabase db,
    Iterable<ProductionTask> auftraege, {
    Map<String, ProductionTask>? wurzelVon,
  }) async {
    final liste = auftraege.toList();
    final erfasst =
        await erfassteAuftraege(db, liste, wurzelVon: wurzelVon);
    return {
      for (final t in liste)
        if (erfasst.contains(t.id))
          t.id: Erledigt.erfasst
        else if (t.status == statusErledigt)
          t.id: Erledigt.abgehakt,
    };
  }

  static String _schluessel(String productId, DateTime d) =>
      '$productId|${d.year}-${d.month}-${d.day}';

  /// SQLite begrenzt die Zahl der Platzhalter je Abfrage.
  static Iterable<List<String>> _bloecke(Iterable<String> ids) sync* {
    final liste = ids.toList();
    for (var i = 0; i < liste.length; i += 400) {
      yield liste.sublist(i, i + 400 > liste.length ? liste.length : i + 400);
    }
  }
}
