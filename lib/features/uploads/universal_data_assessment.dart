/// Conservative, provider-independent profiling of untrusted tabular uploads.
///
/// This module never writes financial records. It recommends which analyses
/// might be possible once a human confirms dataset meaning and mappings.
enum DatasetKind {
  sales, expenses, quotations, invoices, payments, refunds, inventory,
  purchaseOrders, customers, projects, attendance, unknown
}

enum DataRole {
  date, identifier, description, money, quantity, customer, supplier,
  product, status, currency, unknown
}

class ColumnAssessment {
  const ColumnAssessment(this.name, this.role, this.missing,
      this.nonEmpty, this.invalid, this.examples);
  final String name;
  final DataRole role;
  final int missing;
  final int nonEmpty;
  final int invalid;
  final List<String> examples;
}

class DataQualityIssue {
  const DataQualityIssue(this.code, this.message, this.count);
  final String code;
  final String message;
  final int count;
}

class DatasetAssessment {
  const DatasetAssessment({
    required this.kind, required this.confident, required this.rowCount,
    required this.columns, required this.issues, required this.eligibleAnalyses,
    required this.blockedAnalyses, required this.duplicateRows,
  });
  final DatasetKind kind;
  final bool confident;
  final int rowCount;
  final List<ColumnAssessment> columns;
  final List<DataQualityIssue> issues;
  final List<String> eligibleAnalyses;
  final List<String> blockedAnalyses;
  final int duplicateRows;

  String get kindLabel => switch (kind) {
    DatasetKind.sales => 'Sales records',
    DatasetKind.expenses => 'Expenses',
    DatasetKind.quotations => 'Quotations / estimates',
    DatasetKind.invoices => 'Invoices',
    DatasetKind.payments => 'Payments',
    DatasetKind.refunds => 'Refunds / returns',
    DatasetKind.inventory => 'Inventory',
    DatasetKind.purchaseOrders => 'Purchase orders',
    DatasetKind.customers => 'Customers',
    DatasetKind.projects => 'Projects / jobs',
    DatasetKind.attendance => 'Attendance',
    DatasetKind.unknown => 'Unclassified business data',
  };
}

String _token(String source) => source.toLowerCase().trim()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '_').replaceAll(RegExp(r'^_|_$'), '');

const _semanticNames = <DataRole, List<String>>{
  DataRole.date: ['date', 'transaction_date', 'invoice_date', 'sale_date',
    'payment_date', 'quote_date', 'quotation_date', 'order_date', 'created_at'],
  DataRole.identifier: ['id', 'invoice_no', 'invoice_number', 'receipt_no',
    'receipt_number', 'order_no', 'order_number', 'reference', 'transaction_id',
    'quote_no', 'quotation_number', 'sku', 'item_code', 'product_id'],
  DataRole.description: ['description', 'details', 'notes', 'remarks'],
  DataRole.money: ['amount', 'total', 'grand_total', 'subtotal', 'net_amount',
    'gross_amount', 'expense_amount', 'sale_amount', 'invoice_amount',
    'inv_amt', 'tot_amount',
    'quotation_amount', 'quote_amount', 'unit_price', 'price', 'cost', 'vat',
    'tax', 'balance', 'paid_amount'],
  DataRole.quantity: ['qty', 'quantity', 'stock', 'stock_on_hand',
    'units', 'units_sold', 'opening_stock', 'closing_stock'],
  DataRole.customer: ['customer', 'customer_name', 'client', 'client_name'],
  DataRole.supplier: ['vendor', 'vendor_name', 'supplier', 'supplier_name'],
  DataRole.product: ['item', 'item_name', 'product', 'product_name',
    'item_description', 'product_description'],
  DataRole.status: ['status', 'invoice_status', 'quote_status',
    'payment_status', 'order_status'],
  DataRole.currency: ['currency', 'currency_code'],
};

DataRole _role(String header) {
  final h = _token(header);
  for (final entry in _semanticNames.entries) {
    if (entry.value.contains(h)) return entry.key;
  }
  return DataRole.unknown;
}

const _kindSignals = <DatasetKind, List<String>>{
  DatasetKind.sales: ['sale_id', 'sale_date', 'sales_amount', 'sale_amount',
    'receipt_number', 'receipt_no', 'units_sold'],
  DatasetKind.expenses: ['expense_id', 'expense_date', 'expense_amount',
    'expense_category', 'expense_type', 'vendor_name'],
  DatasetKind.quotations: ['quotation_no', 'quotation_number', 'quote_no',
    'quotation_date', 'quote_date', 'quotation_amount', 'quote_amount',
    'estimate_number'],
  DatasetKind.invoices: ['invoice_no', 'invoice_number', 'invoice_date',
    'invoice_amount', 'invoice_status'],
  DatasetKind.payments: ['payment_id', 'payment_date', 'paid_amount',
    'payment_method', 'payment_reference'],
  DatasetKind.refunds: ['refund_id', 'refund_date', 'refund_amount',
    'return_reason', 'return_id'],
  DatasetKind.inventory: ['sku', 'stock_on_hand', 'opening_stock',
    'closing_stock', 'reorder_level', 'warehouse'],
  DatasetKind.purchaseOrders: ['purchase_order_no', 'po_number',
    'purchase_order_date', 'purchase_order_id'],
  DatasetKind.customers: ['customer_id', 'customer_name', 'client_name',
    'customer_email'],
  DatasetKind.projects: ['project_id', 'project_name', 'job_number',
    'project_status'],
  DatasetKind.attendance: ['employee_id', 'check_in', 'check_out',
    'attendance_date'],
};

