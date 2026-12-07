import 'package:businesspilot/features/expenses/expense_overlap_explanations.dart';
import 'package:flutter_test/flutter_test.dart';

void main(){
  test('same workbook overlap shows both source rows',(){
    final result=describeExpenseOverlapCandidates([
      {'row':47,'code':'possible_within_file_overlap',
       'matching_source_row':13,'matching_records':1},
    ],[]);
    expect(result,contains('Row 47 resembles row 13'));
    expect(result,contains('same date, merchant, currency and amounts'));
  });
  test('posted expense candidate is a warning, not a duplicate verdict',(){
    final result=describeExpenseOverlapCandidates([
      {'row':47,'code':'possible_cross_file_overlap','matching_records':2},
    ],[]);
    expect(result,contains('2 existing posted expense(s)'));
    expect(result,contains('resembles'));
  });
  test('external ID conflicts are explicitly distinguished',(){
    final result=describeExpenseOverlapCandidates([],[
      {'row':8,'code':'existing_id_conflict'},
    ]);
    expect(result,contains('Row 8 has the same expense ID'));
  });
}
