import '../../core/services/reihenfolge_regeln.dart';
import '../../core/utils/datum.dart';
import '../../core/utils/format.dart';
import '../../core/utils/zeit.dart';
import '../auftragsbestand/auftragsbestand_ansicht.dart';
import '../auftragsbestand/lieferfaehigkeit.dart';
import '../auftragsbestand/planung_pruefen.dart';
import '../board/board_providers.dart';
import '../planung/planungsvorschlag_service.dart';
import '../statistik/statistik_ueberblick_daten.dart' show Ampel;

// ═══════════════════════════════════════════════════════════════════════
// Assistent: die Antworten
//
// Jede Frage des Katalogs (assistent_fragen.dart) wird hier aus fertig
// geladenen Daten beantwortet — ein Satz zum Ergebnis, eine Tabelle mit
// den Zahlen und darunter, wie gerechnet wurde. Gerechnet wird mit den
// Bausteinen, die auch die Seiten des Planers benutzen: Deckung des
// Auftragsbestands, Lieferfähigkeit, Planung prüfen, Planungsvorschlag,
// Board und Reihenfolge-Regeln. Der Assistent ändert nichts — er zeigt,
// wohin man für die Änderung geht.
//
// Bewusst ohne Flutter: Die Antworten lassen sich so prüfen.
// ═══════════════════════════════════════════════════════════════════════

/// Eine Tabelle in der Antwort.
class AntwortTabelle {
  const AntwortTabelle({
    required this.spalten,
    required this.zeilen,
    this.rechts = const {},
  });

  final List<String> spalten;
  final List<List<String>> zeilen;

  /// Spalten (Index), die rechtsbündig stehen — Zahlen.
  final Set<int> rechts;
}

/// Ein Weg aus der Antwort zu der Seite, auf der man handelt.
class AntwortAktion {
  const AntwortAktion(this.label, this.route, {this.query = const {}});

  final String label;

  /// Name der Route (go_router).
  final String route;
  final Map<String, String> query;
}

/// Die Antwort auf eine Frage.
class AssistentAntwort {
  const AssistentAntwort({
    required this.kernsatz,
    this.ampel = Ampel.neutral,
    this.tabelle,
    this.hinweise = const [],
    this.soGerechnet = const [],
    this.aktionen = const [],
  });

  /// Das Ergebnis in einem Satz.
  final String kernsatz;
  final Ampel ampel;
  final AntwortTabelle? tabelle;

  /// Was man wissen sollte: alter Bericht, fehlende Daten, Grenzen.
  final List<String> hinweise;

  /// Wie gerechnet wurde — damit jede Zahl nachprüfbar ist.
  final List<String> soGerechnet;
  final List<AntwortAktion> aktionen;
}

/// So viele Zeilen zeigt eine Tabelle höchstens; der Rest steht als
/// Hinweis darunter.
const int kAntwortZeilenMax = 25;

const double _schwelle = 0.005;

const AssistentAntwort _ohneBestand = AssistentAntwort(
  kernsatz: 'Es ist noch kein Auftragsbestand eingelesen.',
  hinweise: [
    'Den Navision-Bericht unter „Auftragsbestand" einlesen — dann lässt '
        'sich die Frage beantworten.',
  ],
  aktionen: [AntwortAktion('Zum Auftragsbestand', 'auftragsbestand')],
);

/// Hinweis bei einem alten Bericht — null, wenn er frisch ist.
String? _berichtHinweis(Lieferfaehigkeit l) {
  if (!l.berichtAlt) return null;
  final tag = l.berichtTag;
  return 'Der Auftragsbestand ist ${l.berichtAlterTage} Tage alt'
      '${tag == null ? '' : ' (Bericht vom ${Format.datum(tag)})'} — '
      'neu einlesen, sonst stimmen die Zahlen nicht mehr.';
}

/// [liste] gekürzt auf [kAntwortZeilenMax] — und der Hinweis, wie viele
/// fehlen.
(List<T>, String?) _gekuerzt<T>(List<T> liste, String was) {
  if (liste.length <= kAntwortZeilenMax) return (liste, null);
  return (
    liste.take(kAntwortZeilenMax).toList(),
    'Die Tabelle zeigt die ersten $kAntwortZeilenMax von ${liste.length} '
        '$was.',
  );
}

