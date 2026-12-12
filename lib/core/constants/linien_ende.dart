import 'dart:convert';

import '../database/database.dart';

// ═══════════════════════════════════════════════════════════════════════
// Teile einer Produktion (intern: Abschnitte)
//
// Jede Anlage der Prozesskette wird entweder **in der App erfasst** oder
// **nach Leistungsdaten** geplant (`product_steps.abschnitt_ohne_erfassung`
// = Leistungsdaten). Wo das in der Kette wechselt, beginnt ein neuer Teil
// — auch mitten in einer Abteilung (der Rollenschneider an der
// Bratstraße). Eine Trennung von Hand gibt es nicht.
//
// - Jeder Teil ist im Board eine eigene Karte (Teil 2/4) und lässt sich
//   für sich verschieben.
// - Ein Teil nach Leistungsdaten steht im Board und rechnet nur mit
//   seinen Leistungsdaten; am Handy gibt es ihn nicht.
// - Der **erste erfasste** Teil trägt Rohware, Fleischeinwaage, Start,
//   Ende Auflegen, „Ende Teil n". Sein Tag ist der Tag der Produktion.
// - Jeder **weitere erfasste**: Start, Ende Auflegen, „Ende Teil n" —
//   der **letzte erfasste** stattdessen Ende VPK und die Fertigware, auch
//   wenn danach noch Teile nach Leistungsdaten kommen. Seine Zeiten
//   stehen in `production_history.abschnitte`.
// - Alles in der App oder alles nach Leistungsdaten: ein einziger Teil,
//   die Produktion wird erfasst wie immer.
//
// Bewusst ohne Flutter: Die Regeln lassen sich so prüfen.
// ═══════════════════════════════════════════════════════════════════════

/// Ein Abschnitt der Prozesskette.
class Abschnitt {
  const Abschnitt({
    required this.nummer,
    required this.schritte,
    required this.erfassen,
    required this.letzter,
  });

  /// 1, 2, …
  final int nummer;

  /// Seine Schritte in Prozessreihenfolge.
  final List<ProductStep> schritte;

  /// Wird er in der App erfasst? Sonst rechnet er nach Leistungsdaten.
  final bool erfassen;

  /// Der letzte erfasste Teil: Ende VPK und Fertigware.
  final bool letzter;

  /// Wie sein drittes Zeitfeld heißt.
  String get endeText => abschnittEndeText(nummer, letzter: letzter);

  /// Sein Name — der erste Prozessschritt, der einen hat („Braten",
  /// „Schneiden"). null ohne; dann nennt die Oberfläche die Abteilung.
  String? get name {
    for (final s in schritte) {
      final p = s.prozessschritt?.trim();
      if (p != null && p.isNotEmpty) return p;
    }
    return null;
  }

  /// Was in ihm erfasst wird — bei Teilen [alle] des Artikels.
  String erfasstText(List<Abschnitt> alle) {
    if (!erfassen) return 'nach Leistungsdaten — nicht in der App';
    final erster = ersterErfassterAbschnitt(alle);
    if (nummer == erster) {
      return letzter
          ? 'App: Rohware, Fleisch, Zeiten, Fertigware'
          : 'App: Rohware, Fleisch, Zeiten';
    }
    return letzter ? 'App: Zeiten, Ende VPK, Fertigware' : 'App: Zeiten';
  }
}

/// „Ende VPK" für den letzten erfassten Teil, sonst „Ende Teil n".
String abschnittEndeText(int nummer, {required bool letzter}) =>
    letzter ? 'Ende VPK' : 'Ende Teil $nummer';

/// Wird der Schritt [s] in der App erfasst — oder nach Leistungsdaten
/// geplant?
bool inAppErfasst(ProductStep s) => !(s.abschnittOhneErfassung ?? false);

/// Die aktiven Schritte von [schritte] in Prozessreihenfolge.
List<ProductStep> _aktivSortiert(Iterable<ProductStep> schritte) =>
    [
      for (final s in schritte)
        if (s.deletedAt == null) s,
    ]..sort((a, b) => a.reihenfolge.compareTo(b.reihenfolge));

