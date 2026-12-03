import '../../core/services/erledigt_service.dart';
import '../../core/utils/datum.dart';
import '../../core/utils/format.dart';
import '../articles/artikel_luecken.dart';
import '../bedarf/bedarf_modell.dart' show bedarfQuelleText;
import '../planung/planungsvorschlag_service.dart' show OffenerBedarf;
import '../statistik/statistik_daten.dart' show PlanKarte, StatistikArtikel;
import '../statistik/statistik_ueberblick_daten.dart' show Ampel;
import 'assistent_antworten.dart';
import 'assistent_fragen.dart' show zeitraumText;

// ═══════════════════════════════════════════════════════════════════════
// Assistent: Datenpflege
//
// Wo die Daten fehlen, mit denen der Planer rechnet: Lücken an Artikeln,
// Produktionen ohne Erfassung, Bedarfe, deren Termin vorbei ist. Nach
// denselben Regeln wie Statistik, Artikelliste und Bedarfsliste.
//
// Bewusst ohne Flutter: Die Rechnungen lassen sich so prüfen.
// ═══════════════════════════════════════════════════════════════════════

(List<T>, String?) _gekuerzt<T>(List<T> liste, String was) {
  if (liste.length <= kAntwortZeilenMax) return (liste, null);
  return (
    liste.take(kAntwortZeilenMax).toList(),
    'Die Tabelle zeigt die ersten $kAntwortZeilenMax von ${liste.length} '
        '$was.',
  );
}

// ═══════════════════════════════════════════════════════════════════════
// D1: Bei welchen Artikeln rechnet die Planung falsch?
// ═══════════════════════════════════════════════════════════════════════

/// D1: Artikel mit Lücken in den Stammdaten — nur aktive, also mit Karte
/// oder erfasster Produktion in den letzten [tage] Tagen ([aktiv]).
AssistentAntwort antwortArtikelLuecken(
  Map<String, StatistikArtikel> artikel,
  Set<String> aktiv, {
  required int tage,
}) {
  final zeitraum = zeitraumText(tage);
  final liste = [
    for (final id in aktiv)
      if (artikel[id] case final a? when a.luecken.isNotEmpty) a,
  ]..sort((a, b) {
      final n = b.luecken.length.compareTo(a.luecken.length);
      if (n != 0) return n;
      return a.artikelnummer.compareTo(b.artikelnummer);
    });
  final jeLuecke = <ArtikelLuecke, int>{};
  for (final a in liste) {
    for (final l in a.luecken) {
      jeLuecke[l] = (jeLuecke[l] ?? 0) + 1;
    }
  }
  final soGerechnet = [
    'Aktiv: Artikel mit einer Karte im Board oder einer erfassten '
        'Produktion in den letzten $zeitraum.',
    'Die Lücken nach denselben Regeln wie die Statistik und der Filter der '
        'Artikelliste — die Zahl hier ist die Länge der Liste dort.',
  ];
  if (liste.isEmpty) {
    return AssistentAntwort(
      kernsatz: aktiv.isEmpty
          ? 'In den letzten $zeitraum war kein Artikel aktiv.'
          : 'Alle ${aktiv.length} aktiven Artikel sind so gepflegt, dass '
              'die Planung mit ihnen rechnen kann.',
      ampel: aktiv.isEmpty ? Ampel.neutral : Ampel.gut,
      soGerechnet: soGerechnet,
    );
  }
  final (zeilen, mehr) = _gekuerzt(liste, 'Artikeln');
  final n = liste.length;
  final schwer = (jeLuecke[ArtikelLuecke.ohneSchritte] ?? 0) > 0;
  return AssistentAntwort(
    kernsatz: '$n von ${aktiv.length} aktiven Artikeln '
        '${n == 1 ? 'hat' : 'haben'} Lücken, mit denen die Planung falsch '
        'oder gar nicht rechnet.',
    ampel: schwer ? Ampel.kritisch : Ampel.warnung,
    tabelle: AntwortTabelle(
      spalten: const ['Artikel', 'Bezeichnung', 'Was fehlt'],
      zeilen: [
        for (final a in zeilen)
          [
            a.artikelnummer,
            a.bezeichnung,
            [
              for (final l in ArtikelLuecke.values)
                if (a.luecken.contains(l)) l.titel,
            ].join(', '),
          ],
      ],
    ),
    hinweise: [
      for (final l in ArtikelLuecke.values)
        if (jeLuecke[l] case final x?) '${l.titel} ($x): ${l.folge}',
      if (mehr != null) mehr,
    ],
    soGerechnet: soGerechnet,
    aktionen: [
      for (final l in ArtikelLuecke.values)
        if (jeLuecke.containsKey(l))
          AntwortAktion(
            'Artikel: ${l.titel}',
            'articles',
            query: {'luecke': l.name},
          ),
    ],
  );
}

// ═══════════════════════════════════════════════════════════════════════
// D2: Welche Produktionen sind noch nicht erfasst?
// ═══════════════════════════════════════════════════════════════════════

