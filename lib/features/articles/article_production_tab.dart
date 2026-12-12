part of 'article_detail_screen.dart';

// ---------------------------------------------------------------------------
// Tab 3: Produktionsdaten
// ---------------------------------------------------------------------------

class _ProductionTab extends ConsumerWidget {
  const _ProductionTab({required this.productId});

  final String productId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final histAsync = ref.watch(productionHistoryProvider(productId));
    final einmessung = ref.watch(einmessStandProvider(productId)).valueOrNull;
    final teile = ref.watch(teileAuswertungProvider(productId)).valueOrNull;

    return histAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('Fehler: ${fehlerText(e)}')),
      data: (rows) {
        if (rows.isEmpty) {
          return const Center(
            child: LeerHinweis(
              'Noch keine Produktionsdaten.\n'
              'Oben rechts mit „Produktion erfassen" eintragen — oder eine '
              'Excel-Vorlage mit ausgefülltem Block „HISTORISCHE DATEN" '
              'importieren. Dann stehen hier alle vergangenen Produktionen '
              'samt Ausbeute und kg/h.',
              icon: Icons.insights,
            ),
          );
        }

        // Abschnitte: Die Spalte zeigt das Ende des ersten erfassten, die
        // weiteren stehen unter der Zeile.
        final alle = abschnitteVon(
          ref.watch(productStepsProvider(productId)).valueOrNull ??
              const <ProductStep>[],
        );
        final abschnitte = alle.length > 1 ? alle : const <Abschnitt>[];
        // Je Erfassung ihre Teile — zum Aufklappen in der Liste.
        final teileJeId = {
          for (final p in teile?.produktionen ?? const <ProduktionTeile>[])
            p.eintrag.id: p,
        };
        final ersterTeil = ersterErfassterAbschnitt(abschnitte);

        Future<void> bearbeiten(ProductionHistoryData r) async {
          final geaendert = await ProductionEntryDialog.show(
            context,
            productId,
            existing: r,
          );
          if (geaendert) {
            ref.invalidate(productionHistoryProvider(productId));
          }
        }

        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _KennzahlenCard(
              rows: rows,
              leistungLabel: ersterTeil == null
                  ? 'Ø Leistung roh'
                  : 'Ø Leistung ${teilTitel(abschnitte[ersterTeil - 1])}',
            ),
            const SizedBox(height: 12),
            if (teile != null && !teile.leer) ...[
              TeileBereich(auswertung: teile),
              const SizedBox(height: 12),
            ],
            if (einmessung != null) ...[
              EinmessBereich(
                stand: einmessung,
                productId: productId,
                nachAenderung: (c) =>
                    c.invalidate(einmessStandProvider(productId)),
              ),
              const SizedBox(height: 12),
            ],
            Bereich(
              titel: 'Vergangene Produktionen',
              untertitel: '${rows.length} · neueste zuerst',
              innenAbstand: EdgeInsets.zero,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  // Breit: eine Spalte je Kennzahl. Schmal: zweizeilig.
                  final breit = constraints.maxWidth >= 1060;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (breit) _HistorieKopf(abschnitte: abschnitte),
                      for (var i = 0; i < rows.length; i++)
                        _HistorieZeile(
                          eintrag: rows[i],
                          abschnitte: abschnitte,
                          teile: teileJeId[rows[i].id],
                          breit: breit,
                          letzte: i == rows.length - 1,
                          onTap: () => bearbeiten(rows[i]),
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Kennzahlen der erfassten Produktionen. Ausbeute und Leistung sind der
/// Ø der letzten [kLetzteProduktionen] — genau die Zahlen, mit denen die
/// Planung rechnet.
class _KennzahlenCard extends StatelessWidget {
  const _KennzahlenCard({
    required this.rows,
    this.leistungLabel = 'Ø Leistung roh',
  });

  /// Neueste zuerst (siehe [productionHistoryProvider]).
  final List<ProductionHistoryData> rows;

  /// Bei Teilen: die Leistung ist die des ersten erfassten Teils.
  final String leistungLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final f = AppFarben.von(context);
    double summeRoh = 0;
    double summeFertig = 0;
    double summeFleisch = 0;
    var mitRoh = 0;
    var mitFleisch = 0;
    for (final r in rows) {
      if (r.kgRohware != null) {
        summeRoh += r.kgRohware!;
        mitRoh++;
      }
      if (r.kgFertigware != null) summeFertig += r.kgFertigware!;
      if (r.kgFleischeinwaage != null) {
        summeFleisch += r.kgFleischeinwaage!;
        mitFleisch++;
      }
    }
    final hatMengen = mitRoh > 0;
    // „davon … Fleisch" nur, wenn es bei jeder Produktion erfasst ist —
    // sonst stünde ein Teil gegen das Ganze.
    final fleischUeberall = mitFleisch > 0 && mitFleisch >= mitRoh;

    final ausbeute = ausbeuteAusProduktionen(rows);
    final leistung = leistungAusProduktionen(rows);
    final hinweis = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    // Weiße Fläche wie jeder Bereich der App — vorher eine dunkle Karte mit
    // Farbverlauf, die als einzige aus dem Rahmen fiel.
    return Bereich(
      titel: 'Kennzahlen',
      icon: Icons.insights,
      aktionen: const [
        BegriffInfo(['Ausbeute', 'Garverlust', 'Leistung']),
      ],
      innenAbstand: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Dieselbe Kennzahl wie auf den übrigen Seiten, nur größer:
          // Hier stehen wenige Zahlen allein in ihrem Bereich.
          Wrap(
            spacing: 32,
            runSpacing: 14,
            children: [
              Kennzahl(
                wert: '${rows.length}',
                label: 'Produktionen',
                gross: true,
              ),
              if (ausbeute != null) ...[
                Kennzahl(
                  wert: fmtProzent(ausbeute.faktor),
                  label: 'Ø Ausbeute',
                  gross: true,
                ),
                // Der Verlust in Orange: die Zahl, auf die man schaut.
                Kennzahl(
                  wert: fmtProzent(1 - ausbeute.faktor),
                  label: 'Ø Garverlust',
                  farbe: f.warnung,
                  gross: true,
                ),
              ],
              if (leistung != null)
                Kennzahl(
                  wert: '${fmtKg(leistung.kgProStunde.roundToDouble())} '
                      'kg/h',
                  label: leistungLabel,
                  gross: true,
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Ausbeute und Leistung: Ø der letzten $kLetzteProduktionen '
            'Produktionen — damit rechnet die Planung.',
            style: hinweis,
          ),
          if (hatMengen) ...[
            const SizedBox(height: 2),
            Text(
              [
                'Gesamt: ${fmtKg(summeRoh)} kg Rohware',
                if (fleischUeberall)
                  '(davon ${fmtKg(summeFleisch)} kg Fleisch)',
                '→ ${fmtKg(summeFertig)} kg Fertigware',
              ].join(' '),
              style: hinweis,
            ),
          ],
          if (mitFleisch > 0 && !fleischUeberall) ...[
            const SizedBox(height: 2),
            Text(
              'Fleischeinwaage in $mitFleisch von ${rows.length} '
              'Produktionen erfasst: ${fmtKg(summeFleisch)} kg',
              style: hinweis,
            ),
          ],
        ],
      ),
    );
  }
}

/// Spaltenbreiten der Produktionsliste — für Kopf und Zeilen dieselben.
abstract final class _HistSpalten {
  static const double datum = 96;
  static const double zeit = 72;
  static const double menge = 96;
  static const double anteil = 84;
  static const double dauer = 104;
  static const double leistung = 80;
  static const double luecke = 16;
}

/// Ziffern gleich breit, damit Mengen untereinander stehen.
const List<FontFeature> _histZiffern = [FontFeature.tabularFigures()];

/// Spaltenköpfe der Produktionsliste — dieselben Breiten wie
/// [_HistorieZeile].
class _HistorieKopf extends StatelessWidget {
  const _HistorieKopf({required this.abschnitte});

  /// Die Abschnitte des Artikels — leer ohne Zwischenabschluss.
  final List<Abschnitt> abschnitte;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final stil = TextStyle(
      fontSize: 11.5,
      fontWeight: FontWeight.w600,
      color: theme.colorScheme.onSurfaceVariant,
    );
    Widget rechts(String text, double breite) => SizedBox(
          width: breite,
          child: Text(text, textAlign: TextAlign.right, style: stil),
        );

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: BoxDecoration(
        color: AppFarben.von(context).leiste,
        border: Border(
          bottom: BorderSide(color: theme.colorScheme.outline),
        ),
      ),
      child: Row(
        children: [
          SizedBox(
            width: _HistSpalten.datum,
            child: Text('Datum', style: stil),
          ),
          rechts('Start', _HistSpalten.zeit),
          rechts('Ende Aufl.', _HistSpalten.zeit),
          rechts(_endeKurz(abschnitte), _HistSpalten.zeit),
          rechts('Rohware', _HistSpalten.menge),
          rechts('davon Fleisch', _HistSpalten.menge),
          rechts('Fertigware', _HistSpalten.menge),
          rechts('Garverlust', _HistSpalten.anteil),
          rechts('Dauer', _HistSpalten.dauer),
          rechts('kg/h roh', _HistSpalten.leistung),
          const SizedBox(width: _HistSpalten.luecke),
          Expanded(child: Text('Quelle · Notiz', style: stil)),
        ],
      ),
    );
  }
}

