import 'package:drift/drift.dart';

import 'products.dart';

/// Ein geplanter Produktions-Auftrag in der Wochenplanung.
///
/// Jede Karte auf dem Whiteboard entspricht einem Eintrag hier. Aus den
/// [ProductSteps] eines Produkts werden bei der Anlage automatisch
/// vorgelagerte Tasks über [parentTaskId] erzeugt — so entsteht die
/// Abhängigkeits-Kette zwischen Abteilungen.
///
/// Die `geplante_*`-Felder werden beim Anlegen aus den `basis_*`-Werten
/// der [ProductSteps] skaliert, können danach aber manuell übersteuert
/// werden (Produktionsleiter weiß es diese Woche besser).
class ProductionTasks extends Table {
  TextColumn get id => text()();

  TextColumn get productId => text().references(Products, #id)();

  RealColumn get mengeKg => real()();

  /// Das Datum, für das der Auftrag geplant ist (Konvention: 00:00 Uhr lokal).
  DateTimeColumn get datum => dateTime()();

  /// Abteilung, in der dieser Task ausgeführt wird.
  /// Gespeichert als [Abteilung.dbValue].
  TextColumn get abteilung => text()();

  /// Anlage, auf der dieser Auftrag läuft (optional).
  ///
  /// Wird beim Planen aus dem Prozessschritt übernommen. In Abteilungen mit
  /// mehreren parallelen Anlagen (Verpackung) bestimmt sie die Kapazitäts-
  /// spur; ein Umbelegen auf eine andere Anlage ändert nur dieses Feld
  /// (und ggf. die Abteilung, wenn die Ausweichanlage woanders steht).
  TextColumn get maschineId => text().nullable()();

  /// Bedarf, aus dem dieser Auftrag entstanden ist (optional).
  ///
  /// Über diese Verknüpfung weiß die Bedarfsliste, wie viel von der
  /// benötigten Menge schon eingeplant ist — ohne dass irgendwo ein
  /// Zähler mitgeführt werden muss, der aus dem Tritt geraten kann.
  /// Wird ein Auftrag gelöscht, ist der Bedarf automatisch wieder offen.
  TextColumn get bedarfId => text().nullable()();

  /// Geplante FERTIGWARE-Menge dieser Produktion in kg.
  ///
  /// Nur beim ERSTEN Auftrag einer Kette gesetzt (`parentTaskId == null`);
  /// die Folgeschritte tragen ihre jeweilige Eingangsmenge in `mengeKg`.
  /// Genau dieser Wert wird gegen den Bedarf gerechnet.
  RealColumn get fertigMengeKg => real().nullable()();

  /// Geplante Fleischeinwaage dieser Produktion in kg — wie viel von der
  /// Rohware Fleisch ist.
  ///
  /// Wie [fertigMengeKg] nur an der Wurzel der Kette. Leer, solange
  /// niemand sie geplant hat; dann rechnet die App sie aus dem
  /// Fleischanteil der letzten Produktionen oder der Rezeptur.
  RealColumn get fleischMengeKg => real().nullable()();

  /// Auftragszeilen aus dem Auftragsbestand, für die diese Produktion
  /// eingeplant wurde — als JSON-Liste (siehe `AuftragsBezug`).
  ///
  /// Wie [fertigMengeKg] nur an der Wurzel der Kette. Bewusst hier und
  /// nicht in einer eigenen Tabelle: Die Zuordnung lebt und stirbt mit der
  /// Produktion. Wird die Kette im Board gelöscht, sind die Zeilen im
  /// Auftragsbestand ohne weiteres Zutun wieder offen — und das Backup
  /// trägt die Zuordnung mit, ohne dass es davon wissen muss.
  TextColumn get auftragsZeilen => text().nullable()();

  /// Geplante Startzeit als "HH:MM"-String (z.B. "08:30"). Null, wenn der
  /// Task für den Tag geplant ist, aber keine feste Uhrzeit hat.
  TextColumn get startZeit => text().nullable()();

  /// Aus Skalierung berechnete Dauer, aber speicherbar, weil manuell
  /// übersteuerbar.
  RealColumn get geplanteDauerMinuten => real()();

  IntColumn get geplanteMitarbeiter => integer()();

  /// Manuelle Reihenfolge innerhalb einer Abteilung an einem Tag.
  /// Kleinere Werte zuerst. Standard 0 (dann greift die Sekundär-Sortierung
  /// nach Startzeit/Dauer). Wird über Hoch/Runter im Tagesplan gesetzt.
  IntColumn get sortierung => integer().withDefault(const Constant(0))();

  /// Status des Auftrags. Erlaubte Werte (als Konstanten im Repo-Layer):
  /// 'geplant', 'in_arbeit', 'fertig', 'storniert'.
  TextColumn get status =>
      text().withDefault(const Constant('geplant'))();

  /// Self-Referenz für automatisch erzeugte Vor-Tasks.
  /// Beispiel: Auftrag "Leberkäse Bratstraße" erzeugt vorgelagert
  /// "Leberkäse Wurstküche" und "Leberkäse Zerlegung" — alle mit
  /// parent_task_id auf den Bratstraßen-Task.
  TextColumn get parentTaskId => text().nullable()();

  TextColumn get notizen => text().nullable()();

  /// Der Auftrag gehört zum Folgeschritt — er liegt in der Prozesskette
  /// hinter dem Zwischenabschluss. Erledigt ist er erst, wenn der
  /// Folgeschritt erfasst ist. null: nein.
  BoolColumn get folgeschritt => boolean().nullable()();

  /// Der Abschnitt der Produktion, zu dem der Auftrag gehört (1, 2, …) —
  /// bei Artikeln mit Zwischenabschluss. null: ohne Abschnitte (oder aus
  /// der Zeit vor ihnen; dann zählt [folgeschritt]).
  IntColumn get abschnitt => integer().nullable()();

  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
