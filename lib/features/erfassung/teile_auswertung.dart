import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/linien_ende.dart';
import '../../core/database/database.dart';
import '../../core/providers/database_provider.dart';
import '../../core/services/erledigt_service.dart';
import '../../core/services/produktion_erfassen_service.dart'
    show kQuelleNurZeiten;
import '../articles/article_detail_providers.dart';
import '../whiteboard/whiteboard_provider.dart' show kLetzteProduktionen;

// ═══════════════════════════════════════════════════════════════════════
// Produktionen in Teilen: was jeder Teil gemessen hat
//
// Je Produktion: Start, Ende Auflegen und Ende (Ende Teil n oder Ende VPK)
// jedes in der App erfassten Teils — daraus Auflegen (Start bis Ende
// Auflegen), Nachlauf (Ende Auflegen bis Ende), die Leistung in kg/h roh,
// die Durchlaufzeit (erster Start bis letztes Ende) und die Wartezeit
// zwischen den Teilen.
//
// Je Teil: der Ø der letzten [kLetzteProduktionen] Produktionen, die ihn
// gemessen haben — wie die Planung. Dazu Plan gegen Ist: die geplante
// Dauer seiner Aufträge im Board gegen das gemessene Auflegen.
// ═══════════════════════════════════════════════════════════════════════

/// „HH:MM" in Minuten seit Mitternacht — null, wenn unlesbar.
int? _minuten(String? hhmm) {
  if (hhmm == null) return null;
  final teile = hhmm.trim().split(':');
  if (teile.length != 2) return null;
  final h = int.tryParse(teile[0]);
  final m = int.tryParse(teile[1]);
  if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) {
    return null;
  }
  return h * 60 + m;
}

/// Minuten von [von] bis [bis] — über Mitternacht weiter gezählt.
int? _dauer(String? von, String? bis) {
  final a = _minuten(von);
  final b = _minuten(bis);
  if (a == null || b == null) return null;
  final d = b - a;
  return d < 0 ? d + 24 * 60 : d;
}

double? _schnitt(Iterable<num> werte) {
  final liste = werte.toList();
  if (liste.isEmpty) return null;
  return liste.fold<double>(0, (s, w) => s + w) / liste.length;
}

/// Die Zeiten eines erfassten Teils einer Produktion.
class TeilMessung {
  const TeilMessung({
    required this.nummer,
    required this.tag,
    this.start,
    this.ende,
    this.bis,
    required this.letzter,
  });

  final int nummer;

  /// Der Tag, an dem er lief.
  final DateTime tag;

  /// Start Auflegen, Ende Auflegen und Ende Teil n bzw. Ende VPK — "HH:MM".
  final String? start;
  final String? ende;
  final String? bis;

  /// Der letzte erfasste Teil — sein Ende ist Ende VPK.
  final bool letzter;

  /// Start bis Ende Auflegen, in Minuten.
  int? get auflegenMinuten => _dauer(start, ende);

  /// Ende Auflegen bis Ende Teil n bzw. Ende VPK, in Minuten.
  int? get nachlaufMinuten => _dauer(ende, bis);

  /// Start bis zum letzten Ende, in Minuten.
  int? get gesamtMinuten => _dauer(start, bis ?? ende);

  /// Wann er begann.
  DateTime? get von {
    final m = _minuten(start);
    if (m == null) return null;
    return DateTime(tag.year, tag.month, tag.day).add(Duration(minutes: m));
  }

  /// Wann er endete — Ende Teil n bzw. Ende VPK, sonst Ende Auflegen.
  DateTime? get bisZeitpunkt {
    final v = von;
    final g = gesamtMinuten;
    if (v == null || g == null) return null;
    return v.add(Duration(minutes: g));
  }

  /// Leistung in kg/h bei [rohKg] Rohware.
  double? kgProStunde(double? rohKg) {
    final m = auflegenMinuten;
    if (rohKg == null || rohKg <= 0 || m == null || m <= 0) return null;
    return rohKg / m * 60;
  }
}

/// Eine Produktion mit ihren erfassten Teilen.
class ProduktionTeile {
  const ProduktionTeile({
    required this.eintrag,
    required this.teile,
    required this.fertig,
  });

  final ProductionHistoryData eintrag;

  /// Die erfassten Teile mit Zeiten, in ihrer Reihenfolge.
  final List<TeilMessung> teile;

  /// Sind alle Teile erfasst (mit der Fertigware)?
  final bool fertig;