/// D2: Produktionen der letzten [tage] Tage vor [heute], die im Board
/// stehen, aber nicht erfasst sind — je Kette einmal, an ihrer Wurzel.
AssistentAntwort antwortNichtErfasst(
  List<PlanKarte> karten,
  Map<String, StatistikArtikel> artikel, {
  required DateTime heute,
  required int tage,
}) {
  final bis = tagOhneZeit(heute);
  final von = tagPlus(bis, -tage);
  final offen = [
    for (final k in karten)
      if (k.wurzel &&
          k.pflicht &&
          k.erledigt != Erledigt.erfasst &&
          k.datum.isBefore(bis) &&
          !k.datum.isBefore(von))
        k,
  ]..sort((a, b) {
      final t = a.datum.compareTo(b.datum);
      if (t != 0) return t;
      final x = artikel[a.productId]?.artikelnummer ?? '';
      final y = artikel[b.productId]?.artikelnummer ?? '';
      return x.compareTo(y);
    });
  final soGerechnet = [
    'Karten im Board von ${Format.tagKurz(von)} bis gestern, je '
        'Produktion einmal (der erste Schritt der Kette).',
    'Erfasst ist eine Produktion, sobald sie in der Produktionserfassung '
        'oder vom Handy eingelesen ist. Abgehakt zählt hier als nicht '
        'erfasst: Die Ware ist gelaufen, aber Rohware, Ausbeute und Zeit '
        'fehlen der Statistik und der Planung.',
    'Produktionen eingemessener Artikel zählen nur als Stichprobe: Die '
        'übrigen müssen nicht erfasst werden.',
  ];
  const aktionen = [
    AntwortAktion('Zur Produktionserfassung', 'erfassung'),
  ];
  if (offen.isEmpty) {
    return AssistentAntwort(
      kernsatz: 'Alle Produktionen der letzten ${zeitraumText(tage)} sind '
          'erfasst.',
      ampel: Ampel.gut,
      soGerechnet: soGerechnet,
      aktionen: aktionen,
    );
  }
  final abgehakt = offen.where((k) => k.erledigt == Erledigt.abgehakt).length;
  final (zeilen, mehr) = _gekuerzt(offen, 'Produktionen');
  final n = offen.length;
  return AssistentAntwort(
    kernsatz: '$n ${n == 1 ? 'Produktion' : 'Produktionen'} der letzten '
        '${zeitraumText(tage)} ${n == 1 ? 'ist' : 'sind'} nicht erfasst'
        '${abgehakt > 0 ? ' — $abgehakt davon abgehakt' : ''}.',
    ampel: Ampel.warnung,
    tabelle: AntwortTabelle(
      spalten: const ['Tag', 'Artikel', 'Bezeichnung', 'Rohware', 'Stand'],
      rechts: const {3},
      zeilen: [
        for (final k in zeilen)
          [
            Format.tagKurz(k.datum),
            artikel[k.productId]?.artikelnummer ?? '—',
            artikel[k.productId]?.bezeichnung ?? 'Unbekannter Artikel',
            k.mengeKg == null ? '—' : Format.kg(k.mengeKg!),
            k.erledigt == Erledigt.abgehakt
                ? 'abgehakt, nicht erfasst'
                : 'offen',
          ],
      ],
    ),
    hinweise: [
      if (mehr != null) mehr,
      'Was gar nicht gelaufen ist, im Board verschieben oder löschen — '
          'sonst zählt es als geplant und nicht erfüllt.',
    ],
    soGerechnet: soGerechnet,
    aktionen: aktionen,
  );
}

// ═══════════════════════════════════════════════════════════════════════
// D3: Welche Bedarfe liegen offen, obwohl der Termin vorbei ist?
// ═══════════════════════════════════════════════════════════════════════

/// D3: offene Bedarfe mit einem Termin vor [heute] — der älteste zuerst.
AssistentAntwort antwortBedarfeUeberfaellig(
  List<OffenerBedarf> bedarfe, {
  required DateTime heute,
}) {
  final h = tagOhneZeit(heute);
  final liste = [
    for (final b in bedarfe)
      if (b.termin case final t? when tagOhneZeit(t).isBefore(h)) b,
  ]..sort((a, b) => a.termin!.compareTo(b.termin!));
  const soGerechnet = [
    'Offene Bedarfe wie in der Bedarfsliste: was noch nicht ganz im Board '
        'steht und nicht als erledigt markiert ist.',
    'Überfällig: der Termin — der späteste Produktionstag — liegt vor '
        'heute.',
  ];
  const aktionen = [
    AntwortAktion(
      'Zur Bedarfsliste',
      'planungsvorschlag',
      query: {'reiter': 'bedarf'},
    ),
  ];
  if (liste.isEmpty) {
    return AssistentAntwort(
      kernsatz: bedarfe.isEmpty
          ? 'Es liegen keine offenen Bedarfe vor.'
          : 'Kein offener Bedarf ist überfällig — ${bedarfe.length} '
              '${bedarfe.length == 1 ? 'liegt' : 'liegen'} offen, alle mit '
              'Termin ab heute oder ohne Termin.',
      ampel: Ampel.gut,
      soGerechnet: soGerechnet,
      aktionen: aktionen,
    );
  }
  final (zeilen, mehr) = _gekuerzt(liste, 'Bedarfen');
  final kg = liste.fold<double>(0, (s, b) => s + b.offenKg);
  final n = liste.length;
  return AssistentAntwort(
    kernsatz: '$n ${n == 1 ? 'Bedarf ist' : 'Bedarfe sind'} überfällig — '
        'zusammen ${Format.kg(kg)} offen.',
    ampel: Ampel.kritisch,
    tabelle: AntwortTabelle(
      spalten: const ['Termin', 'Artikel', 'Bezeichnung', 'Offen', 'Quelle'],
      rechts: const {3},
      zeilen: [
        for (final b in zeilen)
          [
            Format.tagKurz(b.termin!),
            b.artikelnummer,
            b.bezeichnung,
            Format.kg(b.offenKg),
            bedarfQuelleText(b.quelle),
          ],
      ],
    ),
    hinweise: [
      if (mehr != null) mehr,
      'Je Bedarf entscheiden: noch einplanen, Termin verschieben oder als '
          'erledigt markieren, wenn er anders gedeckt ist.',
    ],
    soGerechnet: soGerechnet,
    aktionen: aktionen,
  );
}
