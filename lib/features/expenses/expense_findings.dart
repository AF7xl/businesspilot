/// Deterministic expense observations, never generated financial facts.
/// All comparisons stay within one currency. No FX conversions or net profit.
class ExpenseFinding {
  const ExpenseFinding(this.heading,this.explanation);
  final String heading;
  final String explanation;
}

List<ExpenseFinding> deriveExpenseFindings(Map<String,dynamic> data) {
  final output=<ExpenseFinding>[];
  final totals=data['currency_totals'];
  final categories=data['categories'];
  final months=data['months'];
  if(totals is! List || categories is! List || months is! List) return output;

  for(final raw in totals) {
    if(raw is! Map || raw['currency'] is! String) continue;
    final currency=raw['currency'] as String;
    final total=num.tryParse('${raw['total']}');
    if(total==null || !total.isFinite || total<=0) continue;

    Map? largest;
    num largestTotal=0;
    for(final c in categories) {
      if(c is! Map || c['currency']!=currency) continue;
      final amount=num.tryParse('${c['total']}');
      if(amount!=null && amount.isFinite && amount>largestTotal) {
        largest=c;largestTotal=amount;
      }
    }
    if(largest!=null) {
      final percentage=largestTotal/total*100;
      output.add(ExpenseFinding(
        '$currency · Largest recorded cost category',
        '${largest['category']} accounts for '
          '${percentage.toStringAsFixed(1)}% of the ${currency} '
          'expenses in the uploaded records. Review its underlying '
          'receipts and suppliers before making cost decisions.',
      ));
    }

    final series=<String,num>{};
    for(final m in months) {
      if(m is! Map || m['currency']!=currency || m['month'] is! String) continue;
      final amount=num.tryParse('${m['total']}');
      if(amount!=null && amount.isFinite && amount>=0) {
        series[m['month'] as String]=amount;
      }
    }
    final keys=series.keys.toList()..sort();
    if(keys.length>=2) {
      final previous=keys[keys.length-2];
      final current=keys.last;
      final p=DateTime.tryParse('$previous-01');
      final n=DateTime.tryParse('$current-01');
      final consecutive=p!=null && n!=null &&
        (n.year*12+n.month)-(p.year*12+p.month)==1;
      final old=series[previous]!;
      final latest=series[current]!;
      if(consecutive && old>0) {
        final pct=(latest-old)/old*100;
        if(pct.abs()>=10) {
          output.add(ExpenseFinding(
            '$currency · Monthly expenses ${pct>0?'increased':'decreased'}',
            'Recorded ${currency} expenses changed '
            '${pct.abs().toStringAsFixed(1)}% from $previous to $current '
            '(${old.toStringAsFixed(2)} → ${latest.toStringAsFixed(2)}). '
            'Check data completeness and category changes before '
            'drawing conclusions.',
          ));
        }
      }
    }
  }
  return output;
}
