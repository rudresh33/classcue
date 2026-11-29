import 'package:classcue/core/utils/csv_timetable_parser.dart';
import 'package:classcue/core/utils/date_time_utils.dart';
import 'package:classcue/core/widgets/status_badge.dart';
import 'package:classcue/main.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'ClassCueApp renders developer setup screen when Supabase is not configured',
    (WidgetTester tester) async {
      await tester.pumpWidget(const ClassCueApp());

      expect(find.text('Supabase Environment Required'), findsOneWidget);
      expect(
        find.textContaining('--dart-define-from-file=env.json'),
        findsOneWidget,
      );
      expect(find.textContaining('KYUJUSAN 93'), findsOneWidget);
    },
  );

  testWidgets('StatusBadge renders semantic lecture statuses accurately', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              StatusBadge.lecture('scheduled'),
              StatusBadge.lecture('cancelled'),
              StatusBadge.lecture('rescheduling_pending'),
              StatusBadge.lecture('rescheduled'),
              StatusBadge.lecture('covered'),
            ],
          ),
        ),
      ),
    );

    expect(find.text('Scheduled'), findsOneWidget);
    expect(find.text('Cancelled'), findsOneWidget);
    expect(find.text('Rescheduling Pending'), findsOneWidget);
    expect(find.text('Rescheduled'), findsOneWidget);
    expect(find.text('Covered'), findsOneWidget);
  });

  test(
    'DateTimeUtils formats SQL dates, SQL times, and IST offsets cleanly',
    () {
      expect(DateTimeUtils.toSqlDate(DateTime(2026, 11, 23)), '2026-11-23');
      expect(
        DateTimeUtils.toSqlTime(const TimeOfDay(hour: 9, minute: 5)),
        '09:05:00',
      );
      expect(
        DateTimeUtils.formatTimeRange('10:30:00', '12:30:00'),
        '10:30 – 12:30',
      );
      expect(DateTimeUtils.formatDurationLabel('10:30:00', '12:30:00'), '2h');
      expect(DateTimeUtils.formatMinutesShort(90), '1.5h');
      final utc = DateTime.utc(2026, 11, 23, 5, 0);
      expect(DateTimeUtils.formatTimestampIst(utc), '23 Nov, 10:30 IST');
    },
  );

  group('CsvTimetableParser', () {
    test(
      'parses sample template with quoted course names and shared cohorts',
      () {
        final csv = CsvTimetableParser.sampleTemplate();
        final result = CsvTimetableParser.parse(csv);

        expect(result.hasErrors, isFalse);
        expect(result.rows.length, 2);
        expect(result.rows[0]['cohort_code'], 'IDS-SEM7');
        expect(result.rows[0]['course_code'], 'IMC-704');
        expect(
          result.rows[0]['course_name'],
          'Design Thinking for Data Driven App Development',
        );
        expect(result.rows[1]['cohort_code'], 'IDS-SEM7;IDS-SEM9');
        expect(result.rows[1]['batch'], 'ALL');
        expect(result.rows[1]['session_type'], 'theory');
      },
    );

    test('handles quoted fields containing commas and trims whitespace', () {
      const csv = '''
cohort_code, course_code, course_name, faculty_code, room_number, day, start_time, end_time
 IDS-SEM7 , IMC-701 , "AI, Search & Problem Solving" , TN , FF13 , Mon , 10:30 , 12:30
''';
      final result = CsvTimetableParser.parse(csv);

      expect(result.hasErrors, isFalse);
      expect(result.rows.length, 1);
      expect(result.rows[0]['course_name'], 'AI, Search & Problem Solving');
      expect(result.rows[0]['batch'], 'ALL');
      expect(result.rows[0]['session_type'], 'theory');
    });

    test('reports missing required headers cleanly', () {
      const csv = 'cohort_code,course_code\nIDS-SEM7,IMC-704';
      final result = CsvTimetableParser.parse(csv);

      expect(result.hasErrors, isTrue);
      expect(result.rows, isEmpty);
      expect(result.errors.first, contains('Missing required CSV column'));
    });
  });
}
