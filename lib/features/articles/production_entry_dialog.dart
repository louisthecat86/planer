import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/linien_ende.dart';
import '../../core/database/database.dart';
import '../../core/providers/database_provider.dart';
import '../../core/services/auto_backup_trigger.dart';
import '../../core/services/loeschen_mit_rueckweg.dart';
import '../../core/services/produktion_erfassen_service.dart';
import '../../core/theme/app_stil.dart';
import '../../core/ui/bausteine.dart';
import '../../core/ui/rueckgaengig.dart';
import '../../core/utils/fehler_text.dart';
import '../../core/utils/format.dart';
import '../../core/utils/sheet_utils.dart';
import '../../core/utils/zeit.dart';
import 'article_detail_providers.dart'
    show productStepsProvider, productionHistoryProvider;

/// Das EINE Formular, mit dem Produktionen erfasst werden — aus dem
/// Artikel heraus genauso wie aus der Produktionserfassung der Woche.
///
/// Ohne [existing] entsteht eine neue Zeile in `production_history`
/// (`quelle = 'app'`); mit [existing] wird die bestehende Zeile geändert
/// oder gelöscht. Verlust, Produktionszeit und kg/h rechnet
/// [ProduktionErfassenService] — identisch zur Excel-Vorlage und auch über
/// Mitternacht richtig.
///
/// Rohware ist alles, was hineinkommt; die Fleischeinwaage daneben, wie
/// viel davon Fleisch war — freiwillig, für jeden Artikel.
///
/// Aus diesen Zeilen stammen Ausbeute und Leistung der Planung (Ø der
/// letzten zehn Produktionen).
///
/// Hat der Artikel einen Zwischenabschluss in der Prozesskette, steht der
/// Folgeschritt als eigener Teil darunter — mit eigenem Tag, eigenen
/// Zeiten und der Fertigware. Er kann leer bleiben und später ergänzt
/// werden; bis dahin ist die Produktion teilabgeschlossen.
class ProductionEntryDialog extends ConsumerStatefulWidget {
  const ProductionEntryDialog({
    super.key,
    required this.productId,
    this.existing,
    this.vorschlagRohKg,
    this.vorschlagFleischKg,
    this.vorschlagDatum,
    this.vorschlagStart,
  });

  final String productId;
  final ProductionHistoryData? existing;

  /// Vorbelegung für eine neue Produktion, etwa aus dem Wochenplan.
  final double? vorschlagRohKg;
  final double? vorschlagFleischKg;
  final DateTime? vorschlagDatum;
  final String? vorschlagStart;

  /// Öffnet das Formular. Gibt `true` zurück, wenn gespeichert oder
  /// gelöscht wurde.
  static Future<bool> show(
    BuildContext context,
    String productId, {
    ProductionHistoryData? existing,
    double? vorschlagRohKg,
    double? vorschlagFleischKg,
    DateTime? vorschlagDatum,
    String? vorschlagStart,
  }) async {
    final result = await showSheetOhneAnimation<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (_) => UncontrolledProviderScope(
        container: ProviderScope.containerOf(context),
        child: ProductionEntryDialog(
          productId: productId,
          existing: existing,
          vorschlagRohKg: vorschlagRohKg,
          vorschlagFleischKg: vorschlagFleischKg,
          vorschlagDatum: vorschlagDatum,
          vorschlagStart: vorschlagStart,
        ),
      ),
    );
    return result ?? false;
  }

  @override
  ConsumerState<ProductionEntryDialog> createState() =>
      _ProductionEntryDialogState();
}