  /// Die Rohware — null bei einer Kurz-Erfassung (nur Zeiten).
  double? get rohKg =>
      eintrag.quelle == kQuelleNurZeiten ? null : eintrag.kgRohware;

  TeilMessung? teil(int nummer) {
    for (final t in teile) {
      if (t.nummer == nummer) return t;
    }
    return null;
  }

  /// Erster Start bis letztes Ende — nur, wenn alle Teile erfasst sind.
  int? get durchlaufMinuten {
    if (!fertig || teile.length < 2) return null;
    final a = teile.first.von;
    final b = teile.last.bisZeitpunkt;
    if (a == null || b == null || b.isBefore(a)) return null;
    return b.difference(a).inMinutes;
  }

  /// Die Zeit, in der die Teile an ihren Anlagen liefen (Start bis Ende).
  int? get anlagenMinuten {
    if (!fertig || teile.length < 2) return null;
    var summe = 0;
    for (final t in teile) {
      final g = t.gesamtMinuten;
      if (g == null) return null;
      summe += g;
    }
    return summe;
  }

  /// Wartezeit zwischen den Teilen: vom Ende eines Teils bis zum Start
  /// des nächsten, zusammengezählt.
  int? get wartezeitMinuten {
    if (!fertig || teile.length < 2) return null;
    var summe = 0;
    for (var i = 1; i < teile.length; i++) {
      final a = teile[i - 1].bisZeitpunkt;
      final b = teile[i].von;
      if (a == null || b == null) return null;
      final d = b.difference(a).inMinutes;
      summe += d < 0 ? 0 : d;
    }
    return summe;
  }
}

/// Die erfassten Teile von [h] — bei Teilen [abschnitte] des Artikels.
ProduktionTeile produktionTeileVon(
  ProductionHistoryData h,
  List<Abschnitt> abschnitte,
) {
  final erster = ersterErfassterAbschnitt(abschnitte);
  final teile = <TeilMessung>[];
  for (final a in abschnitte) {
    if (!a.erfassen) continue;
    if (a.nummer == erster) {
      if (h.startzeit == null && h.endzeit == null) continue;
      teile.add(
        TeilMessung(
          nummer: a.nummer,
          tag: h.datum,
          start: h.startzeit,
          ende: h.endzeit,
          bis: h.endeVpk,
          letzter: a.letzter,
        ),
      );
      continue;
    }
    final z = abschnittZeitenNr(h, a.nummer);
    if (z == null || (z.start == null && z.ende == null)) continue;
    teile.add(
      TeilMessung(
        nummer: a.nummer,
        tag: z.tag ?? h.datum,
        start: z.start,
        ende: z.ende,
        bis: z.bis,
        letzter: a.letzter,
      ),
    );
  }
  return ProduktionTeile(
    eintrag: h,
    teile: teile,
    fertig: abschnitte.length > 1 &&
        h.quelle != kQuelleNurZeiten &&
        produktionFertig(h, abschnitte),
  );
}

/// Die Kennzahlen eines Teils.
class TeilKennzahl {
  const TeilKennzahl({
    required this.abschnitt,
    required this.messungen,
    this.kgProStunde,
    this.auflegenMinuten,
    this.nachlaufMinuten,
    this.planMinuten,
    this.istMinuten,
    this.planIstAnzahl = 0,
    this.leistungsdatenKgProStunde,
  });

  final Abschnitt abschnitt;

  /// Wie viele Produktionen ihn gemessen haben (höchstens
  /// [kLetzteProduktionen]).
  final int messungen;

  /// Ø Leistung in kg/h roh.
  final double? kgProStunde;

  /// Ø Start bis Ende Auflegen.
  final double? auflegenMinuten;

  /// Ø Ende Auflegen bis Ende Teil n bzw. Ende VPK.
  final double? nachlaufMinuten;

  /// Plan gegen Ist: Ø geplante Dauer und Ø gemessenes Auflegen der
  /// Produktionen, die beides haben.
  final double? planMinuten;
  final double? istMinuten;
  final int planIstAnzahl;

  /// Ein Teil nach Leistungsdaten: die hinterlegte Leistung.
  final double? leistungsdatenKgProStunde;

  /// Ist gegen Plan als Anteil (0,1 = 10 % länger) — null ohne beides.
  double? get abweichung {
    final p = planMinuten;
    final i = istMinuten;
    if (p == null || i == null || p <= 0) return null;
    return i / p - 1;
  }
}

