import 'package:classcue/core/models/models.dart';
import 'package:classcue/core/utils/csv_timetable_parser.dart';
import 'package:classcue/core/utils/date_time_utils.dart';
import 'package:classcue/core/widgets/status_badge.dart';
import 'package:classcue/features/polls/polls_provider.dart';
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

    test('rejects unclosed quoted field at EOF (Audit D4)', () {
      const csv = '''
cohort_code,course_code,course_name,faculty_code,room_number,day,start_time,end_time
IDS-SEM7,IMC-704,"Unclosed Course Name,VP,FF13,Mon,10:30,12:30
''';
      final result = CsvTimetableParser.parse(csv);

      expect(result.hasErrors, isTrue);
      expect(result.rows, isEmpty);
      expect(result.errors.first.toLowerCase(), contains('unclosed'));
    });

    test('rejects unexpected mid-field quote (Audit D4)', () {
      const csv = '''
cohort_code,course_code,course_name,faculty_code,room_number,day,start_time,end_time
IDS-SEM7,IMC-704,24" Lab Display,VP,FF13,Mon,10:30,12:30
''';
      final result = CsvTimetableParser.parse(csv);

      expect(result.hasErrors, isTrue);
      expect(result.rows, isEmpty);
      expect(result.errors.first.toLowerCase(), contains('mid-field quote'));
    });

    test('rejects duplicate column headers (Audit D4)', () {
      const csv = '''
cohort_code,course_code,course_name,course_code,room_number,day,start_time,end_time
IDS-SEM7,IMC-704,Design Thinking,IMC-705,FF13,Mon,10:30,12:30
''';
      final result = CsvTimetableParser.parse(csv);

      expect(result.hasErrors, isTrue);
      expect(result.rows, isEmpty);
      expect(result.errors.first.toLowerCase(), contains('duplicate'));
    });

    test('supports blank/TBA faculty_code, mentoring session_type, and is_elective column', () {
      const csv = '''
cohort_code,course_code,course_name,faculty_code,room_number,day,start_time,end_time,batch,session_type,is_elective
IDS-SEM7,IMC-710,Reinforcement Learning,,FF13,Thu,10:30,12:30,ALL,theory,true
IDS-SEM7,IMC-799,Student Mentoring,TBA,FF14,Fri,14:00,15:00,ALL,mentoring,false
''';
      final result = CsvTimetableParser.parse(csv);

      expect(result.hasErrors, isFalse);
      expect(result.rows.length, 2);
      expect(result.rows[0]['faculty_code'], 'TBA');
      expect(result.rows[0]['is_elective'], 'true');
      expect(result.rows[1]['faculty_code'], 'TBA');
      expect(result.rows[1]['session_type'], 'mentoring');
      expect(result.rows[1]['is_elective'], 'false');
    });
  });

  group('Stage 2 Models & Audit Fixes', () {
    test(
      'LectureSession and BaseTimetableEntry handle null facultyId as TBA',
      () {
        final tbaSession = LectureSession.fromJson({
          'id': 'sess-1',
          'course_id': 'course-1',
          'faculty_id': null,
          'room_id': 'room-1',
          'session_date': '2026-12-01',
          'start_time': '10:30:00',
          'end_time': '12:30:00',
          'batch': 'ALL',
          'status': 'scheduled',
          'change_scope': 'temporary',
          'is_open_for_coverage': false,
          'version': 1,
          'updated_at': '2026-11-29T10:00:00Z',
        });
        expect(tbaSession.facultyId, isNull);
        expect(tbaSession.isFacultyTba, isTrue);
        expect(tbaSession.effectiveFacultyId, isNull);

        final assignedSession = LectureSession.fromJson({
          'id': 'sess-2',
          'course_id': 'course-1',
          'faculty_id': 'fac-1',
          'room_id': 'room-1',
          'session_date': '2026-12-01',
          'start_time': '10:30:00',
          'end_time': '12:30:00',
          'batch': 'ALL',
          'status': 'scheduled',
          'change_scope': 'temporary',
          'is_open_for_coverage': false,
          'version': 1,
          'updated_at': '2026-11-29T10:00:00Z',
        });
        expect(assignedSession.isFacultyTba, isFalse);
        expect(assignedSession.effectiveFacultyId, 'fac-1');

        final tbaBase = BaseTimetableEntry.fromJson({
          'id': 'bt-1',
          'course_id': 'course-1',
          'faculty_id': null,
          'room_id': 'room-1',
          'day_of_week': 1,
          'start_time': '10:30:00',
          'end_time': '12:30:00',
          'batch': 'ALL',
          'session_type': 'mentoring',
          'effective_from': '2026-12-01',
        });
        expect(tbaBase.facultyId, isNull);
        expect(tbaBase.isFacultyTba, isTrue);
        expect(tbaBase.sessionType, 'mentoring');
      },
    );

    test('Cohort parses provisional metadata and curriculumTag', () {
      final provisionalCohort = Cohort.fromJson({
        'id': 'coh-1',
        'code': 'IDS-SEM8',
        'name': 'MSc IDS Sem VIII',
        'program': 'MSc Integrated Data Science',
        'semester': 8,
        'is_active': true,
        'timetable_status': 'provisional',
        'timetable_version_label': 'Draft v1',
        'curriculum_tag': 'OB-32',
      });
      expect(provisionalCohort.isProvisional, isTrue);
      expect(provisionalCohort.timetableStatus, 'provisional');
      expect(provisionalCohort.timetableVersionLabel, 'Draft v1');
      expect(provisionalCohort.curriculumTag, 'OB-32');

      final defaultCohort = Cohort.fromJson({
        'id': 'coh-2',
        'code': 'IDS-SEM7',
        'name': 'MSc IDS Sem VII',
        'program': 'MSc Integrated Data Science',
        'semester': 7,
      });
      expect(defaultCohort.isProvisional, isFalse);
      expect(defaultCohort.timetableStatus, 'official');
      expect(defaultCohort.curriculumTag, 'OB-32');
    });

    test('ElectiveOption deserializes get_my_elective_options() payload', () {
      final option = ElectiveOption.fromJson({
        'course_id': 'c-710',
        'course_code': 'IMC-710',
        'course_name': 'Reinforcement Learning',
        'default_semester': 7,
        'has_lab': true,
        'curriculum_tag': 'OB-32',
        'is_enrolled': true,
        'weekly_slots': 'Thu 10:30–12:30 (FF13)',
      });
      expect(option.courseId, 'c-710');
      expect(option.courseCode, 'IMC-710');
      expect(option.courseName, 'Reinforcement Learning');
      expect(option.defaultSemester, 7);
      expect(option.hasLab, isTrue);
      expect(option.curriculumTag, 'OB-32');
      expect(option.isEnrolled, isTrue);
      expect(option.weeklySlots, 'Thu 10:30–12:30 (FF13)');
    });

    test('AdminUserEntry, AdminOverviewCounts, and TimetableImportResult parse 008 fields', () {
      final user = AdminUserEntry.fromJson({
        'id': 'u-1',
        'email': 'vp@unigoa.ac.in',
        'full_name': 'Prof. V. P.',
        'role': 'faculty',
        'lab_batch': 'ALL',
        'faculty_code': 'VP',
        'faculty_type': 'visiting',
        'is_active': true,
      });
      expect(user.facultyType, 'visiting');

      final counts = AdminOverviewCounts.fromJson({
        'total_sessions': 1250,
        'upcoming_sessions': 310,
        'tba_upcoming_sessions': 14,
        'base_slots': 42,
        'tba_base_slots': 3,
        'open_polls': 2,
        'stale_polls': 1,
        'active_cohorts': 4,
        'provisional_cohorts': 1,
      });
      expect(counts.totalSessions, 1250);
      expect(counts.tbaUpcomingSessions, 14);
      expect(counts.tbaBaseSlots, 3);
      expect(counts.provisionalCohorts, 1);

      final importRes = TimetableImportResult.fromJson({
        'valid': true,
        'dry_run': true,
        'row_count': 6,
        'new_base_slots': 6,
        'tba_slots': 2,
        'pruned_course_cohorts': 4,
        'generated_sessions': 18,
      });
      expect(importRes.tbaSlots, 2);
      expect(importRes.prunedCourseCohorts, 4);
    });

    test('PollViewData.isVotingOpen dynamically returns false when closesAt is in the past (Audit C3)', () {
      final expiredPoll = ReschedulePoll(
        id: 'poll-1',
        lectureSessionId: 'sess-1',
        createdBy: 'cr-1',
        expectedSessionVersion: 1,
        status: 'open',
        closesAt: DateTime.now().toUtc().subtract(const Duration(minutes: 5)),
        createdAt: DateTime.now().toUtc().subtract(const Duration(hours: 2)),
      );
      // Simulate stale server option claiming isVotingOpen == true
      final staleOption = PollOptionResult(
        optionId: 'opt-1',
        proposedDate: DateTime(2026, 12, 2),
        proposedStartTime: '10:30:00',
        proposedEndTime: '12:30:00',
        isSelected: false,
        voteCount: 3,
        votedByMe: false,
        pollStatus: 'open',
        closesAt: expiredPoll.closesAt,
        isVotingOpen: true,
      );
      final expiredView = PollViewData(
        poll: expiredPoll,
        options: [staleOption],
      );
      expect(expiredView.isVotingOpen, isFalse);

      final activePoll = ReschedulePoll(
        id: 'poll-2',
        lectureSessionId: 'sess-1',
        createdBy: 'cr-1',
        expectedSessionVersion: 1,
        status: 'open',
        closesAt: DateTime.now().toUtc().add(const Duration(hours: 2)),
        createdAt: DateTime.now().toUtc(),
      );
      final activeView = PollViewData(poll: activePoll, options: [staleOption]);
      expect(activeView.isVotingOpen, isTrue);
    });
  });
}