// ═══════════════════════════════════════════════════════════════════════
// Auftragsbestand und Lieferung
// ═══════════════════════════════════════════════════════════════════════

/// Ein Artikel, der in den nächsten Tagen nicht gedeckt ist.
class _Ungedeckt {
  _Ungedeckt(this.zeile, this.ab);

  final AuftragsbestandZeile zeile;
  DateTime ab;
  double zuBuendeln = 0;
  double vorgemerkt = 0;
  double zuSpaet = 0;

  double get summe => zuBuendeln + vorgemerkt + zuSpaet;
}

/// A1: Was ist in den nächsten [tage] Tagen ab [heute] nicht gedeckt?
///
/// Je Artikel aus den Versandtagen im Zeitraum: noch zu bündeln (weder
/// im Lager noch eingeplant noch beim Planungsvorschlag), beim
/// Planungsvorschlag vorgemerkt und zu spät eingeplant.
AssistentAntwort antwortUngedeckt(
  AuftragsbestandAnsicht ansicht, {
  required DateTime heute,
  required int tage,
}) {
  if (ansicht.leer) return _ohneBestand;
  final von = tagOhneZeit(heute);
  final bisExkl = tagPlus(von, tage);
  final liste = <_Ungedeckt>[];
  for (final z in ansicht.zeilen) {
    _Ungedeckt? u;
    for (final t in z.deckung.tage) {
      final tag = tagOhneZeit(t.tag);
      if (tag.isBefore(von) || !tag.isBefore(bisExkl)) continue;
      if (!t.offen) continue;
      final neu = u ?? _Ungedeckt(z, tag);
      u = neu;
      if (tag.isBefore(neu.ab)) neu.ab = tag;
      neu.zuBuendeln += t.offenKg;
      neu.vorgemerkt += t.vorgemerktKg;
      neu.zuSpaet += t.zuSpaetKg;
    }
    if (u != null && u.summe >= _schwelle) liste.add(u);
  }
  liste.sort((a, b) {
    final t = a.ab.compareTo(b.ab);
    if (t != 0) return t;
    return b.summe.compareTo(a.summe);
  });

  final lieferung = werteLieferfaehigkeitAus(ansicht, heute: heute, tage: tage);
  final bisText = Format.tagKurz(tagPlus(bisExkl, -1));
  final hinweise = <String>[
    if (_berichtHinweis(lieferung) case final h?) h,
  ];
  final soGerechnet = [
    'Auftragsbestand ${ansicht.herkunft}.',
    'Gezählt werden Versandtage von ${Format.tagKurz(von)} bis $bisText.',
    'Je Versandtag zuerst das Lager, dann die Produktionen im Board, die '
        'bis dahin fertig sind — wie auf der Seite Auftragsbestand.',
    '„Zu bündeln": weder im Lager noch eingeplant. „Beim Vorschlag": an '
        'den Planungsvorschlag übergeben, noch nicht im Board. „Zu spät": '
        'eingeplant, aber erst nach dem Versandtag fertig.',
  ];
  if (liste.isEmpty) {
    return AssistentAntwort(
      kernsatz: 'Bis $bisText ist alles rechtzeitig gedeckt.',
      ampel: Ampel.gut,
      hinweise: hinweise,
      soGerechnet: soGerechnet,
      aktionen: const [
        AntwortAktion('Zum Auftragsbestand', 'auftragsbestand'),
      ],
    );
  }

  final buendeln = liste.fold<double>(0, (s, u) => s + u.zuBuendeln);
  final vorgemerkt = liste.fold<double>(0, (s, u) => s + u.vorgemerkt);
  final spaet = liste.fold<double>(0, (s, u) => s + u.zuSpaet);
  final (zeilen, mehr) = _gekuerzt(liste, 'Artikeln');
  final n = liste.length;
  return AssistentAntwort(
    kernsatz: '$n ${n == 1 ? 'Artikel ist' : 'Artikel sind'} bis $bisText '
        'nicht rechtzeitig gedeckt — ${Format.kg(buendeln)} noch zu '
        'bündeln, ${Format.kg(vorgemerkt)} beim Planungsvorschlag, '
        '${Format.kg(spaet)} zu spät eingeplant.',
    ampel: buendeln + spaet >= _schwelle ? Ampel.kritisch : Ampel.warnung,
    tabelle: AntwortTabelle(
      spalten: const [
        'Artikel',
        'Bezeichnung',
        'Ab',
        'Zu bündeln',
        'Beim Vorschlag',
        'Zu spät',
      ],
      rechts: const {3, 4, 5},
      zeilen: [
        for (final u in zeilen)
          [
            u.zeile.artikel.artikelnummer,
            u.zeile.artikel.bezeichnung,
            Format.tagKurz(u.ab),
            u.zuBuendeln >= _schwelle ? Format.kg(u.zuBuendeln) : '—',
            u.vorgemerkt >= _schwelle ? Format.kg(u.vorgemerkt) : '—',
            u.zuSpaet >= _schwelle ? Format.kg(u.zuSpaet) : '—',
          ],
      ],
    ),
    hinweise: [
      ...hinweise,
      if (mehr != null) mehr,
      if (vorgemerkt >= _schwelle)
        'Was beim Planungsvorschlag liegt, wird erst gedeckt, wenn der '
            'Vorschlag gerechnet und der Tag übernommen ist.',
    ],
    soGerechnet: soGerechnet,
    aktionen: const [
      AntwortAktion('Zum Auftragsbestand', 'auftragsbestand'),
      AntwortAktion('Zum Planungsvorschlag', 'planungsvorschlag'),
    ],
  );
}

