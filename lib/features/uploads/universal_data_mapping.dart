import 'universal_data_assessment.dart';

/// A reversible review of user-confirmed column roles. Does not mutate
/// source rows, persist mappings, or create accounting transactions.
enum DecimalConvention { dot, comma }

class MappingReviewIssue {
  const MappingReviewIssue(this.rowNumber, this.column, this.message,
      {this.originalValue = ''});
  final int rowNumber;
  final String column;
  final String message;
  /// Exact source cell text for owner-only diagnosis. Never auto-correct it.
  final String originalValue;
}

class MappingReview {
  const MappingReview(this.normalizedRows, this.issues, this.changedCells);
  final List<List<String>> normalizedRows;
  final List<MappingReviewIssue> issues;
  final int changedCells;
  bool get valid => issues.isEmpty;
}

/// Prevents more than one column being assigned the same unique semantic
/// role, while allowing multiple monetary or identifier columns.
bool validColumnRoles(List<DataRole> roles) {
  for (final uniqueRole in [DataRole.date, DataRole.currency,
      DataRole.customer, DataRole.supplier, DataRole.status]) {
    if (roles.where((r) => r == uniqueRole).length > 1) return false;
  }
  return true;
}

MappingReview reviewMappedRows(List<String> headers, List<List<String>> rows,
    List<DataRole> roles, DecimalConvention convention) {
  if (headers.isEmpty || headers.length != roles.length ||
      rows.any((r) => r.length != headers.length) ||
      !validColumnRoles(roles)) {
    throw const FormatException('Invalid or conflicting column mapping');
  }
  final normalized = <List<String>>[];
  final issues = <MappingReviewIssue>[];
  var changes = 0;
  for (var rowIndex = 0; rowIndex < rows.length; rowIndex++) {
    final source = rows[rowIndex];
    final output = <String>[];
    for (var columnIndex = 0; columnIndex < source.length; columnIndex++) {
      final original = source[columnIndex];
      var proposed = original.trim();
      final role = roles[columnIndex];
      if (proposed.isNotEmpty &&
          (role == DataRole.money || role == DataRole.quantity)) {
        final normalizedNumber = _canonicalDecimal(proposed, convention);
        if (normalizedNumber == null) {
          issues.add(MappingReviewIssue(rowIndex + 2, headers[columnIndex],
              'Invalid or ambiguous number for the selected format',
              originalValue: original));
        } else {
          proposed = normalizedNumber;
        }
      }
      // Dates are preserved in the review: an explicit date convention and
      // timezone are required in a subsequent milestone step.
      if (proposed != original) changes++;
      output.add(proposed);
    }
    normalized.add(List.unmodifiable(output));
  }
  return MappingReview(List.unmodifiable(normalized),
      List.unmodifiable(issues), changes);
}

String? _canonicalDecimal(String input, DecimalConvention convention) {
  // Reject symbols, signs mixed into numbers, exponent notation and
  // inconsistent grouping. No implicit currency conversion.
  final negative = input.startsWith('-');
  final unsigned = negative ? input.substring(1) : input;
  if (unsigned.isEmpty) return null;
  String integral;
  String? fraction;
  if (convention == DecimalConvention.dot) {
    final m = RegExp(r'^(?:[0-9]+|[1-9][0-9]{0,2}(?:,[0-9]{3})+)(?:\.([0-9]+))?$')
        .firstMatch(unsigned);
    if (m == null) return null;
    final split = unsigned.split('.');
    integral = split.first.replaceAll(',', '');
    fraction = split.length == 2 ? split.last : null;
  } else {
    final m = RegExp(r'^(?:[0-9]+|[1-9][0-9]{0,2}(?:\.[0-9]{3})+)(?:,([0-9]+))?$')
        .firstMatch(unsigned);
    if (m == null) return null;
    final split = unsigned.split(',');
    integral = split.first.replaceAll('.', '');
    fraction = split.length == 2 ? split.last : null;
  }
  if (integral.length > 15 || (fraction?.length ?? 0) > 4) return null;
  final candidate = '${negative ? '-' : ''}$integral${fraction == null ? '' : '.$fraction'}';
  final value = double.tryParse(candidate);
  if (value == null || !value.isFinite) return null;
  return candidate;
}
