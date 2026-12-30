import 'package:cgpa_calculator/core/models/marks.dart';
import 'package:cgpa_calculator/features/marks/add_evaluative_helpers.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('EvalPartFields', () {
    test('blank when new', () {
      final f = EvalPartFields();
      expect(
        [f.name.text, f.marks.text, f.outOf.text, f.average.text],
        ['', '', '', ''],
      );
      expect(f.date, isNull);
      expect(f.toPart(false), isNull);
    });

    test('seeds from a part; a seeded out-of of 0 stays blank', () {
      final f = EvalPartFields(
        EvalPart(
          name: 'Quiz 1',
          marks: 7.5,
          outOf: 10,
          date: '2026-09-08',
          average: 6.25,
        ),
      );
      expect(f.name.text, 'Quiz 1');
      expect(f.marks.text, '7.50');
      expect(f.outOf.text, '10');
      expect(f.average.text, '6.25');
      expect(f.date, '2026-09-08');
      expect(EvalPartFields(EvalPart(name: 'Lab', outOf: 0)).outOf.text, '');
    });

    test('after: next name, same out-of, nothing else', () {
      final f = EvalPartFields.after(
        EvalPartFields(EvalPart(name: 'Quiz 1', marks: 8, outOf: 20)),
      );
      expect(f.name.text, 'Quiz 2');
      expect(f.outOf.text, '20');
      expect([f.marks.text, f.average.text, f.date], ['', '', null]);
    });

    test('toPart needs a positive out-of; single preserves the part name', () {
      final f =
          EvalPartFields()
            ..name.text = '  Mid  '
            ..marks.text = '12'
            ..outOf.text = '0';
      expect(f.toPart(false), isNull);
      f.outOf.text = '-3';
      expect(f.toPart(false), isNull);
      f.outOf.text = '30';
      final several = f.toPart(false)!;
      expect(several.name, 'Mid');
      expect(several.marks, 12);
      expect(several.outOf, 30);
      expect(several.average, isNull);
      expect(f.toPart(true)!.name, 'Mid');
      f.marks.text = 'x';
      expect(f.toPart(false)!.marks, isNull);
    });
  });
}