/// A2: Wie ist unsere Lieferfähigkeit?
AssistentAntwort antwortLieferfaehigkeit(Lieferfaehigkeit l) {
  final von = l.von;
  final bisExkl = l.bisExkl;
  if (von == null || bisExkl == null) return _ohneBestand;
  final bisText = Format.tagKurz(tagPlus(bisExkl, -1));
  final anteil = l.anteil;
  final hinweise = <String>[
    if (_berichtHinweis(l) case final h?) h,
  ];
  final soGerechnet = [
    'Versandtage von ${Format.tagKurz(von)} bis $bisText aus dem zuletzt '
        'eingelesenen Auftragsbestand.',
    'Rechtzeitig gedeckt ist, was im Lager liegt oder bis zum Versandtag '
        'aus einer Produktion im Board fertig ist.',
    'Ampel: grün ab ${Format.prozent(kLieferGut, nachkomma: 0)}, rot unter '
        '${Format.prozent(kLieferWarnung, nachkomma: 0)} — grau, wenn der '
        'Bericht älter als $kBerichtAltTage Tage ist.',
  ];
  if (anteil == null) {
    return AssistentAntwort(
      kernsatz: 'Bis $bisText steht kein Versand im Auftragsbestand.',
      hinweise: hinweise,
      soGerechnet: soGerechnet,
    );
  }
  final (zeilen, mehr) = _gekuerzt(l.gefaehrdet, 'gefährdeten Versandtagen');
  final n = l.gefaehrdet.length;
  return AssistentAntwort(
    kernsatz: '${Format.prozent(anteil)} der Auftragsmenge bis $bisText '
        'sind rechtzeitig gedeckt (${Format.kg(l.gedecktKg)} von '
        '${Format.kg(l.auftragKg)}) — '
        '${n == 0 ? 'kein Versandtag gefährdet' : '$n von ${l.versandtage} '
            'Versandtagen gefährdet'}.',
    ampel: l.ampel,
    tabelle: n == 0
        ? null
        : AntwortTabelle(
            spalten: const [
              'Versand',
              'Artikel',
              'Bezeichnung',
              'Fehlt',
              'Zu spät',
            ],
            rechts: const {3, 4},
            zeilen: [
              for (final g in zeilen)
                [
                  Format.tagKurz(g.tag),
                  g.artikelnummer,
                  g.bezeichnung,
                  g.fehltKg >= _schwelle ? Format.kg(g.fehltKg) : '—',
                  g.zuSpaetKg >= _schwelle ? Format.kg(g.zuSpaetKg) : '—',
                ],
            ],
          ),
    hinweise: [...hinweise, if (mehr != null) mehr],
    soGerechnet: soGerechnet,
    aktionen: const [
      AntwortAktion('Zum Auftragsbestand', 'auftragsbestand'),
    ],
  );
}