/// Eine vergangene Produktion als Tabellenzeile. Antippen öffnet sie zum
/// Bearbeiten.
class _HistorieZeile extends StatefulWidget {
  const _HistorieZeile({
    required this.eintrag,
    required this.abschnitte,
    required this.breit,
    required this.letzte,
    required this.onTap,
    this.teile,
  });

  final ProductionHistoryData eintrag;

  /// Die Abschnitte des Artikels — leer ohne Zwischenabschluss.
  final List<Abschnitt> abschnitte;

  /// Die Teile dieser Produktion — null ohne Teile.
  final ProduktionTeile? teile;

  /// Breite Tabelle mit allen Spalten — sonst zweizeilig.
  final bool breit;

  /// Letzte Zeile: ohne Linie darunter, die zieht der Bereich.
  final bool letzte;
  final VoidCallback onTap;

  @override
  State<_HistorieZeile> createState() => _HistorieZeileState();
}

class _HistorieZeileState extends State<_HistorieZeile> {
  /// Die Teile aufgeklappt?
  bool _offen = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final grau = theme.colorScheme.onSurfaceVariant;
    final e = widget.eintrag;
    final abschnitte = widget.abschnitte;
    final breit = widget.breit;

    // Garverlust: gespeicherten Anteil bevorzugen, sonst aus Roh/Fertig.
    var verlust = e.verlustAnteil;
    final roh = e.kgRohware;
    final fleisch = e.kgFleischeinwaage;
    final fertig = e.kgFertigware;
    if (verlust == null && roh != null && fertig != null && roh > 0) {
      verlust = 1 - (fertig / roh);
    }

