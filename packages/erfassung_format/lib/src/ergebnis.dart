import 'datei.dart';
import 'foto.dart';
import 'paket.dart';
import 'werte.dart';

/// Was vom Handy zurückkommt: die erfassten Produktionen, die an der
/// Anlage geänderten Maschineneinstellungen, die Fotos und die Maschinen,
/// die in einer Prozesskette dazukamen oder wegfielen.
class ErfassungsErgebnis {
  const ErfassungsErgebnis({
    required this.paketId,
    required this.erstellt,
    this.paketErstellt,
    this.produktionen = const [],
    this.werte = const [],
    this.fotos = const [],
    this.neueSchritte = const [],
    this.entfernteSchritte = const [],
  });

  /// Das Paket, auf dem die Erfassung beruht.
  final String paketId;
  final DateTime? paketErstellt;

  final DateTime erstellt;
  final List<ErfassteProduktion> produktionen;
  final List<GeaenderterWert> werte;

  /// Die Fotos samt Bild.
  final List<ErfasstesFoto> fotos;

  /// Maschinen, die in eine Prozesskette dazukommen — in der Reihenfolge,
  /// in der der Planer sie einfügt.
  final List<NeuerSchritt> neueSchritte;

  /// Schritte, die aus ihrer Prozesskette entfallen.
  final List<EntfernterSchritt> entfernteSchritte;

  /// Ob Prozessketten geändert sind.
  bool get hatKettenAenderungen =>
      neueSchritte.isNotEmpty || entfernteSchritte.isNotEmpty;

  bool get leer =>
      produktionen.isEmpty &&
      werte.isEmpty &&
      fotos.isEmpty &&
      !hatKettenAenderungen;

  /// „Planer-Erfassung-Ergebnis_2026-11-09_1810_AB.json".
  String dateiname({String? kuerzel}) {
    final k =
        (kuerzel ?? '').trim().replaceAll(RegExp(r'[^A-Za-z0-9ÄÖÜäöüß]'), '');
    return 'Planer-Erfassung-Ergebnis_${zeitstempelText(erstellt)}'
        '${k.isEmpty ? '' : '_$k'}.json';
  }

  JsonObjekt toJson() => {
        // Mit Fotos, geänderten Ketten, einem Ende an der Verpackung oder
        // einer Kurz-Erfassung eine neuere Fassung: Ein Planer auf älterem
        // Stand sagt dann, dass er die Datei nicht liest — statt etwas
        // stillschweigend wegzulassen. Eine Kurz-Erfassung trüge dort die
        // geplante Rohware als gewogene ein.
        ...dateiKopf(
          DateiArt.ergebnis,
          version: produktionen.any((p) => p.abschnitt != null)
              ? kFormatVersion
              : produktionen.any((p) => p.mitFolgeschritt)
              ? kFormatVersionMitFolgeschritt
              : produktionen.any((p) => p.nurFertigware)
              ? kFormatVersionMitNachtrag
              : produktionen.any((p) => p.nurZeiten)
              ? kFormatVersionMitKurzErfassung
              : produktionen.any((p) => p.endeVpk != null)
                  ? kFormatVersionMitVpk
                  : hatKettenAenderungen
                  ? kFormatVersionMitKetten
                  : fotos.isEmpty
                      ? kFormatVersionOhneFotos
                      : kFormatVersionMitFotos,
        ),
        'paket': paketId,
        if (paketErstellt != null)
          'paketErstellt': paketErstellt!.toIso8601String(),
        'erstellt': erstellt.toIso8601String(),
        'produktionen': [for (final p in produktionen) p.toJson()],
        'werte': [for (final w in werte) w.toJson()],
        if (fotos.isNotEmpty) 'fotos': [for (final f in fotos) f.toJson()],
        if (neueSchritte.isNotEmpty)
          'neueSchritte': [for (final s in neueSchritte) s.toJson()],
        if (entfernteSchritte.isNotEmpty)
          'entfernteSchritte': [for (final s in entfernteSchritte) s.toJson()],
      };

  /// Die Datei als Text.
  String alsText() => dateiText(toJson());

  /// Liest die Datei — oder wirft einen [FormatFehler] mit dem Grund.
  static ErfassungsErgebnis ausText(String text) =>
      ausJson(dateiLesen(text, DateiArt.ergebnis));

