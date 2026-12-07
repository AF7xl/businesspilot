import 'dart:convert';

/// Strict RFC4180-style CSV reader. One record may span several lines.
List<List<String>> readExpenseCsv(String input) {
  final source = input.startsWith('\uFEFF') ? input.substring(1) : input;
  if (source.length > 1024 * 1024) {
    throw const FormatException('This file is too large. Choose a smaller CSV file.');
  }
  final records = <List<String>>[];
  var row = <String>[];
  var field = StringBuffer();
  var quoted = false;
  var closedQuote = false;
  var atFieldStart = true;

  void finishField() {
    row.add(field.toString().trim());
    field = StringBuffer();
    closedQuote = false;
    atFieldStart = true;
  }
  void finishRow() {
    finishField();
    if (row.any((part) => part.isNotEmpty)) records.add(row);
    row = <String>[];
  }
  for (var i = 0; i < source.length; i++) {
    final ch = source[i];
    if (quoted) {
      if (ch == '"') {
        if (i + 1 < source.length && source[i + 1] == '"') {
          field.write('"');
          i++;
        } else {
          quoted = false;
          closedQuote = true;
        }
      } else {
        field.write(ch);
      }
    } else if (ch == ',' || ch == '\n' || ch == '\r') {
      if (ch == ',') {
        finishField();
      } else {
        finishRow();
        if (ch == '\r' && i + 1 < source.length && source[i + 1] == '\n') i++;
      }
    } else if (ch == '"' && atFieldStart) {
      quoted = true;
      atFieldStart = false;
    } else if (closedQuote || ch == '"') {
      throw const FormatException('This file has an unreadable quote. Save it as CSV again.');
    } else {
      field.write(ch);
      atFieldStart = false;
    }
    if (records.length > 101) {
      throw const FormatException('Add up to 100 expenses in one file.');
    }
  }
  if (quoted) throw const FormatException('A text cell in this file has a missing closing quote.');
  if (field.isNotEmpty || row.isNotEmpty || source.endsWith(',')) finishRow();
  if (records.length < 2) {
    throw const FormatException('This file needs column names and at least one expense.');
  }
  final width = records.first.length;
  if (width > 40 || width < 3 || records.first.any((s) => s.isEmpty)) {
    throw const FormatException('Please use a file with 3 to 40 named columns.');
  }
  if (records.any((r) => r.length != width)) {
    throw const FormatException('Some rows have extra or missing columns. Please check your file.');
  }
  if (records.first.map((s) => s.toLowerCase()).toSet().length != width) {
    throw const FormatException('Two columns have the same name. Please rename one.');
  }
  return records;
}

const expenseFields = <String>[
  'external_id', 'date', 'amount', 'currency', 'category', 'vendor', 'description'
];
const requiredExpenseFields = <String>[
  'external_id', 'date', 'amount', 'currency', 'category'
];

final Map<String,List<String>> expenseAliases = {
  'external_id':['expense id','id','reference','receipt id','invoice number','expense_id'],
  'date':['expense date','transaction date','paid date','payment date'],
  'amount':['cost','expense amount','total','total amount','paid amount'],
  'currency':['currency code','ccy'],
  'category':['expense category','type','cost type'],
  'vendor':['supplier','payee','merchant','supplier name'],
  'description':['notes','details','memo','narration'],
};

Map<String,int?> autoMapExpenseHeaders(List<String> headers) {
  final result = <String,int?>{};
  for (final name in expenseFields) {
    final aliases = [name.replaceAll('_',' '),name,...?expenseAliases[name]];
    final index = headers.indexWhere((h) =>
      aliases.any((alias) => alias.toLowerCase() == h.trim().toLowerCase()));
    result[name] = index < 0 ? null : index;
  }
  return result;
}

String _dateValue(String raw) {
  final value = raw.trim();
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
    throw const FormatException('Write dates like 2026-12-01 (year-month-day).');
  }
  final date = DateTime.tryParse(value);
  if (date == null ||
    '${date.year.toString().padLeft(4,'0')}-${date.month.toString().padLeft(2,'0')}-${date.day.toString().padLeft(2,'0')}' != value) {
    throw const FormatException('This date does not exist. Please check it.');
  }
  final now = DateTime.now();
  if (date.isAfter(DateTime(now.year,now.month,now.day+1)) ||
      date.isBefore(DateTime(2000))) {
    throw const FormatException('Please use a date from year 2000 up to tomorrow.');
  }
  return value;
}

/// Returns normalized rows plus validation errors. Never sends invalid rows.
ExpenseCsvValidation validateExpenseCsv(
    List<List<String>> grid, Map<String,int?> mapping) {
  final errors = <String>[];
  final rows = <Map<String,String>>[];
  final used = mapping.values.whereType<int>().toList();
  if (used.toSet().length != used.length) {
    return ExpenseCsvValidation([],['Choose a different file column for each box.']);
  }
  if (requiredExpenseFields.any((field) => mapping[field] == null)) {
    return ExpenseCsvValidation([],['Please select the required columns before continuing.']);
  }
  final ids = <String>{};
  for (var i=1; i<grid.length; i++) {
    final line = i+1;
    try {
      final entry = <String,String>{};
      for (final field in expenseFields) {
        final index = mapping[field];
        entry[field] = index == null ? '' : grid[i][index].trim();
      }
      final id = entry['external_id']!;
      final category = entry['category']!;
      final amount = entry['amount']!;
      final currency = entry['currency']!.toUpperCase();
      if (id.isEmpty || id.length > 120 || !ids.add(id)) {
        throw const FormatException('Each expense needs its own ID. This ID is missing, too long or repeated.');
      }
      entry['date'] = _dateValue(entry['date']!);
      if (!RegExp(r'^\d{1,14}(\.\d{1,4})?$').hasMatch(amount) ||
        double.tryParse(amount) == null || double.parse(amount) <= 0) {
        throw const FormatException('Enter an amount above zero, like 25.50.');
      }
      if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency)) {
        throw const FormatException('Use a currency code such as AED, INR or USD.');
      }
      if (category.isEmpty || category.length > 100) {
        throw const FormatException('Say what this expense was for, like Rent or Travel.');
      }
      if (entry['vendor']!.length > 150 || entry['description']!.length > 300) {
        throw const FormatException('The company name or notes are too long. Please shorten them.');
      }
      entry['currency'] = currency;
      rows.add(entry);
    } on FormatException catch(e) {
      if (errors.length < 25) errors.add('Row $line: ${e.message}');
    }
  }
  if (errors.isNotEmpty) rows.clear();
  return ExpenseCsvValidation(rows,errors);
}

class ExpenseCsvValidation {
  const ExpenseCsvValidation(this.rows,this.errors);
  final List<Map<String,String>> rows;
  final List<String> errors;
  bool get valid => errors.isEmpty && rows.isNotEmpty;
}

String decodeExpenseCsv(List<int> bytes) {
  return utf8.decode(bytes,allowMalformed:false);
}