/// Die Auswertung der Teile eines Artikels.
class TeileAuswertung {
  const TeileAuswertung({
    required this.abschnitte,
    required this.teile,
    required this.produktionen,
    this.durchlaufMinuten,
    this.wartezeitMinuten,
    this.anlagenMinuten,
    this.vollstaendig = 0,
    this.offen = 0,
  });

  /// Die Teile des Artikels — leer, wenn er nicht in Teilen läuft.
  final List<Abschnitt> abschnitte;

  /// Je Teil seine Kennzahlen, in Reihenfolge.
  final List<TeilKennzahl> teile;

  /// Die Produktionen mit ihren Teilen, neueste zuerst.
  final List<ProduktionTeile> produktionen;

  /// Ø der vollständigen Produktionen (letzte [kLetzteProduktionen]).
  final double? durchlaufMinuten;
  final double? wartezeitMinuten;
  final double? anlagenMinuten;

  /// Wie viele Produktionen vollständig sind, wie viele noch auf einen
  /// Teil warten.
  final int vollstaendig;
  final int offen;

  bool get leer => abschnitte.length < 2;

  /// Die Kennzahl des Teils [nummer].
  TeilKennzahl? teil(int nummer) {
    for (final t in teile) {
      if (t.abschnitt.nummer == nummer) return t;
    }
    return null;
  }
}

/// Die hinterlegte Leistung eines Teils in kg/h — aus dem ersten Schritt,
/// der Leistungsdaten trägt.
double? _leistungsdaten(Abschnitt a) {
  for (final s in a.schritte) {
    if (s.basisMengeKg > 0 && s.basisDauerMinuten > 0) {
      return s.basisMengeKg / s.basisDauerMinuten * 60;
    }
  }
  return null;
}

/// Wertet die Produktionen [rows] (neueste zuerst) eines Artikels mit den
/// Schritten [schritte] aus. [planJeProduktion]: je Erfassung (ID) die
/// geplante Dauer je Teil in Minuten.
TeileAuswertung teileAuswerten({
  required List<ProductionHistoryData> rows,
  required List<ProductStep> schritte,
  Map<String, Map<int, double>> planJeProduktion = const {},
}) =>
    teileAuswertenAus(
      rows: rows,
      abschnitte: abschnitteVon(schritte),
      planJeProduktion: planJeProduktion,
    );

/// Wie [teileAuswerten], mit den schon ermittelten Teilen [abschnitte].
TeileAuswertung teileAuswertenAus({
  required List<ProductionHistoryData> rows,
  required List<Abschnitt> abschnitte,
  Map<String, Map<int, double>> planJeProduktion = const {},
}) {
  if (abschnitte.length < 2) {
    return const TeileAuswertung(
      abschnitte: [],
      teile: [],
      produktionen: [],
    );
  }
  final produktionen = [
    for (final h in rows)
      if (h.deletedAt == null) produktionTeileVon(h, abschnitte),
  ];

  final teile = <TeilKennzahl>[];
  for (final a in abschnitte) {
    if (!a.erfassen) {
      teile.add(
        TeilKennzahl(
          abschnitt: a,
          messungen: 0,
          leistungsdatenKgProStunde: _leistungsdaten(a),
        ),
      );
      continue;
    }
    final gemessen = <(ProduktionTeile, TeilMessung)>[];
    for (final p in produktionen) {
      final t = p.teil(a.nummer);
      if (t == null || t.auflegenMinuten == null) continue;
      gemessen.add((p, t));
      if (gemessen.length >= kLetzteProduktionen) break;
    }
    final plan = <double>[];
    final ist = <double>[];
    for (final (p, t) in gemessen) {
      final geplant = planJeProduktion[p.eintrag.id]?[a.nummer];
      final m = t.auflegenMinuten;
      if (geplant == null || geplant <= 0 || m == null || m <= 0) continue;
      plan.add(geplant);
      ist.add(m.toDouble());
    }
    teile.add(
      TeilKennzahl(
        abschnitt: a,
        messungen: gemessen.length,
        kgProStunde: _schnitt([
          for (final (p, t) in gemessen)
            if (t.kgProStunde(p.rohKg) case final k?) k,
        ]),
        auflegenMinuten: _schnitt([
          for (final (_, t) in gemessen)
            if (t.auflegenMinuten case final m?) m,
        ]),
        nachlaufMinuten: _schnitt([
          for (final (_, t) in gemessen)
            if (t.nachlaufMinuten case final m?) m,
        ]),
        planMinuten: _schnitt(plan),
        istMinuten: _schnitt(ist),
        planIstAnzahl: plan.length,
      ),
    );
  }

  final vollstaendige = [
    for (final p in produktionen)
      if (p.fertig) p,
  ];
  final letzte = vollstaendige.take(kLetzteProduktionen).toList();
  return TeileAuswertung(
    abschnitte: abschnitte,
    teile: teile,
    produktionen: produktionen,
    durchlaufMinuten: _schnitt([
      for (final p in letzte)
        if (p.durchlaufMinuten case final m?) m,
    ]),
    wartezeitMinuten: _schnitt([
      for (final p in letzte)
        if (p.wartezeitMinuten case final m?) m,
    ]),
    anlagenMinuten: _schnitt([
      for (final p in letzte)
        if (p.anlagenMinuten case final m?) m,
    ]),
    vollstaendig: vollstaendige.length,
    offen: [
      for (final p in produktionen)
        if (!p.fertig && p.eintrag.quelle != kQuelleNurZeiten) p,
    ].length,
  );
}