  static ErfassungsErgebnis ausJson(JsonObjekt j) {
    const wo = 'dem Ergebnis';
    final paketErstellt = jsonTextOder(j, 'paketErstellt');
    return ErfassungsErgebnis(
      paketId: jsonText(j, 'paket', wo),
      paketErstellt:
          paketErstellt == null ? null : DateTime.tryParse(paketErstellt),
      erstellt: jsonZeitpunkt(j, 'erstellt', wo),
      produktionen: [
        for (final p in jsonListe(j, 'produktionen', wo))
          ErfassteProduktion.ausJson(p),
      ],
      werte: [
        for (final w in jsonListe(j, 'werte', wo)) GeaenderterWert.ausJson(w),
      ],
      fotos: [
        for (final f in jsonListe(j, 'fotos', wo)) ErfasstesFoto.ausJson(f),
      ],
      neueSchritte: [
        for (final s in jsonListe(j, 'neueSchritte', wo))
          NeuerSchritt.ausJson(s),
      ],
      entfernteSchritte: [
        for (final s in jsonListe(j, 'entfernteSchritte', wo))
          EntfernterSchritt.ausJson(s),
      ],
    );
  }
}

/// Was an einer Erfassung nicht stimmt — null, wenn alles passt. Gilt in
/// der App beim Speichern und im Planer beim Einlesen.
String? produktionFehler({
  required double? rohKg,
  double? fleischKg,
  double? fertigKg,
}) {
  if (rohKg == null || rohKg <= 0) {
    return 'Bitte die Rohware (kg) eintragen.';
  }
  if (fleischKg != null && fleischKg > rohKg) {
    return 'Die Fleischeinwaage ist ein Teil der Rohware — sie kann nicht '
        'größer sein.';
  }
  // Ein Schritt verliert Gewicht oder bleibt gleich — mehr Fertigware als
  // Rohware ist immer ein Tippfehler.
  if (fertigKg != null && fertigKg > rohKg) {
    return 'Mehr Fertigware als Rohware geht nicht — bitte prüfen.';
  }
  return null;
}

/// Eine an der Anlage erfasste Produktion.
class ErfassteProduktion {
  const ErfassteProduktion({
    required this.produktionId,
    required this.artikelId,
    required this.artikel,
    required this.datum,
    required this.rohKg,
    required this.erfasstAm,
    this.fleischKg,
    this.fertigKg,
    this.start,
    this.ende,
    this.endeVpk,
    this.charge,
    this.kuerzel,
    this.bemerkung,
    this.nurZeiten = false,
    this.nurFertigware = false,
    this.folgeschritt = false,
    this.kettenId,
    this.folgeTag,
    this.abschnitt,
  });

  /// Bei Abschnitten: welcher erfasst ist — beim Folgeschritt und beim
  /// Nachtrag. null aus älteren Apps: der bisherige Folgeschritt (2).
  final int? abschnitt;

  /// Der Auftrag (Wurzel der Kette) aus dem Paket.
  final String produktionId;
  final String artikelId;

  /// Die Bezeichnung des Artikels — zur Anzeige.
  final String artikel;

  /// Der Tag der Produktion.
  final DateTime datum;

  final double rohKg;
  final double? fleischKg;
  final double? fertigKg;

  /// „HH:MM". [ende] ist das Ende des Auflegens — es zählt mit [start]
  /// für die Leistung. [endeVpk] ist das Ende an der Verpackung: Danach
  /// ist die Produktion ganz durch die Anlagen.
  final String? start;
  final String? ende;
  final String? endeVpk;

  final String? charge;
  final String? kuerzel;
  final String? bemerkung;

  final DateTime erfasstAm;

  /// Kurz-Erfassung eines eingemessenen Artikels: nur [start] und [ende]
  /// zählen. [rohKg] ist dann die geplante Rohware — gewogen wurde nichts,
  /// und der Planer trägt sie nicht als Rohware ein.
  final bool nurZeiten;

  /// Nachtrag: nur [fertigKg] zu einer Produktion, die im Planer schon
  /// erfasst ist ([ErfassungsArt.fertigwareNachtragen]). [produktionId] ist
  /// dann die Erfassung im Planer; [rohKg] die dort erfasste Rohware.
  final bool nurFertigware;

  /// Der Folgeschritt einer Produktion mit Zwischenabschluss
  /// ([ErfassungsArt.folgeschritt]): [produktionId] ist sein Auftrag,
  /// [kettenId] die Produktion, zu der er gehört. [start], [ende] und
  /// [endeVpk] sind seine Zeiten, [fertigKg] die Fertigware.
  final bool folgeschritt;

  /// Beim Folgeschritt: die Wurzel der Kette.
  final String? kettenId;

  /// Der Tag des Folgeschritts — beim Folgeschritt und beim Nachtrag mit
  /// Zeiten.
  final DateTime? folgeTag;

  /// Trägt den Folgeschritt einer Produktion — als eigener Folgeschritt
  /// oder als Nachtrag mit Zeiten. Seit Fassung 7.
  bool get mitFolgeschritt =>
      folgeschritt ||
      (nurFertigware && (start != null || ende != null || endeVpk != null));