    final start = e.startzeit;
    final ende = e.endzeit;
    final vpk = e.endeVpk;
    // Nur in der schmalen Ansicht unter dem Datum — breit haben die Zeiten
    // eigene Spalten.
    final zeitText = [
      if (start != null && ende != null)
        '$start – $ende'
      else if (start != null)
        start,
      if (vpk != null) '${_endeKurz(abschnitte)} $vpk',
    ].join(' · ');
    final notiz = e.notizen?.trim() ?? '';
    final ausApp = e.quelle == 'app';
    // Mit Abschnitten: die weiteren — oder dass einer noch fehlt.
    final mitFolge = abschnitte.isNotEmpty;
    final teilabgeschlossen = mitFolge &&
        e.quelle != kQuelleNurZeiten &&
        !produktionFertig(e, abschnitte);
    // Mit Teilen: wie viele erfasst sind — antippen klappt sie auf.
    final pt = widget.teile;
    final erfassteTeile = [
      for (final a in abschnitte)
        if (a.erfassen) a,
    ];
    final String? teileText;
    if (!mitFolge || pt == null || e.quelle == kQuelleNurZeiten) {
      teileText = null;
    } else if (pt.fertig) {
      teileText = '${erfassteTeile.length} Teile ✓';
    } else {
      final fehlt = [
        for (final a in erfassteTeile)
          if (pt.teil(a.nummer) == null) a.nummer,
      ];
      teileText = fehlt.isEmpty
          ? '${pt.teile.length}/${erfassteTeile.length} Teile'
          : 'Teil ${fehlt.join(', ')} offen';
    }

    final stil = theme.textTheme.bodyMedium;
    final zahlen = stil?.copyWith(fontFeatures: _histZiffern);

