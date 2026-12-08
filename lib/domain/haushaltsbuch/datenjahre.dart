/// Das kleinste Kalenderjahr unter allen [buchungstage]n und [zahlungstage]n;
/// `null`, wenn beide leer sind. Begrenzt nichts – auch ein Jahr nach dem
/// Planjahr zählt. Wer eine Grenze braucht, setzt sie selbst.
int? erstesDatenjahr(Iterable<DateTime> buchungstage, Iterable<DateTime> zahlungstage) {
  int? erstes;
  for (final tag in [...buchungstage, ...zahlungstage]) {
    if (erstes == null || tag.year < erstes) erstes = tag.year;
  }
  return erstes;
}