  /// Die Notiz, wie sie im Planer an der Produktion steht: Bemerkung,
  /// Charge und wer erfasst hat.
  String? get notiz {
    String? leerZuNull(String? s) {
      final t = s?.trim();
      return t == null || t.isEmpty ? null : t;
    }

    final teile = [
      if (leerZuNull(bemerkung) case final b?) b,
      if (leerZuNull(charge) case final c?) 'Charge $c',
      if (leerZuNull(kuerzel) case final k?) 'erfasst von $k',
    ];
    return teile.isEmpty ? null : teile.join(' · ');
  }

  /// Minuten von Start bis Ende.
  double? get dauerMin => dauerMinuten(start, ende);

  JsonObjekt toJson() => {
        'produktion': produktionId,
        'artikelId': artikelId,
        'artikel': artikel,
        'datum': tagText(datum),
        'rohKg': rohKg,
        if (fleischKg != null) 'fleischKg': fleischKg,
        if (fertigKg != null) 'fertigKg': fertigKg,
        if (start != null) 'start': start,
        if (ende != null) 'ende': ende,
        if (endeVpk != null) 'endeVpk': endeVpk,
        if (charge != null) 'charge': charge,
        if (kuerzel != null) 'kuerzel': kuerzel,
        if (bemerkung != null) 'bemerkung': bemerkung,
        if (nurZeiten) 'nurZeiten': true,
        if (nurFertigware) 'nurFertigware': true,
        if (folgeschritt) 'folgeschritt': true,
        if (kettenId != null) 'kettenId': kettenId,
        if (folgeTag != null) 'folgeTag': tagText(folgeTag!),
        if (abschnitt != null) 'abschnitt': abschnitt,
        'erfasstAm': erfasstAm.toIso8601String(),
      };

  static ErfassteProduktion ausJson(JsonObjekt j) {
    const wo = 'einer erfassten Produktion';
    return ErfassteProduktion(
      produktionId: jsonText(j, 'produktion', wo),
      artikelId: jsonText(j, 'artikelId', wo),
      artikel: jsonTextOder(j, 'artikel') ?? '',
      datum: jsonTag(j, 'datum', wo),
      rohKg: jsonZahl(j, 'rohKg', wo),
      fleischKg: jsonZahlOder(j, 'fleischKg'),
      fertigKg: jsonZahlOder(j, 'fertigKg'),
      start: zeitAus(jsonTextOder(j, 'start')),
      ende: zeitAus(jsonTextOder(j, 'ende')),
      endeVpk: zeitAus(jsonTextOder(j, 'endeVpk')),
      charge: jsonTextOder(j, 'charge'),
      kuerzel: jsonTextOder(j, 'kuerzel'),
      bemerkung: jsonTextOder(j, 'bemerkung'),
      erfasstAm: jsonZeitpunkt(j, 'erfasstAm', wo),
      nurZeiten: j['nurZeiten'] == true,
      nurFertigware: j['nurFertigware'] == true,
      folgeschritt: j['folgeschritt'] == true,
      kettenId: jsonTextOder(j, 'kettenId'),
      folgeTag: jsonTextOder(j, 'folgeTag') == null
          ? null
          : jsonTag(j, 'folgeTag', wo),
      abschnitt: jsonGanzOder(j, 'abschnitt'),
    );
  }
}

/// Eine an der Anlage geänderte Maschineneinstellung: der Stand im Paket
/// und der neue Wert. Der Planer übernimmt sie nur, wenn am PC noch der
/// alte Stand steht — sonst zeigt er den Unterschied.
class GeaenderterWert {
  const GeaenderterWert({
    required this.artikelId,
    required this.schrittId,
    required this.schluessel,
    required this.art,
    required this.name,
    required this.erfasstAm,
    this.alt,
    this.neu,
    this.kuerzel,
    this.anlage,
    this.nummer,
  });

  final String artikelId;
  final String schrittId;

  /// Die Anlage des Schritts und seine Nummer in der Kette, wie im Paket.
  /// Damit findet der Planer den Schritt auch dann, wenn die Kette am PC
  /// inzwischen neu angelegt wurde und die ID nicht mehr stimmt. Fehlen in
  /// Ergebnissen älterer Apps.
  final String? anlage;
  final int? nummer;

  /// Der Schlüssel des Felds im Schritt (PaketFeld.schluessel).
  final String schluessel;
  final FeldArt art;
  final String name;

  /// Der Stand im Paket.
  final String? alt;

  /// Der erfasste Wert — leer heißt: Wert löschen.
  final String? neu;

  final String? kuerzel;
  final DateTime erfasstAm;