    final datum = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          fmtDatum(e.datum),
          style: zahlen?.copyWith(fontWeight: FontWeight.w600),
        ),
        if (!breit && zeitText.isNotEmpty)
          Text(
            zeitText,
            style: theme.textTheme.bodySmall?.copyWith(color: grau),
          ),
      ],
    );
    final quelle = Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (ausApp)
          const StatusMarke('in App erfasst', art: StatusArt.ok),
        if (teileText != null)
          StatusMarke(
            '$teileText ${_offen ? '▴' : '▾'}',
            key: ValueKey('historie-teile-${e.id}'),
            art: teilabgeschlossen ? StatusArt.info : StatusArt.ok,
            icon: Icons.account_tree_outlined,
            hinweis: teilabgeschlossen
                ? 'Ein Teil fehlt noch — erst mit der Fertigware zählt die '
                    'Ausbeute. Antippen: Teile zeigen.'
                : 'Antippen: die Teile dieser Produktion zeigen.',
            onTap: () => setState(() => _offen = !_offen),
          ),
        if (notiz.isNotEmpty)
          Text(
            notiz,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              fontStyle: FontStyle.italic,
              color: grau,
            ),
          ),
      ],
    );

    // Fehlt eine Menge, steht nur „—" da, nicht „— kg".
    String kg(double? wert) => wert == null ? '—' : '${fmtKg(wert)} kg';

    Widget zelle(String text, double breite) => SizedBox(
          width: breite,
          child: Text(
            text,
            maxLines: 1,
            textAlign: TextAlign.right,
            style: zahlen,
          ),
        );

    final Widget inhalt;
    if (breit) {
      inhalt = Row(
        children: [
          SizedBox(width: _HistSpalten.datum, child: datum),
          zelle(start ?? '—', _HistSpalten.zeit),
          zelle(ende ?? '—', _HistSpalten.zeit),
          zelle(vpk ?? '—', _HistSpalten.zeit),
          zelle(kg(roh), _HistSpalten.menge),
          zelle(kg(fleisch), _HistSpalten.menge),
          zelle(kg(fertig), _HistSpalten.menge),
          zelle(
            verlust == null ? '—' : fmtProzent(verlust),
            _HistSpalten.anteil,
          ),
          zelle(fmtDauer(e.produktionszeitMinuten), _HistSpalten.dauer),
          zelle(fmtKg(e.kgProStundeRoh), _HistSpalten.leistung),
          const SizedBox(width: _HistSpalten.luecke),
          Expanded(child: quelle),
        ],
      );
    } else {
      // Schmal: Datum und Quelle oben, die Zahlen als eine Zeile darunter.
      final teile = <String>[
        [
          kg(roh),
          if (fleisch != null) '(davon ${kg(fleisch)} Fleisch)',
          '→ ${kg(fertig)}',
        ].join(' '),
        if (verlust != null) '${fmtProzent(verlust)} Verlust',
        if (e.produktionszeitMinuten != null)
          fmtDauer(e.produktionszeitMinuten),
        if (e.kgProStundeRoh != null) '${fmtKg(e.kgProStundeRoh)} kg/h roh',
      ];
      inhalt = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              datum,
              const SizedBox(width: 12),
              Expanded(child: quelle),
            ],
          ),
          const SizedBox(height: 4),
          Text(teile.join(' · '), style: zahlen),
        ],
      );
    }

    // Material statt Farbe am Container: Die Hover- und Tipp-Welle malt auf
    // das nächste Material.
    return Material(
      color: Colors.transparent,
      child: Container(
        decoration: BoxDecoration(
          border: widget.letzte
              ? null
              : Border(
                  bottom: BorderSide(color: theme.colorScheme.outlineVariant),
                ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            InkWell(
              onTap: widget.onTap,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: inhalt,
              ),
            ),
            if (_offen && pt != null)
              TeileDerProduktion(produktion: pt, abschnitte: abschnitte),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Leistungsdaten-Dialog: Referenzleistung je Abteilung erfassen
// ---------------------------------------------------------------------------

/// Geführte Maske: fragt für jede Abteilung des Prozesses die
/// Referenzleistung ab — „Menge X kg in Zeit Y". Daraus zeigt sie live die
/// Kennzahl kg/h und schreibt die Werte beim Speichern über den
/// [ProzesskettenService] an den ersten Schritt jeder Abteilungsgruppe.
/// Damit skaliert die App die Dauer jeder Planmenge
/// (Dauer = Zeit × Planmenge ÷ Referenzmenge). Bleibt eine Abteilung
/// leer, rechnet sie mit den erfassten Produktionen.
///
/// Bewusst **personenunabhängig**: Wie viele Leute an einer Anlage stehen,
/// hängt am einzelnen Schritt (`basisMitarbeiter`) und wird dort im
/// Step-Editor gepflegt. Die Abteilungszahl ist die Summe über ihre
/// Schritte und wird nur angezeigt, nie hier geschrieben.
class _LeistungsdatenDialog extends ConsumerStatefulWidget {
  const _LeistungsdatenDialog({required this.eintraege});

  /// Je Station: ihre Nummer in der Prozesskette, die Abteilung, der erste
  /// Schritt (dort landen die Referenzwerte) und alle Schritte der Station
  /// (für die geltenden Werte und die Personensumme in der Anzeige).
  ///
  /// Bei Artikeln mit Zwischenabschluss je Abschnitt einer Station eine
  /// Zeile: [abschnitt] ist ihr Abschnitt, [ersterImAbschnitt] sagt, ob
  /// dort der Abschnitt gemessen wird, [ersterErfasster] ist die Nummer
  /// des ersten erfassten Abschnitts.
  final List<
      ({
        int nummer,
        Abteilung abteilung,
        ProductStep erster,
        List<ProductStep> schritte,
        Abschnitt? abschnitt,
        bool ersterImAbschnitt,
        int? ersterErfasster,
      })> eintraege;

  @override
  ConsumerState<_LeistungsdatenDialog> createState() =>
      _LeistungsdatenDialogState();
}

class _LeistungsdatenDialogState
    extends ConsumerState<_LeistungsdatenDialog> {
  late final List<TextEditingController> _menge;

  /// Dauer je Abteilung in MINUTEN (aus der Stunden/Minuten-Eingabe).
  late List<double?> _zeitMin;

  /// Stand beim Öffnen — unveränderte Zeilen werden nicht geschrieben,
  /// und eine geleerte Zeile erkennt man nur im Vergleich.
  late final List<Leistungsdaten?> _vorher;
  late final List<String> _mengeVorher;

  /// Was die erfassten Produktionen sagen: die Grundlage, wenn für eine
  /// Abteilung nichts hinterlegt ist.
  HistorienLeistung? _historie;

  /// Je weiterem erfassten Abschnitt der Ø seiner Messung.
  final Map<int, HistorienLeistung?> _abschnittHistorie = {};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _vorher = [
      for (final e in widget.eintraege) leistungsdatenVon(e.schritte),
    ];
    _mengeVorher = [
      for (final l in _vorher) l == null ? '' : l.mengeKg.round().toString(),
    ];
    _menge = [for (final t in _mengeVorher) TextEditingController(text: t)];
    _zeitMin = [for (final l in _vorher) l?.minuten];
    _ladeHistorie();
  }

  Future<void> _ladeHistorie() async {
    if (widget.eintraege.isEmpty) return;
    final db = ref.read(databaseProvider);
    final productId = widget.eintraege.first.erster.productId;
    final h = await historienLeistung(db, productId);
    final weitere = <int, HistorienLeistung?>{};
    for (final e in widget.eintraege) {
      final a = e.abschnitt;
      if (a == null || !e.ersterImAbschnitt || !a.erfassen) continue;
      if (a.nummer == e.ersterErfasster) continue;
      weitere[a.nummer] = await abschnittLeistung(db, productId, a.nummer);
    }
    if (mounted) {
      setState(() {
        _historie = h;
        _abschnittHistorie.addAll(weitere);
      });
    }
  }

  @override
  void dispose() {
    for (final c in _menge) {
      c.dispose();
    }
    super.dispose();
  }

  /// Personen der Abteilung = Summe über ihre Schritte. Reine Anzeige;
  /// gepflegt wird die Zahl je Schritt im Step-Editor.
  int _personenSumme(int i) => widget.eintraege[i].schritte
      .fold<int>(0, (sum, s) => sum + s.basisMitarbeiter);

  String _kgProStunde(int i) {
    final kg = Format.lies(_menge[i].text);
    final min = _zeitMin[i];
    if (kg == null || kg <= 0 || min == null || min <= 0) return '—';
    final kgh = kg / (min / 60);
    return '${Format.zahl(kgh)} kg/h';
  }

  /// „3 · Bratstraße · Abschnitt 2" — mit der Nummer der Station, so
  /// passt die Zeile zur Kette, auch wenn eine Abteilung zweimal darin
  /// vorkommt.
  String _titel(int i) {
    final e = widget.eintraege[i];
    final a = e.abschnitt;
    return [
      '${e.nummer}',
      e.abteilung.anzeigeName,
      if (a != null)
        'Teil ${a.nummer}'
            '${a.name == null ? '' : ' (${a.name})'}'
            '${a.erfassen ? '' : ' · nach Leistungsdaten'}',
    ].join(' · ');
  }

  bool _istLeer(int i) => _menge[i].text.trim().isEmpty && _zeitMin[i] == null;

  /// Womit die Abteilung rechnet, solange ihre Zeile leer ist — und für
  /// die Bratstraße, ob hinterlegte Werte überhaupt zählen.
  String? _grundlage(int i) {
    final e = widget.eintraege[i];
    final a = e.abschnitt;
    // Abschnitte: Gemessen wird nur in erfassten — und nur dort, wo der
    // Abschnitt beginnt.
    if (a != null && a.nummer != e.ersterErfasster) {
      final ah = _abschnittHistorie[a.nummer];
      if (a.erfassen && e.ersterImAbschnitt && ah != null) {
        return 'Rechnet mit ${ah.herkunft} von Teil ${a.nummer}: '
            '${ah.kennzahlen}. Hinterlegte Werte gelten hier nur ohne '
            'erfassten Teil.';
      }
      if (!_istLeer(i)) return null;
      return a.erfassen
          ? 'Leer: die Dauer ist ein Platzhalter, bis Teil '
              '${a.nummer} erfasst ist.'
          : 'Teil ${a.nummer} nach Leistungsdaten: rechnet nur mit '
              'Leistungsdaten — leer ist die Dauer ein Platzhalter.';
    }
    final h = _historie;
    final bratstrasse =
        widget.eintraege[i].abteilung == Abteilung.bratstrasse;
    if (bratstrasse && h != null) {
      return 'Rechnet mit ${h.herkunft}: ${h.kennzahlen}. Hinterlegte '
          'Werte gelten hier nur ohne erfasste Produktionen.';
    }
    if (!_istLeer(i)) return null;
    if (h != null) return 'Leer: rechnet mit ${h.herkunft}: ${h.kennzahlen}';
    return 'Leer: noch keine Produktion mit Zeit erfasst — die Dauer ist '
        'dann ein Platzhalter.';
  }

  /// Geändert, aber weder vollständig noch ganz geleert — so lässt sich
  /// nichts speichern.
  bool _halbAusgefuellt(int i) {
    final text = _menge[i].text.trim();
    final min = _zeitMin[i];
    if (text == _mengeVorher[i] && min == _vorher[i]?.minuten) return false;
    final kg = double.tryParse(text.replaceAll(',', '.'));
    final vollstaendig = kg != null && kg > 0 && min != null && min > 0;
    return !vollstaendig && !_istLeer(i);
  }

  Future<void> _speichern() async {
    // Eine halb geleerte Zeile nicht stillschweigend verwerfen.
    for (var i = 0; i < widget.eintraege.length; i++) {
      if (!_halbAusgefuellt(i)) continue;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${widget.eintraege[i].abteilung.anzeigeName}: Menge und Zeit '
            'eintragen — oder beide Felder leeren, dann rechnet die '
            'Abteilung mit den erfassten Produktionen.',
          ),
        ),
      );
      return;
    }

    setState(() => _busy = true);
    final db = ref.read(databaseProvider);
    var geaendert = 0;
    try {
      for (var i = 0; i < widget.eintraege.length; i++) {
        final e = widget.eintraege[i];
        final vorher = _vorher[i];
        final text = _menge[i].text.trim();
        final kg = double.tryParse(text.replaceAll(',', '.'));
        final min = _zeitMin[i];
        if (text == _mengeVorher[i] && min == vorher?.minuten) continue;

        if (kg != null && kg > 0 && min != null && min > 0) {
          // Landet am ersten Schritt der Abteilung; ältere Werte an
          // anderen Schritten verschwinden — danach gibt es eine Stelle.
          await ProzesskettenService.setzeLeistungsdaten(
            db,
            productId: e.erster.productId,
            stepId: e.erster.id,
            mengeKg: kg,
            minuten: min,
          );
          geaendert++;
        } else if (_istLeer(i) && vorher != null) {
          // Beide Felder geleert: Die Abteilung rechnet wieder mit den
          // erfassten Produktionen.
          await ProzesskettenService.entferneLeistungsdaten(
            db,
            productId: e.erster.productId,
            stepId: e.erster.id,
          );
          geaendert++;
        }
        // Halb ausgefüllte Zeilen bleiben, wie sie waren.
      }
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Speichern fehlgeschlagen: ${fehlerText(e)}')),
        );
      }
      return;
    }

    if (geaendert > 0) {
      ref.read(autoBackupTriggerProvider).fireDebounced(
            reason: 'Leistungsdaten erfasst',
          );
    }
    if (mounted) Navigator.of(context).pop(geaendert > 0);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final grau = theme.colorScheme.onSurfaceVariant;
    final linie = theme.colorScheme.outlineVariant;
    final anzahl = widget.eintraege.length;
    return AlertDialog(
      title: Text(
        anzahl == 1
            ? 'Leistungsdaten · ${widget.eintraege.first.abteilung.anzeigeName}'
            : 'Leistungsdaten je Abteilung',
      ),
      content: SizedBox(
        // Breit genug für Menge + Std./Min. + die Kennzahlen rechts.
        // Bei 560 lief der Minutenwert in seine eigene Beschriftung.
        width: 720,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const HinweisBox(
                'Welche Menge schafft die Abteilung bei diesem Artikel in '
                'welcher Zeit? Daraus rechnet die App die Dauer jeder '
                'Planmenge hoch. Bleibt eine Abteilung leer, rechnet sie mit '
                'dem Ø der letzten $kLetzteProduktionen erfassten '
                'Produktionen. Die Personen je Anlage pflegst du im '
                'jeweiligen Schritt.',
              ),
              const SizedBox(height: 4),
              for (var i = 0; i < anzahl; i++)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  decoration: BoxDecoration(
                    border: i == anzahl - 1
                        ? null
                        : Border(bottom: BorderSide(color: linie)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          AbteilungsMarke(
                            abteilung: widget.eintraege[i].abteilung,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            // Mit der Nummer der Station — so passt die
                            // Zeile zur Kette, auch wenn eine Abteilung
                            // zweimal darin vorkommt.
                            child: Text(
                              _titel(i),
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                          Text(
                            '${_personenSumme(i)} Pers.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: grau,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            _kgProStunde(i),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: theme.colorScheme.primary,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller: _menge[i],
                              decoration: const InputDecoration(
                                labelText: 'Menge',
                                suffixText: 'kg',
                              ),
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              onChanged: (_) => setState(() {}),
                            ),
                          ),
                          const SizedBox(width: 8),
                          // Getrennte Stunden-/Minutenfelder: „0:08" war als
                          // Freitext fehleranfällig und ließ offen, ob 8
                          // Minuten oder 8 Stunden gemeint sind.
                          //
                          // Nicht kompakt: Die schmalen Felder (66pt) sind
                          // zu eng, sobald Wert und Einheit zusammen darin
                          // stehen.
                          ZeitEingabe(
                            kompakt: false,
                            minuten: _zeitMin[i],
                            onChanged: (m) => setState(() => _zeitMin[i] = m),
                          ),
                        ],
                      ),
                      if (_grundlage(i) case final text?) ...[
                        const SizedBox(height: 6),
                        Text(
                          text,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: grau,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          onPressed: _busy ? null : _speichern,
          child: Text(_busy ? 'Speichern …' : 'Speichern'),
        ),
      ],
    );
  }
}

/// Kurz für die Spalte „Ende …": ohne Abschnitte „Ende VPK", sonst das
/// Ende des ersten erfassten Abschnitts.
String _endeKurz(List<Abschnitt> abschnitte) {
  final erster = ersterErfassterAbschnitt(abschnitte);
  if (erster == null || erster == letzterErfassterAbschnitt(abschnitte)) {
    return 'Ende VPK';
  }
  return 'Ende Teil $erster';
}
