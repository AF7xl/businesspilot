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
        final normalizedNumber = normalizeDecimalForReview(proposed, convention);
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

/// Normalize explicit decimal conventions without rounding meaningful precision.
/// Returns null for ambiguous values or precision not explained by Excel noise.
String? normalizeDecimalForReview(String input, DecimalConvention convention) {
  // Original values are never changed. Long decimal tails are normalized only
  // if the exact decimal is within 0.0000000001 of a four-decimal value.
  // BigInt avoids introducing another floating-point rounding error.
  final negative=input.startsWith('-');
  final unsigned=negative?input.substring(1):input;
  if(unsigned.isEmpty || unsigned.length>55)return null;
  final pattern=convention==DecimalConvention.dot
    ?RegExp(r'^(?:[0-9]+|[1-9][0-9]{0,2}(?:,[0-9]{3})+)(?:\.[0-9]{1,20})?$')
    :RegExp(r'^(?:[0-9]+|[1-9][0-9]{0,2}(?:\.[0-9]{3})+)(?:,[0-9]{1,20})?$');
  if(!pattern.hasMatch(unsigned))return null;
  final separator=convention==DecimalConvention.dot?'.':',';
  final parts=unsigned.split(separator);
  final integral=parts[0].replaceAll(convention==DecimalConvention.dot?',':'.','');
  final fraction=parts.length==2?parts[1]:'';
  if(integral.length>15)return null;
  if(fraction.length<=4){
    return '${negative?'-':''}$integral${fraction.isEmpty?'':'.$fraction'}';
  }
  final base=BigInt.from(10);
  final fractionBase=base.pow(fraction.length);
  final absolute=BigInt.parse(integral)*fractionBase+BigInt.parse(fraction);
  final divisor=base.pow(fraction.length-4);
  final rounded=(absolute+divisor~/BigInt.from(2))~/divisor;
  final difference=(absolute-rounded*divisor).abs();
  // Any meaningful fifth decimal, e.g. 5.95251, is rejected.
  if(difference*base.pow(10)>fractionBase)return null;
  final major=(rounded~/BigInt.from(10000)).toString();
  final minor=(rounded%BigInt.from(10000)).toString().padLeft(4,'0');
  final sign=negative&&rounded!=BigInt.zero?'-':'';
  return '$sign$major.$minor';
}
