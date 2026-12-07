import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Step 044: review a single pending transaction through the authenticated
/// Edge Function. No direct writes to canonical sales tables are permitted.
/// Returns true ONLY after the backend confirms the decision and audit event.
Future<bool> reviewBusinessTransaction({
  required BuildContext context,
  required String businessId,
  required Map<String, dynamic> transaction,
}) async {
  final transactionId = transaction['id'];
  if (transactionId is! String || transactionId.isEmpty ||
      transaction['status'] != 'pending_review') {
    _reviewNotice(context, 'This transaction is not eligible for review. Refresh the list.');
    return false;
  }

  final input = await showDialog<_TransactionReviewInput>(
    context: context,
    builder: (dialogContext) => _ReviewInputDialog(
      transaction: transaction,
    ),
  );
  if (input == null || !context.mounted) return false;
  if (input.decision == 'approved' && transaction['cancelled'] == true) {
    _reviewNotice(context, 'Cancelled transactions cannot be approved.');
    return false;
  }

  final client = Supabase.instance.client;
  final userId = client.auth.currentUser?.id;
  final firstSession = client.auth.currentSession;
  if (userId == null || firstSession == null) {
    _reviewNotice(context, 'Your login expired. Sign in again before reviewing.');
    return false;
  }

  final body = <String, dynamic>{
    'business_id': businessId,
    'transaction_id': transactionId,
    'decision': input.decision,
    'reason': input.reason,
  };

  try {
    // This preflight performs zero writes; the backend checks user/business
    // ownership and pending state before returning.
    final preview = await client.functions.invoke(
      'businesspilot-review-transaction',
      headers: {'Authorization': 'Bearer ${firstSession.accessToken}'},
      body: {...body, 'dry_run': true},
    );
    final preflight = preview.data;
    if (preview.status != 200 ||
        preflight is! Map ||
        preflight['success'] != true ||
        preflight['dry_run'] != true ||
        preflight['database_writes'] != 0 ||
        preflight['business_access'] != 'verified' ||
        preflight['transaction_found'] != true ||
        preflight['transaction_pending_review'] != true ||
        preflight['requested_decision'] != input.decision ||
        preflight['final_decision_not_executed'] != true) {
      throw const FormatException('Review preflight did not pass.');
    }

    if (!context.mounted) return false;
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(input.decision == 'approved'
            ? 'Confirm approval?' : 'Confirm exclusion?'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Transaction: ${transaction['transaction_id'] ?? transactionId}'),
                Text('Amount: ${transaction['currency'] ?? ''} ${transaction['amount'] ?? ''}'),
                const SizedBox(height: 12),
                Text('Reason: ${input.reason}'),
                const SizedBox(height: 12),
                const Text(
                  'This will change financial reporting and create an audit '
                  'event. A matching record may be a legitimate separate '
                  'sale: verify the original source before deciding.',
                ),
                const SizedBox(height: 8),
                const Text(
                  'A successful preflight does NOT guarantee the final '
                  'decision will pass the database duplicate safeguards.',
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(input.decision == 'approved'
                ? 'Confirm approval' : 'Confirm exclusion'),
          ),
        ],
      ),
    );
    if (approved != true || !context.mounted) return false;

    // Re-check session before the state-changing request. Authentication is
    // validated again by the Edge Function and authorization by PostgreSQL.
    final session = client.auth.currentSession;
    if (session == null || client.auth.currentUser?.id != userId) {
      _reviewNotice(context, 'Your session changed. Sign in again and refresh.');
      return false;
    }
    final response = await client.functions.invoke(
      'businesspilot-review-transaction',
      headers: {'Authorization': 'Bearer ${session.accessToken}'},
      body: {...body, 'dry_run': false, 'confirm': true},
    );
    final result = response.data;
    if (response.status != 200 ||
        result is! Map ||
        result['success'] != true ||
        result['dry_run'] != false ||
        result['transaction_id'] != transactionId ||
        result['new_state'] != input.decision ||
        result['previous_state'] != 'pending_review' ||
        result['audit_written'] != true) {
      throw const FormatException('Decision outcome could not be verified.');
    }
    if (context.mounted) {
      _reviewNotice(context,
          'Transaction ${input.decision == 'approved' ? 'approved' : 'excluded'}; audit recorded.');
    }
    return true;
  } on FunctionException {
    if (context.mounted) {
      _reviewNotice(context,
          'Review request failed or was rejected. Refresh the financial '
          'data and review history before trying again.');
    }
    return false;
  } catch (_) {
    if (context.mounted) {
      _reviewNotice(context,
          'The review result is uncertain. Refresh the transaction and '
          'audit history before deciding whether to try again.');
    }
    return false;
  }
}

void _reviewNotice(BuildContext context, String message) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

class _TransactionReviewInput {
  const _TransactionReviewInput(this.decision, this.reason);
  final String decision;
  final String reason;
}

class _ReviewInputDialog extends StatefulWidget {
  const _ReviewInputDialog({required this.transaction});
  final Map<String, dynamic> transaction;

  @override
  State<_ReviewInputDialog> createState() => _ReviewInputDialogState();
}

class _ReviewInputDialogState extends State<_ReviewInputDialog> {
  final TextEditingController _reason = TextEditingController();
  String _decision = 'excluded';
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Review transaction'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Receipt: ${widget.transaction['transaction_id'] ?? 'Not supplied'}'),
              Text('Amount: ${widget.transaction['currency'] ?? ''} ${widget.transaction['amount'] ?? ''}'),
              const SizedBox(height: 14),
              const Text('What should happen to this transaction?'),
              RadioListTile<String>(
                title: const Text('Exclude from reports'),
                subtitle: const Text('Use when the record should not be counted.'),
                value: 'excluded',
                groupValue: _decision,
                onChanged: (v) => setState(() { _decision = v!; _error = null; }),
              ),
              RadioListTile<String>(
                title: const Text('Approve for reports'),
                subtitle: const Text('Include this transaction in financial totals.'),
                value: 'approved',
                groupValue: _decision,
                onChanged: (v) => setState(() { _decision = v!; _error = null; }),
              ),
              TextField(
                controller: _reason,
                maxLength: 1000,
                minLines: 2,
                maxLines: 4,
                onChanged: (_) => setState(() => _error = null),
                decoration: InputDecoration(
                  labelText: 'Reason for decision (12–1000 characters)',
                  hintText: 'Explain what you checked in the source records',
                  errorText: _error,
                  border: const OutlineInputBorder(),
                ),
              ),
              const Text(
                'Check the actual source records before approving or '
                'excluding. Matching amounts alone do not prove duplication.',
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final reason = _reason.text.trim();
            if (reason.length < 12 || reason.length > 1000) {
              setState(() => _error = 'Enter 12–1000 characters.');
              return;
            }
            Navigator.pop(context, _TransactionReviewInput(_decision, reason));
          },
          child: const Text('Check decision'),
        ),
      ],
    );
  }
}
