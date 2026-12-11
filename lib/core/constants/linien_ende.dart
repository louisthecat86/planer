import '../database/database.dart';

/// Wo die Linie nach dem Auflegen endet — das dritte Zeitfeld der
/// Erfassung. Gemessen wird immer dasselbe: wie lange die Linie nach dem
/// Ende des Auflegens noch belegt ist (Nachlauf). Nur der Name passt sich
/// dem Artikel an.
enum LinienEnde {
  /// Das Letzte ist verpackt.
  vpk('vpk', 'Ende VPK', 'VPK', 'Wann das Letzte verpackt ist.'),

  /// Das Letzte ist aus dem Froster heruntergekühlt — danach geht es
  /// außerhalb der Linie weiter (Schneiden, Schocken, Kochen im Beutel …).
  abkuehlen(
    'abkuehlen',
    'Ende Abkühlen',
    'Abk.',
    'Wann das Letzte heruntergekühlt aus dem Froster kommt.',
  );

  const LinienEnde(this.dbWert, this.bezeichnung, this.kurz, this.erklaerung);

  /// Wie es in der Datenbank steht (`products.linien_ende`).
  final String dbWert;

  /// Die Beschriftung des Felds.
  final String bezeichnung;

  /// Kurz, für enge Spalten: „VPK", „Abk.".
  final String kurz;

  /// Ein Satz darunter.
  final String erklaerung;

  /// Aus dem gespeicherten Wert — Unbekanntes und null: [vpk].
  static LinienEnde aus(String? wert) {
    for (final l in values) {
      if (l.dbWert == wert) return l;
    }
    return vpk;
  }

  /// Wie der Artikel [p] die Linie enden lässt.
  static LinienEnde von(Product? p) => aus(p?.linienEnde);
}

/// Die Fertigware von [p] steht erst später fest und wird nachgetragen.
bool fertigwareFolgt(Product? p) => p?.fertigwareFolgt ?? false;