/// A4: Passt meine Planung noch zum Auftragsbestand?
AssistentAntwort antwortPlanungPruefen(AuftragsbestandAnsicht ansicht) {
  if (ansicht.leer) return _ohneBestand;
  const soGerechnet = [
    'Verglichen wird jede Planung, die an einer Auftragszeile hängt — '
        'Produktionen im Board und Vormerkungen beim Planungsvorschlag — '
        'mit dem zuletzt eingelesenen Bericht.',
    '„Weniger bestellt": Die Zeile steht mit weniger Menge im Bericht. '
        '„Verschoben": Derselbe Auftrag steht an einem anderen Versandtag. '
        '„Vermutlich ausgeliefert": Die Zeile fehlt, ihr Versandtag ist '
        'vorbei. „Entfallen": Die Zeile fehlt, obwohl ihr Versandtag noch '
        'kommt.',
  ];
  final konflikte = [...ansicht.konflikte]..sort((a, b) {
      final t = a.warenausgang.compareTo(b.warenausgang);
      if (t != 0) return t;
      return a.artikelnummer.compareTo(b.artikelnummer);
    });
  if (konflikte.isEmpty) {
    return const AssistentAntwort(
      kernsatz: 'Ja — die Planung passt zum Auftragsbestand.',
      ampel: Ampel.gut,
      soGerechnet: soGerechnet,
    );
  }
  final arten = <PruefArt, int>{};
  for (final k in konflikte) {
    arten[k.art] = (arten[k.art] ?? 0) + 1;
  }
  final (zeilen, mehr) = _gekuerzt(konflikte, 'Zeilen');
  final n = konflikte.length;
  final sicher = konflikte.where((k) => k.sicher).length;
  return AssistentAntwort(
    kernsatz: 'Nein — $n ${n == 1 ? 'Planung passt' : 'Planungen passen'} '
        'nicht mehr: ${[
      for (final a in PruefArt.values)
        if (arten[a] case final x?) '$x × ${a.label}',
    ].join(', ')}.',
    ampel: Ampel.warnung,
    tabelle: AntwortTabelle(
      spalten: const [
        'Was',
        'Versand',
        'Artikel',
        'Beleg',
        'Kunde',
        'Verplant',
        'Im Bericht',
      ],
      rechts: const {5, 6},
      zeilen: [
        for (final k in zeilen)
          [
            k.art.label,
            k.neuerWarenausgang == null
                ? Format.tagKurz(k.warenausgang)
                : '${Format.tagKurz(k.warenausgang)} → '
                    '${Format.tagKurz(k.neuerWarenausgang!)}',
            k.artikelnummer,
            k.beleg,
            k.debitor,
            Format.kg(k.geplantKg),
            Format.kg(k.imBerichtKg),
          ],
      ],
    ),
    hinweise: [
      if (mehr != null) mehr,
      if (sicher > 0)
        '$sicher davon ${sicher == 1 ? 'ist' : 'sind'} eindeutig und '
            'lassen sich in der Änderungsansicht gesammelt anpassen.',
    ],
    soGerechnet: soGerechnet,
    aktionen: const [
      AntwortAktion('Änderungen ansehen', 'auftragsbestandAenderungen'),
    ],
  );
}

// ═══════════════════════════════════════════════════════════════════════
// Einen Tag planen
// ═══════════════════════════════════════════════════════════════════════

/// Antwort für einen Tag, an dem nicht gearbeitet wird.
AssistentAntwort antwortKeinArbeitstag(DateTime tag) => AssistentAntwort(
      kernsatz: '${Format.datumLang(tag)} ist kein Arbeitstag.',
      hinweise: const [
        'Der Planungsvorschlag plant Montag bis Freitag — einen Samstag '
            'nur, wenn er im Planungsvorschlag freigegeben ist.',
      ],
    );

