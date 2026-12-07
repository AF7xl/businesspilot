import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/theme/app_theme.dart';
import 'transaction_review_flow.dart';
import 'pending_review_panel.dart';
import 'review_history_panel.dart';
import '../expenses/expense_insights_page.dart';

enum _Section {
  overview,
  connections,
  sales,
  expenses,
  products,
  analyst,
  reports,
  settings,
}

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.business});

  final Map<String, dynamic> business;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  _Section _selected = _Section.overview;
  // 038E: owner-authorized, read-only analytics RPC.
  bool _loadingAnalytics = false;
  String? _analyticsError;
  List<Map<String, dynamic>> _dailyAnalytics = [];
  int _analyticsRequestId = 0;
  // 042E: read-only Business Data Doctor duplicate candidates.
  bool _loadingDoctor = false;
  String? _doctorError;
  List<Map<String, dynamic>> _duplicateCandidates = [];
  int _doctorRequestId = 0;
  bool _reviewingTransaction = false;
  int _reviewHistoryRevision = 0;
  final Map<String, String> _selectedAnalyticsDate = {};
  bool _testingLoyverse = false;
  String? _loyverseTestMessage;
  bool _loyverseTestPassed = false;
  bool _testingLoyverseApi = false;
  String? _loyverseApiResult;
  bool _loyverseApiPassed = false;
  bool _testingLoyverseReceipts = false;
  String? _receiptsTestResult;
  bool _receiptsTestPassed = false;
  bool _validatingSalesImport = false;
  String? _salesDryRunResult;
  bool _salesDryRunPassed = false;
  bool _salesDryRunReceiptFound = false;
  // Step 11D-B: read-only pagination preview, never imports sales.
  bool _previewingSalesPages = false;
  String? _salesPagesPreviewResult;
  bool _salesPagesPreviewPassed = false;
  // Step 11D-F: bounded batch importer validation; always read-only.
  bool _validatingBatchSync = false;
  String? _batchSyncDryRunResult;
  bool _batchSyncDryRunPassed = false;
  // Step 11D-G: explicitly confirmed first multi-receipt import.
  // Step 11E-D: read-only authenticated CSV preview test.
  bool _testingCsvPreview = false;
  bool _csvPreviewPassed = false;
  String? _csvPreviewResult;
  // Step 11E-E: actual CSV file selection; preview only, never import.
  bool _previewingCsvFile = false;
  bool _csvFilePreviewPassed = false;
  String? _csvFilePreviewResult;
  String? _csvFilePreviewName;
  // Step 11E-F: in-memory manual CSV mapping only. No imports or DB writes.
  List<String> _csvMappingColumns = [];
  Map<String, String?> _csvSelectedMapping = {};
  bool _csvMappingConfirmed = false;
  String? _csvMappingFeedback;
  int _csvMappingRevision = 0;
  // Step 11E-H: persisted mapping metadata only; never saves CSV rows.
  bool _savingCsvMappingTemplate = false;
  String? _csvTemplateSaveFeedback;
  bool _csvTemplateSavePassed = false;
  // Step 11E-I: list and apply previously saved mappings (read-only).
  bool _loadingSavedCsvMappings = false;
  List<Map<String, dynamic>> _savedCsvMappings = [];
  String? _selectedSavedCsvMappingId;
  String? _savedCsvMappingsFeedback;
  bool _savedCsvMappingsFeedbackOk = false;
  int _csvPreviewRevision = 0;
  // Step 11E-L: validate actual row values with the confirmed mapping.
  // CSV contents stay in memory and are sent only to the authorized validator.
  String? _csvSelectedText;
  bool _validatingCsvRows = false;
  String? _csvRowValidationFeedback;
  bool _csvRowValidationPassed = false;
  int _csvRowValidationRevision = 0;
  // Step 11E-M: local interpretation settings (no database writes).
  String _csvValidationDateFormat = 'ISO';
  String _csvValidationDecimalSeparator = '.';
  // Step 11E-Q: prepare metadata only, never save sales.
  bool _preparingCsvJob = false;
  String? _csvPrepareJobFeedback;
  bool _csvPrepareJobPassed = false;
  // Step 11E-T: read-only preview of an already prepared CSV job.
  String? _preparedCsvJobId;
  bool _previewingPreparedCsvJob = false;
  String? _preparedCsvJobPreviewResult;
  bool _preparedCsvJobPreviewPassed = false;
  // Step 11F-S: authenticated, read-only reconciliation API test.
  bool _loadingReconciliationPreview = false;
  bool _loadingReconciliationSecurity = false;
  String? _reconciliationSecurityResult;
  String _otherBusinessIdInput = '';
  bool _testingCrossTenant = false;
  String? _crossTenantResult;
  String? _reconciliationPreviewResult;
  bool _reconciliationPreviewPassed = false;
  List<Map<String, dynamic>> _reconciliationPreviewRows = [];
  // 11F-AB: decision preflight remains strictly read-only.
  bool _testingDecisionPreflight = false;
  String? _decisionPreflightResult;
  bool _testingDecisionGate = false;
  String? _decisionGateResult;

  // Step 11E-V: explicit first CSV import, never automatic.
  bool _executingCsvJob = false;
  bool _csvJobImportPassed = false;
  String? _csvJobImportResult;

  static const Map<String, String> _csvMappingFieldLabels = {
    'transaction_id': 'Receipt / transaction ID *',
    'transaction_date': 'Transaction date *',
    'total_amount': 'Sales total *',
    'tax_amount': 'Tax amount',
    'discount_amount': 'Discount amount',
    'currency': 'Currency',
    'store': 'Store / branch',
    'payment_method': 'Payment method',
    'transaction_type': 'Sale / refund type',
    'product_name': 'Product name',
    'quantity': 'Quantity',
    'unit_price': 'Unit price',
  };

  bool _importingSalesBatch = false;
  String? _salesBatchImportResult;
  bool _salesBatchImportPassed = false;
  int? _lastBatchDryRunReceiptCount;

  bool _importingOneReceipt = false;
  String? _firstSalesImportResult;
  bool _firstSalesImportPassed = false;
  bool _inspectingLoyverseReceipt = false;
  String? _receiptInspectionResult;
  bool _receiptInspectionPassed = false;
  bool _syncingLoyverseProducts = false;
  String? _productSyncResult;
  bool _productSyncPassed = false;
  bool _loadingLoyverseStatus = false;
  String _loyverseStatus = 'loading';
  String? _loyverseStatusError;
  DateTime? _loyverseConnectedAt;
  DateTime? _loyverseLastSyncedAt;
  DateTime? _loyverseTokenExpiresAt;
  int _statusRequestNumber = 0;

  // Step 10B-D: owner-scoped, read-only product catalog.
  static const int _productsPageSize = 25;
  int _productsPage = 0;
  bool _loadingProducts = false;
  String? _productsError;
  List<Map<String, dynamic>> _products = [];
  Map<String, List<Map<String, dynamic>>> _variantsByProduct = {};
  bool _hasMoreProducts = false;
  int _productsRequestNumber = 0;

  @override
  void initState() {
    super.initState();
    _loadLoyverseStatus();
    _loadAnalytics();
    _loadDuplicateCandidates();
  }

  Future<void> _loadLoyverseStatus() async {
    final requestNumber = ++_statusRequestNumber;
    if (!mounted) return;
    setState(() {
      _loadingLoyverseStatus = true;
      _loyverseStatusError = null;
    });

    try {
      final businessId = widget.business['id'];
      final client = Supabase.instance.client;
      if (client.auth.currentSession == null) {
        throw StateError('Sign in again to view connection status.');
      }
      if (businessId is! String || businessId.isEmpty) {
        throw StateError('Business ID is missing.');
      }

      // This RPC checks auth.uid() against businesses.owner_id and
      // returns ONLY safe metadata, never tokens or Vault references.
      final raw = await client.rpc(
        'get_loyverse_connection_status',
        params: {'p_business_id': businessId},
      );
      if (raw is! Map) {
        throw const FormatException('Unexpected connection-status response.');
      }
      final status = raw['status'];
      const statuses = {
        'not_connected',
        'pending',
        'connected',
        'error',
        'disconnected',
      };
      if (status is! String || !statuses.contains(status)) {
        throw const FormatException('Unknown connection status.');
      }
      DateTime? parseDate(Object? value) =>
          value is String ? DateTime.tryParse(value)?.toLocal() : null;

      if (!mounted || requestNumber != _statusRequestNumber) return;
      setState(() {
        _loyverseStatus = status;
        _loyverseConnectedAt = parseDate(raw['connected_at']);
        _loyverseLastSyncedAt = parseDate(raw['last_synced_at']);
        _loyverseTokenExpiresAt = parseDate(raw['token_expires_at']);
      });
    } catch (_) {
      if (!mounted || requestNumber != _statusRequestNumber) return;
      setState(() {
        _loyverseStatus = 'unknown';
        _loyverseConnectedAt = null;
        _loyverseLastSyncedAt = null;
        _loyverseTokenExpiresAt = null;
        _loyverseStatusError =
        'Could not load connection status. Check your session and try again.';
      });
    } finally {
      if (mounted && requestNumber == _statusRequestNumber) {
        setState(() => _loadingLoyverseStatus = false);
      }
    }
  }

  // Read-only: rows are returned only for the authenticated business owner.
  // Never query the backend-only canonical financial table from Flutter.
  Future<void> _loadAnalytics() async {
    final requestId = ++_analyticsRequestId;
    if (!mounted) return;
    setState(() {
      _loadingAnalytics = true;
      _analyticsError = null;
    });

    try {
      final client = Supabase.instance.client;
      final businessId = widget.business['id'];
      if (client.auth.currentSession == null) {
        throw StateError('Please sign in again.');
      }
      if (businessId is! String || businessId.isEmpty) {
        throw StateError('A business must be selected.');
      }

      final today = DateTime.now();
      final from = today.subtract(const Duration(days: 29));
      String isoDate(DateTime date) =>
          '${date.year.toString().padLeft(4, '0')}-'
              '${date.month.toString().padLeft(2, '0')}-'
              '${date.day.toString().padLeft(2, '0')}';

      final raw = await client.rpc(
        'get_business_daily_analytics',
        params: {
          'p_business_id': businessId,
          'p_from': isoDate(from),
          'p_to': isoDate(today),
        },
      );

      if (raw is! List) {
        throw const FormatException('Invalid analytics response.');
      }
      final rows = <Map<String, dynamic>>[];
      for (final item in raw) {
        if (item is! Map) {
          throw const FormatException('Invalid daily analytics row.');
        }
        final row = Map<String, dynamic>.from(item);
        if (row['transaction_date'] is! String ||
            row['currency'] is! String ||
            (row['currency'] as String).length != 3) {
          throw const FormatException('Missing analytics date or currency.');
        }
        for (final field in const [
          'total_transactions',
          'pending_review_count',
          'approved_sales_count',
          'approved_refunds_count',
          'gross_sales',
          'refund_amount',
          'net_sales',
        ]) {
          final number = num.tryParse('${row[field]}');
          if (number == null || !number.isFinite) {
            throw FormatException('Invalid analytics value: $field');
          }
          row[field] = number;
        }
        rows.add(row);
      }

      if (!mounted || requestId != _analyticsRequestId) return;
      setState(() => _dailyAnalytics = rows);
    } catch (_) {
      if (!mounted || requestId != _analyticsRequestId) return;
      setState(() {
        _analyticsError =
        'Unable to load approved financial data. Verify the staging '
            'analytics RPC, your login, and the business connection.';
        _dailyAnalytics = [];
      });
    } finally {
      if (mounted && requestId == _analyticsRequestId) {
        setState(() => _loadingAnalytics = false);
      }
    }
  }

  String _analyticsMoney(num value, String currency) =>
      '$currency ${value.toStringAsFixed(2)}';

  Widget _analyticsMetric(String title, String value, String note, IconData icon) {
    return Container(
      width: 230,
      padding: const EdgeInsets.all(16),
      decoration: _cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(title,
                    style: const TextStyle(
                        fontSize: 12, color: AppColors.muted)),
              ),
              Icon(icon, color: AppColors.blue, size: 19),
            ],
          ),
          const SizedBox(height: 12),
          Text(value,
              style: const TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                  color: AppColors.navy)),
          const SizedBox(height: 6),
          Text(note,
              style: const TextStyle(
                  fontSize: 11, color: AppColors.muted)),
        ],
      ),
    );
  }

  // Only the authenticated owner can call this backend RPC.
  // It returns possible matches, never proven duplicates.
  Future<void> _loadDuplicateCandidates() async {
    final requestId = ++_doctorRequestId;
    if (!mounted) return;
    setState(() {
      _loadingDoctor = true;
      _doctorError = null;
    });
    try {
      final client = Supabase.instance.client;
      final businessId = widget.business['id'];
      if (client.auth.currentSession == null) {
        throw StateError('Sign in again to view warnings.');
      }
      if (businessId is! String || businessId.isEmpty) {
        throw StateError('Business ID is missing.');
      }
      final now = DateTime.now();
      final from = now.subtract(const Duration(days: 29));
      String dateString(DateTime d) =>
          '${d.year.toString().padLeft(4, '0')}-'
              '${d.month.toString().padLeft(2, '0')}-'
              '${d.day.toString().padLeft(2, '0')}';
      final raw = await client.rpc(
        'get_business_duplicate_candidates',
        params: {
          'p_business_id': businessId,
          'p_from': dateString(from),
          'p_to': dateString(now),
        },
      );
      if (raw is! List || raw.length > 101) {
        throw const FormatException('Invalid duplicate warning response.');
      }
      final results = <Map<String, dynamic>>[];
      for (final item in raw) {
        if (item is! Map) {
          throw const FormatException('Invalid warning item.');
        }
        final entry = Map<String, dynamic>.from(item);
        if (entry['transaction_date'] is! String ||
            entry['currency'] is! String ||
            entry['finding'] != 'POSSIBLE_DUPLICATE_REVIEW_REQUIRED' ||
            entry['first_status'] != 'pending_review' ||
            entry['second_status'] != 'pending_review' ||
            entry['first_transaction_id'] is! String ||
            entry['second_transaction_id'] is! String) {
          throw const FormatException('Invalid duplicate warning fields.');
        }
        final amount = num.tryParse('${entry['total_amount']}');
        if (amount == null || !amount.isFinite || amount < 0) {
          throw const FormatException('Invalid duplicate warning amount.');
        }
        entry['total_amount'] = amount;
        results.add(entry);
      }
      if (!mounted || requestId != _doctorRequestId) return;
      setState(() => _duplicateCandidates = results);
    } catch (_) {
      if (!mounted || requestId != _doctorRequestId) return;
      setState(() {
        _doctorError =
        'Could not check for possible duplicate sales. Please try again.';
        _duplicateCandidates = [];
      });
    } finally {
      if (mounted && requestId == _doctorRequestId) {
        setState(() => _loadingDoctor = false);
      }
    }
  }

  // Step 043G: Owner-scoped read-only comparison. No decisions or writes.
  Future<void> _compareDuplicatePair(Map<String, dynamic> candidate) async {
    final businessId = widget.business['id'];
    final firstId = candidate['first_transaction_id'];
    final secondId = candidate['second_transaction_id'];
    if (businessId is! String || firstId is! String || secondId is! String) {
      return;
    }

    // Progress dialog prevents repeated taps while loading.
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => const AlertDialog(
        content: Row(children: [
          CircularProgressIndicator(),
          SizedBox(width: 16),
          Expanded(child: Text('Loading transaction details…')),
        ]),
      ),
    );

    Map<String, dynamic>? result;
    String? failure;
    try {
      final client = Supabase.instance.client;
      if (client.auth.currentSession == null) {
        throw StateError('Your session has expired. Please sign in again.');
      }
      final raw = await client.rpc(
        'get_business_transaction_comparison',
        params: {
          'p_business_id': businessId,
          'p_first_transaction_id': firstId,
          'p_second_transaction_id': secondId,
        },
      );
      if (raw is! Map || raw['success'] != true ||
          raw['database_writes'] != 0 ||
          raw['first_transaction'] is! Map ||
          raw['second_transaction'] is! Map) {
        throw const FormatException('Unexpected comparison response.');
      }
      final first = Map<String, dynamic>.from(raw['first_transaction'] as Map);
      final second = Map<String, dynamic>.from(raw['second_transaction'] as Map);
      if (first['id'] != firstId || second['id'] != secondId) {
        throw const FormatException('Comparison transactions do not match.');
      }
      result = Map<String, dynamic>.from(raw);
    } catch (_) {
      failure = 'Unable to load these transactions. Check your session and '
          'the staging comparison API, then try again.';
    }

    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
    if (failure != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(failure)),
      );
      return;
    }

    final comparison = result!;
    final first = Map<String, dynamic>.from(
        comparison['first_transaction'] as Map);
    final second = Map<String, dynamic>.from(
        comparison['second_transaction'] as Map);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Compare possible matching sales'),
        content: SizedBox(
          width: 690,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Matching details are clues, not proof that the '
                    'two records are the same sale.'),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    _comparisonTransactionCard('Transaction A', first),
                    _comparisonTransactionCard('Transaction B', second),
                  ],
                ),
                const SizedBox(height: 14),
                Text('Different sources: '
                    '${comparison['different_sources'] == true ? 'Yes' : 'No'}'),
                Text('Same date: '
                    '${comparison['same_date'] == true ? 'Yes' : 'No'}'),
                Text('Same amount: '
                    '${comparison['same_amount'] == true ? 'Yes' : 'No'}'),
                Text('Same currency: '
                    '${comparison['same_currency'] == true ? 'Yes' : 'No'}'),
                Text('Same sale type: '
                    '${comparison['same_type'] == true ? 'Yes' : 'No'}'),
                const SizedBox(height: 14),
                const Text('No transaction has been approved, excluded, '
                    'merged or removed by this comparison.'),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _reviewingTransaction ? null : () {
              Navigator.of(dialogContext).pop();
              _reviewDuplicateTransaction(first);
            },
            child: const Text('Review A'),
          ),
          TextButton(
            onPressed: _reviewingTransaction ? null : () {
              Navigator.of(dialogContext).pop();
              _reviewDuplicateTransaction(second);
            },
            child: const Text('Review B'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close comparison'),
          ),
        ],
      ),
    );
  }

  // Step 044: one review at a time; only the verified backend response
  // counts as completed. Reload all read-only panels even after uncertainty.
  Future<void> _reviewDuplicateTransaction(Map<String, dynamic> transaction) async {
    if (_reviewingTransaction || !mounted) return;
    final businessId = widget.business['id'];
    if (businessId is! String || businessId.isEmpty) return;
    setState(() => _reviewingTransaction = true);
    try {
      await reviewBusinessTransaction(
        context: context,
        businessId: businessId,
        transaction: transaction,
      );
    } finally {
      if (mounted) {
        setState(() {
          _reviewingTransaction = false;
          _reviewHistoryRevision += 1;
        });
        await _loadAnalytics();
        await _loadDuplicateCandidates();
      }
    }
  }

  Widget _comparisonTransactionCard(
      String heading, Map<String, dynamic> row) {
    final source = row['source_kind'] == 'pos_api'
        ? 'POS system'
        : row['source_kind'] == 'spreadsheet'
        ? 'Spreadsheet'
        : 'Other data source';
    final amount = num.tryParse('${row['amount']}');
    final currency = row['currency'] is String ? row['currency'] as String : '';
    final formatted = amount != null && amount.isFinite
        ? _analyticsMoney(amount, currency)
        : 'Amount unavailable';
    String detail(String title, Object? value) =>
        '$title: ${value == null || '$value'.trim().isEmpty ? 'Not provided' : value}';
    return Container(
      width: 310,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(heading, style: const TextStyle(
              fontWeight: FontWeight.w800, color: AppColors.navy)),
          const SizedBox(height: 7),
          Text(source, style: const TextStyle(color: AppColors.muted)),
          const SizedBox(height: 6),
          Text(formatted, style: const TextStyle(
              fontSize: 19, fontWeight: FontWeight.w800,
              color: AppColors.navy)),
          const SizedBox(height: 9),
          Text(detail('Date', row['date'])),
          Text(detail('Source receipt ID', row['transaction_id'])),
          Text(detail('Type', row['type'])),
          Text(detail('Review status', row['status'])),
          Text(detail('Store', row['store'])),
          Text(detail('Payment method', row['payment_method'])),
        ],
      ),
    );
  }

  Widget _duplicateWarningsPanel() {
    final limited = _duplicateCandidates.length > 100;
    final visible = _duplicateCandidates.take(5).toList();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: _cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              const Text('Needs attention',
                  style: TextStyle(fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: AppColors.navy)),
              OutlinedButton.icon(
                onPressed: _loadingDoctor ? null : _loadDuplicateCandidates,
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('Check again'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'Possible duplicate sales from different data sources, '
                'based on matching date, amount, currency and sale type. '
                'These are not confirmed duplicates.',
            style: TextStyle(fontSize: 13, color: AppColors.muted),
          ),
          const SizedBox(height: 14),
          if (_loadingDoctor)
            const LinearProgressIndicator()
          else if (_doctorError != null)
            Text(_doctorError!,
                style: const TextStyle(color: Colors.redAccent))
          else if (_duplicateCandidates.isEmpty)
              const Text(
                'No possible duplicates found in the last 30 days using '
                    'this basic rule. This does not mean all your data is error-free.',
                style: TextStyle(fontSize: 13, color: AppColors.muted),
              )
            else ...[
                Text(
                  limited
                      ? 'At least 101 possible matching pairs found.'
                      : '${_duplicateCandidates.length} possible matching pair(s) found.',
                  style: const TextStyle(fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy),
                ),
                if (limited)
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text('Results are limited. More matches may exist.',
                        style: TextStyle(fontSize: 12, color: Colors.deepOrange)),
                  ),
                const SizedBox(height: 10),
                ...visible.map((row) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF8ED),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFFFDFC2)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Possible matching transactions · '
                              '${_analyticsMoney(row['total_amount'] as num, row['currency'] as String)}',
                          style: const TextStyle(fontSize: 14,
                              fontWeight: FontWeight.w700, color: AppColors.navy),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Date: ${row['transaction_date']} · '
                              'Type: ${row['transaction_type'] == 'REFUND' ? 'Refund' : 'Sale'}',
                          style: const TextStyle(fontSize: 12, color: AppColors.muted),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Two unreviewed records may refer to the same transaction. '
                              'Check both sources before deciding.',
                          style: TextStyle(fontSize: 12, color: AppColors.muted),
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          onPressed: () => _compareDuplicatePair(row),
                          icon: const Icon(Icons.compare_arrows, size: 17),
                          label: const Text('Compare transactions'),
                        ),
                      ],
                    ),
                  ),
                )),
                if (_duplicateCandidates.length > visible.length)
                  const Text(
                    'Showing the first 5 matching pairs. Review all potential '
                        'duplicates in the reconciliation workflow.',
                    style: TextStyle(fontSize: 12, color: AppColors.muted),
                  ),
              ],
          const SizedBox(height: 10),
          const Text(
            'No records have been automatically changed, combined or removed.',
            style: TextStyle(fontSize: 12, color: AppColors.muted),
          ),
        ],
      ),
    );
  }

  Widget _analyticsSummaryPanel() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 10,
          children: [
            const Text('Your sales · Last 30 days',
                style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: AppColors.navy)),
            OutlinedButton.icon(
              onPressed: _loadingAnalytics ? null : _loadAnalytics,
              icon: const Icon(Icons.refresh, size: 17),
              label: const Text('Refresh'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_loadingAnalytics)
          const LinearProgressIndicator()
        else if (_analyticsError != null)
          Text(_analyticsError!,
              style: const TextStyle(color: Colors.redAccent))
        else if (_dailyAnalytics.isEmpty)
            const Text(
              'No canonical transactions in the last 30 days. '
                  'This does not confirm that the data source is synchronized.',
              style: TextStyle(color: AppColors.muted),
            )
          else
            ..._analyticsCurrencyGroups(),
      ],
    );
  }

  // 039: Read-only, interactive chart. Render only dates returned by the API.
  // Missing dates are unknown, not verified zero-sales days.
  Widget _dailySalesChart(String currency, List<Map<String, dynamic>> rows) {
    final daily = <String, Map<String, num>>{};
    for (final row in rows) {
      final date = row['transaction_date'] as String;
      final values = daily.putIfAbsent(date, () => {
        'net_sales': 0,
        'gross_sales': 0,
        'refund_amount': 0,
        'pending_review_count': 0,
      });
      for (final field in values.keys.toList()) {
        values[field] = values[field]! + (row[field] as num);
      }
    }
    final dates = daily.keys.toList()..sort();
    if (dates.isEmpty) return const SizedBox.shrink();
    final maxAbs = dates.fold<double>(0, (max, date) {
      final magnitude = (daily[date]!['net_sales']!).abs().toDouble();
      return magnitude > max ? magnitude : max;
    });
    final selected = _selectedAnalyticsDate[currency];
    final activeDate = dates.contains(selected) ? selected! : dates.last;
    final active = daily[activeDate]!;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: _cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Sales each day',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800,
                  color: AppColors.navy)),
          const SizedBox(height: 5),
          const Text('Tap a day to see its sales. Make sure your data is up to date.',
              style: TextStyle(fontSize: 12, color: AppColors.muted)),
          const SizedBox(height: 16),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: dates.map((date) {
                final value = daily[date]!['net_sales']!.toDouble();
                final height = maxAbs == 0 ? 0.0 : value.abs() / maxAbs * 86;
                final activeBar = date == activeDate;
                return Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => setState(() => _selectedAnalyticsDate[currency] = date),
                    child: SizedBox(
                      width: 66,
                      child: Column(
                        children: [
                          SizedBox(
                            height: 91,
                            child: Align(
                              alignment: Alignment.bottomCenter,
                              child: Container(
                                width: 34,
                                height: value >= 0 ? (height < 3 ? 3 : height) : 3,
                                decoration: BoxDecoration(
                                  color: activeBar ? AppColors.blue : const Color(0xFF9CB8E8),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                              ),
                            ),
                          ),
                          Container(height: 1, color: AppColors.border),
                          SizedBox(
                            height: 91,
                            child: Align(
                              alignment: Alignment.topCenter,
                              child: Container(
                                width: 34,
                                height: value < 0 ? (height < 3 ? 3 : height) : 0,
                                decoration: BoxDecoration(
                                  color: const Color(0xFFCB665B),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(date.substring(5),
                              style: TextStyle(fontSize: 11,
                                  color: activeBar ? AppColors.blue : AppColors.muted,
                                  fontWeight: activeBar ? FontWeight.w800 : FontWeight.w500)),
                        ],
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 12),
          Text('$activeDate · ${_analyticsMoney(active['net_sales']!, currency)} net',
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700,
                  color: AppColors.navy)),
          const SizedBox(height: 5),
          Text('Gross ${_analyticsMoney(active['gross_sales']!, currency)}  ·  '
              'Refunds ${_analyticsMoney(active['refund_amount']!, currency)}  ·  '
              'Pending ${active['pending_review_count']!.toInt()}',
              style: const TextStyle(fontSize: 12, color: AppColors.muted)),
          const SizedBox(height: 8),
          const Text('Only dates with recorded transactions appear. Missing dates are not assumed to be zero.',
              style: TextStyle(fontSize: 11, color: AppColors.muted)),
        ],
      ),
    );
  }

  List<Widget> _analyticsCurrencyGroups() {
    // Never aggregate money from different currencies.
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final row in _dailyAnalytics) {
      groups.putIfAbsent(row['currency'] as String, () => []).add(row);
    }
    final currencies = groups.keys.toList()..sort();
    return currencies.map((currency) {
      final rows = groups[currency]!;
      num sum(String field) =>
          rows.fold<num>(0, (total, row) => total + (row[field] as num));
      final pending = sum('pending_review_count').toInt();
      final approvedCount = sum('approved_sales_count').toInt();
      final gross = sum('gross_sales');
      final refunds = sum('refund_amount');
      final net = sum('net_sales');
      return Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('$currency reporting',
                style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.navy)),
            const SizedBox(height: 10),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                _analyticsMetric('Approved net sales',
                    _analyticsMoney(net, currency),
                    'Approved, non-cancelled sales less refunds',
                    Icons.payments_outlined),
                _analyticsMetric('Gross approved sales',
                    _analyticsMoney(gross, currency),
                    '$approvedCount approved sale(s)',
                    Icons.shopping_bag_outlined),
                _analyticsMetric('Approved refunds',
                    _analyticsMoney(refunds, currency),
                    '${sum('approved_refunds_count').toInt()} refund(s)',
                    Icons.assignment_return_outlined),
                _analyticsMetric('Pending review', '$pending',
                    'Not counted as approved revenue',
                    Icons.rule_outlined),
              ],
            ),
            const SizedBox(height: 16),
            _dailySalesChart(currency, rows),
            if (pending > 0) ...[
              const SizedBox(height: 10),
              Text(
                '$pending transaction(s) need reconciliation. '
                    'Financial totals exclude these pending records.',
                style: const TextStyle(
                    fontSize: 12, color: AppColors.muted),
              ),
            ],
          ],
        ),
      );
    }).toList();
  }

  Future<void> _loadProducts({int page = 0}) async {
    final requestNumber = ++_productsRequestNumber;
    if (!mounted) return;
    setState(() {
      _loadingProducts = true;
      _productsError = null;
    });
    try {
      final businessId = widget.business['id'];
      final client = Supabase.instance.client;
      if (client.auth.currentSession == null) {
        throw StateError('Sign in to view your products.');
      }
      if (businessId is! String || businessId.isEmpty) {
        throw StateError('Business ID is missing.');
      }

      // Explicit business filter AND database RLS protect tenant isolation.
      final start = page * _productsPageSize;
      final fetched = await client
          .from('pos_products')
          .select('id,name,description,category_id,is_deleted,updated_at')
          .eq('business_id', businessId)
          .eq('provider', 'loyverse')
          .eq('is_deleted', false)
          .order('name', ascending: true)
          .order('id', ascending: true)
          .range(start, start + _productsPageSize);

      final rows =
      (fetched as List)
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();
      final hasMore = rows.length > _productsPageSize;
      final visible = rows.take(_productsPageSize).toList();
      final ids = visible.map((row) => row['id'] as String).toList();
      final variants = <String, List<Map<String, dynamic>>>{};
      for (final id in ids) {
        variants[id] = [];
      }
      if (ids.isNotEmpty) {
        // These rows are also RLS-scoped. Fetch per-page variants only.
        // Initial pilot supports at most 1000 variants per displayed page.
        final fetchedVariants = await client
            .from('pos_product_variants')
            .select(
          'product_id,sku,barcode,default_price,option1_value,option2_value,option3_value',
        )
            .eq('business_id', businessId)
            .eq('provider', 'loyverse')
            .eq('is_deleted', false)
            .inFilter('product_id', ids)
            .limit(1001);
        if (fetchedVariants.length > 1000) {
          throw const FormatException(
            'This page contains too many variants for the pilot viewer.',
          );
        }
        for (final raw in fetchedVariants) {
          final variant = Map<String, dynamic>.from(raw as Map);
          final productId = variant['product_id'];
          if (productId is String && variants.containsKey(productId)) {
            variants[productId]!.add(variant);
          }
        }
      }

      if (!mounted || requestNumber != _productsRequestNumber) return;
      setState(() {
        _products = visible;
        _variantsByProduct = variants;
        _productsPage = page;
        _hasMoreProducts = hasMore;
      });
    } catch (_) {
      if (!mounted || requestNumber != _productsRequestNumber) return;
      setState(() {
        _productsError =
        'Unable to load products. Check your session and database permissions, then retry.';
      });
    } finally {
      if (mounted && requestNumber == _productsRequestNumber) {
        setState(() => _loadingProducts = false);
      }
    }
  }

  String _formatConnectionDate(DateTime? date) {
    if (date == null) return 'Not yet';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(date.day)}/${two(date.month)}/${date.year} '
        '${two(date.hour)}:${two(date.minute)}';
  }

  bool get _loyverseTokenExpired =>
      _loyverseTokenExpiresAt != null &&
          !_loyverseTokenExpiresAt!.isAfter(DateTime.now());

  String get _loyverseStatusLabel {
    if (_loadingLoyverseStatus && _loyverseStatus == 'loading') {
      return 'Checking connection…';
    }
    if (_loyverseStatusError != null) return 'Status unavailable';
    switch (_loyverseStatus) {
      case 'connected':
        return _loyverseTokenExpired
            ? 'Connected · token expired'
            : 'Connected';
      case 'not_connected':
        return 'Not connected';
      case 'pending':
        return 'Connection pending';
      case 'error':
        return 'Connection error';
      case 'disconnected':
        return 'Disconnected';
      default:
        return 'Checking connection…';
    }
  }

  Future<void> _testLoyverseStart() async {
    if (_testingLoyverse) return;
    setState(() {
      _testingLoyverse = true;
      _loyverseTestMessage = null;
      _loyverseTestPassed = false;
    });

    try {
      final client = Supabase.instance.client;
      final session = client.auth.currentSession;
      final businessId = widget.business['id'];

      if (session == null) {
        throw StateError('You are signed out. Sign in again.');
      }
      if (businessId is! String || businessId.isEmpty) {
        throw StateError('Your business ID could not be found.');
      }

      final response = await client.functions.invoke(
        'loyverse-start',
        headers: {'Authorization': 'Bearer ${session.accessToken}'},
        body: {'business_id': businessId},
      );

      final data = response.data;
      final responseMap = data is Map ? data : null;
      final authorizationUrl = responseMap?['authorization_url'];

      if (response.status != 200 ||
          authorizationUrl is! String ||
          !authorizationUrl.startsWith(
            'https://api.loyverse.com/oauth/authorize?',
          )) {
        final message =
            responseMap?['error'] ??
                'Unexpected response (HTTP ${response.status}).';
        throw StateError('$message');
      }

      // Do not print or automatically open the short-lived OAuth URL.
      if (!mounted) return;
      setState(() {
        _loyverseTestPassed = true;
        _loyverseTestMessage =
        'Authorization start passed. A temporary state was created. '
            'No POS account was connected.';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loyverseTestPassed = false;
        _loyverseTestMessage = 'Test failed: $error';
      });
    } finally {
      if (mounted) setState(() => _testingLoyverse = false);
    }
  }

  // Calls our authenticated Edge Function, never Loyverse directly.
  // The Edge Function checks business ownership before using Vault.
  Future<void> _testLoyverseApi() async {
    if (_testingLoyverseApi) return;

    setState(() {
      _testingLoyverseApi = true;
      _loyverseApiResult = null;
      _loyverseApiPassed = false;
    });

    try {
      final client = Supabase.instance.client;
      final session = client.auth.currentSession;
      final businessId = widget.business['id'];

      if (session == null) {
        throw StateError('Your session expired. Please sign in again.');
      }
      if (businessId is! String || businessId.isEmpty) {
        throw StateError('Your business ID could not be found.');
      }

      final response = await client.functions.invoke(
        'loyverse-test-api',
        headers: {'Authorization': 'Bearer ${session.accessToken}'},
        body: {'business_id': businessId},
      );

      final data = response.data;
      if (data is! Map ||
          response.status != 200 ||
          data['success'] != true ||
          data['api_connected'] != true) {
        throw StateError('The secure API test did not succeed.');
      }

      final count = data['returned_items'];
      if (count is! int || count < 0 || count > 1) {
        throw StateError('Unexpected item count from the test endpoint.');
      }

      if (!mounted) return;
      _loadLoyverseStatus();
      setState(() {
        _loyverseApiPassed = true;
        _loyverseApiResult =
        'Loyverse API verified successfully. '
            'The read-only items endpoint returned $count item(s). '
            'No products were imported or changed.';
      });
    } on FunctionException catch (error) {
      if (!mounted) return;
      setState(() {
        _loyverseApiResult =
        'API test failed (HTTP ${error.status}). '
            'Check the loyverse-test-api Edge Function logs.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loyverseApiResult =
        'Unable to verify Loyverse API access. '
            'Check the function logs and your connection status.';
      });
    } finally {
      if (mounted) {
        setState(() => _testingLoyverseApi = false);
      }
    }
  }

  // Step 11B: read-only receipt test. No sales data is saved here.
  // The user JWT goes to our Edge Function; Loyverse credentials never
  // leave the backend. The response contains no receipt/customer IDs.
  Future<void> _testLoyverseReceipts() async {
    if (_testingLoyverseReceipts) return;
    setState(() {
      _testingLoyverseReceipts = true;
      _receiptsTestResult = null;
      _receiptsTestPassed = false;
    });

    try {
      final client = Supabase.instance.client;
      final session = client.auth.currentSession;
      final businessId = widget.business['id'];
      if (session == null) {
        throw StateError('Sign in again to test Loyverse receipts.');
      }
      if (businessId is! String || businessId.isEmpty) {
        throw StateError('Business ID is missing.');
      }

      final response = await client.functions.invoke(
        'loyverse-test-receipts',
        headers: {'Authorization': 'Bearer ${session.accessToken}'},
        body: {'business_id': businessId},
      );
      final data = response.data;
      if (response.status != 200 ||
          data is! Map ||
          data['success'] != true ||
          data['api_connected'] != true ||
          data['endpoint'] != 'receipts' ||
          data['database_writes'] != 0) {
        throw const FormatException('Receipt test did not pass.');
      }
      final count = data['receipts_returned'];
      if (count is! int || count < 0 || count > 1) {
        throw const FormatException('Unexpected receipt count.');
      }

      String message;
      if (count == 0) {
        message =
        'Loyverse Receipts API verified. No receipts were '
            'returned from this one-record test. No sales were saved.';
      } else {
        final sample = data['sample'];
        if (sample is! Map ||
            (sample['receipt_type'] != 'SALE' &&
                sample['receipt_type'] != 'REFUND')) {
          throw const FormatException('Unexpected receipt sample.');
        }
        final type = sample['receipt_type'] as String;
        final cancelled = sample['is_cancelled'] == true;
        final itemCount = sample['line_items_count'];
        final paymentCount = sample['payments_count'];
        message =
        'Loyverse Receipts API verified. '
            'Sample type: $type${cancelled ? ' (cancelled)' : ''}. '
            'Line items: ${itemCount is int ? itemCount : 'unknown'}. '
            'Payments: ${paymentCount is int ? paymentCount : 'unknown'}. '
            'No sales were saved.';
      }

      if (!mounted) return;
      setState(() {
        _receiptsTestPassed = true;
        _receiptsTestResult = message;
      });
    } on FunctionException catch (error) {
      if (!mounted) return;
      setState(() {
        _receiptsTestResult =
        'Receipt API test failed (HTTP ${error.status}). '
            'Check the loyverse-test-receipts function logs. '
            'No sales were imported.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _receiptsTestResult =
        'Could not verify Loyverse receipts. Check your POS '
            'connection and Edge Function logs. No sales were imported.';
      });
    } finally {
      if (mounted) {
        setState(() => _testingLoyverseReceipts = false);
      }
    }
  }

  // Step 11C-C: Read-only inspection of the newest Loyverse receipt.
  // The Edge Function returns only structural checks, not receipt IDs,
  // customer details, payment identifiers, or POS credentials.
  Future<void> _inspectLoyverseReceipt() async {
    if (_inspectingLoyverseReceipt) return;
    setState(() {
      _inspectingLoyverseReceipt = true;
      _receiptInspectionResult = null;
      _receiptInspectionPassed = false;
    });

    try {
      final client = Supabase.instance.client;
      final session = client.auth.currentSession;
      final businessId = widget.business['id'];
      if (session == null) {
        throw StateError('Sign in again to inspect Loyverse receipts.');
      }
      if (businessId is! String || businessId.isEmpty) {
        throw StateError('Business ID is missing.');
      }

      final response = await client.functions.invoke(
        'loyverse-inspect-receipt',
        headers: {'Authorization': 'Bearer ${session.accessToken}'},
        body: {'business_id': businessId},
      );
      final data = response.data;
      if (response.status != 200 ||
          data is! Map ||
          data['success'] != true ||
          data['database_writes'] != 0) {
        throw const FormatException('Receipt inspection failed.');
      }

      final count = data['receipts_returned'];
      if (count is! int || count < 0 || count > 1) {
        throw const FormatException('Invalid inspection count.');
      }

      String message;
      if (count == 0) {
        message =
        'Inspection succeeded, but no receipt was returned. '
            'Complete a test sale in Loyverse and try again. '
            'Database writes: 0.';
      } else {
        final receipt = data['receipt'];
        final items = data['line_items'];
        final payments = data['payments'];
        if (receipt is! Map || items is! Map || payments is! Map) {
          throw const FormatException('Missing receipt inspection sections.');
        }
        final itemFields = items['first_item_fields'];
        final paymentFields = payments['first_payment_fields'];
        if (itemFields != null && itemFields is! Map ||
            paymentFields != null && paymentFields is! Map) {
          throw const FormatException('Invalid field inspection results.');
        }
        String check(Object? value) => value == true ? 'YES' : 'NO';
        String fields(Object? value) {
          if (value is! Map) return 'No sample available';
          return value.entries
              .map((entry) => '${entry.key}: ${check(entry.value)}')
              .join('\n');
        }

        message =
        'RECEIPT MAPPING INSPECTION\n'
            'Type: ${receipt['type']}\n'
            'Receipt number present: ${check(receipt['receipt_number_present'])}\n'
            'Receipt date valid: ${check(receipt['receipt_date_valid'])}\n'
            'Created at valid: ${check(receipt['created_at_valid'])}\n'
            'Updated at valid: ${check(receipt['updated_at_valid'])}\n'
            'Cancelled at valid: ${check(receipt['cancelled_at_valid'])}\n'
            'Is cancelled: ${check(receipt['is_cancelled'])}\n'
            'Refund reference present: ${check(receipt['refund_for_present'])}\n'
            'Total money valid: ${check(receipt['total_money_valid'])}\n'
            'Total tax valid: ${check(receipt['total_tax_valid'])}\n'
            'Total discount valid: ${check(receipt['total_discount_valid'])}\n'
            'Tip valid: ${check(receipt['tip_valid'])}\n'
            'Surcharge valid: ${check(receipt['surcharge_valid'])}\n\n'
            'LINE ITEMS (${items['count']})\n'
            'Array present: ${check(items['array_present'])}\n'
            'All objects: ${check(items['all_objects'])}\n'
            '${fields(itemFields)}\n\n'
            'PAYMENTS (${payments['count']})\n'
            'Array present: ${check(payments['array_present'])}\n'
            '${fields(paymentFields)}\n\n'
            'Database writes: 0';
      }

      if (!mounted) return;
      setState(() {
        _receiptInspectionPassed = true;
        _receiptInspectionResult = message;
      });
    } on FunctionException catch (error) {
      if (!mounted) return;
      setState(() {
        _receiptInspectionResult =
        'Receipt inspection failed (HTTP ${error.status}). '
            'Check the loyverse-inspect-receipt Edge Function logs. '
            'No sales were saved.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _receiptInspectionResult =
        'Unable to inspect the receipt. Check the Edge Function logs '
            'and your Loyverse connection. No sales were saved.';
      });
    } finally {
      if (mounted) {
        setState(() => _inspectingLoyverseReceipt = false);
      }
    }
  }

  // Step 11C-E: Validate a single receipt without saving any sales.
  // The server fetches and normalizes the receipt; Flutter sends no receipt data.
  Future<void> _validateSalesImport() async {
    if (_validatingSalesImport) return;
    setState(() {
      _validatingSalesImport = true;
      _salesDryRunResult = null;
      _salesDryRunPassed = false;
      _salesDryRunReceiptFound = false;
    });

    try {
      final client = Supabase.instance.client;
      final session = client.auth.currentSession;
      final businessId = widget.business['id'];
      if (session == null) {
        throw StateError('Session expired. Please sign in again.');
      }
      if (businessId is! String || businessId.isEmpty) {
        throw StateError('Business ID is missing.');
      }

      final response = await client.functions.invoke(
        'loyverse-sync-sales',
        headers: {'Authorization': 'Bearer ${session.accessToken}'},
        body: {'business_id': businessId, 'dry_run': true},
      );

      final data = response.data;
      if (response.status != 200 || data is! Map || data['success'] != true) {
        throw const FormatException('Receipt validation was not successful.');
      }
      // Always verify the backend confirms dry-run and no database writes.
      if (data['dry_run'] != true || data['database_writes'] != 0) {
        throw const FormatException('Unexpected sales import response.');
      }

      String message;
      if (data['receipt_found'] == false) {
        message =
        'DRY RUN PASSED\nNo Loyverse receipt was found.\n'
            'Database writes: 0';
      } else if (data['receipt_found'] == true &&
          data['normalized'] == true &&
          data['receipt_type'] is String &&
          data['line_items_count'] is int &&
          data['payments_count'] is int &&
          data['total_money'] is num &&
          data['receipt_date'] is String) {
        message =
        'SALES IMPORT DRY RUN PASSED\n'
            'Receipt type: ${data['receipt_type']}\n'
            'Receipt date: ${data['receipt_date']}\n'
            'Receipt cancelled: ${data['cancelled'] == true ? 'YES' : 'NO'}\n'
            'Line items: ${data['line_items_count']}\n'
            'Payments: ${data['payments_count']}\n'
            'Receipt total: ${data['total_money']}\n'
            'Normalized: YES\n'
            'Database writes: 0';
      } else {
        throw const FormatException(
          'Unexpected validation response structure.',
        );
      }

      if (!mounted) return;
      setState(() {
        _salesDryRunPassed = true;
        _salesDryRunReceiptFound = data['receipt_found'] == true;
        _salesDryRunResult = message;
      });
    } on FunctionException catch (error) {
      if (!mounted) return;
      setState(() {
        _salesDryRunResult =
        'Sales dry run failed (HTTP ${error.status}). '
            'Check Supabase Edge Functions > loyverse-sync-sales > Logs. '
            'Do not enable imports yet.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _salesDryRunResult =
        'Sales dry run could not be validated. '
            'Check the loyverse-sync-sales Edge Function logs. '
            'Do not enable imports yet.';
      });
    } finally {
      if (mounted) setState(() => _validatingSalesImport = false);
    }
  }

  // Pilot-only: imports the newest receipt, after a fresh successful dry run.
  // The Edge Function fetches receipt data itself; Flutter never supplies it.
  Future<void> _importFirstSalesReceipt() async {
    if (_importingOneReceipt ||
        !_salesDryRunPassed ||
        !_salesDryRunReceiptFound) {
      return;
    }

    final approved = await showDialog<bool>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
        title: const Text('Import one test receipt?'),
        content: const Text(
          'This saves the newest receipt from Loyverse into BusinessPilot. '
              'It creates or updates its sales record, line items and payments. '
              'It will NOT change anything in Loyverse. '
              'Only continue if this is your test store and the latest receipt '
              'still matches the dry-run result.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Import one receipt'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) {
      return;
    }
    setState(() {
      _importingOneReceipt = true;
      _firstSalesImportResult = null;
      _firstSalesImportPassed = false;
      // Require another dry run before a repeat import.
      _salesDryRunPassed = false;
      _salesDryRunReceiptFound = false;
    });

    try {
      final client = Supabase.instance.client;
      final session = client.auth.currentSession;
      final businessId = widget.business['id'];
      if (session == null) throw StateError('Please sign in again.');
      if (businessId is! String || businessId.isEmpty) {
        throw StateError('Business ID is missing.');
      }
      final response = await client.functions.invoke(
        'loyverse-sync-sales',
        headers: {'Authorization': 'Bearer ${session.accessToken}'},
        body: {'business_id': businessId, 'dry_run': false},
      );
      final data = response.data;
      if (response.status != 200 ||
          data is! Map ||
          data['success'] != true ||
          data['dry_run'] != false ||
          data['receipt_found'] != true ||
          data['imported'] != true ||
          data['database_writes'] != 1 ||
          data['line_items_count'] is! int ||
          data['payments_count'] is! int ||
          data['total_money'] is! num) {
        throw const FormatException('Import response was not confirmed.');
      }
      if (!mounted) return;
      setState(() {
        _firstSalesImportPassed = true;
        _firstSalesImportResult =
        'ONE RECEIPT IMPORT CONFIRMED\n'
            'Type: ${data['receipt_type']}\n'
            'Line items: ${data['line_items_count']}\n'
            'Payments: ${data['payments_count']}\n'
            'Receipt total: ${data['total_money']}\n'
            'Receipt record imported: 1\n'
            'Verify exact database counts in Supabase before continuing.';
      });
    } on FunctionException catch (error) {
      if (!mounted) return;
      setState(() {
        _firstSalesImportResult =
        'Import not confirmed (HTTP ${error.status}). '
            'Check the loyverse-sync-sales Edge Function logs and database '
            'before retrying; a request can succeed even if the response was lost.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _firstSalesImportResult =
        'Import not confirmed. Check Supabase sales '
            'tables before retrying; do not assume no data was written.';
      });
    } finally {
      if (mounted) setState(() => _importingOneReceipt = false);
    }
  }

  // Step 11D-B: inspect up to three receipt pages; zero database writes.
  // The backend verifies owner access and retrieves the POS token server-side.
  Future<void> _previewSalesPagination() async {
    if (_previewingSalesPages) {
      return;
    }
    setState(() {
      _previewingSalesPages = true;
      _salesPagesPreviewResult = null;
      _salesPagesPreviewPassed = false;
    });

    try {
      final client = Supabase.instance.client;
      final session = client.auth.currentSession;
      final businessId = widget.business['id'];
      if (session == null) {
        throw StateError('Please sign in again.');
      }
      if (businessId is! String || businessId.isEmpty) {
        throw StateError('Business ID is missing.');
      }

      final response = await client.functions.invoke(
        'loyverse-preview-sales-pages',
        headers: {'Authorization': 'Bearer ${session.accessToken}'},
        body: {'business_id': businessId},
      );
      final data = response.data;
      if (response.status != 200 ||
          data is! Map ||
          data['success'] != true ||
          data['mode'] != 'preview_only' ||
          data['provider'] != 'loyverse' ||
          data['database_writes'] != 0) {
        throw const FormatException('Pagination preview was not verified.');
      }

      const intFields = [
        'page_limit',
        'max_pages',
        'pages_fetched',
        'receipts_seen',
        'sale_receipts',
        'refund_receipts',
        'cancelled_receipts',
        'line_items_seen',
        'payments_seen',
        'invalid_receipt_checks',
      ];
      for (final key in intFields) {
        final value = data[key];
        if (value is! int || value < 0) {
          throw FormatException('Invalid preview count: $key');
        }
      }
      if (data['page_limit'] != 50 ||
          data['max_pages'] != 3 ||
          data['pages_fetched'] > 3 ||
          data['receipts_seen'] > 150 ||
          data['sale_receipts'] + data['refund_receipts'] >
              data['receipts_seen'] ||
          data['cancelled_receipts'] > data['receipts_seen'] ||
          data['more_pages_available'] is! bool ||
          data['complete_for_window'] is! bool ||
          data['complete_for_window'] == data['more_pages_available']) {
        throw const FormatException('Inconsistent pagination response.');
      }
      final window = data['window'];
      if (window is! Map ||
          window['updated_at_min'] is! String ||
          window['updated_at_max'] is! String ||
          DateTime.tryParse(window['updated_at_min'] as String) == null ||
          DateTime.tryParse(window['updated_at_max'] as String) == null) {
        throw const FormatException('Invalid preview time window.');
      }

      final complete = data['complete_for_window'] == true;
      final message =
          'SALES PAGINATION PREVIEW PASSED\n'
          'Updated window: last 30 days\n'
          'Pages fetched: ${data['pages_fetched']} / ${data['max_pages']}\n'
          'Receipts inspected: ${data['receipts_seen']}\n'
          'Sales: ${data['sale_receipts']}\n'
          'Refunds: ${data['refund_receipts']}\n'
          'Cancelled receipts: ${data['cancelled_receipts']}\n'
          'Line items: ${data['line_items_seen']}\n'
          'Payments: ${data['payments_seen']}\n'
          'Invalid checks: ${data['invalid_receipt_checks']}\n'
          'Window preview complete: ${complete ? 'YES' : 'NO'}\n'
          'More pages available: ${data['more_pages_available'] == true ? 'YES' : 'NO'}\n'
          'Database writes: 0\n'
          '${complete ? 'The pages returned for this 30-day window were fully previewed.' : 'LIMIT REACHED: More receipts remain; these counts are partial.'}';

      if (!mounted) {
        return;
      }
      setState(() {
        _salesPagesPreviewPassed = true;
        _salesPagesPreviewResult = message;
      });
    } on FunctionException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _salesPagesPreviewResult =
        'Pagination preview failed (HTTP ${error.status}). '
            'Check Supabase Edge Functions > loyverse-preview-sales-pages > Logs. '
            'No sales were imported by this preview.';
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _salesPagesPreviewResult =
        'Unable to verify sales pagination. Check the Edge Function logs. '
            'No sales were imported by this preview.';
      });
    } finally {
      if (mounted) {
        setState(() => _previewingSalesPages = false);
      }
    }
  }

  // Step 11D-F: read-only validation of the ACTUAL batch importer.
  // Do not enable dry_run:false here until checkpoint behavior is verified.
  Future<void> _validateBatchSalesSync() async {
    if (_validatingBatchSync) {
      return;
    }
    setState(() {
      _validatingBatchSync = true;
      _batchSyncDryRunResult = null;
      _batchSyncDryRunPassed = false;
      _lastBatchDryRunReceiptCount = null;
    });

    try {
      final client = Supabase.instance.client;
      final session = client.auth.currentSession;
      final businessId = widget.business['id'];
      if (session == null) {
        throw StateError('Please sign in again.');
      }
      if (businessId is! String || businessId.isEmpty) {
        throw StateError('Business ID is missing.');
      }
      final response = await client.functions.invoke(
        'loyverse-sync-sales-batch',
        headers: {'Authorization': 'Bearer ${session.accessToken}'},
        body: {'business_id': businessId, 'dry_run': true},
      );
      final data = response.data;
      if (response.status != 200 ||
          data is! Map ||
          data['success'] != true ||
          data['dry_run'] != true ||
          data['database_writes'] != 0 ||
          data['complete_for_window'] != true) {
        throw const FormatException('Batch sales dry run was not verified.');
      }
      for (final key in const [
        'pages_fetched',
        'receipts_fetched',
        'sale_receipts',
        'refund_receipts',
        'cancelled_receipts',
        'line_items',
        'payments',
      ]) {
        if (data[key] is! int || (data[key] as int) < 0) {
          throw FormatException('Invalid batch dry-run count: $key');
        }
      }
      final pages = data['pages_fetched'] as int;
      final receipts = data['receipts_fetched'] as int;
      final sales = data['sale_receipts'] as int;
      final refunds = data['refund_receipts'] as int;
      final cancelled = data['cancelled_receipts'] as int;
      if (pages < 1 ||
          pages > 2 ||
          receipts > 20 ||
          sales + refunds != receipts ||
          cancelled > receipts) {
        throw const FormatException('Inconsistent batch dry-run counts.');
      }
      if (!mounted) {
        return;
      }
      setState(() {
        _batchSyncDryRunPassed = true;
        _lastBatchDryRunReceiptCount = receipts;
        _batchSyncDryRunResult =
        'BATCH SYNC DRY RUN PASSED\n'
            'Pages fetched: $pages / 2\n'
            'Receipts inspected: $receipts / 20\n'
            'Sales: $sales\n'
            'Refunds: $refunds\n'
            'Cancelled receipts: $cancelled\n'
            'Line items: ${data['line_items']}\n'
            'Payments: ${data['payments']}\n'
            'Window fully fetched: YES\n'
            'Database writes: 0\n'
            'No checkpoint advanced. Import is not enabled.';
      });
    } on FunctionException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _batchSyncDryRunResult =
        'Batch dry run not confirmed (HTTP ${error.status}). '
            'Check loyverse-sync-sales-batch Edge Function logs. '
            'No write was requested. Do not start batch importing.';
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _batchSyncDryRunResult =
        'Batch sales dry run could not be verified. '
            'Check the loyverse-sync-sales-batch logs. '
            'No write was requested.';
      });
    } finally {
      if (mounted) {
        setState(() => _validatingBatchSync = false);
      }
    }
  }

  // Step 11D-G: only manually import after an acknowledged dry run.
  // The backend re-fetches its fixed window. It can contain newer receipts,
  // so verify the returned counts and database checkpoint after completion.
  Future<void> _importSalesBatch() async {
    if (_importingSalesBatch ||
        _validatingBatchSync ||
        !_batchSyncDryRunPassed ||
        _lastBatchDryRunReceiptCount == null) {
      return;
    }

    final approved = await showDialog<bool>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
        title: const Text('Import a bounded batch of Loyverse receipts?'),
        content: Text(
          'This will SAVE all eligible receipts in the selected update '
              'window (maximum 20, across at most 2 pages) to BusinessPilot. '
              'Your last dry run inspected $_lastBatchDryRunReceiptCount receipt(s). '
              'The backend fetches a NEW window at import time, so counts may change. '
              'Existing receipts may be updated; nothing changes in Loyverse. '
              'Do this only with your test store. Afterward, verify the run '
              'history, checkpoint and receipt counts in Supabase. '
              'If an error occurs, check the database BEFORE retrying.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Import test batch'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) {
      return;
    }
    setState(() {
      _importingSalesBatch = true;
      _salesBatchImportPassed = false;
      _salesBatchImportResult = null;
      // Requiring a new dry run avoids accidental repeated imports.
      _batchSyncDryRunPassed = false;
      _lastBatchDryRunReceiptCount = null;
    });

    try {
      final client = Supabase.instance.client;
      final session = client.auth.currentSession;
      final businessId = widget.business['id'];
      if (session == null) {
        throw StateError('Session expired. Please sign in again.');
      }
      if (businessId is! String || businessId.isEmpty) {
        throw StateError('Business ID is missing.');
      }
      final response = await client.functions.invoke(
        'loyverse-sync-sales-batch',
        headers: {'Authorization': 'Bearer ${session.accessToken}'},
        body: {'business_id': businessId, 'dry_run': false},
      );
      final data = response.data;
      if (response.status != 200 ||
          data is! Map ||
          data['success'] != true ||
          data['dry_run'] != false ||
          data['complete_for_window'] != true ||
          data['checkpoint_advanced'] != true) {
        throw const FormatException('Batch import was not confirmed.');
      }
      for (final key in const [
        'pages_fetched',
        'receipts_fetched',
        'receipts_saved',
        'sale_receipts',
        'refund_receipts',
        'cancelled_receipts',
        'line_items',
        'payments',
      ]) {
        if (data[key] is! int || (data[key] as int) < 0) {
          throw FormatException('Invalid batch import result: $key');
        }
      }
      final pages = data['pages_fetched'] as int;
      final receipts = data['receipts_fetched'] as int;
      final saved = data['receipts_saved'] as int;
      final sales = data['sale_receipts'] as int;
      final refunds = data['refund_receipts'] as int;
      final cancelled = data['cancelled_receipts'] as int;
      if (pages < 1 ||
          pages > 2 ||
          receipts > 20 ||
          receipts != saved ||
          sales + refunds != receipts ||
          cancelled > receipts) {
        throw const FormatException('Inconsistent batch import counts.');
      }
      if (!mounted) {
        return;
      }
      setState(() {
        _salesBatchImportPassed = true;
        _salesBatchImportResult =
        'CONTROLLED SALES BATCH IMPORT COMPLETED\n'
            'Pages fetched: $pages / 2\n'
            'Receipts fetched: $receipts\n'
            'Receipt save operations: $saved\n'
            'Sales: $sales; refunds: $refunds; cancelled: $cancelled\n'
            'Line items in source batch: ${data['line_items']}\n'
            'Payments in source batch: ${data['payments']}\n'
            'Checkpoint advanced: YES\n'
            'IMPORTANT: Receipt save operations include updates, not just new inserts. '
            'Verify saved rows and the completed run in Supabase SQL Editor.';
      });
    } on FunctionException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _salesBatchImportResult =
        'Batch import not confirmed (HTTP ${error.status}). '
            'Some receipts may already have been saved. Check pos_sync_runs, '
            'pos_sync_state and pos_sales before retrying. '
            'See loyverse-sync-sales-batch Edge Function logs.';
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _salesBatchImportResult =
        'Batch import could not be confirmed. Do not assume there were '
            'zero writes. Check Supabase sync history and sales before retrying.';
      });
    } finally {
      if (mounted) {
        setState(() => _importingSalesBatch = false);
      }
    }
  }

  // Triggers an owner-authorized, read-only-from-Loyverse catalog sync.
  // The POS access token is retrieved server-side; never log API responses
  // containing credentials or expose the Supabase privileged key in Flutter.
  Future<void> _syncLoyverseProducts() async {
    if (_syncingLoyverseProducts) return;
    setState(() {
      _syncingLoyverseProducts = true;
      _productSyncResult = null;
      _productSyncPassed = false;
    });

    try {
      final client = Supabase.instance.client;
      final session = client.auth.currentSession;
      final businessId = widget.business['id'];
      if (session == null) {
        throw StateError('Sign in again to synchronize products.');
      }
      if (businessId is! String || businessId.isEmpty) {
        throw StateError('Business ID is missing.');
      }

      final response = await client.functions.invoke(
        'loyverse-sync-products',
        headers: {'Authorization': 'Bearer ${session.accessToken}'},
        body: {'business_id': businessId},
      );

      final result = response.data;
      if (result is! Map ||
          response.status != 200 ||
          result['success'] != true) {
        throw const FormatException('Product sync did not complete.');
      }
      final products = result['products_processed'];
      final variants = result['variants_processed'];
      final pages = result['pages_fetched'];
      if (products is! int ||
          products < 0 ||
          variants is! int ||
          variants < 0 ||
          pages is! int ||
          pages < 1 ||
          result['scope'] != 'products_only') {
        throw const FormatException('Unexpected product sync response.');
      }

      if (!mounted) return;
      setState(() {
        _productSyncPassed = true;
        _productSyncResult =
        'Product sync completed: $products product(s), '
            '$variants variant(s) across $pages page(s). '
            'Stored in BusinessPilot only; nothing changed in Loyverse.';
      });
      await _loadLoyverseStatus();
      if (_selected == _Section.products) await _loadProducts();
    } on FunctionException catch (error) {
      if (!mounted) return;
      setState(() {
        _productSyncPassed = false;
        _productSyncResult =
        'Product sync failed (HTTP ${error.status}). '
            'Check loyverse-sync-products logs. Some records may have '
            'been saved if the failure occurred during database writes.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _productSyncPassed = false;
        _productSyncResult =
        'Product sync could not be confirmed. Check your connection '
            'and Edge Function logs before retrying.';
      });
    } finally {
      if (mounted) {
        setState(() => _syncingLoyverseProducts = false);
      }
    }
  }

  String get _businessName =>
      (widget.business['name'] as String?) ?? 'My business';

  String get _currency => (widget.business['currency'] as String?) ?? 'USD';

  void _navigate(_Section section) {
    setState(() => _selected = section);
    if (section == _Section.overview) _loadDuplicateCandidates();
    if (section == _Section.connections) _loadLoyverseStatus();
    if (section == _Section.products) _loadProducts();
    final scaffold = Scaffold.maybeOf(context);
    if (scaffold?.isDrawerOpen ?? false) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _signOut() async {
    try {
      await Supabase.instance.client.auth.signOut();
    } on AuthException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to sign out. Please try again.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final desktop = constraints.maxWidth >= 900;
        return Scaffold(
          backgroundColor: AppColors.canvas,
          drawer:
          desktop
              ? null
              : Drawer(
            width: 282,
            child: SafeArea(child: _sidebar(isDrawer: true)),
          ),
          appBar:
          desktop
              ? null
              : AppBar(
            backgroundColor: Colors.white,
            title: const Text(
              'BusinessPilot',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                color: AppColors.navy,
              ),
            ),
            actions: [
              IconButton(
                onPressed: _signOut,
                tooltip: 'Sign out',
                icon: const Icon(Icons.logout_rounded),
              ),
            ],
          ),
          body: Row(
            children: [
              if (desktop)
                SizedBox(width: 252, child: _sidebar(isDrawer: false)),
              Expanded(
                child: Column(
                  children: [
                    if (desktop) _desktopTopBar(),
                    Expanded(
                      child: SingleChildScrollView(
                        padding: EdgeInsets.symmetric(
                          horizontal: desktop ? 26 : 16,
                          vertical: desktop ? 25 : 18,
                        ),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 1120),
                            child: _sectionBody(),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _sidebar({required bool isDrawer}) {
    return Container(
      color: const Color(0xFFFDFEFB),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 16, 20),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: AppColors.blue,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.insights_rounded,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'BusinessPilot',
                    style: TextStyle(
                      fontSize: 19,
                      color: AppColors.navy,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: AppColors.canvas,
                border: Border.all(color: AppColors.border),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Icon(Icons.storefront_outlined, color: AppColors.blue),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _businessName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: AppColors.navy,
                            fontSize: 13,
                          ),
                        ),
                        Text(
                          'Your business · $_currency',
                          style: const TextStyle(
                            color: AppColors.muted,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 26, vertical: 8),
            child: Text(
              'WORKSPACE',
              style: TextStyle(
                color: AppColors.muted,
                letterSpacing: 1.4,
                fontSize: 10,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                _navTile(
                  _Section.overview,
                  Icons.space_dashboard_outlined,
                  'Overview',
                  isDrawer,
                ),
                _navTile(
                  _Section.connections,
                  Icons.cable_outlined,
                  'Add data',
                  isDrawer,
                ),
                _navTile(
                  _Section.sales,
                  Icons.show_chart_rounded,
                  'Sales',
                  isDrawer,
                ),
                _navTile(
                  _Section.expenses,
                  Icons.receipt_long_outlined,
                  'Spending',
                  isDrawer,
                ),
                _navTile(
                  _Section.products,
                  Icons.inventory_2_outlined,
                  'Products',
                  isDrawer,
                ),
                _navTile(
                  _Section.analyst,
                  Icons.auto_awesome_outlined,
                  'Ask BusinessPilot',
                  isDrawer,
                ),
                _navTile(
                  _Section.reports,
                  Icons.description_outlined,
                  'Reports',
                  isDrawer,
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(14, 24, 14, 8),
                  child: Text(
                    'ACCOUNT',
                    style: TextStyle(
                      color: AppColors.muted,
                      letterSpacing: 1.4,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                _navTile(
                  _Section.settings,
                  Icons.settings_outlined,
                  'Settings',
                  isDrawer,
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.border),
          Padding(
            padding: const EdgeInsets.all(12),
            child: ListTile(
              leading: const Icon(Icons.logout_rounded, size: 20),
              title: const Text('Sign out', style: TextStyle(fontSize: 14)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              onTap: _signOut,
            ),
          ),
        ],
      ),
    );
  }

  Widget _navTile(_Section section, IconData icon, String text, bool isDrawer) {
    final active = _selected == section;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Material(
        color: active ? AppColors.softBlue : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: ListTile(
          dense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 15),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          leading: Icon(
            icon,
            size: 21,
            color: active ? AppColors.blue : AppColors.muted,
          ),
          title: Text(
            text,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              color: active ? AppColors.blue : AppColors.navy,
            ),
          ),
          onTap: () {
            if (isDrawer) {
              Navigator.of(context).pop();
            }
            setState(() => _selected = section);
            if (section == _Section.connections) _loadLoyverseStatus();
            if (section == _Section.products) _loadProducts();
          },
        ),
      ),
    );
  }

  Widget _desktopTopBar() {
    return Container(
      height: 76,
      padding: const EdgeInsets.symmetric(horizontal: 32),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              _sectionName(_selected),
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.navy,
              ),
            ),
          ),
          const Icon(
            Icons.verified_user_outlined,
            color: AppColors.muted,
            size: 18,
          ),
          const SizedBox(width: 8),
          const Text(
            'Secure workspace',
            style: TextStyle(fontSize: 12, color: AppColors.muted),
          ),
          const SizedBox(width: 20),
          const CircleAvatar(
            backgroundColor: AppColors.softBlue,
            child: Icon(Icons.person_outline, color: AppColors.blue),
          ),
        ],
      ),
    );
  }

  String _sectionName(_Section section) {
    switch (section) {
      case _Section.overview:
        return 'Overview';
      case _Section.connections:
        return 'Add data';
      case _Section.sales:
        return 'Sales';
      case _Section.expenses:
        return 'Spending';
      case _Section.products:
        return 'Products';
      case _Section.analyst:
        return 'Ask BusinessPilot';
      case _Section.reports:
        return 'Reports';
      case _Section.settings:
        return 'Settings';
    }
  }

  // Step 11F-S: authenticated user-scoped preview; no approvals or writes.
  Future<void> _testReconciliationPreview() async {
    if (_loadingReconciliationPreview) {
      return;
    }
    setState(() {
      _loadingReconciliationPreview = true;
      _reconciliationPreviewPassed = false;
      _reconciliationPreviewResult = null;
      _reconciliationPreviewRows = [];
    });
    // Keep diagnostic variables outside try so error handlers can read them.
    final rawBusinessId = widget.business['id'];
    final businessId = rawBusinessId is String ? rawBusinessId : null;
    final uuidPattern = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
    );
    try {
      final client = Supabase.instance.client;
      final session = client.auth.currentSession;
      if (session == null) {
        throw StateError('Sign in before testing reconciliation.');
      }
      // Local diagnostics only: never display the actual business ID or JWT.
      // The API rejects malformed UUIDs before authentication and DB queries.
      if (businessId == null || !uuidPattern.hasMatch(businessId)) {
        final type =
        rawBusinessId == null
            ? 'null'
            : rawBusinessId.runtimeType.toString();
        final length = businessId?.length ?? 0;
        final trimmedMatches =
            businessId != null &&
                businessId.trim() != businessId &&
                uuidPattern.hasMatch(businessId.trim());
        if (mounted) {
          setState(() {
            _reconciliationPreviewResult =
            'LOCAL BUSINESS ID FORMAT CHECK FAILED.\n'
                'Value type: $type; string length: $length; '
                'valid UUID after trimming whitespace: $trimmedMatches.\n'
                'The full ID and authentication token were not displayed.\n'
                'No API call or database write was attempted.';
          });
        }
        return;
      }
      final response = await client.functions.invoke(
        'businesspilot-reconciliation',
        headers: {'Authorization': 'Bearer ${session.accessToken}'},
        body: {
          'action': 'preview',
          'business_id': businessId,
          'page': 0,
          'page_size': 20,
        },
      );
      final data = response.data;
      if (response.status != 200 ||
          data is! Map ||
          data['success'] != true ||
          data['preview_only'] != true ||
          data['can_execute'] != false ||
          data['database_writes'] != 0 ||
          data['business_id'] != businessId ||
          data['rows'] is! List) {
        throw const FormatException('Unexpected reconciliation API response.');
      }
      final rawRows = data['rows'] as List;
      if (rawRows.length > 20) {
        throw const FormatException(
          'Preview page exceeded the requested size.',
        );
      }
      final parsed = <Map<String, dynamic>>[];
      for (final rawRow in rawRows) {
        if (rawRow is! Map ||
            rawRow['reporting_state'] != 'pending_review' ||
            rawRow['id'] is! String ||
            rawRow['source'] is! Map) {
          throw const FormatException('Invalid pending-transaction data.');
        }
        parsed.add(Map<String, dynamic>.from(rawRow));
      }
      if (!mounted) {
        return;
      }
      setState(() {
        _reconciliationPreviewPassed = true;
        _reconciliationPreviewRows = parsed;
        _reconciliationPreviewResult =
        'AUTHENTICATED READ-ONLY PREVIEW PASSED\n'
            'Pending transactions on first page: ${parsed.length}\n'
            'More pages: ${data['more_available'] == true ? 'yes' : 'no'}\n'
            'Database writes: 0. Approval and exclusion remain disabled.';
      });
    } on FunctionException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        // Show the structured Edge Function validation code instead of
        // incorrectly attributing every HTTP error to JWT configuration.
        // Do not log or display bearer tokens or request headers.
        final details = error.details;
        String serverCode = 'unavailable';
        if (details is Map && details['error'] is String) {
          serverCode = details['error'] as String;
        } else if (details is String) {
          try {
            final decoded = jsonDecode(details);
            if (decoded is Map && decoded['error'] is String) {
              serverCode = decoded['error'] as String;
            }
          } catch (_) {
            // Non-JSON details are not copied to the UI.
          }
        }
        _reconciliationPreviewResult =
        'Reconciliation request rejected (HTTP ${error.status}).\n'
            'Server error: $serverCode\n'
            'Request action: preview; page: 0; page_size: 20.\n'
            'Local business ID format: '
            '${uuidPattern.hasMatch(businessId ?? '') ? 'valid UUID' : 'invalid UUID'}.\n'
            'No approval was attempted and no sales were changed.';
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _reconciliationPreviewResult =
        'Read-only preview not verified: $error. No approval was attempted.';
      });
    } finally {
      if (mounted) {
        setState(() => _loadingReconciliationPreview = false);
      }
    }
  }

  // Step 11F-V: negative API tests; never request financial writes.
  Future<void> _testReconciliationSecurity() async {
    if (_loadingReconciliationSecurity) return;
    setState(() {
      _loadingReconciliationSecurity = true;
      _reconciliationSecurityResult = null;
    });
    final client = Supabase.instance.client;
    final session = client.auth.currentSession;
    final businessId = widget.business['id'];
    final uuidPattern = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
    );
    try {
      if (session == null ||
          businessId is! String ||
          !uuidPattern.hasMatch(businessId)) {
        throw StateError('Sign in and select a valid business first.');
      }
      Future<String> rejectionCode(
          Map<String, dynamic> body,
          int expectedStatus,
          ) async {
        try {
          final response = await client.functions.invoke(
            'businesspilot-reconciliation',
            headers: {'Authorization': 'Bearer ${session.accessToken}'},
            body: body,
          );
          throw StateError(
            'Request unexpectedly returned HTTP ${response.status}.',
          );
        } on FunctionException catch (e) {
          String code = '';
          final details = e.details;
          if (details is Map && details['error'] is String) {
            code = details['error'] as String;
          } else if (details is String) {
            try {
              final decoded = jsonDecode(details);
              if (decoded is Map && decoded['error'] is String) {
                code = decoded['error'] as String;
              }
            } catch (_) {}
          }
          if (e.status != expectedStatus) {
            throw StateError(
              'Expected HTTP $expectedStatus; got ${e.status} ($code).',
            );
          }
          return code;
        }
      }

      // An unsupported financial decision action must fail before any writes.
      final actionCode = await rejectionCode({
        'action': 'approve',
        'business_id': businessId,
        'page': 0,
        'page_size': 20,
      }, 422);
      if (actionCode != 'read_only_action_required' &&
          actionCode != 'read_only_preview_required') {
        throw StateError('Unexpected action rejection: $actionCode');
      }

      // A well-formed but unowned/nonexistent business UUID must be denied.
      // This is an inaccessible-ID test, not a full second-tenant test.
      const inaccessibleId = '00000000-0000-4000-8000-000000000000';
      if (businessId.toLowerCase() == inaccessibleId) {
        throw StateError('Test ID collides with current business.');
      }
      final businessCode = await rejectionCode({
        'action': 'preview',
        'business_id': inaccessibleId,
        'page': 0,
        'page_size': 20,
      }, 403);
      if (businessCode != 'business_not_accessible') {
        throw StateError('Unexpected business rejection: $businessCode');
      }
      if (mounted) {
        setState(() {
          _reconciliationSecurityResult =
          'NEGATIVE API TESTS PASSED\n'
              'Unsupported approval action: HTTP 422 (blocked).\n'
              'Inaccessible business UUID: HTTP 403 (blocked).\n'
              'No financial writes were requested.\n'
              'Separate-user tenant and concurrency tests remain unverified.';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(
              () =>
          _reconciliationSecurityResult =
          'NEGATIVE API TESTS NOT VERIFIED: $e\nNo approval was attempted.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _loadingReconciliationSecurity = false);
      }
    }
  }

  // Step 11F-Y: Account B must not access Account A's business.
  // This always requests the read-only preview action. No financial writes.
  Future<void> _testActualCrossTenantRejection() async {
    if (_testingCrossTenant) return;
    setState(() {
      _testingCrossTenant = true;
      _crossTenantResult = null;
    });
    try {
      final client = Supabase.instance.client;
      final session = client.auth.currentSession;
      if (session == null) {
        throw StateError('Sign in to the SECOND test account first.');
      }
      final target = _otherBusinessIdInput.trim();
      final ownId = widget.business['id'];
      final uuidPattern = RegExp(
        r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
      );
      if (!uuidPattern.hasMatch(target)) {
        throw StateError('Enter the valid UUID of Account A business.');
      }
      if (ownId is! String || !uuidPattern.hasMatch(ownId)) {
        throw StateError('The signed-in business has an invalid ID.');
      }
      if (target.toLowerCase() == ownId.toLowerCase()) {
        throw StateError(
          'Target is your OWN business. Enter Account A business UUID while logged in as Account B.',
        );
      }
      try {
        final response = await client.functions.invoke(
          'businesspilot-reconciliation',
          headers: {'Authorization': 'Bearer ${session.accessToken}'},
          body: {
            'action': 'preview',
            'business_id': target,
            'page': 0,
            'page_size': 20,
          },
        );
        // Never display any returned rows if the ownership check fails.
        throw StateError(
          'SECURITY FAILURE: API returned HTTP ${response.status} instead of 403. Stop testing and do not enable approvals.',
        );
      } on FunctionException catch (e) {
        String? errorCode;
        if (e.details is Map) {
          final details = e.details as Map;
          errorCode = details['error']?.toString();
        } else if (e.details is String) {
          try {
            final data = jsonDecode(e.details as String);
            if (data is Map) errorCode = data['error']?.toString();
          } catch (_) {}
        }
        if (e.status != 403 || errorCode != 'business_not_accessible') {
          throw StateError(
            'Cross-tenant test NOT PASSED: HTTP ${e.status}, error ${errorCode ?? 'unavailable'}.',
          );
        }
        if (mounted) {
          setState(
                () =>
            _crossTenantResult =
            'CROSS-TENANT ACCESS BLOCKED — PASS\n'
                'Authenticated Account B request for Account A business: HTTP 403.\n'
                'Server error: business_not_accessible.\n'
                'No business records returned. No financial writes requested.',
          );
        }
      }
    } catch (e) {
      if (mounted) {
        setState(
              () =>
          _crossTenantResult =
          'CROSS-TENANT TEST NOT VERIFIED: $e\nNo financial writes requested.',
        );
      }
    } finally {
      if (mounted) setState(() => _testingCrossTenant = false);
    }
  }

  // 11F-AB: verify a proposed decision using a transaction returned by the
  // authenticated preview. No actual approval or exclusion is invoked.
  Future<void> _testDecisionPreflight() async {
    if (_testingDecisionPreflight) return;
    setState(() {
      _testingDecisionPreflight = true;
      _decisionPreflightResult = null;
    });
    try {
      if (!_reconciliationPreviewPassed || _reconciliationPreviewRows.isEmpty) {
        throw StateError(
          'Sign in as Account A and run the pending-sales preview first.',
        );
      }
      final businessId = widget.business['id'];
      final transactionId = _reconciliationPreviewRows.first['id'];
      final session = Supabase.instance.client.auth.currentSession;
      final uuidPattern = RegExp(
        r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
      );
      if (session == null ||
          businessId is! String ||
          transactionId is! String ||
          !uuidPattern.hasMatch(businessId) ||
          !uuidPattern.hasMatch(transactionId)) {
        throw StateError(
          'Missing valid session, business ID, or transaction ID.',
        );
      }
      final client = Supabase.instance.client;
      final body = <String, dynamic>{
        'action': 'decision_preflight',
        'business_id': businessId,
        'transaction_id': transactionId,
        'decision': 'approved',
        'reason': 'Read-only financial decision preflight test',
      };
      final response = await client.functions.invoke(
        'businesspilot-reconciliation',
        headers: {'Authorization': 'Bearer ${session.accessToken}'},
        body: body,
      );
      final data = response.data;
      if (response.status != 200 ||
          data is! Map ||
          data['success'] != true ||
          data['action'] != 'decision_preflight' ||
          data['preview_only'] != true ||
          data['can_execute'] != false ||
          data['decision_enabled'] != false ||
          data['database_writes'] != 0 ||
          data['business_id'] != businessId ||
          data['transaction_id'] != transactionId ||
          data['proposed_decision'] != 'approved' ||
          data['current_state'] != 'pending_review' ||
          data['eligible_under_current_rules'] is! bool ||
          data['blocking_reasons'] is! List ||
          data['cross_source_candidate_count'] is! int) {
        throw const FormatException('Unexpected decision preflight response.');
      }
      // A short reason must be rejected, without writing an audit event.
      String invalidReasonCode = '';
      try {
        final invalidResponse = await client.functions.invoke(
          'businesspilot-reconciliation',
          headers: {'Authorization': 'Bearer ${session.accessToken}'},
          body: {...body, 'reason': 'short'},
        );
        throw StateError(
          'Short reason unexpectedly accepted: HTTP ${invalidResponse.status}',
        );
      } on FunctionException catch (e) {
        if (e.status != 422) {
          throw StateError(
            'Short reason returned HTTP ${e.status}, expected 422.',
          );
        }
        final details = e.details;
        if (details is Map && details['error'] is String) {
          invalidReasonCode = details['error'] as String;
        } else if (details is String) {
          try {
            final parsed = jsonDecode(details);
            if (parsed is Map && parsed['error'] is String) {
              invalidReasonCode = parsed['error'] as String;
            }
          } catch (_) {
            /* No response secrets displayed. */
          }
        }
      }
      if (invalidReasonCode != 'invalid_reason') {
        throw StateError('Unexpected short-reason error: $invalidReasonCode');
      }
      if (!mounted) return;
      final eligible = data['eligible_under_current_rules'] == true;
      final reasons = (data['blocking_reasons'] as List).join(', ');
      setState(() {
        _decisionPreflightResult =
        'AUTHENTICATED DECISION PREFLIGHT PASSED\n'
            'Proposed approval eligible under current rules: $eligible\n'
            'Blocking reasons: ${reasons.isEmpty ? 'none' : reasons}\n'
            'Potential cross-source candidates: ${data['cross_source_candidate_count']}\n'
            'Invalid reason blocked: HTTP 422 (invalid_reason).\n'
            'Execution disabled; API reports 0 database writes.\n'
            'No approval or exclusion was attempted.';
      });
    } catch (e) {
      if (mounted) {
        setState(
              () =>
          _decisionPreflightResult =
          'DECISION PREFLIGHT NOT VERIFIED: $e\n'
              'No approval or exclusion was requested.',
        );
      }
    } finally {
      if (mounted) setState(() => _testingDecisionPreflight = false);
    }
  }

  // Step 11F-AE: authenticated negative test of the deployment safety gate.
  // Deliberately uses a nonexistent UUID and omits execution confirmation.
  // This must never approve or exclude a real transaction.
  Future<void> _testDecisionExecutionGate() async {
    if (_testingDecisionGate) return;
    setState(() {
      _testingDecisionGate = true;
      _decisionGateResult = null;
    });
    try {
      final businessId = widget.business['id'];
      final session = Supabase.instance.client.auth.currentSession;
      final uuidPattern = RegExp(
        r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
      );
      if (session == null ||
          businessId is! String ||
          !uuidPattern.hasMatch(businessId)) {
        throw StateError('Sign in to a business with a valid business UUID.');
      }
      try {
        final response = await Supabase.instance.client.functions.invoke(
          'businesspilot-reconciliation',
          headers: {'Authorization': 'Bearer ${session.accessToken}'},
          body: {
            'action': 'decision_execute',
            'business_id': businessId,
            'transaction_id': '00000000-0000-0000-0000-000000000000',
            'decision': 'approved',
            'reason':
            'Confirm that the disabled execution gate blocks requests',
            'expected_state': 'pending_review',
            // No confirmation is supplied deliberately.
          },
        );
        throw StateError(
          'SECURITY TEST FAILED: decision execution returned HTTP ${response.status} instead of the disabled-gate rejection.',
        );
      } on FunctionException catch (e) {
        String? errorCode;
        int? reportedWrites;
        bool? enabled;
        final details = e.details;
        Map? parsed;
        if (details is Map) {
          parsed = details;
        } else if (details is String) {
          try {
            final decoded = jsonDecode(details);
            if (decoded is Map) parsed = decoded;
          } catch (_) {
            /* Error remains unverified if response is malformed. */
          }
        }
        if (parsed != null) {
          errorCode = parsed['error']?.toString();
          reportedWrites =
          parsed['database_writes'] is int
              ? parsed['database_writes'] as int
              : null;
          enabled =
          parsed['decision_enabled'] is bool
              ? parsed['decision_enabled'] as bool
              : null;
        }
        if (e.status != 409 ||
            errorCode != 'decision_execution_disabled' ||
            reportedWrites != 0 ||
            enabled != false) {
          throw StateError(
            'GATE NOT VERIFIED: HTTP ${e.status}, error ${errorCode ?? 'unknown'}, reported writes ${reportedWrites ?? 'unknown'}. Do not enable approvals.',
          );
        }
        if (mounted) {
          setState(
                () =>
            _decisionGateResult =
            'DECISION EXECUTION GATE PASSED\n'
                'Authenticated execution request rejected: HTTP 409.\n'
                'Server error: decision_execution_disabled.\n'
                'Decision enabled: false; reported database writes: 0.\n'
                'No real transaction ID or confirmation was submitted.',
          );
        }
      }
    } catch (e) {
      if (mounted) {
        setState(
              () =>
          _decisionGateResult =
          'DECISION EXECUTION GATE NOT VERIFIED: $e\n'
              'Do not enable financial approvals or exclusions.',
        );
      }
    } finally {
      if (mounted) setState(() => _testingDecisionGate = false);
    }
  }

  Widget _reconciliationPreviewPanel() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _eyebrow('STEP 11F-S • API TEST'),
        const SizedBox(height: 12),
        const Text(
          'Pending sales — reconciliation preview',
          style: TextStyle(
            fontSize: 23,
            fontWeight: FontWeight.w800,
            color: AppColors.navy,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Read-only verification of the authenticated reconciliation API. '
              'No approvals, exclusions, or financial writes are available here.',
          style: TextStyle(color: AppColors.muted),
        ),
        const SizedBox(height: 18),
        ElevatedButton.icon(
          onPressed:
          _loadingReconciliationPreview ? null : _testReconciliationPreview,
          icon:
          _loadingReconciliationPreview
              ? const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
              : const Icon(Icons.verified_user_outlined),
          label: const Text('Test authenticated reconciliation preview'),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed:
          _loadingReconciliationSecurity
              ? null
              : _testReconciliationSecurity,
          icon:
          _loadingReconciliationSecurity
              ? const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
              : const Icon(Icons.security_outlined),
          label: const Text('Test API rejection safeguards (no writes)'),
        ),
        const SizedBox(height: 16),
        const Text(
          'Step 11F-AB — Read-only decision preflight',
          style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.navy),
        ),
        const SizedBox(height: 6),
        const Text(
          'Sign in as Account A and run the authenticated pending preview first. '
              'Checks one pending transaction and rejects a short reason. No approvals.',
          style: TextStyle(color: AppColors.muted),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed:
          _testingDecisionPreflight ||
              !_reconciliationPreviewPassed ||
              _reconciliationPreviewRows.isEmpty
              ? null
              : _testDecisionPreflight,
          icon:
          _testingDecisionPreflight
              ? const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
              : const Icon(Icons.fact_check_outlined),
          label: const Text('Test read-only decision preflight'),
        ),
        if (_decisionPreflightResult != null) ...[
          const SizedBox(height: 10),
          SelectableText(
            _decisionPreflightResult!,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ],
        const SizedBox(height: 18),
        const Text(
          'Step 11F-AE — Verify financial execution is disabled',
          style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.navy),
        ),
        const SizedBox(height: 6),
        const Text(
          'Uses your signed-in business, a nonexistent transaction UUID and no execution confirmation. '
              'Expected: HTTP 409 decision_execution_disabled. No financial decisions.',
          style: TextStyle(color: AppColors.muted),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _testingDecisionGate ? null : _testDecisionExecutionGate,
          icon:
          _testingDecisionGate
              ? const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
              : const Icon(Icons.lock_outline),
          label: const Text('Test execution disabled (no writes)'),
        ),
        if (_decisionGateResult != null) ...[
          const SizedBox(height: 10),
          SelectableText(
            _decisionGateResult!,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ],
        const SizedBox(height: 20),
        const Text(
          'Step 11F-Y — Real second-account isolation test',
          style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.navy),
        ),
        const SizedBox(height: 6),
        const Text(
          'Sign in as Account B, then paste Account A business UUID from SQL Editor. '
              'The UUID remains in this screen. Never paste a token or password.',
          style: TextStyle(color: AppColors.muted),
        ),
        const SizedBox(height: 8),
        TextField(
          decoration: const InputDecoration(
            labelText: 'Account A business UUID (not Account B)',
            border: OutlineInputBorder(),
          ),
          autocorrect: false,
          enableSuggestions: false,
          onChanged: (value) => _otherBusinessIdInput = value,
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed:
          _testingCrossTenant ? null : _testActualCrossTenantRejection,
          icon:
          _testingCrossTenant
              ? const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
              : const Icon(Icons.lock_outline),
          label: const Text('Test Account B cannot read Account A (no writes)'),
        ),
        if (_crossTenantResult != null) ...[
          const SizedBox(height: 10),
          SelectableText(
            _crossTenantResult!,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ],
        if (_reconciliationSecurityResult != null) ...[
          const SizedBox(height: 10),
          SelectableText(
            _reconciliationSecurityResult!,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ],
        if (_reconciliationPreviewResult != null) ...[
          const SizedBox(height: 16),
          SelectableText(
            _reconciliationPreviewResult!,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color:
              _reconciliationPreviewPassed
                  ? const Color(0xFF116A39)
                  : Colors.red.shade800,
            ),
          ),
        ],
        if (_reconciliationPreviewPassed) ...[
          const SizedBox(height: 16),
          for (final item in _reconciliationPreviewRows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Text(
                '${item['external_transaction_id']} • '
                    '${item['transaction_date']} • '
                    '${item['currency']} ${item['total_amount']} • '
                    '${(item['source'] as Map)['display_name']}',
                style: const TextStyle(fontSize: 13, color: AppColors.navy),
              ),
            ),
        ],
        const SizedBox(height: 16),
        const Text(
          'Check each record before deciding. Only approved sales count toward your reports.',
          style: TextStyle(fontSize: 12, color: AppColors.muted),
        ),
      ],
    );
  }

  /// Customer-first landing page. Keep legacy connection diagnostics
  /// available for administrators without showing them by default.
  Widget _dataHub() {
    return Column(
      crossAxisAlignment:CrossAxisAlignment.start,
      children:[
        Text('Add your business data',
          style:Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height:7),
        Text('Your data helps BusinessPilot show what is happening '
          'and what you can improve.',
          style:Theme.of(context).textTheme.bodyMedium),
        const SizedBox(height:18),
        Container(
          width:double.infinity,
          padding:const EdgeInsets.all(22),
          decoration:_cardDecoration(),
          child:Column(
            crossAxisAlignment:CrossAxisAlignment.start,
            children:[
              const Icon(Icons.receipt_long_outlined,
                color:AppColors.gold,size:28),
              const SizedBox(height:12),
              Text('Start with your expenses',
                style:Theme.of(context).textTheme.titleLarge),
              const SizedBox(height:5),
              Text('Add a CSV file of what you spent. We will '
                'organize it and show you simple insights.',
                style:Theme.of(context).textTheme.bodyMedium),
              const SizedBox(height:14),
              FilledButton.icon(
                onPressed:()=>_navigate(_Section.expenses),
                icon:const Icon(Icons.arrow_forward_rounded,size:18),
                label:const Text('Add expenses'),
              ),
            ],
          ),
        ),
        const SizedBox(height:14),
        Container(
          decoration:_cardDecoration(),
          child:ExpansionTile(
            leading:const Icon(Icons.settings_input_component_outlined,
              color:AppColors.blue),
            title:const Text('Advanced connections and tools'),
            subtitle:const Text('For POS connections, sales-file checks, '
              'and technical setup.'),
            children:[Padding(
              padding:const EdgeInsets.all(16),
              child:_connections(),
            )],
          ),
        ),
      ],
    );
  }

  Widget _salesHome() {
    return Column(
      crossAxisAlignment:CrossAxisAlignment.start,
      children:[
        Text('Understand your sales',
          style:Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height:7),
        Text('See sales that have been checked and added to your reports.',
          style:Theme.of(context).textTheme.bodyMedium),
        const SizedBox(height:19),
        _analyticsSummaryPanel(),
        const SizedBox(height:18),
        Container(
          decoration:_cardDecoration(),
          child:ExpansionTile(
            leading:const Icon(Icons.manage_search_outlined,
              color:AppColors.blue),
            title:const Text('Advanced sales checks'),
            subtitle:const Text('Extra tools for testing and checking data.'),
            children:[Padding(
              padding:const EdgeInsets.all(16),
              child:_reconciliationPreviewPanel(),
            )],
          ),
        ),
      ],
    );
  }

  Widget _sectionBody() {
    switch (_selected) {
      case _Section.overview:
        return _overview();
      case _Section.connections:
        return _dataHub();
      case _Section.sales:
        return _salesHome();
      case _Section.expenses:
        return ExpenseInsightsPage(businessId:widget.business['id'] as String);
      case _Section.products:
        return _productsSection();
      case _Section.analyst:
        return _emptySection(
          'AI business analyst',
          'Ask simple questions about your business',
          Icons.auto_awesome_outlined,
          'This feature is coming soon. For now, explore your spending and sales insights.',
        );
      case _Section.reports:
        return _emptySection(
          'Reports',
          'See the story behind your business numbers',
          Icons.description_outlined,
          'Beautiful, shareable reports are coming soon.',
        );
      case _Section.settings:
        return _settings();
    }
  }

  Widget _overview() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _eyebrow('BUSINESS OVERVIEW'),
        const SizedBox(height: 9),
        Text(
          'Your business, made clearer.',
          style: TextStyle(color: AppColors.muted, fontSize: 17),
        ),
        const SizedBox(height: 3),
        Text(
          _businessName,
          style: const TextStyle(
            fontSize: 31,
            fontWeight: FontWeight.w800,
            color: AppColors.navy,
          ),
        ),
        const SizedBox(height: 10),
        const Text(
          'See how your business is doing. Discover what needs your attention.',
          style: TextStyle(fontSize: 14, color: AppColors.muted),
        ),
        const SizedBox(height: 26),
        _setupBanner(),
        const SizedBox(height: 25),
        _analyticsSummaryPanel(),
        const SizedBox(height: 24),
        PendingReviewPanel(
          businessId: widget.business['id'] as String,
          onReview: _reviewDuplicateTransaction,
        ),
        const SizedBox(height: 24),
        _duplicateWarningsPanel(),
        const SizedBox(height: 24),
        ReviewHistoryPanel(
          businessId: widget.business['id'] as String,
          refreshRevision: _reviewHistoryRevision,
        ),
        const SizedBox(height: 24),
      ],
    );
  }

  Widget _setupBanner() {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF153936), Color(0xFF28645B)],
        ),
        borderRadius: BorderRadius.circular(18),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 570;
          final button = ElevatedButton.icon(
            onPressed: () => _navigate(_Section.connections),
            icon: const Icon(Icons.arrow_forward_rounded, size: 18),
            label: const Text('Add your data'),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: AppColors.blue,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
            ),
          );
          final message = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'YOUR NEXT STEP',
                style: TextStyle(
                  color: Color(0xFFBED6FF),
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.4,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _dailyAnalytics.isNotEmpty ? 'Your data is ready to explore' : 'Start with your business data',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 7),
              Text(
                _dailyAnalytics.isNotEmpty ? 'You can add more files whenever you need.' : 'Add a file to discover how your business is doing.',
                style: TextStyle(color: Color(0xFFE0EAFF), fontSize: 13),
              ),
            ],
          );
          if (compact) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [message, const SizedBox(height: 19), button],
            );
          }
          return Row(
            children: [
              Expanded(child: message),
              const SizedBox(width: 16),
              button,
            ],
          );
        },
      ),
    );
  }

  Widget _productsSection() {
    final isFirstLoad = _loadingProducts && _products.isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _eyebrow('SYNCED CATALOG'),
        const SizedBox(height: 9),
        const Text(
          'Products',
          style: TextStyle(
            color: AppColors.navy,
            fontSize: 29,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Read-only products imported from Loyverse. Sales rankings will be available after receipt synchronization.',
          style: TextStyle(color: AppColors.muted, fontSize: 14),
        ),
        const SizedBox(height: 22),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: _cardDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 12,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Loyverse catalog',
                        style: const TextStyle(
                          fontSize: 17,
                          color: AppColors.navy,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _products.isEmpty
                            ? 'No imported products on this page'
                            : '${_products.length} product(s) on page ${_productsPage + 1}',
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                  OutlinedButton.icon(
                    onPressed: _loadingProducts ? null : () => _loadProducts(),
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('Refresh catalog'),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              if (_loadingProducts) const LinearProgressIndicator(minHeight: 2),
              if (_productsError != null) ...[
                const SizedBox(height: 18),
                Text(
                  _productsError!,
                  style: const TextStyle(color: Color(0xFFB91C1C)),
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton(
                    onPressed: () => _loadProducts(page: _productsPage),
                    child: const Text('Try again'),
                  ),
                ),
              ] else if (isFirstLoad) ...[
                const SizedBox(height: 35),
                const Center(
                  child: Text(
                    'Loading synchronized products…',
                    style: TextStyle(color: AppColors.muted),
                  ),
                ),
                const SizedBox(height: 35),
              ] else if (_products.isEmpty) ...[
                const SizedBox(height: 22),
                const Center(
                  child: Icon(
                    Icons.inventory_2_outlined,
                    color: AppColors.blue,
                    size: 48,
                  ),
                ),
                const SizedBox(height: 16),
                const Center(
                  child: Text(
                    'No synchronized products yet',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 17,
                      color: AppColors.navy,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Your Loyverse test store returned 0 items. Add a sample item in Loyverse, then open Data connections and select Sync Loyverse products. Return here and refresh the catalog.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.muted, height: 1.5),
                ),
                const SizedBox(height: 20),
                Center(
                  child: OutlinedButton.icon(
                    onPressed: () => _navigate(_Section.connections),
                    icon: const Icon(Icons.cable_outlined),
                    label: const Text('Go to Data connections'),
                  ),
                ),
                const SizedBox(height: 20),
              ] else ...[
                for (final product in _products) ...[
                  _productRow(product),
                  const Divider(height: 22, color: AppColors.border),
                ],
                Wrap(
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  children: [
                    OutlinedButton(
                      onPressed:
                      (_loadingProducts || _productsPage == 0)
                          ? null
                          : () => _loadProducts(page: _productsPage - 1),
                      child: const Text('Previous'),
                    ),
                    Text(
                      'Page ${_productsPage + 1}',
                      style: const TextStyle(color: AppColors.muted),
                    ),
                    OutlinedButton(
                      onPressed:
                      (_loadingProducts || !_hasMoreProducts)
                          ? null
                          : () => _loadProducts(page: _productsPage + 1),
                      child: const Text('Next'),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _productRow(Map<String, dynamic> product) {
    final productId = product['id'] as String;
    final variants = _variantsByProduct[productId] ?? [];
    final name = product['name']?.toString() ?? 'Unnamed item';
    final description = product['description']?.toString();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: AppColors.softBlue,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.inventory_2_outlined,
                  color: AppColors.blue,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: const TextStyle(
                        color: AppColors.navy,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (description != null &&
                        description.trim().isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: 12,
                        ),
                      ),
                    ],
                    const SizedBox(height: 5),
                    Text(
                      '${variants.length} variant(s)',
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          for (final variant in variants) ...[
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(left: 54),
              child: Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  Text(
                    'SKU: ${_variantLabel(variant['sku'])}',
                    style: const TextStyle(fontSize: 12, color: AppColors.navy),
                  ),
                  Text(
                    'Price: ${_variantPrice(variant['default_price'])}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _variantLabel(Object? value) {
    final string = value?.toString().trim();
    return (string == null || string.isEmpty) ? '—' : string;
  }

  String _variantPrice(Object? value) {
    if (value == null) return 'Not provided';
    final amount = num.tryParse(value.toString());
    if (amount == null) return 'Not provided';
    return '$_currency ${amount.toStringAsFixed(2)}';
  }

  // Step 11E-D: sends a fixed non-sensitive CSV sample; no import or uploads.
  Future<void> _testCsvPreview() async {
    if (_testingCsvPreview) {
      return;
    }
    setState(() {
      _testingCsvPreview = true;
      _csvPreviewPassed = false;
      _csvPreviewResult = null;
    });

    const sampleCsv =
        'receipt_number,date,amount,tax,store,payment_method\n'
        'BP-DEMO-001,2026-11-20,76.00,0.00,Demo Store,Cash\n'
        'BP-DEMO-002,2026-11-21,25.50,1.25,Demo Store,Card';

    try {
      final client = Supabase.instance.client;
      final session = client.auth.currentSession;
      final businessId = widget.business['id'];
      if (session == null) {
        throw StateError('Sign in again to preview CSV.');
      }
      if (businessId is! String || businessId.isEmpty) {
        throw StateError('Business ID is missing.');
      }

      final response = await client.functions.invoke(
        'businesspilot-preview-csv',
        headers: {'Authorization': 'Bearer ${session.accessToken}'},
        body: {'business_id': businessId, 'csv_text': sampleCsv},
      );
      final data = response.data;
      if (response.status != 200 ||
          data is! Map ||
          data['success'] != true ||
          data['preview_only'] != true ||
          data['format'] != 'csv' ||
          data['database_writes'] != 0 ||
          data['mapping_confirmation_required'] != true ||
          data['structurally_valid'] != true ||
          data['rows_inspected'] != 2 ||
          data['columns_count'] != 6 ||
          data['rows_with_column_mismatch'] != 0 ||
          data['empty_rows'] != 0) {
        throw const FormatException('Unexpected CSV preview response.');
      }

      final mapping = data['suggested_mapping'];
      final missing = data['missing_basic_sales_fields'];
      final headers = data['columns'];
      if (mapping is! Map ||
          missing is! List ||
          missing.isNotEmpty ||
          headers is! List ||
          headers.length != 6 ||
          mapping['transaction_id'] != 'receipt_number' ||
          mapping['transaction_date'] != 'date' ||
          mapping['total_amount'] != 'amount' ||
          mapping['tax_amount'] != 'tax' ||
          mapping['store'] != 'store' ||
          mapping['payment_method'] != 'payment_method') {
        throw const FormatException('CSV mapping suggestions did not match.');
      }

      final previewMessage =
          'CSV PREVIEW PASSED\n'
          'Sample rows: ${data['rows_inspected']}\n'
          'Columns: ${data['columns_count']}\n'
          'Delimiter: ${data['delimiter']}\n'
          'Suggested mappings:\n'
          '• Transaction ID → ${mapping['transaction_id']}\n'
          '• Date → ${mapping['transaction_date']}\n'
          '• Total → ${mapping['total_amount']}\n'
          '• Tax → ${mapping['tax_amount']}\n'
          '• Store → ${mapping['store']}\n'
          '• Payment → ${mapping['payment_method']}\n'
          'Structure valid: YES\n'
          'Mapping confirmation required: YES\n'
          'Database writes: 0';
      if (!mounted) {
        return;
      }
      setState(() {
        _csvPreviewPassed = true;
        _csvPreviewResult = previewMessage;
      });
    } on FunctionException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _csvPreviewResult =
        'CSV preview returned HTTP ${error.status}. '
            'Check Supabase Edge Functions > businesspilot-preview-csv > Logs. '
            'No spreadsheet import was requested.';
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _csvPreviewResult =
        'CSV preview validation failed. Check the function logs and '
            'ensure you are signed in. No spreadsheet import was requested.';
      });
    } finally {
      if (mounted) {
        setState(() => _testingCsvPreview = false);
      }
    }
  }

  // Step 11E-E: preview a user-selected CSV without saving rows or jobs.
  // The server validates business ownership. No client-side service key is used.
  Future<void> _previewSelectedCsvFile() async {
    if (_previewingCsvFile) {
      return;
    }
    setState(() {
      _previewingCsvFile = true;
      _csvFilePreviewPassed = false;
      _csvFilePreviewResult = null;
      _csvFilePreviewName = null;
      _csvSelectedText = null;
      _csvPrepareJobPassed = false;
      _csvPrepareJobFeedback = null;
      _preparedCsvJobId = null;
      _preparedCsvJobPreviewPassed = false;
      _preparedCsvJobPreviewResult = null;
      _csvJobImportPassed = false;
      _csvJobImportResult = null;
      _csvRowValidationFeedback = null;
      _csvRowValidationPassed = false;
      _validatingCsvRows = false;
      _csvRowValidationRevision++;
      _csvMappingColumns = [];
      _csvSelectedMapping = {};
      _csvMappingConfirmed = false;
      _csvMappingFeedback = null;
      _csvTemplateSaveFeedback = null;
      _csvTemplateSavePassed = false;
      _csvPreviewRevision++;
      _savedCsvMappings = [];
      _selectedSavedCsvMappingId = null;
      _savedCsvMappingsFeedback = null;
      _savedCsvMappingsFeedbackOk = false;
    });

    try {
      final selected = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['csv'],
        withData: true,
        allowMultiple: false,
      );
      if (selected == null || selected.files.isEmpty) {
        // Cancelled file picker: no request was sent.
        return;
      }

      final picked = selected.files.single;
      // Conservative limit: text is sent as JSON, with possible escaping.
      const maxFileBytes = 100000;
      if (picked.size == 0 || picked.size > maxFileBytes) {
        throw const FormatException(
          'Select a non-empty CSV file smaller than 100 KB for this preview.',
        );
      }
      final bytes = picked.bytes;
      if (bytes == null || bytes.isEmpty || bytes.length > maxFileBytes) {
        throw const FormatException(
          'Unable to read this CSV file. Try a smaller UTF-8 CSV.',
        );
      }

      String csvText;
      try {
        // Strict decoding avoids silently corrupting non-UTF-8 headers.
        csvText = utf8.decode(bytes, allowMalformed: false);
      } on FormatException {
        throw const FormatException(
          'CSV must use UTF-8 encoding. Export it as UTF-8 CSV and retry.',
        );
      }
      if (csvText.trim().isEmpty) {
        throw const FormatException('The selected CSV file is empty.');
      }

      final client = Supabase.instance.client;
      final session = client.auth.currentSession;
      final businessId = widget.business['id'];
      if (session == null) {
        throw StateError('Sign in again to preview your CSV.');
      }
      if (businessId is! String || businessId.isEmpty) {
        throw StateError('Business ID is missing.');
      }

      final response = await client.functions.invoke(
        'businesspilot-preview-csv',
        headers: {'Authorization': 'Bearer ${session.accessToken}'},
        body: {'business_id': businessId, 'csv_text': csvText},
      );
      final data = response.data;
      if (response.status != 200 ||
          data is! Map ||
          data['success'] != true ||
          data['preview_only'] != true ||
          data['database_writes'] != 0 ||
          data['format'] != 'csv' ||
          data['mapping_confirmation_required'] != true ||
          data['columns'] is! List ||
          data['suggested_mapping'] is! Map ||
          data['missing_basic_sales_fields'] is! List ||
          data['rows_inspected'] is! int ||
          data['columns_count'] is! int ||
          data['structurally_valid'] is! bool ||
          data['rows_with_column_mismatch'] is! int ||
          data['empty_rows'] is! int) {
        throw const FormatException('Unexpected CSV preview response.');
      }
      final headers = data['columns'] as List;
      final mapping = data['suggested_mapping'] as Map;
      final missing = data['missing_basic_sales_fields'] as List;
      if (headers.length != data['columns_count'] ||
          !headers.every((value) => value is String) ||
          !missing.every((value) => value is String) ||
          !mapping.keys.every((value) => value is String) ||
          !mapping.values.every((value) => value is String)) {
        throw const FormatException('Invalid CSV preview metadata.');
      }

      // All values must refer to actual headers; reject malformed responses.
      final availableHeaders = headers.cast<String>();
      if (mapping.values.any((value) => !availableHeaders.contains(value)) ||
          mapping.keys.any(
                (value) => !_csvMappingFieldLabels.containsKey(value),
          )) {
        throw const FormatException(
          'Invalid mapping suggestions from backend.',
        );
      }

      final suggestions = mapping.entries
          .map((entry) => '• ${entry.key} → ${entry.value}')
          .join('\n');
      final missingLabel = missing.isEmpty ? 'None' : missing.join(', ');
      final structureOk = data['structurally_valid'] == true;
      final summary =
          'CSV FILE PREVIEW ${structureOk ? 'COMPLETE' : 'NEEDS CORRECTION'}\n'
          'Rows inspected: ${data['rows_inspected']}\n'
          'Columns: ${data['columns_count']}\n'
          'Delimiter: ${data['delimiter']}\n'
          'Headers: ${headers.join(', ')}\n'
          'Suggested mappings:\n${suggestions.isEmpty ? 'None' : suggestions}\n'
          'Missing basic sales fields: $missingLabel\n'
          'Rows with column mismatch: ${data['rows_with_column_mismatch']}\n'
          'Empty rows: ${data['empty_rows']}\n'
          'Structural validation: ${structureOk ? 'PASSED' : 'FAILED'}\n'
          'Mappings are suggestions only — no confirmation or import yet.\n'
          'Database writes: 0';
      if (!mounted) {
        return;
      }
      setState(() {
        _csvFilePreviewPassed = structureOk;
        _csvFilePreviewName = picked.name;
        _csvSelectedText = structureOk ? csvText : null;
        _csvFilePreviewResult = summary;
        if (structureOk) {
          _csvMappingRevision++;
          _csvMappingColumns = availableHeaders;
          _csvSelectedMapping = {
            for (final field in _csvMappingFieldLabels.keys)
              field: mapping[field] as String?,
          };
          _csvMappingConfirmed = false;
          _csvMappingFeedback = null;
          _csvTemplateSaveFeedback = null;
          _csvTemplateSavePassed = false;
        }
      });
    } on FunctionException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _csvFilePreviewResult =
        'CSV preview endpoint returned HTTP ${error.status}. '
            'Check businesspilot-preview-csv function logs. '
            'No database import was requested.';
      });
    } on FormatException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _csvFilePreviewResult = error.message;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _csvFilePreviewResult =
        'Unable to preview the selected CSV. Check login, file permissions '
            'and Edge Function logs. No import was requested.';
      });
    } finally {
      if (mounted) {
        setState(() => _previewingCsvFile = false);
      }
    }
  }

  // Local-only confirmation. Does not send mappings or sales data to backend.
  void _confirmCsvColumnMapping() {
    const requiredFields = [
      'transaction_id',
      'transaction_date',
      'total_amount',
    ];
    final missing =
    requiredFields
        .where((field) => _csvSelectedMapping[field] == null)
        .toList();
    final chosen = _csvSelectedMapping.values.whereType<String>().toList();
    final duplicates = chosen.length != chosen.toSet().length;
    final invalid = chosen.any(
          (column) => !_csvMappingColumns.contains(column),
    );
    setState(() {
      _csvMappingConfirmed = false;
      if (!_csvFilePreviewPassed || _csvMappingColumns.isEmpty) {
        _csvMappingFeedback = 'Preview a structurally valid CSV first.';
      } else if (missing.isNotEmpty) {
        _csvMappingFeedback =
        'Required fields must be mapped: ${missing.join(', ')}.';
      } else if (duplicates) {
        _csvMappingFeedback =
        'A CSV column cannot be assigned to multiple fields.';
      } else if (invalid) {
        _csvMappingFeedback = 'One or more selected columns are invalid.';
      } else {
        _csvMappingConfirmed = true;
        _csvMappingFeedback =
        'COLUMN MAPPING CONFIRMED (LOCAL PREVIEW ONLY)\n'
            'Required fields: 3 / 3\n'
            'Mapped fields: ${chosen.length}\n'
            'Database writes: 0\n'
            'Nothing has been saved or imported. '
            'You can revise mappings or choose another file.';
      }
    });
  }

  // Stores only a user-confirmed mapping and its name. The CSV file and
  // transaction rows are NEVER sent to this endpoint or stored by this step.
  Future<void> _saveCsvMappingTemplate() async {
    if (_savingCsvMappingTemplate ||
        !_csvFilePreviewPassed ||
        !_csvMappingConfirmed ||
        _csvMappingColumns.isEmpty) {
      return;
    }

    var enteredName = 'My sales CSV';
    final templateName = await showDialog<String>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
        title: const Text('Save CSV mapping template'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Only the template name and confirmed column mappings will '
                  'be saved. No CSV rows or sales will be imported.',
            ),
            const SizedBox(height: 12),
            TextField(
              onChanged: (value) => enteredName = value,
              maxLength: 120,
              autofocus: true,
              decoration: const InputDecoration(
                hintText: 'My sales CSV',
                labelText: 'Template name',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(enteredName),
            child: const Text('Save mapping'),
          ),
        ],
      ),
    );
    if (!mounted || templateName == null) {
      return;
    }
    final name = templateName.trim();
    if (name.isEmpty || name.length > 120) {
      setState(() {
        _csvTemplateSavePassed = false;
        _csvTemplateSaveFeedback = 'Enter a template name (1–120 characters).';
      });
      return;
    }

    // Snapshot the confirmed fields before the asynchronous request.
    final mapping = <String, String>{
      for (final entry in _csvSelectedMapping.entries)
        if (entry.value != null) entry.key: entry.value!,
    };
    const mandatory = ['transaction_id', 'transaction_date', 'total_amount'];
    if (mandatory.any((key) => !mapping.containsKey(key)) ||
        mapping.values.toSet().length != mapping.length ||
        mapping.values.any((column) => !_csvMappingColumns.contains(column))) {
      setState(() {
        _csvTemplateSavePassed = false;
        _csvTemplateSaveFeedback = 'Reconfirm a valid mapping before saving.';
      });
      return;
    }

    setState(() {
      _savingCsvMappingTemplate = true;
      _csvTemplateSavePassed = false;
      _csvTemplateSaveFeedback = null;
    });
    try {
      final client = Supabase.instance.client;
      final session = client.auth.currentSession;
      final businessId = widget.business['id'];
      if (session == null) {
        throw StateError('Session expired. Sign in again.');
      }
      if (businessId is! String || businessId.isEmpty) {
        throw StateError('Business ID is missing.');
      }
      final response = await client.functions.invoke(
        'businesspilot-save-csv-mapping',
        headers: {'Authorization': 'Bearer ${session.accessToken}'},
        body: {
          'business_id': businessId,
          'template_name': name,
          'columns': List<String>.from(_csvMappingColumns),
          'column_mapping': mapping,
        },
      );
      final data = response.data;
      if (response.status == 409 &&
          data is Map &&
          data['error'] == 'template_name_exists') {
        if (!mounted) return;
        setState(() {
          _csvTemplateSaveFeedback =
          'That template name already exists. Choose another name.';
        });
        return;
      }
      if (response.status != 200 ||
          data is! Map ||
          data['success'] != true ||
          data['template_saved'] != true ||
          data['template_name'] != name ||
          data['mapped_fields'] != mapping.length ||
          data['sales_written'] != 0 ||
          data['file_rows_written'] != 0 ||
          data['template_records_created'] != 1 ||
          data['template_id'] is! String) {
        throw const FormatException('Template saving was not confirmed.');
      }
      if (!mounted) return;
      setState(() {
        _csvTemplateSavePassed = true;
        _csvTemplateSaveFeedback =
        'MAPPING TEMPLATE SAVED\n'
            'Name: $name\n'
            'Mapped fields: ${mapping.length}\n'
            'Sales written: 0\n'
            'CSV rows written: 0';
      });
    } on FunctionException catch (error) {
      if (!mounted) return;
      setState(() {
        _csvTemplateSaveFeedback =
        'Save not confirmed (HTTP ${error.status}). '
            'Check businesspilot-save-csv-mapping logs before retrying.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _csvTemplateSaveFeedback =
        'Template save not confirmed. Check Supabase before retrying.';
      });
    } finally {
      if (mounted) {
        setState(() => _savingCsvMappingTemplate = false);
      }
    }
  }

  // Fetch mapping metadata only; never sends the CSV file or saves rows.
  Future<void> _loadSavedCsvMappings() async {
    if (_loadingSavedCsvMappings ||
        !_csvFilePreviewPassed ||
        _csvMappingColumns.isEmpty) {
      return;
    }
    final previewRevision = _csvPreviewRevision;
    setState(() {
      _loadingSavedCsvMappings = true;
      _savedCsvMappings = [];
      _selectedSavedCsvMappingId = null;
      _savedCsvMappingsFeedback = null;
      _savedCsvMappingsFeedbackOk = false;
    });
    try {
      final client = Supabase.instance.client;
      final session = client.auth.currentSession;
      final businessId = widget.business['id'];
      if (session == null) {
        throw StateError('Sign in again to load saved mappings.');
      }
      if (businessId is! String || businessId.isEmpty) {
        throw StateError('Business ID is missing.');
      }
      final response = await client.functions.invoke(
        'businesspilot-list-csv-mappings',
        headers: {'Authorization': 'Bearer ${session.accessToken}'},
        body: {'business_id': businessId},
      );
      final data = response.data;
      if (response.status != 200 ||
          data is! Map ||
          data['success'] != true ||
          data['database_writes'] != 0 ||
          data['more_available'] != false ||
          data['templates'] is! List ||
          data['templates_returned'] is! int) {
        throw const FormatException(
          'Saved template list could not be verified.',
        );
      }
      final rawTemplates = data['templates'] as List;
      if (rawTemplates.length != data['templates_returned'] ||
          rawTemplates.length > 50) {
        throw const FormatException('Invalid saved template count.');
      }
      final templates = <Map<String, dynamic>>[];
      final ids = <String>{};
      for (final raw in rawTemplates) {
        if (raw is! Map ||
            raw['id'] is! String ||
            raw['name'] is! String ||
            raw['dataset_type'] != 'sales_transactions' ||
            raw['column_mapping'] is! Map) {
          throw const FormatException('Invalid saved template metadata.');
        }
        final id = raw['id'] as String;
        final name = raw['name'] as String;
        if (id.isEmpty || name.trim().isEmpty || !ids.add(id)) {
          throw const FormatException('Duplicate or empty template metadata.');
        }
        final mapping = raw['column_mapping'] as Map;
        if (!mapping.keys.every(
              (key) => key is String && _csvMappingFieldLabels.containsKey(key),
        ) ||
            !mapping.values.every((value) => value is String)) {
          throw const FormatException('Invalid saved mapping fields.');
        }
        templates.add({
          'id': id,
          'name': name,
          'column_mapping': Map<String, String>.from(mapping),
        });
      }
      if (!mounted || previewRevision != _csvPreviewRevision) return;
      setState(() {
        _savedCsvMappings = templates;
        _savedCsvMappingsFeedbackOk = true;
        _savedCsvMappingsFeedback =
        templates.isEmpty
            ? 'No saved sales mapping templates yet.'
            : 'Loaded ${templates.length} saved template(s). Select one to apply.';
      });
    } on FunctionException catch (error) {
      if (!mounted || previewRevision != _csvPreviewRevision) return;
      setState(() {
        _savedCsvMappingsFeedbackOk = false;
        _savedCsvMappingsFeedback =
        'Unable to list templates (HTTP ${error.status}). '
            'Check businesspilot-list-csv-mappings function logs.';
      });
    } catch (_) {
      if (!mounted || previewRevision != _csvPreviewRevision) return;
      setState(() {
        _savedCsvMappingsFeedbackOk = false;
        _savedCsvMappingsFeedback =
        'Could not load saved templates. Check your connection and function logs.';
      });
    } finally {
      if (mounted && previewRevision == _csvPreviewRevision) {
        setState(() => _loadingSavedCsvMappings = false);
      }
    }
  }

  void _applySavedCsvMapping() {
    final id = _selectedSavedCsvMappingId;
    if (!_csvFilePreviewPassed || id == null) return;
    Map<String, dynamic>? selected;
    for (final template in _savedCsvMappings) {
      if (template['id'] == id) {
        selected = template;
        break;
      }
    }
    if (selected == null) return;
    final mapping = selected['column_mapping'] as Map<String, String>;
    const required = ['transaction_id', 'transaction_date', 'total_amount'];
    final columns = mapping.values.toList();
    final valid =
        required.every(mapping.containsKey) &&
            mapping.keys.every(_csvMappingFieldLabels.containsKey) &&
            columns.every(_csvMappingColumns.contains) &&
            columns.toSet().length == columns.length;
    if (!valid) {
      setState(() {
        _savedCsvMappingsFeedbackOk = false;
        _savedCsvMappingsFeedback =
        'This template cannot be applied: required fields are missing, '
            'or its columns do not match this CSV. No mapping was changed.';
      });
      return;
    }
    setState(() {
      _csvMappingRevision++;
      _csvSelectedMapping = {
        for (final field in _csvMappingFieldLabels.keys) field: mapping[field],
      };
      _csvMappingConfirmed = false; // User must confirm after applying.
      _csvRowValidationRevision++;
      _csvRowValidationPassed = false;
      _validatingCsvRows = false;
      _csvRowValidationFeedback = null;
      _csvMappingFeedback = null;
      _csvTemplateSaveFeedback = null;
      _csvTemplateSavePassed = false;
      _savedCsvMappingsFeedbackOk = true;
      _savedCsvMappingsFeedback =
      'Applied "${selected!['name']}" locally. Review and confirm mappings. '
          'Database writes: 0.';
    });
  }

  // Step 11E-L: read-only row validation after user confirms column mapping.
  // Does not create import jobs, store CSV rows, or write transactions.
  Future<void> _validateCsvRows() async {
    if (_validatingCsvRows ||
        !_csvMappingConfirmed ||
        !_csvFilePreviewPassed ||
        _csvSelectedText == null) {
      return;
    }
    final revision = ++_csvRowValidationRevision;
    final mapping = <String, String>{
      for (final entry in _csvSelectedMapping.entries)
        if (entry.value != null) entry.key: entry.value!,
    };
    final csvText = _csvSelectedText!;
    setState(() {
      _validatingCsvRows = true;
      _csvRowValidationPassed = false;
      _csvRowValidationFeedback = null;
    });

    try {
      final client = Supabase.instance.client;
      final session = client.auth.currentSession;
      final businessId = widget.business['id'];
      if (session == null || businessId is! String || businessId.isEmpty) {
        throw const FormatException('Sign in and select a business first.');
      }
      // Interpret the CSV using settings explicitly selected by the user.
      // The validator remains read-only and never performs FX conversion.
      final currency = _currency.toUpperCase();
      final response = await client.functions.invoke(
        'businesspilot-validate-csv-rows',
        headers: {'Authorization': 'Bearer ${session.accessToken}'},
        body: {
          'business_id': businessId,
          'csv_text': csvText,
          'mapping': mapping,
          'date_format': _csvValidationDateFormat,
          'decimal_separator': _csvValidationDecimalSeparator,
          'default_currency':
          RegExp(r'^[A-Z]{3}$').hasMatch(currency) ? currency : 'AED',
        },
      );
      final data = response.data;
      if (response.status != 200 ||
          data is! Map ||
          data['success'] != true ||
          data['validation_only'] != true ||
          data['database_writes'] != 0 ||
          data['dataset_grain'] != 'transaction' ||
          data['format'] != 'csv') {
        throw const FormatException(
          'The CSV row-validation response was not verified.',
        );
      }
      for (final field in [
        'rows_inspected',
        'valid_rows',
        'invalid_rows',
        'duplicate_ids_within_file',
        'sales_valid',
        'refunds_valid',
      ]) {
        if (data[field] is! int || (data[field] as int) < 0) {
          throw const FormatException('Invalid row-validation counts.');
        }
      }
      if (data['issues'] is! List ||
          data['all_rows_valid'] is! bool ||
          data['rows_inspected'] != data['valid_rows'] + data['invalid_rows'] ||
          data['sales_valid'] + data['refunds_valid'] != data['valid_rows'] ||
          data['all_rows_valid'] != (data['invalid_rows'] == 0)) {
        throw const FormatException('Inconsistent row-validation results.');
      }
      final issues = (data['issues'] as List)
          .take(20)
          .map((issue) {
        if (issue is! Map ||
            issue['row'] is! int ||
            issue['code'] is! String) {
          throw const FormatException('Invalid row issue detail.');
        }
        return 'Row ${issue['row']}: ${issue['code']}';
      })
          .join('\n');
      final passed = data['all_rows_valid'] == true;
      if (!mounted || revision != _csvRowValidationRevision) return;
      setState(() {
        _csvRowValidationPassed = passed;
        _csvRowValidationFeedback =
        'CSV ROW VALIDATION ${passed ? 'PASSED' : 'FOUND ISSUES'}\n'
            'Rows inspected: ${data['rows_inspected']}\n'
            'Valid rows: ${data['valid_rows']}\n'
            'Invalid rows: ${data['invalid_rows']}\n'
            'Duplicate IDs inside file: ${data['duplicate_ids_within_file']}\n'
            'Valid sales: ${data['sales_valid']}\n'
            'Valid refunds: ${data['refunds_valid']}\n'
            'Database writes: 0\n'
            'Database duplicate lookup: not performed\n'
            'Date interpretation: $_csvValidationDateFormat\n'
            'Decimal interpretation: ${_csvValidationDecimalSeparator == '.' ? 'dot (.)' : 'comma (,)'}\n'
            '${issues.isEmpty ? 'No row errors found.' : 'Issues (first 20):\n$issues'}';
      });
    } on FunctionException catch (error) {
      if (!mounted || revision != _csvRowValidationRevision) return;
      setState(() {
        _csvRowValidationPassed = false;
        _csvRowValidationFeedback =
        'CSV validation request failed (HTTP ${error.status}). '
            'Check businesspilot-validate-csv-rows logs. No import requested.';
      });
    } catch (_) {
      if (!mounted || revision != _csvRowValidationRevision) return;
      setState(() {
        _csvRowValidationPassed = false;
        _csvRowValidationFeedback =
        'CSV validation was not confirmed. Check format settings and '
            'businesspilot-validate-csv-rows logs. No import requested.';
      });
    } finally {
      if (mounted && revision == _csvRowValidationRevision) {
        setState(() => _validatingCsvRows = false);
      }
    }
  }

  bool get _csvCanPrepareJob {
    if (_preparingCsvJob ||
        _validatingCsvRows ||
        !_csvRowValidationPassed ||
        !_csvMappingConfirmed ||
        !_csvFilePreviewPassed ||
        _csvSelectedText == null ||
        _selectedSavedCsvMappingId == null) {
      return false;
    }
    Map<String, dynamic>? chosen;
    for (final item in _savedCsvMappings) {
      if (item['id'] == _selectedSavedCsvMappingId) {
        chosen = item;
        break;
      }
    }
    if (chosen == null || chosen['column_mapping'] is! Map<String, String>) {
      return false;
    }
    final selected = <String, String>{
      for (final entry in _csvSelectedMapping.entries)
        if (entry.value != null) entry.key: entry.value!,
    };
    final saved = chosen['column_mapping'] as Map<String, String>;
    if (selected.length != saved.length) return false;
    for (final entry in selected.entries) {
      if (saved[entry.key] != entry.value) return false;
    }
    return true;
  }

  Future<void> _prepareCsvImportJob() async {
    if (!_csvCanPrepareJob) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
        title: const Text('Prepare CSV import job?'),
        content: const Text(
          'This creates or reuses an import-job record in Supabase. '
              'It does NOT import sales or save CSV rows. '
              'The server revalidates the file using your saved template.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Prepare metadata only'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || !_csvCanPrepareJob) return;
    final revision = _csvRowValidationRevision;
    final previewRevision = _csvPreviewRevision;
    final templateId = _selectedSavedCsvMappingId!;
    final csvText = _csvSelectedText!;
    final dateFormat = _csvValidationDateFormat;
    final decimalSeparator = _csvValidationDecimalSeparator;
    final businessId = widget.business['id'];
    setState(() {
      _preparingCsvJob = true;
      _csvPrepareJobPassed = false;
      _csvPrepareJobFeedback = null;
    });
    try {
      final client = Supabase.instance.client;
      final session = client.auth.currentSession;
      if (session == null || businessId is! String || businessId.isEmpty) {
        throw StateError('Sign in again.');
      }
      final currency = _currency.toUpperCase();
      final response = await client.functions.invoke(
        'businesspilot-prepare-csv-job',
        headers: {'Authorization': 'Bearer ${session.accessToken}'},
        body: {
          'business_id': businessId,
          'template_id': templateId,
          'csv_text': csvText,
          'date_format': dateFormat,
          'decimal_separator': decimalSeparator,
          'default_currency':
          RegExp(r'^[A-Z]{3}$').hasMatch(currency) ? currency : 'AED',
        },
      );
      final data = response.data;
      if (response.status != 200 ||
          data is! Map ||
          data['success'] != true ||
          data['job_id'] is! String ||
          (data['job_id'] as String).isEmpty ||
          data['rows_validated'] is! int ||
          (data['rows_validated'] as int) < 1 ||
          data['database_sales_writes'] != 0 ||
          data['import_started'] != false ||
          data['csv_file_stored'] != false ||
          data['source_kind'] != 'spreadsheet' ||
          data['created'] is! bool ||
          (data['status'] != 'created' && data['status'] != 'completed')) {
        throw const FormatException('Job preparation response not confirmed.');
      }
      if (!mounted ||
          revision != _csvRowValidationRevision ||
          previewRevision != _csvPreviewRevision) {
        return;
      }
      if (data['status'] == 'completed') {
        // This exact file/template/settings combination was already imported.
        // Never offer a preview or execute action for a completed job.
        setState(() {
          _csvPrepareJobPassed = false;
          _preparedCsvJobId = null;
          _preparedCsvJobPreviewPassed = false;
          _preparedCsvJobPreviewResult = null;
          _csvPrepareJobFeedback =
          'ALREADY IMPORTED — NO CHANGES MADE\n'
              'An import job for this CSV and mapping has already completed.\n'
              'No new import started and no sales were written.';
        });
        return;
      }
      setState(() {
        _csvPrepareJobPassed = true;
        _preparedCsvJobId = data['job_id'] as String;
        _preparedCsvJobPreviewPassed = false;
        _preparedCsvJobPreviewResult = null;
        _csvPrepareJobFeedback =
        'CSV IMPORT JOB PREPARED\n'
            'Job: ${data['job_id']}\n'
            'Status: ${data['status']}\n'
            'Rows validated: ${data['rows_validated']}\n'
            'New job: ${data['created'] == true ? 'YES' : 'NO (reused)'}\n'
            'Sales written: 0\n'
            'File stored: NO\n'
            'Import started: NO';
      });
    } on FunctionException catch (error) {
      if (!mounted ||
          revision != _csvRowValidationRevision ||
          previewRevision != _csvPreviewRevision) {
        return;
      }
      setState(() {
        _csvPrepareJobFeedback =
        'Job preparation not confirmed (HTTP ${error.status}). '
            'Check function logs and import jobs before trying again.';
      });
    } catch (_) {
      if (!mounted ||
          revision != _csvRowValidationRevision ||
          previewRevision != _csvPreviewRevision) {
        return;
      }
      setState(() {
        _csvPrepareJobFeedback =
        'Job preparation not confirmed. Check the backend logs and '
            'import jobs before trying again.';
      });
    } finally {
      if (mounted) setState(() => _preparingCsvJob = false);
    }
  }

  // Step 11E-T: preview a prepared CSV job with zero database writes.
  // This function does not call execute_spreadsheet_sales_job_atomic.
  Future<void> _previewPreparedCsvExecution() async {
    if (_previewingPreparedCsvJob ||
        !_csvPrepareJobPassed ||
        !_csvRowValidationPassed ||
        _preparedCsvJobId == null ||
        _csvSelectedText == null ||
        !_csvCanPrepareJob) {
      return;
    }
    final revision = _csvRowValidationRevision;
    final fileRevision = _csvPreviewRevision;
    final jobId = _preparedCsvJobId!;
    final csvText = _csvSelectedText!;
    final dateFormat = _csvValidationDateFormat;
    final decimalSeparator = _csvValidationDecimalSeparator;
    setState(() {
      _previewingPreparedCsvJob = true;
      _preparedCsvJobPreviewResult = null;
      _preparedCsvJobPreviewPassed = false;
    });
    try {
      final client = Supabase.instance.client;
      final session = client.auth.currentSession;
      final businessId = widget.business['id'];
      if (session == null || businessId is! String || businessId.isEmpty) {
        throw StateError('Please sign in again.');
      }
      final currency = _currency.toUpperCase();
      final response = await client.functions.invoke(
        'businesspilot-preview-csv-execution',
        headers: {'Authorization': 'Bearer ${session.accessToken}'},
        body: {
          'business_id': businessId,
          'job_id': jobId,
          'csv_text': csvText,
          'date_format': dateFormat,
          'decimal_separator': decimalSeparator,
          'default_currency':
          RegExp(r'^[A-Z]{3}$').hasMatch(currency) ? currency : 'AED',
        },
      );
      final data = response.data;
      if (response.status != 200 ||
          data is! Map ||
          data['success'] != true ||
          data['preview_only'] != true ||
          data['import_enabled'] != false ||
          data['database_sales_writes'] != 0 ||
          data['job_status'] != 'created' ||
          data['reporting_state_on_future_import'] != 'pending_review' ||
          data['database_duplicate_check'] != 'not_performed' ||
          data['dataset_grain'] != 'transaction' ||
          data['normalized_rows'] is! int ||
          data['sales'] is! int ||
          data['refunds'] is! int ||
          data['currency_counts'] is! Map) {
        throw const FormatException('Unverified execution preview response.');
      }
      final rows = data['normalized_rows'] as int;
      final sales = data['sales'] as int;
      final refunds = data['refunds'] as int;
      final currencies = data['currency_counts'] as Map;
      if (rows < 1 ||
          rows > 100 ||
          sales < 0 ||
          refunds < 0 ||
          sales + refunds != rows ||
          currencies.entries.any(
                (entry) =>
            entry.key is! String ||
                entry.value is! int ||
                (entry.value as int) < 0,
          ) ||
          currencies.values.fold<int>(
            0,
                (total, value) => total + (value as int),
          ) !=
              rows) {
        throw const FormatException('Inconsistent execution preview counts.');
      }
      if (!mounted ||
          revision != _csvRowValidationRevision ||
          fileRevision != _csvPreviewRevision ||
          jobId != _preparedCsvJobId) {
        return;
      }
      final byCurrency = currencies.entries
          .map((entry) => '${entry.key}: ${entry.value}')
          .join(', ');
      setState(() {
        _preparedCsvJobPreviewPassed = true;
        _preparedCsvJobPreviewResult =
        'PREPARED CSV EXECUTION PREVIEW PASSED\n'
            'Job status: created\n'
            'Normalized transactions: $rows\n'
            'Sales: $sales\n'
            'Refunds: $refunds\n'
            'Currencies: $byCurrency\n'
            'Future reporting state: pending_review\n'
            'Database duplicate check: not performed\n'
            'Sales written: 0\n'
            'Import enabled: NO';
      });
    } on FunctionException catch (error) {
      if (!mounted ||
          revision != _csvRowValidationRevision ||
          fileRevision != _csvPreviewRevision) {
        return;
      }
      setState(() {
        _preparedCsvJobPreviewResult =
        'Execution preview failed (HTTP ${error.status}). '
            'Check the businesspilot-preview-csv-execution function logs. '
            'No import was requested.';
      });
    } catch (_) {
      if (!mounted ||
          revision != _csvRowValidationRevision ||
          fileRevision != _csvPreviewRevision) {
        return;
      }
      setState(() {
        _preparedCsvJobPreviewResult =
        'Execution preview was not verified. Check the prepared job, '
            'file, saved mapping, locale settings, and Edge Function logs. '
            'No sales import was requested.';
      });
    } finally {
      if (mounted) {
        setState(() => _previewingPreparedCsvJob = false);
      }
    }
  }

  // Step 11E-V: confirmed, bounded import of a previously previewed CSV.
  // Revalidation and job execution are performed on the trusted backend.
  Future<void> _executePreparedCsvJob() async {
    if (_executingCsvJob ||
        !_preparedCsvJobPreviewPassed ||
        !_csvPrepareJobPassed ||
        !_csvRowValidationPassed ||
        !_csvCanPrepareJob ||
        _preparedCsvJobId == null ||
        _csvSelectedText == null ||
        _csvJobImportPassed) {
      return;
    }

    final approved = await showDialog<bool>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
        title: const Text('Import validated CSV sales?'),
        content: const Text(
          'This will SAVE the validated transactions into the BusinessPilot '
              'database and COMPLETE the prepared import job. '
              'Imported sales stay pending review and will not automatically '
              'appear in approved financial reports. Nothing is sent to Loyverse. '
              'Continue only if this is your test CSV and you reviewed the '
              'execution preview.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Import test CSV'),
          ),
        ],
      ),
    );
    if (approved != true ||
        !mounted ||
        !_preparedCsvJobPreviewPassed ||
        !_csvCanPrepareJob ||
        _preparedCsvJobId == null) {
      return;
    }

    final jobId = _preparedCsvJobId!;
    final revision = _csvRowValidationRevision;
    final fileRevision = _csvPreviewRevision;
    final csvText = _csvSelectedText!;
    final dateFormat = _csvValidationDateFormat;
    final separator = _csvValidationDecimalSeparator;
    final currency = _currency.toUpperCase();
    setState(() {
      _executingCsvJob = true;
      _csvJobImportPassed = false;
      _csvJobImportResult = null;
      // Force a new server preview if this import is unsuccessful.
      _preparedCsvJobPreviewPassed = false;
    });

    try {
      final client = Supabase.instance.client;
      final session = client.auth.currentSession;
      final businessId = widget.business['id'];
      if (session == null || businessId is! String || businessId.isEmpty) {
        throw StateError('Please sign in again.');
      }
      final response = await client.functions.invoke(
        'businesspilot-execute-csv-job',
        headers: {'Authorization': 'Bearer ${session.accessToken}'},
        body: {
          'business_id': businessId,
          'job_id': jobId,
          'csv_text': csvText,
          'date_format': dateFormat,
          'decimal_separator': separator,
          'default_currency':
          RegExp(r'^[A-Z]{3}$').hasMatch(currency) ? currency : 'AED',
          'execute': true,
          'confirmation': 'IMPORT_TEST_CSV',
        },
      );
      final data = response.data;
      if (response.status != 200 ||
          data is! Map ||
          data['success'] != true ||
          data['dry_run'] != false ||
          data['imported'] != true ||
          data['job_status'] != 'completed' ||
          data['reporting_state'] != 'pending_review' ||
          data['reports_automatically_approved'] != false ||
          data['rows_processed'] is! int ||
          data['inserted'] is! int ||
          data['updated'] is! int ||
          data['unchanged'] is! int) {
        throw const FormatException('Import response not confirmed.');
      }
      final total = data['rows_processed'] as int;
      final inserted = data['inserted'] as int;
      final updated = data['updated'] as int;
      final unchanged = data['unchanged'] as int;
      if (total < 1 ||
          total > 100 ||
          inserted < 0 ||
          updated < 0 ||
          unchanged < 0 ||
          inserted + updated + unchanged != total) {
        throw const FormatException('Inconsistent import totals.');
      }
      if (!mounted ||
          revision != _csvRowValidationRevision ||
          fileRevision != _csvPreviewRevision ||
          jobId != _preparedCsvJobId) {
        return;
      }
      setState(() {
        _csvJobImportPassed = true;
        _csvPrepareJobPassed = false;
        _csvJobImportResult =
        'TEST CSV IMPORT CONFIRMED\n'
            'Job status: completed\n'
            'Rows processed: $total\n'
            'Inserted: $inserted\n'
            'Updated: $updated\n'
            'Unchanged: $unchanged\n'
            'Financial reporting: pending_review\n'
            'Verify the Supabase job and sales rows before continuing.';
      });
    } on FunctionException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _csvJobImportResult =
        'Import not confirmed (HTTP ${error.status}). Check Supabase '
            'job status and transaction counts BEFORE retrying. The server '
            'may have completed the import despite a lost response.';
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _csvJobImportResult =
        'Import not confirmed. Check Supabase job status and sales rows '
            'BEFORE retrying. No automatic retry was attempted.';
      });
    } finally {
      if (mounted) {
        setState(() => _executingCsvJob = false);
      }
    }
  }

  Widget _csvManualMappingEditor() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 16),
        const Divider(),
        const SizedBox(height: 10),
        const Text(
          'Confirm column mappings (read-only)',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: AppColors.navy,
          ),
        ),
        const SizedBox(height: 7),
        const Text(
          'Review the suggestions and select the correct CSV column for each '
              'BusinessPilot field. * marks required fields. Optional fields may '
              'remain unmapped. This step does not save a template or import rows.',
          style: TextStyle(color: AppColors.muted, fontSize: 12),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: _loadingSavedCsvMappings ? null : _loadSavedCsvMappings,
          icon:
          _loadingSavedCsvMappings
              ? const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
              : const Icon(Icons.folder_open_outlined),
          label: Text(
            _loadingSavedCsvMappings
                ? 'Loading saved templates...'
                : 'Load saved mapping templates (read-only)',
          ),
        ),
        if (_savedCsvMappings.isNotEmpty) ...[
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            key: ValueKey('saved_mapping_$_csvPreviewRevision'),
            value: _selectedSavedCsvMappingId,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Saved sales mapping template',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            items: [
              const DropdownMenuItem<String>(
                value: null,
                child: Text('Select a template'),
              ),
              for (final template in _savedCsvMappings)
                DropdownMenuItem<String>(
                  value: template['id'] as String,
                  child: Text(
                    template['name'] as String,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (id) {
              setState(() {
                _selectedSavedCsvMappingId = id;
                _savedCsvMappingsFeedback = null;
              });
            },
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed:
            _selectedSavedCsvMappingId == null
                ? null
                : _applySavedCsvMapping,
            icon: const Icon(Icons.playlist_add_check_outlined),
            label: const Text('Apply selected template (no import)'),
          ),
        ],
        if (_savedCsvMappingsFeedback != null) ...[
          const SizedBox(height: 8),
          Text(
            _savedCsvMappingsFeedback!,
            style: TextStyle(
              fontSize: 12,
              color:
              _savedCsvMappingsFeedbackOk
                  ? const Color(0xFF047857)
                  : const Color(0xFFB91C1C),
            ),
          ),
        ],
        const SizedBox(height: 12),
        for (final entry in _csvMappingFieldLabels.entries) ...[
          DropdownButtonFormField<String>(
            key: ValueKey('csv_mapping_${_csvMappingRevision}_${entry.key}'),
            value: _csvSelectedMapping[entry.key],
            isExpanded: true,
            decoration: InputDecoration(
              labelText: entry.value,
              border: const OutlineInputBorder(),
              isDense: true,
            ),
            items: [
              const DropdownMenuItem<String>(
                value: null,
                child: Text('Not mapped'),
              ),
              for (final column in _csvMappingColumns)
                DropdownMenuItem<String>(
                  value: column,
                  child: Text(column, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (value) {
              setState(() {
                _csvSelectedMapping[entry.key] = value;
                _csvMappingConfirmed = false;
                _csvRowValidationRevision++;
                _csvRowValidationPassed = false;
                _validatingCsvRows = false;
                _csvRowValidationFeedback = null;
                _csvMappingFeedback = null;
                _csvTemplateSaveFeedback = null;
                _csvTemplateSavePassed = false;
                _savedCsvMappingsFeedback = null;
              });
            },
          ),
          const SizedBox(height: 10),
        ],
        FilledButton.icon(
          onPressed: _confirmCsvColumnMapping,
          icon: const Icon(Icons.rule_folder_outlined),
          label: const Text('Confirm mappings (no import)'),
        ),
        if (_csvMappingConfirmed) ...[
          const SizedBox(height: 12),
          const Text(
            'CSV date and number formats (validation only)',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            key: const ValueKey('csv_date_format'),
            value: _csvValidationDateFormat,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Date format used in this file',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            items: const [
              DropdownMenuItem(value: 'ISO', child: Text('YYYY-MM-DD (ISO)')),
              DropdownMenuItem(value: 'DMY', child: Text('DD/MM/YYYY')),
              DropdownMenuItem(value: 'MDY', child: Text('MM/DD/YYYY')),
            ],
            onChanged:
            _validatingCsvRows
                ? null
                : (value) {
              if (value == null) return;
              setState(() {
                _csvValidationDateFormat = value;
                _csvRowValidationRevision++;
                _csvRowValidationPassed = false;
                _preparedCsvJobPreviewPassed = false;
                _csvRowValidationFeedback = null;
              });
            },
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            key: const ValueKey('csv_decimal_separator'),
            value: _csvValidationDecimalSeparator,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Decimal separator in this file',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            items: const [
              DropdownMenuItem(value: '.', child: Text('Dot: 1,234.50')),
              DropdownMenuItem(value: ',', child: Text('Comma: 1.234,50')),
            ],
            onChanged:
            _validatingCsvRows
                ? null
                : (value) {
              if (value == null) return;
              setState(() {
                _csvValidationDecimalSeparator = value;
                _csvRowValidationRevision++;
                _csvRowValidationPassed = false;
                _preparedCsvJobPreviewPassed = false;
                _csvRowValidationFeedback = null;
              });
            },
          ),
          const SizedBox(height: 8),
          const Text(
            'Choose how the original file represents dates and amounts. '
                'No currency conversion or database import is performed.',
            style: TextStyle(fontSize: 12),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _validatingCsvRows ? null : _validateCsvRows,
            icon:
            _validatingCsvRows
                ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
                : const Icon(Icons.fact_check_outlined),
            label: Text(
              _validatingCsvRows
                  ? 'Validating CSV rows...'
                  : 'Validate CSV rows (no import)',
            ),
          ),
          if (_csvRowValidationFeedback != null) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color:
                _csvRowValidationPassed
                    ? const Color(0xFFECFDF5)
                    : const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                _csvRowValidationFeedback!,
                style: TextStyle(
                  fontSize: 12,
                  color:
                  _csvRowValidationPassed
                      ? const Color(0xFF047857)
                      : const Color(0xFFB91C1C),
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          const Divider(height: 28),
          const Text(
            'Prepare import job — metadata only',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          const Text(
            'Load and apply a saved mapping template, confirm it, then '
                'validate all rows. The mapping must exactly match the saved '
                'template. Preparing a job does not import any sales.',
            style: TextStyle(fontSize: 12),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _csvCanPrepareJob ? _prepareCsvImportJob : null,
            icon:
            _preparingCsvJob
                ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
                : const Icon(Icons.assignment_turned_in_outlined),
            label: Text(
              _preparingCsvJob
                  ? 'Preparing import job...'
                  : 'Prepare CSV import job (no sales)',
            ),
          ),
          if (_csvPrepareJobFeedback != null) ...[
            const SizedBox(height: 8),
            Text(
              _csvPrepareJobFeedback!,
              style: TextStyle(
                fontSize: 12,
                color:
                _csvPrepareJobPassed
                    ? const Color(0xFF047857)
                    : const Color(0xFFB91C1C),
              ),
            ),
          ],
          if (_csvPrepareJobPassed && _preparedCsvJobId != null) ...[
            const SizedBox(height: 14),
            const Text(
              'Preview prepared CSV execution — no import',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            const Text(
              'Rechecks the prepared job, original file hash, saved mapping '
                  'and formats on the server. No sales or job status changes.',
              style: TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed:
              _previewingPreparedCsvJob || !_csvRowValidationPassed
                  ? null
                  : _previewPreparedCsvExecution,
              icon: const Icon(Icons.fact_check_outlined),
              label: Text(
                _previewingPreparedCsvJob
                    ? 'Previewing prepared job...'
                    : 'Preview prepared execution (no import)',
              ),
            ),
            if (_preparedCsvJobPreviewResult != null) ...[
              const SizedBox(height: 8),
              Text(
                _preparedCsvJobPreviewResult!,
                style: TextStyle(
                  color:
                  _preparedCsvJobPreviewPassed
                      ? const Color(0xFF16A477)
                      : const Color(0xFFD95359),
                  fontSize: 12,
                ),
              ),
            ],
            if (_preparedCsvJobPreviewPassed && !_csvJobImportPassed) ...[
              const SizedBox(height: 16),
              const Text(
                'Controlled test import',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              const Text(
                'Saves this validated test file only after confirmation. '
                    'Transactions remain pending review; no Loyverse changes.',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed:
                _executingCsvJob || !_csvCanPrepareJob
                    ? null
                    : _executePreparedCsvJob,
                icon:
                _executingCsvJob
                    ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
                    : const Icon(Icons.upload_file_outlined),
                label: Text(
                  _executingCsvJob
                      ? 'Importing test CSV...'
                      : 'Import validated test CSV',
                ),
              ),
            ],
          ],

          if (_csvJobImportResult != null) ...[
            const SizedBox(height: 10),
            Text(
              _csvJobImportResult!,
              style: TextStyle(
                fontSize: 12,
                color:
                _csvJobImportPassed
                    ? const Color(0xFF047857)
                    : const Color(0xFFB91C1C),
              ),
            ),
          ],
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed:
            _savingCsvMappingTemplate ? null : _saveCsvMappingTemplate,
            icon:
            _savingCsvMappingTemplate
                ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
                : const Icon(Icons.save_outlined),
            label: Text(
              _savingCsvMappingTemplate
                  ? 'Saving mapping template...'
                  : 'Save mapping as template',
            ),
          ),
        ],
        if (_csvTemplateSaveFeedback != null) ...[
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color:
              _csvTemplateSavePassed
                  ? const Color(0xFFECFDF5)
                  : const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              _csvTemplateSaveFeedback!,
              style: TextStyle(
                fontSize: 12,
                color:
                _csvTemplateSavePassed
                    ? const Color(0xFF047857)
                    : const Color(0xFFB91C1C),
              ),
            ),
          ),
        ],
        if (_csvMappingFeedback != null) ...[
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color:
              _csvMappingConfirmed
                  ? const Color(0xFFECFDF5)
                  : const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              _csvMappingFeedback!,
              style: TextStyle(
                fontSize: 12,
                color:
                _csvMappingConfirmed
                    ? const Color(0xFF047857)
                    : const Color(0xFFB91C1C),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _connections() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _eyebrow('DATA SOURCES'),
        const SizedBox(height: 9),
        const Text(
          'Connect your business data',
          style: TextStyle(
            color: AppColors.navy,
            fontWeight: FontWeight.w800,
            fontSize: 29,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'View live POS connection details and test read-only API access. '
              'Test POS access and manually synchronize Loyverse products.',
          style: TextStyle(color: AppColors.muted, fontSize: 14),
        ),
        const SizedBox(height: 23),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          decoration: _cardDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Universal CSV preview — test only',
                style: TextStyle(
                  color: AppColors.navy,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 7),
              const Text(
                'Send a built-in two-row CSV sample to the authenticated '
                    'preview endpoint. Verify column mapping and structural '
                    'validation. No files are uploaded and no sales are saved.',
                style: TextStyle(color: AppColors.muted, fontSize: 12),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _testingCsvPreview ? null : _testCsvPreview,
                icon:
                _testingCsvPreview
                    ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
                    : const Icon(Icons.table_chart_outlined),
                label: Text(
                  _testingCsvPreview
                      ? 'Validating CSV sample...'
                      : 'Test CSV preview (read-only)',
                ),
              ),
              if (_csvPreviewResult != null) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color:
                    _csvPreviewPassed
                        ? const Color(0xFFECFDF5)
                        : const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: SelectableText(
                    _csvPreviewResult!,
                    style: TextStyle(
                      color:
                      _csvPreviewPassed
                          ? const Color(0xFF047857)
                          : const Color(0xFFB91C1C),
                      fontSize: 12,
                      height: 1.5,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 15),
        // Step 11E-E: user-selected CSV, read-only preview.
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          decoration: _cardDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Preview your CSV file — no import',
                style: TextStyle(
                  color: AppColors.navy,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 7),
              const Text(
                'Choose a UTF-8 CSV smaller than 100 KB (up to 500 data rows). '
                    'The file text is sent securely to the preview function for '
                    'column suggestions and structural checks. Nothing is saved '
                    'to BusinessPilot. Do not use sensitive customer data for this test.',
                style: TextStyle(color: AppColors.muted, fontSize: 12),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _previewingCsvFile ? null : _previewSelectedCsvFile,
                icon:
                _previewingCsvFile
                    ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
                    : const Icon(Icons.upload_file_outlined),
                label: Text(
                  _previewingCsvFile
                      ? 'Inspecting selected file...'
                      : 'Choose CSV and preview (read-only)',
                ),
              ),
              if (_csvFilePreviewResult != null) ...[
                const SizedBox(height: 12),
                if (_csvFilePreviewName != null)
                  Text(
                    'Selected: $_csvFilePreviewName',
                    style: const TextStyle(
                      color: AppColors.muted,
                      fontSize: 12,
                    ),
                  ),
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color:
                    _csvFilePreviewPassed
                        ? const Color(0xFFECFDF5)
                        : const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: SelectableText(
                    _csvFilePreviewResult!,
                    style: TextStyle(
                      color:
                      _csvFilePreviewPassed
                          ? const Color(0xFF047857)
                          : const Color(0xFFB91C1C),
                      fontSize: 12,
                      height: 1.5,
                    ),
                  ),
                ),
              ],
              if (_csvFilePreviewPassed && _csvMappingColumns.isNotEmpty)
                _csvManualMappingEditor(),
            ],
          ),
        ),
        const SizedBox(height: 15),
        _connectionCard(
          'Loyverse POS',
          Icons.point_of_sale_rounded,
          'Connection details are verified against your BusinessPilot account',
          _loyverseStatusLabel,
        ),
        const SizedBox(height: 12),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          decoration: _cardDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Live connection status',
                      style: TextStyle(
                        color: AppColors.navy,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Refresh connection status',
                    onPressed:
                    _loadingLoyverseStatus ? null : _loadLoyverseStatus,
                    icon:
                    _loadingLoyverseStatus
                        ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                        : const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              _connectionDetail('Status', _loyverseStatusLabel),
              const SizedBox(height: 8),
              _connectionDetail(
                'Connected on',
                _formatConnectionDate(_loyverseConnectedAt),
              ),
              const SizedBox(height: 8),
              _connectionDetail(
                'Last synchronized',
                _formatConnectionDate(_loyverseLastSyncedAt),
              ),
              const SizedBox(height: 8),
              _connectionDetail(
                'Access token expiry',
                _formatConnectionDate(_loyverseTokenExpiresAt),
              ),
              if (_loyverseStatusError != null) ...[
                const SizedBox(height: 10),
                Text(
                  _loyverseStatusError!,
                  style: const TextStyle(color: Color(0xFFB91C1C)),
                ),
              ],
              const SizedBox(height: 8),
              const Text(
                'Times shown in your local time zone. Connection status '
                    'does not guarantee that the API is currently reachable.',
                style: TextStyle(color: AppColors.muted, fontSize: 11),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: _testingLoyverse ? null : _testLoyverseStart,
              icon:
              _testingLoyverse
                  ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
                  : const Icon(Icons.verified_user_outlined),
              label: Text(
                _testingLoyverse
                    ? 'Checking secure connection...'
                    : 'Test secure connection',
              ),
            ),
            const Text(
              'Developer test — creates a temporary OAuth state only',
              style: TextStyle(color: AppColors.muted, fontSize: 12),
            ),
          ],
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _testingLoyverseApi ? null : _testLoyverseApi,
          icon:
          _testingLoyverseApi
              ? const SizedBox(
            height: 18,
            width: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
              : const Icon(Icons.cloud_done_outlined),
          label: Text(
            _testingLoyverseApi
                ? 'Testing Loyverse API...'
                : 'Test real Loyverse API',
          ),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed:
          _syncingLoyverseProducts ||
              _loadingLoyverseStatus ||
              _loyverseStatus != 'connected' ||
              _loyverseTokenExpired
              ? null
              : _syncLoyverseProducts,
          icon:
          _syncingLoyverseProducts
              ? const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
              : const Icon(Icons.sync_rounded),
          label: Text(
            _syncingLoyverseProducts
                ? 'Synchronizing Loyverse products...'
                : 'Sync Loyverse products',
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Manual pilot sync: saves items and variants to BusinessPilot. '
              'Does not update Loyverse or synchronize sales.',
          style: TextStyle(color: AppColors.muted, fontSize: 12),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed:
          _testingLoyverseReceipts ||
              _loadingLoyverseStatus ||
              _loyverseStatus != 'connected' ||
              _loyverseTokenExpired
              ? null
              : _testLoyverseReceipts,
          icon:
          _testingLoyverseReceipts
              ? const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
              : const Icon(Icons.receipt_long_outlined),
          label: Text(
            _testingLoyverseReceipts
                ? 'Testing Loyverse receipts...'
                : 'Test Loyverse sales API',
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Read-only diagnostic: checks at most one receipt. '
              'Does not import sales or customer details.',
          style: TextStyle(color: AppColors.muted, fontSize: 12),
        ),
        if (_receiptsTestResult != null) ...[
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color:
              _receiptsTestPassed
                  ? const Color(0xFFECFDF5)
                  : const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              _receiptsTestResult!,
              style: TextStyle(
                color:
                _receiptsTestPassed
                    ? const Color(0xFF047857)
                    : const Color(0xFFB91C1C),
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed:
          _inspectingLoyverseReceipt ||
              _loadingLoyverseStatus ||
              _loyverseStatus != 'connected' ||
              _loyverseTokenExpired
              ? null
              : _inspectLoyverseReceipt,
          icon:
          _inspectingLoyverseReceipt
              ? const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
              : const Icon(Icons.fact_check_outlined),
          label: Text(
            _inspectingLoyverseReceipt
                ? 'Inspecting receipt mapping...'
                : 'Inspect receipt mapping',
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Read-only inspection of one receipt. Shows field availability '
              'and types, without importing sales or customer data.',
          style: TextStyle(color: AppColors.muted, fontSize: 12),
        ),
        if (_receiptInspectionResult != null) ...[
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color:
              _receiptInspectionPassed
                  ? const Color(0xFFECFDF5)
                  : const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(12),
            ),
            child: SelectableText(
              _receiptInspectionResult!,
              style: TextStyle(
                color:
                _receiptInspectionPassed
                    ? const Color(0xFF047857)
                    : const Color(0xFFB91C1C),
                fontSize: 13,
                height: 1.5,
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed:
          _validatingSalesImport ||
              _loadingLoyverseStatus ||
              _loyverseStatus != 'connected' ||
              _loyverseTokenExpired
              ? null
              : _validateSalesImport,
          icon:
          _validatingSalesImport
              ? const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
              : const Icon(Icons.fact_check_rounded),
          label: Text(
            _validatingSalesImport
                ? 'Validating sales import...'
                : 'Validate sales import (dry run)',
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Checks the newest Loyverse receipt without importing it. '
              'Database writes must remain zero.',
          style: TextStyle(color: AppColors.muted, fontSize: 12),
        ),
        if (_salesDryRunResult != null) ...[
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color:
              _salesDryRunPassed
                  ? const Color(0xFFECFDF5)
                  : const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(12),
            ),
            child: SelectableText(
              _salesDryRunResult!,
              style: TextStyle(
                color:
                _salesDryRunPassed
                    ? const Color(0xFF047857)
                    : const Color(0xFFB91C1C),
                fontSize: 13,
                height: 1.5,
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed:
          _salesDryRunPassed &&
              _salesDryRunReceiptFound &&
              !_importingOneReceipt &&
              !_validatingSalesImport &&
              !_loadingLoyverseStatus &&
              _loyverseStatus == 'connected' &&
              !_loyverseTokenExpired
              ? _importFirstSalesReceipt
              : null,
          icon:
          _importingOneReceipt
              ? const SizedBox(
            height: 18,
            width: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
              : const Icon(Icons.save_alt_rounded),
          label: Text(
            _importingOneReceipt
                ? 'Importing first test receipt...'
                : 'Import one test receipt',
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Pilot test: requires a successful dry run in this session. '
              'Imports the newest Loyverse receipt only, after confirmation. '
              'Repeat the dry run before attempting another import.',
          style: TextStyle(color: AppColors.muted, fontSize: 12),
        ),
        if (_firstSalesImportResult != null) ...[
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color:
              _firstSalesImportPassed
                  ? const Color(0xFFECFDF5)
                  : const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(12),
            ),
            child: SelectableText(
              _firstSalesImportResult!,
              style: TextStyle(
                color:
                _firstSalesImportPassed
                    ? const Color(0xFF047857)
                    : const Color(0xFFB91C1C),
                fontSize: 13,
                height: 1.5,
              ),
            ),
          ),
        ],
        const SizedBox(height: 22),
        const Divider(height: 1, color: AppColors.border),
        const SizedBox(height: 18),
        const Text(
          'Sales pagination preview',
          style: TextStyle(
            color: AppColors.navy,
            fontWeight: FontWeight.w800,
            fontSize: 16,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Read-only preview of up to 150 receipts across 3 pages '
              'from the last 30 days. Does not import or update sales.',
          style: TextStyle(color: AppColors.muted, fontSize: 12),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed:
          _previewingSalesPages ||
              _loadingLoyverseStatus ||
              _loyverseStatus != 'connected' ||
              _loyverseTokenExpired
              ? null
              : _previewSalesPagination,
          icon:
          _previewingSalesPages
              ? const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
              : const Icon(Icons.list_alt_rounded),
          label: Text(
            _previewingSalesPages
                ? 'Previewing sales pages...'
                : 'Preview sales pagination (read-only)',
          ),
        ),
        if (_salesPagesPreviewResult != null) ...[
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color:
              _salesPagesPreviewPassed
                  ? const Color(0xFFECFDF5)
                  : const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(12),
            ),
            child: SelectableText(
              _salesPagesPreviewResult!,
              style: TextStyle(
                color:
                _salesPagesPreviewPassed
                    ? const Color(0xFF047857)
                    : const Color(0xFFB91C1C),
                fontSize: 13,
                height: 1.5,
              ),
            ),
          ),
        ],
        const SizedBox(height: 22),
        const Divider(height: 1, color: AppColors.border),
        const SizedBox(height: 18),
        const Text(
          'Bounded sales batch validation',
          style: TextStyle(
            color: AppColors.navy,
            fontWeight: FontWeight.w800,
            fontSize: 16,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Read-only test of the new batch importer: up to 20 receipts '
              'across 2 pages. This does not write sales or advance checkpoints.',
          style: TextStyle(color: AppColors.muted, fontSize: 12),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed:
          _validatingBatchSync ||
              _loadingLoyverseStatus ||
              _loyverseStatus != 'connected' ||
              _loyverseTokenExpired
              ? null
              : _validateBatchSalesSync,
          icon:
          _validatingBatchSync
              ? const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
              : const Icon(Icons.fact_check_outlined),
          label: Text(
            _validatingBatchSync
                ? 'Validating sales batch...'
                : 'Validate batch sync (dry run)',
          ),
        ),
        if (_batchSyncDryRunResult != null) ...[
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color:
              _batchSyncDryRunPassed
                  ? const Color(0xFFECFDF5)
                  : const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(12),
            ),
            child: SelectableText(
              _batchSyncDryRunResult!,
              style: TextStyle(
                color:
                _batchSyncDryRunPassed
                    ? const Color(0xFF047857)
                    : const Color(0xFFB91C1C),
                fontSize: 13,
                height: 1.5,
              ),
            ),
          ),
        ],
        const SizedBox(height: 14),
        const Text(
          'First bounded batch import — TEST STORE ONLY',
          style: TextStyle(
            color: AppColors.navy,
            fontWeight: FontWeight.w800,
            fontSize: 14,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'This action writes to Supabase and advances the successful sync '
              'checkpoint. Run the dry-run check first, then confirm the import. '
              'Do not use on a production store yet.',
          style: TextStyle(color: AppColors.muted, fontSize: 12),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed:
          _importingSalesBatch ||
              _validatingBatchSync ||
              !_batchSyncDryRunPassed ||
              _lastBatchDryRunReceiptCount == null ||
              _loadingLoyverseStatus ||
              _loyverseStatus != 'connected' ||
              _loyverseTokenExpired
              ? null
              : _importSalesBatch,
          icon:
          _importingSalesBatch
              ? const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
              : const Icon(Icons.cloud_upload_outlined),
          label: Text(
            _importingSalesBatch
                ? 'Importing and tracking batch...'
                : 'Import bounded test batch (confirmation required)',
          ),
        ),
        if (_salesBatchImportResult != null) ...[
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color:
              _salesBatchImportPassed
                  ? const Color(0xFFECFDF5)
                  : const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(12),
            ),
            child: SelectableText(
              _salesBatchImportResult!,
              style: TextStyle(
                color:
                _salesBatchImportPassed
                    ? const Color(0xFF047857)
                    : const Color(0xFFB91C1C),
                fontSize: 13,
                height: 1.5,
              ),
            ),
          ),
        ],
        if (_productSyncResult != null) ...[
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color:
              _productSyncPassed
                  ? const Color(0xFFECFDF5)
                  : const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              _productSyncResult!,
              style: TextStyle(
                color:
                _productSyncPassed
                    ? const Color(0xFF047857)
                    : const Color(0xFFB91C1C),
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
        if (_loyverseApiResult != null) ...[
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color:
              _loyverseApiPassed
                  ? const Color(0xFFECFDF5)
                  : const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              _loyverseApiResult!,
              style: TextStyle(
                color:
                _loyverseApiPassed
                    ? const Color(0xFF047857)
                    : const Color(0xFFB91C1C),
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
        if (_loyverseTestMessage != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            width: double.infinity,
            decoration: BoxDecoration(
              color:
              _loyverseTestPassed
                  ? const Color(0xFFECFDF5)
                  : const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              _loyverseTestMessage!,
              style: TextStyle(
                color:
                _loyverseTestPassed
                    ? const Color(0xFF047857)
                    : const Color(0xFFB91C1C),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
        const SizedBox(height: 12),
        _connectionCard(
          'Shopify',
          Icons.shopping_bag_outlined,
          'Planned after our first verified connector',
          'Not available',
        ),
        const SizedBox(height: 12),
        _connectionCard(
          'CSV / Excel import',
          Icons.file_upload_outlined,
          'File validation and imports are coming next',
          'Not available',
        ),
        const SizedBox(height: 20),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: AppColors.softBlue,
            borderRadius: BorderRadius.circular(14),
          ),
          child: const Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline_rounded, color: AppColors.blue),
              SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Loyverse connection status is read from Supabase. Product sync is available; sales and refunds are not imported yet. The receipt API test is read-only.',
                  style: TextStyle(
                    color: AppColors.navy,
                    fontSize: 13,
                    height: 1.5,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _connectionDetail(String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 145,
          child: Text(
            label,
            style: const TextStyle(color: AppColors.muted, fontSize: 12),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              color: AppColors.navy,
              fontWeight: FontWeight.w600,
              fontSize: 12,
            ),
          ),
        ),
      ],
    );
  }

  Widget _connectionCard(
      String name,
      IconData icon,
      String description,
      String status,
      ) {
    return Container(
      decoration: _cardDecoration(),
      padding: const EdgeInsets.all(20),
      child: Row(
        children: [
          Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(
              color: AppColors.softBlue,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, color: AppColors.blue),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: AppColors.navy,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  description,
                  style: const TextStyle(color: AppColors.muted, fontSize: 12),
                ),
                const SizedBox(height: 7),
                Text(
                  status,
                  style: const TextStyle(
                    color: AppColors.blue,
                    fontWeight: FontWeight.w700,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptySection(
      String title,
      String subtitle,
      IconData icon,
      String explanation,
      ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _eyebrow('BUSINESS INTELLIGENCE'),
        const SizedBox(height: 9),
        Text(
          title,
          style: const TextStyle(
            color: AppColors.navy,
            fontSize: 29,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          subtitle,
          style: const TextStyle(color: AppColors.muted, fontSize: 14),
        ),
        const SizedBox(height: 23),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(28),
          decoration: _cardDecoration(),
          child: Column(
            children: [
              const SizedBox(height: 35),
              Container(
                width: 76,
                height: 76,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.softBlue,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Icon(icon, color: AppColors.blue, size: 36),
              ),
              const SizedBox(height: 18),
              const Text(
                'Not available yet',
                style: TextStyle(
                  color: AppColors.navy,
                  fontWeight: FontWeight.w800,
                  fontSize: 20,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                explanation,
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.muted, height: 1.6),
              ),
              const SizedBox(height: 24),
              OutlinedButton.icon(
                onPressed: () => _navigate(_Section.connections),
                icon: const Icon(Icons.cable_outlined),
                label: const Text('View data connections'),
              ),
              const SizedBox(height: 35),
            ],
          ),
        ),
      ],
    );
  }

  Widget _settings() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _eyebrow('WORKSPACE'),
        const SizedBox(height: 9),
        const Text(
          'Business settings',
          style: TextStyle(
            color: AppColors.navy,
            fontSize: 29,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'These are the details we use for your reports.',
          style: TextStyle(color: AppColors.muted),
        ),
        const SizedBox(height: 23),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(22),
          decoration: _cardDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _detail('Business name', _businessName),
              const Divider(height: 28),
              _detail('Industry', '${widget.business['industry'] ?? '—'}'),
              const Divider(height: 28),
              _detail('Currency', _currency),
              const Divider(height: 28),
              _detail('Country', '${widget.business['country_code'] ?? '—'}'),
              const Divider(height: 28),
              _detail('Time zone', '${widget.business['timezone'] ?? 'UTC'}'),
              const Divider(height: 28),
              _detail(
                'Account',
                Supabase.instance.client.auth.currentUser?.email ?? '—',
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _detail(String name, String value) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        width: 124,
        child: Text(
          name,
          style: const TextStyle(color: AppColors.muted, fontSize: 13),
        ),
      ),
      Expanded(
        child: Text(
          value,
          style: const TextStyle(
            color: AppColors.navy,
            fontWeight: FontWeight.w600,
            fontSize: 13,
          ),
        ),
      ),
    ],
  );

  Widget _eyebrow(String label) => Text(
    label,
    style: const TextStyle(
      color: AppColors.blue,
      fontWeight: FontWeight.w800,
      letterSpacing: 1.4,
      fontSize: 11,
    ),
  );


  BoxDecoration _cardDecoration() => BoxDecoration(
    color: Colors.white,
    border: Border.all(color: AppColors.border),
    borderRadius: BorderRadius.circular(20),
    boxShadow: const [BoxShadow(color: Color(0x07162B2E), blurRadius: 20, offset: Offset(0, 6))],
  );
}