DatasetAssessment assessDataset(List<String> headers, List<List<String>> rows) {
  if (headers.isEmpty || headers.length > 40 || rows.length > 100 ||
      headers.any((x) => x.trim().isEmpty) ||
      headers.map(_token).toSet().length != headers.length ||
      rows.any((r) => r.length != headers.length)) {
    throw const FormatException('Invalid table shape or duplicate column names');
  }
  final names = headers.map(_token).toSet();
  final scores = <DatasetKind, int>{};
  for (final entry in _kindSignals.entries) {
    scores[entry.key] = entry.value.where(names.contains).length;
  }
  final sorted = scores.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  // One common name is not sufficient evidence; conflicting matches are
  // deliberately marked ambiguous and require explicit user selection.
  final confident = sorted.first.value >= 2 &&
      sorted.first.value > sorted[1].value;
  final kind = confident ? sorted.first.key : DatasetKind.unknown;
  final assessments = <ColumnAssessment>[];
  final issues = <DataQualityIssue>[];
  for (var i = 0; i < headers.length; i++) {
    final role = _role(headers[i]);
    var missing = 0, invalid = 0;
    final examples = <String>[];
    for (final row in rows) {
      final value = row[i].trim();
      if (value.isEmpty) {
        missing++;
        continue;
      }
      if (examples.length < 3 && !examples.contains(value)) {
        examples.add(value);
      }
      if (role == DataRole.money && !_validDecimal(value)) invalid++;
      if (role == DataRole.quantity && !_validDecimal(value)) invalid++;
      // Never auto-parse ambiguous dates: the format and timezone must be
      // selected by the owner before time-series aggregation.
    }
    if (missing > 0) {
      issues.add(DataQualityIssue('missing', '${headers[i]}: missing values',
          missing));
    }
    if (invalid > 0) {
      issues.add(DataQualityIssue('invalid_number',
          '${headers[i]}: values that need numeric-format review', invalid));
    }
    assessments.add(ColumnAssessment(headers[i], role, missing,
        rows.length - missing, invalid, List.unmodifiable(examples)));
  }
  final unique = <String>{};
  var duplicateRows = 0;
  for (final row in rows) {
    // Length-prefixed encoding avoids accidental delimiter collisions.
    final signature = row.map((x) => '${x.trim().length}:${x.trim()}').join('|');
    if (!unique.add(signature)) duplicateRows++;
  }
  if (duplicateRows > 0) {
    issues.add(DataQualityIssue('duplicate_row',
        'Exact duplicate rows need review', duplicateRows));
  }
  final available = <String>['Record count', 'Missing-value summary',
    'Column completeness', 'Exact duplicate-row review'];
  final blocked = <String>[];
  final hasDate = assessments.any((c) => c.role == DataRole.date &&
      c.nonEmpty == rows.length && rows.isNotEmpty);
  final hasMoney = assessments.any((c) => c.role == DataRole.money &&
      c.nonEmpty == rows.length && c.invalid == 0 && rows.isNotEmpty);
  if (kind != DatasetKind.unknown) {
    available.add('Category-specific record counts (after confirmation)');
  } else {
    blocked.add('Category-specific analysis: dataset meaning is uncertain');
  }
  if (hasDate) {
    blocked.add('Date trends: date format and timezone must be confirmed');
  }
  if (hasMoney) {
    blocked.add('Financial totals: monetary meaning, currency, and '
        'record status must be confirmed');
  }
  blocked.add('Profit, cash flow, tax and revenue comparisons: require '
      'verified source-specific mappings and reconciliation');
  return DatasetAssessment(
    kind: kind, confident: confident, rowCount: rows.length,
    columns: List.unmodifiable(assessments),
    issues: List.unmodifiable(issues),
    eligibleAnalyses: List.unmodifiable(available),
    blockedAnalyses: List.unmodifiable(blocked),
    duplicateRows: duplicateRows,
  );
}

/// Accept an unambiguous decimal representation only. Do not silently
/// interpret comma thousands/decimal separators or currency symbols.
bool _validDecimal(String value) =>
    RegExp(r'^-?(?:[0-9]+)(?:\.[0-9]+)?$').hasMatch(value) &&
    (double.tryParse(value)?.isFinite ?? false);