/// B1: Was kann ich am [tag] noch produzieren?
///
/// [vorschlag] ist der Planungsvorschlag für genau diesen einen Tag.
/// [nichtUebergeben]: Artikel des Auftragsbestands, bei denen etwas fehlt,
/// das noch nicht an den Planungsvorschlag übergeben ist — sie kennt der
/// Vorschlag nicht.
AssistentAntwort antwortTagNochFrei(
  Planungsvorschlag vorschlag,
  DateTime tag, {
  int nichtUebergeben = 0,
}) {
  final tagText = Format.tagKurz(tag);
  VorschlagTag? t;
  for (final v in vorschlag.tage) {
    if (tagOhneZeit(v.tag) == tagOhneZeit(tag)) t = v;
  }
  final hinweise = <String>[
    if (nichtUebergeben > 0)
      '$nichtUebergeben Artikel im Auftragsbestand '
          '${nichtUebergeben == 1 ? 'hat' : 'haben'} '
          'Fehlmengen, die noch nicht an den Planungsvorschlag übergeben '
          'sind — die fehlen hier. Im Auftragsbestand bündeln und '
          'übergeben.',
  ];
  final soGerechnet = [
    'Der Planungsvorschlag, gerechnet nur für den $tagText: offene '
        'Bedarfe nach Dringlichkeit, Wunschtage aus der Wochenliste zuerst.',
    'Geplant wird an der Bratstraße, dem Engpass — mit Rüsten, '
        'Zwischenreinigung bei Regelwechsel und Endreinigung. Was dort '
        'schon im Board steht, bleibt und belegt die Zeit.',
    'Dauer und Rohware aus den erfassten Produktionen des Artikels, '
        'sonst aus den Leistungsdaten seiner Prozessschritte.',
  ];
  const aktionen = [
    AntwortAktion('Im Planungsvorschlag rechnen', 'planungsvorschlag'),
    AntwortAktion('Zum Planungsboard', 'board'),
  ];
  if (t == null) {
    return AssistentAntwort(
      kernsatz: 'Für den $tagText ließ sich nichts rechnen.',
      hinweise: hinweise,
      soGerechnet: soGerechnet,
      aktionen: aktionen,
    );
  }
  final frei = t.kapazitaetMinuten - t.belegtVorherMinuten;
  final belegtText = 'Im Board belegt: ${Zeit.lang(t.belegtVorherMinuten)} '
      'von ${Zeit.lang(t.kapazitaetMinuten)}.';
  if (t.posten.isEmpty) {
    final grund = frei <= 1
        ? 'die Bratstraße ist schon voll'
        : vorschlag.nichtPlanbar.isEmpty
            ? 'es liegen keine offenen Bedarfe vor'
            : 'keiner der offenen Bedarfe passt in die freien '
                '${Zeit.lang(frei)}';
    return AssistentAntwort(
      kernsatz: 'Am $tagText passt nichts mehr dazu — $grund.',
      ampel: frei <= 1 ? Ampel.warnung : Ampel.neutral,
      hinweise: [belegtText, ...hinweise],
      soGerechnet: soGerechnet,
      aktionen: aktionen,
    );
  }
  final n = t.posten.length;
  final rest = t.kapazitaetMinuten - t.gesamtMinuten;
  return AssistentAntwort(
    kernsatz: 'Am $tagText passen noch $n '
        '${n == 1 ? 'Produktion' : 'Produktionen'} an die Bratstraße — '
        '${Format.kg(t.rohwareKg)} Rohware, ${Zeit.lang(t.neuMinuten)} mit '
        'Rüsten und Reinigung. Danach '
        '${rest > 1 ? 'bleiben ${Zeit.lang(rest)} frei' : 'ist der Tag voll'}.',
    ampel: Ampel.gut,
    tabelle: AntwortTabelle(
      spalten: const [
        'Artikel',
        'Bezeichnung',
        'Menge',
        'Rohware',
        'Dauer',
        'Termin',
        'Warum',
      ],
      rechts: const {2, 3, 4},
      zeilen: [
        for (final p in t.posten)
          [
            p.artikelnummer,
            p.bezeichnung,
            Format.kg(p.mengeKg),
            Format.kg(p.rohwareKg),
            Zeit.kurz(p.gesamtMinuten),
            p.termin == null ? '—' : Format.tagKurz(p.termin!),
            p.begruendung,
          ],
      ],
    ),
    hinweise: [belegtText, ...t.warnungen, ...hinweise],
    soGerechnet: soGerechnet,
    aktionen: aktionen,
  );
}