/// Je Erfassung die geplante Dauer je Teil: die Aufträge im Board, deren
/// Produktion am Tag der Erfassung lief — der Tag des ersten erfassten
/// Teils, wie in der Produktionserfassung.
Future<Map<String, Map<int, double>>> planJeProduktionLaden(
  AppDatabase db, {
  required String productId,
  required List<ProductionHistoryData> rows,
  required List<Abschnitt> abschnitte,
}) async {
  final erster = ersterErfassterAbschnitt(abschnitte);
  if (erster == null || rows.isEmpty) return const {};
  final tasks = await (db.select(db.productionTasks)
        ..where((t) => t.productId.equals(productId))
        ..where((t) => t.deletedAt.isNull())
        ..where((t) => t.status.isNotIn(const ['storniert'])))
      .get();
  final mitTeil = [
    for (final t in tasks)
      if (t.abschnitt != null) t,
  ];
  if (mitTeil.isEmpty) return const {};
  final wurzelVon = await ErledigtService.wurzeln(db, mitTeil);

  DateTime tagVon(DateTime d) => DateTime(d.year, d.month, d.day);

  // Je Kette: der Tag der Produktion und die Dauer je Teil.
  final tagJeKette = <String, DateTime>{};
  final dauerJeKette = <String, Map<int, double>>{};
  for (final t in mitTeil) {
    final kette = wurzelVon[t.id]?.id ?? t.id;
    final nr = t.abschnitt!;
    final d = dauerJeKette.putIfAbsent(kette, () => <int, double>{});
    d[nr] = (d[nr] ?? 0) + t.geplanteDauerMinuten;
    if (nr == erster) {
      final tag = tagVon(t.datum);
      final alt = tagJeKette[kette];
      if (alt == null || tag.isBefore(alt)) tagJeKette[kette] = tag;
    }
  }
  // Je Tag genau eine Kette — sonst ist die Zuordnung nicht eindeutig.
  final ketteJeTag = <DateTime, String?>{};
  for (final e in tagJeKette.entries) {
    ketteJeTag[e.value] = ketteJeTag.containsKey(e.value) ? null : e.key;
  }
  final erfassungenJeTag = <DateTime, int>{};
  for (final h in rows) {
    final tag = tagVon(h.datum);
    erfassungenJeTag[tag] = (erfassungenJeTag[tag] ?? 0) + 1;
  }
  final ergebnis = <String, Map<int, double>>{};
  for (final h in rows) {
    final tag = tagVon(h.datum);
    if (erfassungenJeTag[tag] != 1) continue;
    final kette = ketteJeTag[tag];
    if (kette == null) continue;
    ergebnis[h.id] = dauerJeKette[kette] ?? const {};
  }
  return ergebnis;
}

/// Die Auswertung der Teile eines Artikels — leer, wenn er nicht in
/// Teilen läuft.
final teileAuswertungProvider =
    FutureProvider.family<TeileAuswertung, String>((ref, productId) async {
  final db = ref.watch(databaseProvider);
  final rows = await ref.watch(productionHistoryProvider(productId).future);
  final schritte = await ref.watch(productStepsProvider(productId).future);
  final abschnitte = abschnitteVon(schritte);
  if (abschnitte.length < 2) {
    return teileAuswerten(rows: rows, schritte: schritte);
  }
  final plan = await planJeProduktionLaden(
    db,
    productId: productId,
    rows: rows,
    abschnitte: abschnitte,
  );
  return teileAuswerten(
    rows: rows,
    schritte: schritte,
    planJeProduktion: plan,
  );
});
