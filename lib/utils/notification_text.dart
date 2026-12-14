/// Only for OS notifications. Keep the original text and citations in the
/// library, the reader, sharing and search.
class NotificationText {
  NotificationText._();

  // A scheme is optional (the legacy database contains //defapress.ir/...).
  // Reject an entire link-bearing field before clipping, including markup,
  // so a partial URL or its encoded tail cannot become the collapsed line.
  static final _link = RegExp(
    r'(?:https?:|ftp:|//|www\.|[a-z0-9-]+(?:\.[a-z0-9-]+)*\.[a-z]{2,}\b'
    r'|(?:https?%3a)?%2f%2f)',
    caseSensitive: false,
  );
  static final _spacing = RegExp(r'\s+');
  static final _controls =
      RegExp('[\u200b\u200e\u200f\u202a-\u202e\u2066-\u2069\ufeff]');
  static final _letter =
      RegExp('[a-zA-Z\u0621-\u063a\u0641-\u064a\u0671-\u06d3]');

  static String field(String? value) {
    final text = (value ?? '')
        .replaceAll(_controls, '')
        .replaceAll(_spacing, ' ')
        .trim();
    if (_link.hasMatch(text) || !_letter.hasMatch(text)) return '';
    return text;
  }

  static String body(String? preferred, String full) {
    final short = field(preferred);
    return short.isNotEmpty ? short : field(full);
  }
}