/// Die Spuren eines Tages, die etwas zu sagen haben: mit Karten oder mit
/// Kapazität.
List<DayLane> _spuren(DayBoard board) => [
      for (final l in board.lanes)
        if (l.tasks.isNotEmpty || l.zusatzMinuten > 0) l,
    ];

/// B2: Wie plane ich den [DayBoard.tag] am besten?
///
/// Je Spur mit mindestens zwei Karten die Reihenfolge nach den Regeln
/// neben der jetzigen — und wo die jetzige eine Reinigung erzwingt.
AssistentAntwort antwortTagPlanen(
  DayBoard board,
  Map<String, ArtikelRegel> regeln,
) {
  final tagText = Format.tagKurz(board.tag);
  ArtikelRegel? regel(BoardTask t) => regeln[t.productId];
  String name(BoardTask t) => t.productName;
  final zeilen = <List<String>>[];
  var umstellen = 0;
  var reinigungen = 0;
  var ungeprueft = 0;
  final spuren = _spuren(board);
  for (final l in spuren) {
    if (l.tasks.length < 2) continue;
    final jetzt = l.tasks;
    final besser = ordneNachRegeln(jetzt, regel, name);
    final hinweise = regelHinweise(jetzt, regel);
    var anders = false;
    for (var i = 0; i < jetzt.length; i++) {
      if (jetzt[i].id != besser[i].id) anders = true;
    }
    if (anders) umstellen++;
    for (var i = 0; i < jetzt.length; i++) {
      final h = hinweise[i];
      if (h?.art == RegelArt.reinigung) reinigungen++;
      if (h?.art == RegelArt.ungeprueft) ungeprueft++;
      zeilen.add([
        i == 0 ? l.spur.anzeigeName : '',
        '${i + 1}',
        '${jetzt[i].artikelnummer} ${jetzt[i].productName}',
        '${besser[i].artikelnummer} ${besser[i].productName}',
        h?.text ?? '',
      ]);
    }
  }
  const soGerechnet = [
    'Die Karten im Board je Anlage, in ihrer jetzigen Reihenfolge.',
    'Die Reihenfolge nach den Regeln wie im Board und im '
        'Planungsvorschlag: erst nach Allergenen (wenige vor vielen), Bio '
        'vor konventionell, gegart vor roh — innerhalb davon die '
        'Temperatur ohne Zickzack.',
    'Ein Hinweis steht an der Karte, vor der nach der jetzigen '
        'Reihenfolge gereinigt werden muss oder die Temperatur wieder '
        'wechselt.',
  ];
  const aktionen = [AntwortAktion('Zum Planungsboard', 'board')];
  if (spuren.isEmpty) {
    return AssistentAntwort(
      kernsatz: 'Am $tagText ist noch nichts geplant.',
      hinweise: const [
        'Was an dem Tag noch passt, beantwortet die Frage „Was kann ich an '
            'einem Tag noch produzieren?".',
      ],
      soGerechnet: soGerechnet,
      aktionen: aktionen,
    );
  }
  if (zeilen.isEmpty) {
    return AssistentAntwort(
      kernsatz: 'Am $tagText steht an keiner Anlage mehr als eine Karte — '
          'es gibt keine Reihenfolge zu planen.',
      ampel: Ampel.gut,
      soGerechnet: soGerechnet,
      aktionen: aktionen,
    );
  }
  final kern = umstellen == 0
      ? 'Am $tagText passt die Reihenfolge an allen Anlagen zu den Regeln.'
      : 'Am $tagText sollte die Reihenfolge an $umstellen '
          '${umstellen == 1 ? 'Anlage' : 'Anlagen'} umgestellt werden'
          '${reinigungen > 0 ? ' — so wie jetzt geplant, muss $reinigungen× '
              'zwischendurch gereinigt werden' : ''}.';
  return AssistentAntwort(
    kernsatz: kern,
    ampel: reinigungen > 0
        ? Ampel.kritisch
        : umstellen > 0
            ? Ampel.warnung
            : Ampel.gut,
    tabelle: AntwortTabelle(
      spalten: const ['Anlage', 'Nr.', 'Jetzt', 'Nach den Regeln', 'Hinweis'],
      rechts: const {1},
      zeilen: zeilen,
    ),
    hinweise: [
      if (ungeprueft > 0)
        'Bei $ungeprueft ${ungeprueft == 1 ? 'Karte sind' : 'Karten sind'} '
            'die Allergene des Artikels nicht gepflegt — dort ist die '
            'Reihenfolge geraten.',
    ],
    soGerechnet: soGerechnet,
    aktionen: aktionen,
  );
}