  JsonObjekt toJson() => {
        'artikelId': artikelId,
        'schrittId': schrittId,
        'schluessel': schluessel,
        'art': art.schluessel,
        'name': name,
        if (alt != null) 'alt': alt,
        if (neu != null) 'neu': neu,
        if (kuerzel != null) 'kuerzel': kuerzel,
        if (anlage != null) 'anlage': anlage,
        if (nummer != null) 'nummer': nummer,
        'erfasstAm': erfasstAm.toIso8601String(),
      };

  static GeaenderterWert ausJson(JsonObjekt j) {
    const wo = 'einem geänderten Wert';
    return GeaenderterWert(
      artikelId: jsonText(j, 'artikelId', wo),
      schrittId: jsonText(j, 'schrittId', wo),
      schluessel: jsonText(j, 'schluessel', wo),
      art: FeldArt.aus(jsonTextOder(j, 'art')),
      name: jsonTextOder(j, 'name') ?? '',
      alt: jsonTextOder(j, 'alt'),
      neu: jsonTextOder(j, 'neu'),
      kuerzel: jsonTextOder(j, 'kuerzel'),
      anlage: jsonTextOder(j, 'anlage'),
      nummer: jsonGanzOder(j, 'nummer'),
      erfasstAm: jsonZeitpunkt(j, 'erfasstAm', wo),
    );
  }
}

/// Eine Maschine aus dem Katalog, die an der Anlage in die Prozesskette
/// eines Artikels geholt wurde — etwa weil sie am PC vergessen war.
///
/// Die [id] vergibt das Handy, und der Planer legt den Schritt unter
/// genau dieser ID an: Geänderte Werte des neuen Schritts finden ihn so
/// wieder, und ein zweites Einlesen derselben Datei legt ihn nicht noch
/// einmal an.
class NeuerSchritt {
  const NeuerSchritt({
    required this.id,
    required this.artikelId,
    required this.maschineId,
    required this.maschine,
    required this.abteilung,
    required this.erfasstAm,
    this.nachSchrittId,
    this.kuerzel,
  });

  final String id;
  final String artikelId;
  final String maschineId;

  /// Der Name der Maschine — zur Anzeige.
  final String maschine;

  /// Die Abteilung des Schritts.
  final String abteilung;

  /// Der Schritt, hinter dem er steht — null: ganz vorn. Kann auch ein
  /// anderer neuer Schritt sein.
  final String? nachSchrittId;

  final String? kuerzel;
  final DateTime erfasstAm;

  JsonObjekt toJson() => {
        'id': id,
        'artikelId': artikelId,
        'maschineId': maschineId,
        'maschine': maschine,
        'abteilung': abteilung,
        if (nachSchrittId != null) 'nach': nachSchrittId,
        if (kuerzel != null) 'kuerzel': kuerzel,
        'erfasstAm': erfasstAm.toIso8601String(),
      };

  static NeuerSchritt ausJson(JsonObjekt j) {
    const wo = 'einem neuen Schritt';
    return NeuerSchritt(
      id: jsonText(j, 'id', wo),
      artikelId: jsonText(j, 'artikelId', wo),
      maschineId: jsonText(j, 'maschineId', wo),
      maschine: jsonTextOder(j, 'maschine') ?? '',
      abteilung: jsonTextOder(j, 'abteilung') ?? '',
      nachSchrittId: jsonTextOder(j, 'nach'),
      kuerzel: jsonTextOder(j, 'kuerzel'),
      erfasstAm: jsonZeitpunkt(j, 'erfasstAm', wo),
    );
  }
}

/// Ein Schritt, der an der Anlage aus der Prozesskette genommen wurde.
class EntfernterSchritt {
  const EntfernterSchritt({
    required this.artikelId,
    required this.schrittId,
    required this.anlage,
    required this.erfasstAm,
    this.kuerzel,
  });

  final String artikelId;
  final String schrittId;

  /// Der Name der Anlage im Paket — zur Anzeige.
  final String anlage;

  final String? kuerzel;
  final DateTime erfasstAm;

  JsonObjekt toJson() => {
        'artikelId': artikelId,
        'schrittId': schrittId,
        'anlage': anlage,
        if (kuerzel != null) 'kuerzel': kuerzel,
        'erfasstAm': erfasstAm.toIso8601String(),
      };

  static EntfernterSchritt ausJson(JsonObjekt j) {
    const wo = 'einem entfernten Schritt';
    return EntfernterSchritt(
      artikelId: jsonText(j, 'artikelId', wo),
      schrittId: jsonText(j, 'schrittId', wo),
      anlage: jsonTextOder(j, 'anlage') ?? '',
      kuerzel: jsonTextOder(j, 'kuerzel'),
      erfasstAm: jsonZeitpunkt(j, 'erfasstAm', wo),
    );
  }
}
