/// Pure-Dart CSV parser for Admin Semester Timetable Rollover.
///
/// Expected headers:
/// `cohort_code,course_code,course_name,faculty_code,room_number,day,start_time,end_time,batch,session_type`
class CsvParseResult {
  const CsvParseResult({required this.rows, required this.errors});

  final List<Map<String, String>> rows;
  final List<String> errors;

  bool get hasErrors => errors.isNotEmpty;
}

class CsvTimetableParser {
  const CsvTimetableParser._();

  static const List<String> requiredHeaders = [
    'cohort_code',
    'course_code',
    'course_name',
    'faculty_code',
    'room_number',
    'day',
    'start_time',
    'end_time',
  ];

  static const List<String> allHeaders = [
    'cohort_code',
    'course_code',
    'course_name',
    'faculty_code',
    'room_number',
    'day',
    'start_time',
    'end_time',
    'batch',
    'session_type',
  ];

  /// Builds a realistic 2-row CSV template using live cohort/faculty/room codes.
  static String sampleTemplate({
    String cohort1 = 'IDS-SEM7',
    String cohort2 = 'IDS-SEM9',
    String faculty1 = 'VP',
    String faculty2 = 'ML',
    String room1 = 'FF13',
    String room2 = 'FF5',
  }) {
    return [
      allHeaders.join(','),
      '$cohort1,IMC-704,"Design Thinking for Data Driven App Development",$faculty1,$room1,Mon,10:30,12:30,ALL,theory',
      '$cohort1;$cohort2,IMC-716,"Internet of Things (IoT)",$faculty2,$room2,Wed,10:30,12:30,ALL,theory',
    ].join('\n');
  }

  /// Parses raw CSV text into JSON-ready row maps matching `import_semester_timetable`.
  static CsvParseResult parse(String input) {
    final normalized = input.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final records = _splitCsvRecords(normalized);

    final nonEmpty = records
        .where((r) => r.any((cell) => cell.trim().isNotEmpty))
        .toList();

    if (nonEmpty.isEmpty) {
      return const CsvParseResult(
        rows: [],
        errors: [
          'CSV input is empty. Paste a header row plus at least 1 slot row.',
        ],
      );
    }

    final headerRow = nonEmpty.first
        .map((h) => h.trim().toLowerCase().replaceAll('\uFEFF', ''))
        .toList();

    final errors = <String>[];
    final headerIndex = <String, int>{};
    for (int i = 0; i < headerRow.length; i++) {
      final h = headerRow[i];
      if (h.isNotEmpty) {
        headerIndex[h] = i;
      }
    }

    final missing = requiredHeaders
        .where((h) => !headerIndex.containsKey(h))
        .toList();
    if (missing.isNotEmpty) {
      errors.add('Missing required CSV column(s): ${missing.join(', ')}');
      return CsvParseResult(rows: const [], errors: errors);
    }

    if (nonEmpty.length < 2) {
      return const CsvParseResult(
        rows: [],
        errors: [
          'CSV has only a header row. Add at least 1 timetable slot row.',
        ],
      );
    }

    final parsedRows = <Map<String, String>>[];
    for (int r = 1; r < nonEmpty.length; r++) {
      final fields = nonEmpty[r];
      String cell(String col, {String fallback = ''}) {
        final idx = headerIndex[col];
        if (idx == null || idx >= fields.length) return fallback;
        final val = fields[idx].trim();
        return val.isEmpty ? fallback : val;
      }

      parsedRows.add({
        'cohort_code': cell('cohort_code'),
        'course_code': cell('course_code'),
        'course_name': cell('course_name'),
        'faculty_code': cell('faculty_code'),
        'room_number': cell('room_number'),
        'day': cell('day'),
        'start_time': cell('start_time'),
        'end_time': cell('end_time'),
        'batch': cell('batch', fallback: 'ALL'),
        'session_type': cell('session_type', fallback: 'theory'),
      });
    }

    return CsvParseResult(rows: parsedRows, errors: errors);
  }

  /// RFC-4180 style CSV splitter supporting quoted fields, embedded commas, and escaped `""`.
  static List<List<String>> _splitCsvRecords(String text) {
    final rows = <List<String>>[];
    var currentRow = <String>[];
    final field = StringBuffer();
    bool inQuotes = false;

    for (int i = 0; i < text.length; i++) {
      final ch = text[i];

      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < text.length && text[i + 1] == '"') {
            field.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          field.write(ch);
        }
      } else {
        if (ch == '"') {
          inQuotes = true;
        } else if (ch == ',') {
          currentRow.add(field.toString());
          field.clear();
        } else if (ch == '\n') {
          currentRow.add(field.toString());
          field.clear();
          rows.add(currentRow);
          currentRow = <String>[];
        } else {
          field.write(ch);
        }
      }
    }

    if (field.isNotEmpty || currentRow.isNotEmpty) {
      currentRow.add(field.toString());
      rows.add(currentRow);
    }

    return rows;
  }
}