/// Die Teile eines Artikels mit den Schritten [schritte]: Wo in der Kette
/// zwischen „in der App" und „nach Leistungsdaten" gewechselt wird,
/// beginnt ein neuer. Ohne Wechsel genau einer — dann gibt es keine Teile
/// im eigentlichen Sinn (siehe [hatZwischenabschluss]).
List<Abschnitt> abschnitteVon(Iterable<ProductStep> schritte) {
  final liste = _aktivSortiert(schritte);
  if (liste.isEmpty) return const [];
  // Alles in der App oder nichts: ein Teil, erfasst wie immer.
  if (liste.every(inAppErfasst) || !liste.any(inAppErfasst)) {
    return [
      Abschnitt(nummer: 1, schritte: liste, erfassen: true, letzter: true),
    ];
  }
  final laeufe = <List<ProductStep>>[];
  for (final s in liste) {
    if (laeufe.isEmpty || inAppErfasst(laeufe.last.last) != inAppErfasst(s)) {
      laeufe.add([s]);
    } else {
      laeufe.last.add(s);
    }
  }
  final letzterErfasst = laeufe.lastIndexWhere((l) => inAppErfasst(l.first));
  return [
    for (var i = 0; i < laeufe.length; i++)
      Abschnitt(
        nummer: i + 1,
        schritte: laeufe[i],
        erfassen: inAppErfasst(laeufe[i].first),
        letzter: i == letzterErfasst,
      ),
  ];
}

/// Hat ein Artikel mit den Schritten [schritte] Zwischenabschlüsse — also
/// mehr als einen Abschnitt?
bool hatZwischenabschluss(Iterable<ProductStep> schritte) =>
    abschnitteVon(schritte).length > 1;

/// Die Nummer des ersten erfassten Abschnitts — null ohne
/// Zwischenabschluss.
int? ersterErfassterAbschnitt(List<Abschnitt> abschnitte) {
  if (abschnitte.length < 2) return null;
  for (final a in abschnitte) {
    if (a.erfassen) return a.nummer;
  }
  return abschnitte.last.nummer;
}

/// Die Nummer des letzten erfassten Teils — er trägt Ende VPK und die
/// Fertigware. null ohne Teile.
int? letzterErfassterAbschnitt(List<Abschnitt> abschnitte) {
  if (abschnitte.length < 2) return null;
  for (final a in abschnitte.reversed) {
    if (a.letzter) return a.nummer;
  }
  return abschnitte.last.nummer;
}

/// Je Schritt-ID die Nummer seines Abschnitts — leer ohne
/// Zwischenabschluss.
Map<String, int> abschnittJeSchritt(Iterable<ProductStep> schritte) {
  final abschnitte = abschnitteVon(schritte);
  if (abschnitte.length < 2) return const {};
  return {
    for (final a in abschnitte)
      for (final s in a.schritte) s.id: a.nummer,
  };
}

// ── Zeiten der weiteren Abschnitte ────────────────────────────────────

/// Die Zeiten eines weiteren erfassten Abschnitts einer Produktion.
class AbschnittZeiten {
  const AbschnittZeiten({
    required this.nummer,
    this.tag,
    this.start,
    this.ende,
    this.bis,
  });

  final int nummer;

  /// Der Tag, an dem er lief.
  final DateTime? tag;

  /// Start Auflegen, Ende Auflegen — "HH:MM".
  final String? start;
  final String? ende;

  /// „Ende Abschnitt n" oder — im letzten — Ende VPK.
  final String? bis;

  /// Erfasst ist er mit Start und Ende Auflegen.
  bool get erfasst => start != null && ende != null;

  bool get leer => start == null && ende == null && bis == null;

  static String? _leer(Object? s) {
    if (s is! String) return null;
    final t = s.trim();
    return t.isEmpty ? null : t;
  }

  static String _zwei(int n) => n.toString().padLeft(2, '0');

  Map<String, Object?> toJson() => {
        'nr': nummer,
        if (tag case final t?) 'tag': '${t.year}-${_zwei(t.month)}-${_zwei(t.day)}',
        if (start != null) 'start': start,
        if (ende != null) 'ende': ende,
        if (bis != null) 'bis': bis,
      };

  static AbschnittZeiten? ausJson(Object? j) {
    if (j is! Map) return null;
    final nr = j['nr'];
    if (nr is! num) return null;
    final tagText = _leer(j['tag']);
    final tag = tagText == null ? null : DateTime.tryParse(tagText);
    return AbschnittZeiten(
      nummer: nr.toInt(),
      tag: tag == null ? null : DateTime(tag.year, tag.month, tag.day),
      start: _leer(j['start']),
      ende: _leer(j['ende']),
      bis: _leer(j['bis']),
    );
  }
}

