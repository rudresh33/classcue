/// Pure-Dart CSV parser for Admin Semester Timetable Rollover.
///
/// Expected headers:
/// `cohort_code,course_code,course_name,faculty_code,room_number,day,start_time,end_time,batch,session_type,is_elective`
///
/// Notes:
/// - `faculty_code` may be blank or `TBA` for unassigned faculty slots.
/// - `session_type` supports `theory`, `practical`, and `mentoring`.
/// - `is_elective` is optional (`true`/`false`).
class CsvParseResult {
  const CsvParseResult({required this.rows, required this.errors});

  final List<Map<String, String>> rows;
  final List<String> errors;

  bool get hasErrors => errors.isNotEmpty;
}

class _CsvSplitOutcome {
  const _CsvSplitOutcome({required this.records, required this.errors});

  final List<List<String>> records;
  final List<String> errors;
}

class CsvTimetableParser {
  const CsvTimetableParser._();

  static const List<String> requiredHeaders = [
    'cohort_code',
    'course_code',
    'course_name',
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
    'is_elective',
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
      '$cohort1,IMC-704,"Design Thinking for Data Driven App Development",$faculty1,$room1,Mon,10:30,12:30,ALL,theory,false',
      '$cohort1;$cohort2,IMC-716,"Internet of Things (IoT)",$faculty2,$room2,Wed,10:30,12:30,ALL,theory,true',
    ].join('\n');
  }

  /// Parses raw CSV text into JSON-ready row maps matching `import_semester_timetable`.
  static CsvParseResult parse(String input) {
    final normalized = input.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final split = _splitCsvRecords(normalized);
    if (split.errors.isNotEmpty) {
      return CsvParseResult(rows: const [], errors: split.errors);
    }

    final nonEmpty = split.records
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
    final duplicateHeaders = <String>{};
    for (int i = 0; i < headerRow.length; i++) {
      final h = headerRow[i];
      if (h.isEmpty) continue;
      if (headerIndex.containsKey(h)) {
        duplicateHeaders.add(h);
      } else {
        headerIndex[h] = i;
      }
    }

    if (duplicateHeaders.isNotEmpty) {
      for (final dup in duplicateHeaders) {
        errors.add(
          'Duplicate CSV column header "$dup". Remove duplicate columns before validating.',
        );
      }
      return CsvParseResult(rows: const [], errors: errors);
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

    final hasElectiveCol = headerIndex.containsKey('is_elective');
    final parsedRows = <Map<String, String>>[];
    for (int r = 1; r < nonEmpty.length; r++) {
      final fields = nonEmpty[r];
      String cell(String col, {String fallback = ''}) {
        final idx = headerIndex[col];
        if (idx == null || idx >= fields.length) return fallback;
        final val = fields[idx].trim();
        return val.isEmpty ? fallback : val;
      }

      final facultyRaw = cell('faculty_code');
      final rowMap = <String, String>{
        'cohort_code': cell('cohort_code'),
        'course_code': cell('course_code'),
        'course_name': cell('course_name'),
        'faculty_code': facultyRaw.isEmpty ? 'TBA' : facultyRaw,
        'room_number': cell('room_number'),
        'day': cell('day'),
        'start_time': cell('start_time'),
        'end_time': cell('end_time'),
        'batch': cell('batch', fallback: 'ALL'),
        'session_type': cell('session_type', fallback: 'theory'),
      };
      if (hasElectiveCol) {
        final electiveVal = cell('is_elective');
        if (electiveVal.isNotEmpty) {
          rowMap['is_elective'] = electiveVal;
        }
      }
      parsedRows.add(rowMap);
    }

    return CsvParseResult(rows: parsedRows, errors: errors);
  }

  /// Strict RFC-4180 CSV splitter supporting quoted fields, embedded commas,
  /// and escaped `""`, while rejecting unclosed quotes at EOF and mid-field quotes.
  static _CsvSplitOutcome _splitCsvRecords(String text) {
    final rows = <List<String>>[];
    final errors = <String>[];
    var currentRow = <String>[];
    final field = StringBuffer();
    bool inQuotes = false;
    bool justClosedQuote = false;
    int currentLine = 1;
    int quoteStartLine = 1;

    for (int i = 0; i < text.length; i++) {
      final ch = text[i];

      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < text.length && text[i + 1] == '"') {
            field.write('"');
            i++;
          } else {
            inQuotes = false;
            justClosedQuote = true;
          }
        } else {
          if (ch == '\n') currentLine++;
          field.write(ch);
        }
      } else {
        if (ch == '"') {
          if (justClosedQuote) {
            errors.add(
              'Line $currentLine: unexpected quote (") after a closed quoted field.',
            );
            return _CsvSplitOutcome(records: const [], errors: errors);
          }
          if (field.toString().trim().isNotEmpty) {
            errors.add(
              'Line $currentLine: unexpected mid-field quote (") in "${field.toString().trim()}". Wrap the entire cell in quotes and escape inner quotes as "".',
            );
            return _CsvSplitOutcome(records: const [], errors: errors);
          }
          // Trim any leading spaces before opening quote
          field.clear();
          inQuotes = true;
          quoteStartLine = currentLine;
        } else if (ch == ',') {
          currentRow.add(field.toString());
          field.clear();
          justClosedQuote = false;
        } else if (ch == '\n') {
          currentRow.add(field.toString());
          field.clear();
          rows.add(currentRow);
          currentRow = <String>[];
          justClosedQuote = false;
          currentLine++;
        } else {
          if (justClosedQuote) {
            if (ch != ' ' && ch != '\t') {
              errors.add(
                'Line $currentLine: unexpected character "$ch" after closing quote in "${field.toString().trim()}".',
              );
              return _CsvSplitOutcome(records: const [], errors: errors);
            }
          } else {
            field.write(ch);
          }
        }
      }
    }

    if (inQuotes) {
      errors.add(
        'Line $quoteStartLine: unclosed quoted field (missing closing "). Close every quote before validating.',
      );
      return _CsvSplitOutcome(records: const [], errors: errors);
    }

    if (field.isNotEmpty || currentRow.isNotEmpty) {
      currentRow.add(field.toString());
      rows.add(currentRow);
    }

    return _CsvSplitOutcome(records: rows, errors: errors);
  }
}
