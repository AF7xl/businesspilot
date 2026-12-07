import 'package:businesspilot/features/expenses/expense_findings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reports largest category percentage without mixing currencies', () {
    final result=deriveExpenseFindings({
      'currency_totals':[
        {'currency':'AED','total':200},
        {'currency':'INR','total':500},
      ],
      'categories':[
        {'currency':'AED','category':'Rent','total':150},
        {'currency':'AED','category':'Office','total':50},
        {'currency':'INR','category':'Materials','total':500},
      ],
      'months':[],
    });
    expect(result.length,2);
    expect(result.first.explanation,contains('75.0%'));
    expect(result.first.explanation,contains('AED'));
    expect(result.last.explanation,contains('100.0%'));
    expect(result.last.explanation,contains('INR'));
  });

  test('requires consecutive calendar months to describe month change', () {
    final base={
      'currency_totals':[{'currency':'AED','total':300}],
      'categories':[],
    };
    final gap=deriveExpenseFindings({...base,'months':[
      {'currency':'AED','month':'2026-01','total':100},
      {'currency':'AED','month':'2026-03','total':200},
    ]});
    expect(gap,isEmpty);
    final consecutive=deriveExpenseFindings({...base,'months':[
      {'currency':'AED','month':'2026-01','total':100},
      {'currency':'AED','month':'2026-02','total':200},
    ]});
    expect(consecutive.single.heading,contains('increased'));
    expect(consecutive.single.explanation,contains('100.0%'));
  });

  test('does not infer a rise when base month is zero', () {
    final result=deriveExpenseFindings({
      'currency_totals':[{'currency':'AED','total':50}],
      'categories':[],
      'months':[
        {'currency':'AED','month':'2026-10','total':0},
        {'currency':'AED','month':'2026-11','total':50},
      ],
    });
    expect(result,isEmpty);
  });

  test('low changes do not generate alarming month-over-month findings', () {
    final result=deriveExpenseFindings({
      'currency_totals':[{'currency':'AED','total':205}],
      'categories':[],
      'months':[
        {'currency':'AED','month':'2026-10','total':100},
        {'currency':'AED','month':'2026-11','total':105},
      ],
    });
    expect(result,isEmpty);
  });
}