/// Die Zeiten der weiteren Abschnitte von [h], nach Nummer. Aus der Zeit
/// vor Schema 46 (nur die `folge*`-Spalten): Abschnitt 2.
List<AbschnittZeiten> abschnittZeitenVon(ProductionHistoryData h) {
  final text = h.abschnitte;
  if (text != null && text.trim().isNotEmpty) {
    try {
      final liste = jsonDecode(text);
      if (liste is List) {
        return [
          for (final e in liste)
            if (AbschnittZeiten.ausJson(e) case final z?) z,
        ]..sort((a, b) => a.nummer.compareTo(b.nummer));
      }
    } on FormatException {
      return const [];
    }
  }
  if (h.folgeStartzeit != null ||
      h.folgeEndzeit != null ||
      h.folgeEndeVpk != null) {
    return [
      AbschnittZeiten(
        nummer: 2,
        tag: h.folgeDatum,
        start: h.folgeStartzeit,
        ende: h.folgeEndzeit,
        bis: h.folgeEndeVpk,
      ),
    ];
  }
  return const [];
}

/// Die Zeiten des Abschnitts [nummer] von [h] — null ohne.
AbschnittZeiten? abschnittZeitenNr(ProductionHistoryData h, int nummer) {
  for (final z in abschnittZeitenVon(h)) {
    if (z.nummer == nummer) return z;
  }
  return null;
}

/// [liste] als JSON für `production_history.abschnitte` — null, wenn
/// nichts drinsteht.
String? abschnittZeitenText(Iterable<AbschnittZeiten> liste) {
  final volle = [
    for (final z in liste)
      if (!z.leer || z.tag != null) z,
  ]..sort((a, b) => a.nummer.compareTo(b.nummer));
  if (volle.isEmpty) return null;
  return jsonEncode([for (final z in volle) z.toJson()]);
}

/// [liste] mit [neu] an seiner Stelle (gleiche Nummer ersetzt).
List<AbschnittZeiten> abschnittZeitenMit(
  Iterable<AbschnittZeiten> liste,
  AbschnittZeiten neu,
) =>
    [
      for (final z in liste)
        if (z.nummer != neu.nummer) z,
      neu,
    ]..sort((a, b) => a.nummer.compareTo(b.nummer));

// ── Erfasst? ──────────────────────────────────────────────────────────

/// Ist der Abschnitt [a] der Produktion [h] erledigt — bei Abschnitten
/// [abschnitte] des Artikels?
///
/// - Bis einschließlich des ersten erfassten: mit der Erfassung selbst.
/// - Ein weiterer erfasster: mit seinen Zeiten — der letzte auch mit der
///   Fertigware.
/// - Einer ohne Erfassung dahinter: wenn es der nächste erfasste ist.
bool abschnittErledigt(
  ProductionHistoryData h,
  Abschnitt a,
  List<Abschnitt> abschnitte,
) {
  final erster = ersterErfassterAbschnitt(abschnitte);
  if (erster == null || a.nummer <= erster) return true;
  if (!a.erfassen) {
    // Ein Teil nach Leistungsdaten: erledigt mit dem nächsten erfassten —
    // hinter dem letzten erfassten mit diesem.
    for (final b in abschnitte) {
      if (b.nummer > a.nummer && b.erfassen) {
        return abschnittErledigt(h, b, abschnitte);
      }
    }
    for (final b in abschnitte.reversed) {
      if (b.letzter) return abschnittErledigt(h, b, abschnitte);
    }
    return true;
  }
  if (a.letzter && h.kgFertigware != null) return true;
  return abschnittZeitenNr(h, a.nummer)?.erfasst ?? false;
}

/// Der nächste erfasste Abschnitt von [h], der noch fehlt — null, wenn
/// die Produktion fertig ist (oder der Artikel keine Abschnitte hat).
Abschnitt? naechsterOffenerAbschnitt(
  ProductionHistoryData h,
  List<Abschnitt> abschnitte,
) {
  for (final a in abschnitte) {
    if (a.erfassen && !abschnittErledigt(h, a, abschnitte)) return a;
  }
  return null;
}

/// Ist die Produktion [h] fertig erfasst — mit allen Abschnitten?
bool produktionFertig(ProductionHistoryData h, List<Abschnitt> abschnitte) =>
    abschnitte.length < 2 || naechsterOffenerAbschnitt(h, abschnitte) == null;