/// B3: Ist der [DayBoard.tag] überbucht, und wo hakt es?
AssistentAntwort antwortTagAuslastung(
  DayBoard board,
  Map<String, ArtikelRegel> regeln,
) {
  final tagText = Format.tagKurz(board.tag);
  final spuren = _spuren(board);
  const soGerechnet = [
    'Belegt: die Dauer der Karten im Board, dazu Rüst-, Reinigungs- und '
        'sonstige Zeiten — an der Bratstraße auch der Nachlauf des letzten '
        'Artikels, bis verpackt ist.',
    'Kapazität je Anlage aus dem Maschinen-Katalog, je Abteilung aus der '
        'Abteilungskapazität in den Einstellungen.',
    'Ampel wie im Board: überbucht über 100 %, gut gefüllt ab 75 %.',
    'Reinigungen: Stellen, an denen die Reihenfolge gegen die Regeln geht '
        'und dazwischen gereinigt werden muss.',
  ];
  const aktionen = [AntwortAktion('Zum Planungsboard', 'board')];
  if (spuren.isEmpty) {
    return AssistentAntwort(
      kernsatz: 'Am $tagText ist noch nichts geplant.',
      soGerechnet: soGerechnet,
      aktionen: aktionen,
    );
  }
  final ueber = <DayLane>[];
  var reinigungen = 0;
  final zeilen = <List<String>>[];
  for (final l in spuren) {
    if (l.status == CapacityStatus.ueberbucht) ueber.add(l);
    final hinweise =
        regelHinweise(l.tasks, (BoardTask t) => regeln[t.productId]);
    final r = hinweise.where((h) => h?.art == RegelArt.reinigung).length;
    reinigungen += r;
    zeilen.add([
      l.spur.anzeigeName,
      '${l.tasks.length}',
      Zeit.kurz(l.belegtMinuten),
      l.kapazitaetMinuten > 0 ? Zeit.kurz(l.kapazitaetMinuten) : '—',
      l.kapazitaetMinuten > 0
          ? Format.prozent(l.auslastung, nachkomma: 0)
          : '—',
      switch (l.status) {
        CapacityStatus.ueberbucht =>
          'überbucht um ${Zeit.lang(-l.freiMinuten)}',
        CapacityStatus.gut => 'gut gefüllt',
        CapacityStatus.frei => l.kapazitaetMinuten > 0
            ? '${Zeit.lang(l.freiMinuten)} frei'
            : 'ohne Kapazität',
      },
      r == 0 ? '' : '$r× reinigen',
    ]);
  }
  final String kern;
  if (ueber.isEmpty && reinigungen == 0) {
    kern = 'Am $tagText ist keine Anlage überbucht, und die Reihenfolge '
        'passt zu den Regeln.';
  } else {
    kern = 'Am $tagText hakt es: ${[
      if (ueber.isNotEmpty)
        '${ueber.map((l) => l.spur.anzeigeName).join(', ')} '
            '${ueber.length == 1 ? 'ist' : 'sind'} überbucht',
      if (reinigungen > 0)
        'die Reihenfolge erzwingt $reinigungen× eine Reinigung '
            'zwischendurch',
    ].join(', ')}.';
  }
  return AssistentAntwort(
    kernsatz: kern,
    ampel: ueber.isNotEmpty
        ? Ampel.kritisch
        : reinigungen > 0
            ? Ampel.warnung
            : Ampel.gut,
    tabelle: AntwortTabelle(
      spalten: const [
        'Anlage',
        'Karten',
        'Belegt',
        'Kapazität',
        'Auslastung',
        'Lage',
        'Reihenfolge',
      ],
      rechts: const {1, 2, 3, 4},
      zeilen: zeilen,
    ),
    hinweise: [
      if (reinigungen > 0)
        'Wie sich die Reihenfolge besser legen lässt, beantwortet „Wie plane '
            'ich einen Tag am besten?".',
    ],
    soGerechnet: soGerechnet,
    aktionen: aktionen,
  );
}
