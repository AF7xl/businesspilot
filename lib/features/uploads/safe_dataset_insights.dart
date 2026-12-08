/// Evidence-limited insights from server-reviewed rows.
///
/// Only categorical counts and completeness are allowed here; monetary sums,
/// profit, VAT, cross-file comparisons and time-series metrics remain blocked
/// until source-specific semantics and reconciliation are verified.
class SafeDatasetInsights {
  const SafeDatasetInsights({
    required this.kind,
    required this.reviewedCount,
    required this.quarantinedCount,
    required this.breakdownLabel,
    required this.breakdown,
  });
  final String kind;
  final int reviewedCount;
  final int quarantinedCount;
  final String? breakdownLabel;
  final Map<String,int> breakdown;

  static SafeDatasetInsights fromDetail(Map<String,dynamic> detail) {
    final kind=detail['dataset_kind'] is String
      ?detail['dataset_kind'] as String:'unknown';
    final rows=detail['rows'];
    final roles=detail['column_roles'];
    if(rows is! List || roles is! List) {
      throw const FormatException('Missing validated rows or roles');
    }
    final accepted=<List<dynamic>>[];
    var quarantined=0;
    for(final row in rows){
      if(row is! Map || row['values'] is! List ||
        (row['values'] as List).length!=roles.length ||
        !{'reviewed','quarantined'}.contains(row['status'])) {
        throw const FormatException('Unexpected reviewed row');
      }
      if(row['status']=='reviewed'){
        accepted.add(row['values'] as List);
      }else{
        quarantined++;
      }
    }
    // Prefer a meaningful categorical field only for relevant data families.
    final candidates=switch(kind){
      'quotations'||'invoices'||'payments'||'projects'=>['status'],
      'expenses'||'purchaseOrders'=>['supplier','status'],
      'inventory'||'sales'||'refunds'=>['product','status'],
      'customers'=>['status','customer'],
      _=><String>[],
    };
    var columnIndex=-1;
    String? label;
    for(final role in candidates){
      final i=roles.indexOf(role);
      if(i>=0){columnIndex=i;label=role;break;}
    }
    final counts=<String,int>{};
    if(columnIndex>=0){
      for(final row in accepted){
        final category=row[columnIndex]?.toString().trim()??'';
        if(category.isEmpty)continue;
        // Limit extremely large category labels; never infer an unknown value.
        final key=category.length>70?category.substring(0,70):category;
        counts[key]=(counts[key]??0)+1;
      }
    }
    final sorted=counts.entries.toList()
      ..sort((a,b){
        final byCount=b.value.compareTo(a.value);
        return byCount!=0?byCount:a.key.compareTo(b.key);
      });
    return SafeDatasetInsights(
      kind:kind,
      reviewedCount:accepted.length,
      quarantinedCount:quarantined,
      breakdownLabel:label,
      breakdown:Map.unmodifiable({for(final x in sorted.take(8))x.key:x.value}),
    );
  }
}
