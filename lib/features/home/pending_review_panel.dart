import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Owner-scoped, read-only page of transactions awaiting a review decision.
/// The review callback is responsible for confirmation and any server write.
typedef PendingReviewPageLoader = Future<Map<String, dynamic>> Function(int page);

class PendingReviewPanel extends StatefulWidget {
  const PendingReviewPanel({
    super.key,
    required this.businessId,
    required this.onReview,
    this.pageLoader,
  });

  final String businessId;
  final Future<void> Function(Map<String, dynamic>) onReview;
  /// Injectable only to allow tests to verify the panel without any network.
  final PendingReviewPageLoader? pageLoader;

  @override
  State<PendingReviewPanel> createState() => _PendingReviewPanelState();
}

class _PendingReviewPanelState extends State<PendingReviewPanel> {
  static const int _pageSize = 20;
  List<Map<String, dynamic>> _rows = [];
  int _page = 0;
  int _request = 0;
  bool _loading = false;
  bool _reviewing = false;
  bool _hasMore = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load(0);
  }

  @override
  void didUpdateWidget(covariant PendingReviewPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.businessId != widget.businessId) {
      _load(0);
    }
  }

  Future<Map<String, dynamic>> _fetch(int page) async {
    final client = Supabase.instance.client;
    final session = client.auth.currentSession;
    if (session == null) throw StateError('Please sign in again.');
    final response = await client.functions.invoke(
      'businesspilot-reconciliation',
      headers: {'Authorization': 'Bearer ${session.accessToken}'},
      body: {
        'action': 'preview',
        'business_id': widget.businessId,
        'page': page,
        'page_size': _pageSize,
      },
    );
    if (response.status != 200 || response.data is! Map) {
      throw const FormatException('Pending review endpoint unavailable');
    }
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<void> _load(int page) async {
    if (page < 0 || !mounted) return;
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final raw = await (widget.pageLoader ?? _fetch)(page);
      if (raw['success'] != true ||
          raw['preview_only'] != true ||
          raw['can_execute'] != false ||
          raw['database_writes'] != 0 ||
          raw['business_id'] != widget.businessId ||
          raw['page'] != page ||
          raw['page_size'] != _pageSize ||
          raw['more_available'] is! bool ||
          raw['rows'] is! List) {
        throw const FormatException('Invalid pending review response.');
      }
      final list = raw['rows'] as List;
      if (list.length > _pageSize) {
        throw const FormatException('Too many transactions in response.');
      }
      final parsed = <Map<String, dynamic>>[];
      for (final item in list) {
        if (item is! Map) throw const FormatException('Invalid transaction.');
        final row = Map<String, dynamic>.from(item);
        if (row['id'] is! String ||
            row['reporting_state'] != 'pending_review' ||
            row['external_transaction_id'] is! String ||
            row['currency'] is! String ||
            row['transaction_date'] is! String ||
            row['source'] is! Map ||
            num.tryParse('${row['total_amount']}') == null) {
          throw const FormatException('Invalid pending review item.');
        }
        parsed.add(row);
      }
      if (!mounted || request != _request) return;
      setState(() {
        _rows = parsed;
        _page = page;
        _hasMore = raw['more_available'] == true;
      });
    } catch (_) {
      if (!mounted || request != _request) return;
      setState(() {
        _error = 'Pending transactions could not be loaded. Refresh and try again.';
        _rows = [];
        _hasMore = false;
      });
    } finally {
      if (mounted && request == _request) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _review(Map<String, dynamic> item) async {
    if (_reviewing || _loading) return;
    setState(() => _reviewing = true);
    try {
      await widget.onReview({
        'id': item['id'],
        'status': item['reporting_state'],
        'transaction_id': item['external_transaction_id'],
        'currency': item['currency'],
        'amount': item['total_amount'],
        'cancelled': item['is_cancelled'],
      });
    } finally {
      if (mounted) {
        setState(() => _reviewing = false);
        await _load(_page);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Pending transaction reviews',
                    style: Theme.of(context).textTheme.titleLarge),
                OutlinedButton.icon(
                  onPressed: _reviewing || _loading ? null : () => _load(_page),
                  icon: const Icon(Icons.refresh, size: 16),
                  label: const Text('Refresh'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'Review transactions even when a possible duplicate warning '
              'disappears. Check each source record before deciding. '
              'Pending transactions are excluded from approved financial totals.',
            ),
            const SizedBox(height: 12),
            if (_loading) const LinearProgressIndicator(),
            if (_error != null)
              Text(_error!, style: const TextStyle(color: Colors.redAccent)),
            if (!_loading && _error == null && _rows.isEmpty)
              const Text('No pending transactions on this page.'),
            if (!_loading && _error == null)
              ..._rows.map((item) {
                final source = Map<String, dynamic>.from(item['source'] as Map);
                final amount = num.tryParse('${item['total_amount']}')!;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                    title: Text('${item['currency']} ${amount.toStringAsFixed(2)} · '
                        '${item['external_transaction_id']}'),
                    subtitle: Text('${item['transaction_date']} · '
                        '${source['display_name'] ?? 'Data source'}'
                        '${item['is_cancelled'] == true ? ' · Cancelled' : ''}'),
                    trailing: OutlinedButton(
                      onPressed: _reviewing ? null : () => _review(item),
                      child: const Text('Review'),
                    ),
                  ),
                );
              }),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Page ${_page + 1}'),
                TextButton(
                  onPressed: _loading || _reviewing || _page == 0
                      ? null : () => _load(_page - 1),
                  child: const Text('Previous'),
                ),
                TextButton(
                  onPressed: _loading || _reviewing || !_hasMore
                      ? null : () => _load(_page + 1),
                  child: const Text('Next'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