class _ProductionEntryDialogState
    extends ConsumerState<ProductionEntryDialog> {
  late DateTime _datum;
  final _rohController = TextEditingController();
  final _fleischController = TextEditingController();
  final _fertigController = TextEditingController();
  final _startController = TextEditingController();
  final _endController = TextEditingController();
  final _vpkController = TextEditingController();
  final _notizenController = TextEditingController();
  // Folgeschritt
  DateTime? _folgeDatum;
  final _folgeStartController = TextEditingController();
  final _folgeEndController = TextEditingController();
  final _folgeVpkController = TextEditingController();

  bool _saving = false;

  bool get _istBearbeitung => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e != null) {
      _datum = DateTime(e.datum.year, e.datum.month, e.datum.day);
      _rohController.text = _kgText(e.kgRohware);
      _fleischController.text = _kgText(e.kgFleischeinwaage);
      _fertigController.text = _kgText(e.kgFertigware);
      _startController.text = e.startzeit ?? '';
      _endController.text = e.endzeit ?? '';
      _vpkController.text = e.endeVpk ?? '';
      _notizenController.text = e.notizen ?? '';
      _folgeDatum = e.folgeDatum;
      _folgeStartController.text = e.folgeStartzeit ?? '';
      _folgeEndController.text = e.folgeEndzeit ?? '';
      _folgeVpkController.text = e.folgeEndeVpk ?? '';
    } else {
      final d = widget.vorschlagDatum ?? DateTime.now();
      _datum = DateTime(d.year, d.month, d.day);
      final roh = widget.vorschlagRohKg;
      if (roh != null && roh > 0) _rohController.text = roh.round().toString();
      final fleisch = widget.vorschlagFleischKg;
      if (fleisch != null && fleisch > 0) {
        _fleischController.text = fleisch.round().toString();
      }
      _startController.text = widget.vorschlagStart ?? '';
    }
  }

  @override
  void dispose() {
    _rohController.dispose();
    _fleischController.dispose();
    _fertigController.dispose();
    _startController.dispose();
    _endController.dispose();
    _vpkController.dispose();
    _notizenController.dispose();
    _folgeStartController.dispose();
    _folgeEndController.dispose();
    _folgeVpkController.dispose();
    super.dispose();
  }

  // ── Parsing-Helfer ────────────────────────────────────────────────────

  static double? _num(String s) => Format.lies(s);

  static String _kgText(double? v) =>
      v == null ? '' : Format.eingabe(v, nachkomma: 3);

  double? get _roh => _num(_rohController.text);
  double? get _fleisch => _num(_fleischController.text);
  double? get _fertig => _num(_fertigController.text);

  /// Live gerechnet — mit derselben Rechnung, mit der gespeichert wird.
  ProduktionsKennzahlen get _kennzahlen => ProduktionErfassenService.kennzahlen(
        kgRohware: _roh,
        kgFertigware: _fertig,
        startzeit: _startController.text,
        endzeit: _endController.text,
      );

  // ── Formatierung ──────────────────────────────────────────────────────

  static String _pad(int n) => n.toString().padLeft(2, '0');

  static String _tagText(DateTime d) =>
      '${_pad(d.day)}.${_pad(d.month)}.${d.year}';

  String get _datumLabel => _tagText(_datum);

  /// Ist am Folgeschritt etwas eingetragen?
  bool get _folgeBegonnen =>
      _folgeStartController.text.trim().isNotEmpty ||
      _folgeEndController.text.trim().isNotEmpty ||
      _folgeVpkController.text.trim().isNotEmpty;

  /// Dauer des Folgeschritts von Start bis Ende Auflegen.
  double? get _folgeMinuten => ProduktionErfassenService.produktionszeitMinuten(
        _folgeStartController.text,
        _folgeEndController.text,
      );

  static String _fmtKg(double v) =>
      Format.zahl(v, nachkomma: v == v.roundToDouble() ? 0 : 1);

  // ── Aktionen ──────────────────────────────────────────────────────────

  Future<void> _datumWaehlen() async {
    // Produktionen liegen in der Vergangenheit; morgen ist das Äußerste.
    // Ein bestehender Eintrag außerhalb dieser Spanne bleibt wählbar.
    final morgen = DateTime.now().add(const Duration(days: 1));
    final frueheste = DateTime(2020);
    final picked = await showDatePicker(
      context: context,
      initialDate: _datum,
      firstDate: _datum.isBefore(frueheste) ? _datum : frueheste,
      lastDate: _datum.isAfter(morgen) ? _datum : morgen,
    );
    if (picked != null) {
      setState(() => _datum = DateTime(picked.year, picked.month, picked.day));
    }
  }

  Future<void> _folgeDatumWaehlen() async {
    final morgen = DateTime.now().add(const Duration(days: 1));
    final start = _folgeDatum ?? _datum;
    final frueheste = DateTime(2020);
    final picked = await showDatePicker(
      context: context,
      initialDate: start,
      firstDate: start.isBefore(frueheste) ? start : frueheste,
      lastDate: start.isAfter(morgen) ? start : morgen,
    );
    if (picked != null) {
      setState(
        () => _folgeDatum = DateTime(picked.year, picked.month, picked.day),
      );
    }
  }

  Future<void> _speichern() async {
    final roh = _roh;
    if (roh == null || roh <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Bitte mindestens die Rohware-Menge (kg) eingeben.'),
        ),
      );
      return;
    }
    final fleisch = _fleisch;
    // Die Rohware zählt alles mit, was hineinkommt — Fleisch ist ein Teil
    // davon.
    if (fleisch != null && fleisch > roh) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Die Fleischeinwaage ist ein Teil der Rohware — sie kann nicht '
            'größer sein.',
          ),
        ),
      );
      return;
    }
    final fertig = _fertig;
    final zwischen = hatZwischenabschluss(
      ref.read(productStepsProvider(widget.productId)).valueOrNull ??
          const <ProductStep>[],
    );
    // Der Folgeschritt zählt, sobald etwas an ihm steht — die Fertigware
    // gehört dazu. Ohne Tag gilt der Tag der Produktion.
    final mitFolge = zwischen &&
        (_folgeBegonnen || (fertig != null && fertig > 0) || _folgeDatum != null);

    setState(() => _saving = true);
    try {
      await ProduktionErfassenService.speichere(
        db: ref.read(databaseProvider),
        productId: widget.productId,
        datum: _datum,
        kgRohware: roh,
        kgFleischeinwaage: fleisch,
        kgFertigware: (fertig != null && fertig > 0) ? fertig : null,
        startzeit: _startController.text,
        endzeit: _endController.text,
        endeVpk: _vpkController.text,
        notizen: _notizenController.text,
        vorhandeneId: widget.existing?.id,
        folge: !zwischen
            ? null
            : FolgeErfassung(
                datum: mitFolge ? (_folgeDatum ?? _datum) : null,
                startzeit: _folgeStartController.text,
                endzeit: _folgeEndController.text,
                endeVpk: _folgeVpkController.text,
              ),
      );

      ref
          .read(autoBackupTriggerProvider)
          .fireDebounced(reason: 'Produktion erfasst/bearbeitet');

      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Fehler: ${fehlerText(e)}'),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Löscht ohne Rückfrage — die Produktion wird nur als gelöscht
  /// markiert, und unten steht für ein paar Sekunden „Rückgängig".
  Future<void> _loeschen() async {
    // Vorher holen: Dieses Fenster ist zu, wenn das Rückgängig kommt.
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final db = container.read(databaseProvider);
    final id = widget.existing!.id;
    final artikel = widget.productId;

    setState(() => _saving = true);
    try {
      await LoeschenMitRueckweg.produktion(db, id);
      container
          .read(autoBackupTriggerProvider)
          .fireDebounced(reason: 'Produktion gelöscht');
      if (mounted) Navigator.of(context).pop(true);
      geloeschtMelden(
        messenger,
        text: 'Erfasste Produktion gelöscht.',
        zurueck: () async {
          await LoeschenMitRueckweg.produktionZurueck(db, id);
          container
              .read(autoBackupTriggerProvider)
              .fireDebounced(reason: 'Produktion wiederhergestellt');
          container.invalidate(productionHistoryProvider(artikel));
        },
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Fehler: ${fehlerText(e)}'),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
        setState(() => _saving = false);
      }
    }
  }

  // ── UI ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final k = _kennzahlen;
    final fertig = _fertig;
    // Wie der Artikel erfasst wird: mit Zwischenabschluss in zwei
    // Abschnitten — die Fertigware gehört dann zum Folgeschritt.
    final schritte =
        ref.watch(productStepsProvider(widget.productId)).valueOrNull ??
            const <ProductStep>[];
    final linienEnde = LinienEnde.von(schritte);
    final zwischen = linienEnde == LinienEnde.abschnitt1;
    final folgeMinuten = _folgeMinuten;
    final fertigFeld = TextField(
      key: const ValueKey('erfassung-fertig'),
      controller: _fertigController,
      decoration: const InputDecoration(labelText: 'Fertigware (kg)'),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
      ],
      onChanged: (_) => setState(() {}),
    );

    return DraggableScrollableSheet(
      initialChildSize: 0.85,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      expand: false,
      builder: (context, scrollController) {
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(context).viewInsets.bottom,
          ),
          child: ListView(
            controller: scrollController,
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
            children: [
              // Kopf wie bei jedem Dialog der App: Titel in Blau, rechts
              // ein Kreuz. Der graue Anfasser oben stammte aus der Zeit,
              // als das Fenster ein Bottom-Sheet war.
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _istBearbeitung
                          ? 'Produktion bearbeiten'
                          : 'Produktion erfassen',
                      style: theme.dialogTheme.titleTextStyle ??
                          theme.textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 20),
                    tooltip: 'Schließen ohne Speichern',
                    onPressed: _saving
                        ? null
                        : () => Navigator.of(context).pop(false),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                'Aus den erfassten Produktionen rechnet die Planung Ausbeute '
                'und Leistung (Ø der letzten zehn). Die Werte lassen sich in '
                'die Excel zurückschreiben.',
                style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
              ),
              const SizedBox(height: 16),

              // Datum
              InkWell(
                onTap: _datumWaehlen,
                borderRadius: AppMasse.ecken,
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Datum',
                    prefixIcon: Icon(Icons.event),
                  ),
                  child: Text(_datumLabel),
                ),
              ),
              const SizedBox(height: 14),

              // Roh, davon Fleisch, Fertig
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _rohController,
                      decoration: const InputDecoration(
                        labelText: 'Rohware (kg)',
                      ),
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
                      ],
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      key: const ValueKey('erfassung-fleisch'),
                      controller: _fleischController,
                      decoration: const InputDecoration(
                        labelText: 'Fleischeinwaage (kg)',
                      ),
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
                      ],
                    ),
                  ),
                  if (!zwischen) ...[
                    const SizedBox(width: 12),
                    Expanded(child: fertigFeld),
                  ],
                ],
              ),
              const SizedBox(height: 14),

              // Start, Ende Auflegen, Ende Verpackung
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _startController,
                      decoration: const InputDecoration(
                        labelText: 'Startzeit',
                        hintText: '06:35',
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _endController,
                      decoration: const InputDecoration(
                        labelText: 'Ende Auflegen',
                        hintText: '09:15',
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _vpkController,
                      decoration: InputDecoration(
                        labelText: linienEnde.bezeichnung,
                        hintText: '09:50',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Leistung und Produktionszeit zählen von Start bis Ende '
                'Auflegen; ${linienEnde.bezeichnung} zählt für den '
                'Nachlauf.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
              const SizedBox(height: 14),

              // Folgeschritt — nach dem Zwischenabschluss der Kette.
              if (zwischen) ...[
                Row(
                  children: [
                    Icon(
                      Icons.subdirectory_arrow_right,
                      size: 18,
                      color: colors.primary,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Folgeschritt',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'nach dem Zwischenabschluss — darf leer bleiben und '
                        'später ergänzt werden',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        key: const ValueKey('folge-datum'),
                        onTap: _folgeDatumWaehlen,
                        borderRadius: AppMasse.ecken,
                        child: InputDecorator(
                          decoration: const InputDecoration(
                            labelText: 'Tag',
                            prefixIcon: Icon(Icons.event),
                          ),
                          child: Text(
                            _tagText(_folgeDatum ?? _datum),
                            style: _folgeDatum == null
                                ? TextStyle(color: colors.onSurfaceVariant)
                                : null,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: fertigFeld),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey('folge-start'),
                        controller: _folgeStartController,
                        decoration: const InputDecoration(
                          labelText: 'Start Auflegen',
                          hintText: '07:00',
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        key: const ValueKey('folge-ende'),
                        controller: _folgeEndController,
                        decoration: const InputDecoration(
                          labelText: 'Ende Auflegen',
                          hintText: '08:30',
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        key: const ValueKey('folge-vpk'),
                        controller: _folgeVpkController,
                        decoration: const InputDecoration(
                          labelText: 'Ende VPK',
                          hintText: '09:10',
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                  ],
                ),
                if (folgeMinuten != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Folgeschritt: ${Zeit.lang(folgeMinuten)} von Start bis '
                    'Ende Auflegen.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
                const SizedBox(height: 14),
              ],

              // Notizen
              TextField(
                controller: _notizenController,
                decoration: const InputDecoration(
                  labelText: 'Notizen (optional)',
                ),
                maxLines: 2,
              ),
              const SizedBox(height: 16),

              // Live-Vorschau der berechneten Werte
              _Vorschau(kennzahlen: k),
              if (fertig == null || fertig <= 0) ...[
                const SizedBox(height: 8),
                if (zwischen)
                  const HinweisBox(
                    'Ohne Folgeschritt ist die Produktion teilabgeschlossen. '
                    'Sie steht dann unter „Folgeschritt offen" in der '
                    'Produktionserfassung — erst mit der Fertigware zählt '
                    'die Ausbeute.',
                    art: StatusArt.info,
                  )
                else
                  const HinweisBox(
                    'Ohne Fertigware zählt diese Produktion nicht für die '
                    'Ausbeute, ohne Start und Ende Auflegen nicht für die '
                    'Leistung.',
                    art: StatusArt.warnung,
                  ),
              ],
              const SizedBox(height: 20),

              // Knöpfe unten wie in jedem Dialog der App: rechts Abbrechen
              // und Speichern, links das Löschen — abgesetzt, damit man es
              // nicht aus Versehen trifft.
              Row(
                children: [
                  if (_istBearbeitung)
                    TextButton.icon(
                      onPressed: _saving ? null : _loeschen,
                      style: TextButton.styleFrom(
                        foregroundColor: colors.error,
                      ),
                      icon: const Icon(Icons.delete_outline, size: 18),
                      label: const Text('Löschen'),
                    ),
                  const Spacer(),
                  TextButton(
                    onPressed: _saving
                        ? null
                        : () => Navigator.of(context).pop(false),
                    child: const Text('Abbrechen'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: _saving ? null : _speichern,
                    // Ohne feste Farbe: Der gesperrte Knopf ist hellgrau,
                    // ein weißer Kreisel war darauf unsichtbar.
                    icon: _saving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.save, size: 18),
                    label: Text(
                      _saving
                          ? 'Speichern …'
                          : (_istBearbeitung
                              ? 'Änderungen speichern'
                              : 'Produktion speichern'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Zeigt die live berechneten Kennzahlen (Verlust, Dauer, kg/h).
///
/// Eine ruhige graue Fläche wie die Leisten der App: Hier steht, was die
/// App ausrechnet — keine Bewertung. Vorher war sie grün, und Grün heißt
/// in der App „erledigt".
class _Vorschau extends StatelessWidget {
  const _Vorschau({required this.kennzahlen});

  final ProduktionsKennzahlen kennzahlen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final k = kennzahlen;
    final eintraege = <({String label, String wert})>[
      if (k.verlustAnteil != null)
        (
          label: 'Verlust',
          wert: Format.prozent(k.verlustAnteil!),
        ),
      if (k.produktionszeitMinuten != null)
        (label: 'Dauer', wert: Zeit.lang(k.produktionszeitMinuten)),
      if (k.kgProStundeRoh != null)
        (
          label: 'kg/h roh',
          wert: _ProductionEntryDialogState._fmtKg(k.kgProStundeRoh!),
        ),
      if (k.kgProStundeGegart != null)
        (
          label: 'kg/h gegart',
          wert: _ProductionEntryDialogState._fmtKg(k.kgProStundeGegart!),
        ),
    ];

    if (eintraege.isEmpty) {
      return const HinweisBox(
        'Verlust und kg/h erscheinen hier automatisch, sobald Roh-, '
        'Fertigmenge und Zeiten ausgefüllt sind.',
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      decoration: BoxDecoration(
        color: AppFarben.von(context).leiste,
        borderRadius: AppMasse.ecken,
        border: Border.all(color: theme.colorScheme.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Berechnet',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 24,
            runSpacing: 10,
            children: [
              for (final e in eintraege)
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      e.wert,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: theme.colorScheme.onSurface,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      e.label,
                      style: TextStyle(
                        fontSize: 11,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }
}
