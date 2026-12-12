import 'package:drift/drift.dart';

import 'products.dart';

/// Historische Produktionsdaten je Artikel — eine Zeile pro produzierter
/// Charge. Quelle ist der Block „HISTORISCHE DATEN" der v3-Excel-Vorlage
/// (Datum, Kg Rohware, Kg Fertigware, Verlust %, Start-/Endzeit,
/// Produktionszeit, kg/h roh, Kg Fleischeinwaage). Wird beim Import
/// befüllt und beim Export wieder in dieselbe Vorlage zurückgeschrieben —
/// so haben App und Excel in beide Richtungen denselben Stand.
///
/// Die Tabelle bildet die artikelweite Bilanz einer kompletten Produktion ab
/// (Rohware rein → Fertigware raus), genau wie das Excel-Blatt.
class ProductionHistory extends Table {
  TextColumn get id => text()();
  TextColumn get productId => text().references(Products, #id)();

  /// Produktionsdatum (tagesgenau).
  DateTimeColumn get datum => dateTime()();

  /// Eingesetzte Rohware in kg (Excel: „Kg Rohware") — alles, was
  /// hineinkommt: Fleisch und alle übrigen Zutaten.
  RealColumn get kgRohware => real().nullable()();

  /// Davon das eingewogene Fleisch in kg (Excel: „Kg Fleischeinwaage").
  /// Freiwillig — für jeden Artikel.
  RealColumn get kgFleischeinwaage => real().nullable()();

  /// Erzeugte Fertigware in kg (Excel: „Kg Fertigware").
  RealColumn get kgFertigware => real().nullable()();

  /// Garverlust als Anteil 0..1 (Excel: „Verlust %", dort als 0,25 gespeichert).
  /// = 1 − Fertig/Roh. Beim Import direkt übernommen, beim App-Erfassen
  /// aus Roh/Fertig berechnet.
  RealColumn get verlustAnteil => real().nullable()();

  /// Startzeit der Produktion als "HH:MM".
  TextColumn get startzeit => text().nullable()();

  /// Ende des Auflegens als "HH:MM" — an der Bratstraße: wann das Letzte
  /// aufs Band kam. Zählt mit [startzeit] für die Produktionszeit und die
  /// Leistung.
  TextColumn get endzeit => text().nullable()();

  /// Ende an der Verpackung als "HH:MM" — wann das Letzte verpackt war.
  /// Nach dem Auflegen läuft das Produkt noch durch die Anlagen; diese
  /// Zeit zählt nicht für die Leistung, sie steht nur in der Historie.
  TextColumn get endeVpk => text().nullable()();

  /// Reine Produktionsdauer in Minuten (Excel: „Produktionszeit").
  RealColumn get produktionszeitMinuten => real().nullable()();

  /// kg Rohware pro Stunde (Excel: „kg/h roh").
  RealColumn get kgProStundeRoh => real().nullable()();

  /// kg Fertigware pro Stunde (optionale Excel-Spalte „kg/h gegart").
  RealColumn get kgProStundeGegart => real().nullable()();

  TextColumn get notizen => text().nullable()();

  // ── Folgeschritt ──────────────────────────────────────────────────────
  // Bei Artikeln mit Zwischenabschluss endet die Linie mit [endeVpk]
  // („Ende Abschnitt 1"). Der Folgeschritt läuft danach — oft am
  // Folgetag — und wird in dieselbe Zeile erfasst: seine Zeiten hier,
  // die Fertigware in [kgFertigware].

  /// Tag des Folgeschritts.
  DateTimeColumn get folgeDatum => dateTime().nullable()();

  /// Start Auflegen im Folgeschritt als "HH:MM".
  TextColumn get folgeStartzeit => text().nullable()();

  /// Ende Auflegen im Folgeschritt als "HH:MM".
  TextColumn get folgeEndzeit => text().nullable()();

  /// Ende VPK im Folgeschritt als "HH:MM" — danach ist die Produktion
  /// fertig.
  TextColumn get folgeEndeVpk => text().nullable()();

  /// Seit Schema 46: die Zeiten aller weiteren Abschnitte als JSON-Liste
  /// (`[{"nr":2,"tag":"2026-12-12","start":"07:00","ende":"08:30",
  /// "bis":"09:10"}, …]`, siehe `AbschnittZeiten`). Die Zeilen ab
  /// [startzeit] gehören zum ersten erfassten Abschnitt. Die `folge*`-
  /// Spalten davor sind beim Update hierher übernommen.
  TextColumn get abschnitte => text().nullable()();

  /// Herkunft der Zeile: 'import' (aus Excel geladen) oder 'app' (in der
  /// App erfasst). Steuert später, wie beim Export zurückgeschrieben wird.
  TextColumn get quelle =>
      text().withDefault(const Constant('import'))();

  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}