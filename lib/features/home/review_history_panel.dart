import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Read-only history of owner-authorized financial review decisions.
typedef ReviewHistoryLoader = Future<Map<String, dynamic>> Function(
  int limit, int offset,
);

class ReviewHistoryPanel extends StatefulWidget {
  const ReviewHistoryPanel({
    super.key,
    required this.businessId,
    this.refreshRevision = 0,
    this.loader,
  });

  final String businessId;
  /// Incremented by the parent after a review attempt to refresh audit data.
  final int refreshRevision;
  /// Test seam: inject a read-only response; never accepts write callbacks.
  final ReviewHistoryLoader? loader;

  @override
  State<ReviewHistoryPanel> createState() => _ReviewHistoryPanelState();
}

class _ReviewHistoryPanelState extends State<ReviewHistoryPanel> {
  static const _limit = 20;
  int _page = 0;
  int _requestId = 0;
  bool _loading = false;
  bool _hasMore = false;
  String? _error;
  List<Map<String, dynamic>> _events = [];

  @override
  void initState() {
    super.initState();
    _load(0);
  }

  @override
  void didUpdateWidget(covariant ReviewHistoryPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.businessId != widget.businessId) {
      _load(0);
    } else if (oldWidget.refreshRevision != widget.refreshRevision) {
      _load(_page);
    }
  }

  Future<Map<String, dynamic>> _fetch(int limit, int offset) async {
    final client = Supabase.instance.client;
    if (client.auth.currentSession == null) {
      throw StateError('Sign in again before viewing review history.');
    }
    final raw = await client.rpc(
      'get_business_review_history',
      params: {
        'p_business_id': widget.businessId,
        'p_limit': limit,
        'p_offset': offset,
      },
    );
    if (raw is! Map) {
      throw const FormatException('Invalid history response.');
    }
    return Map<String, dynamic>.from(raw);
  }

  Future<void> _load(int page) async {
    if (!mounted || page < 0 || page > 500) return;
    final requestId = ++_requestId;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final raw = await (widget.loader ?? _fetch)(_limit, page * _limit);
      if (raw['success'] != true ||
          raw['read_only'] != true ||
          raw['database_writes'] != 0 ||
          raw['page_limit'] != _limit ||
          raw['page_offset'] != page * _limit ||
          raw['more_available'] is! bool ||
          raw['rows'] is! List) {
        throw const FormatException('History response failed verification.');
      }
      final rows = raw['rows'] as List;
      if (rows.length > _limit) {
        throw const FormatException('History page exceeded expected size.');
      }
      final parsed = <Map<String, dynamic>>[];
      for (final value in rows) {
        if (value is! Map) {
          throw const FormatException('History event is malformed.');
        }
        final event = Map<String, dynamic>.from(value);
        if (event['event_id'] is! String ||
            event['transaction_id'] is! String ||
            event['reviewed_at'] is! String ||
            event['external_transaction_id'] is! String ||
            event['transaction_date'] is! String ||
            event['reason'] is! String ||
            event['source_name'] is! String ||
            event['currency'] is! String ||
            event['previous_state'] != 'pending_review' ||
            event['reviewed_by_owner'] != true ||
            (event['decision'] != 'approved' &&
                event['decision'] != 'excluded') ||
            num.tryParse('${event['total_amount']}') == null) {
          throw const FormatException('History event did not pass validation.');
        }
        parsed.add(event);
      }
      if (!mounted || _requestId != requestId) return;
      setState(() {
        _events = parsed;
        _page = page;
        _hasMore = raw['more_available'] == true;
      });
    } catch (_) {
      if (!mounted || _requestId != requestId) return;
      setState(() {
        _events = [];
        _hasMore = false;
        _error = 'Review history could not be loaded. Check your login and refresh.';
      });
    } finally {
      if (mounted && _requestId == requestId) {
        setState(() => _loading = false);
      }
    }
  }

  Widget _eventCard(Map<String, dynamic> e) {
    final approved = e['decision'] == 'approved';
    final amount = num.tryParse('${e['total_amount']}')!;
    final timestamp = DateTime.tryParse(e['reviewed_at'] as String);
    final reviewedAt = timestamp == null
        ? e['reviewed_at'] as String
        : timestamp.toLocal().toString().split('.').first;
    return Container(
      padding: const EdgeInsets.all(12),
      margin: const EdgeInsets.only(bottom: 9),
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).dividerColor),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Chip(
                label: Text(approved ? 'Approved' : 'Excluded'),
                avatar: Icon(
                  approved ? Icons.check_circle_outline : Icons.block_outlined,
                  size: 18,
                  color: approved ? Colors.green.shade700 : Colors.deepOrange,
                ),
              ),
              Text(
                '${e['currency']} ${amount.toStringAsFixed(2)}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              Text(
                '${e['external_transaction_id']}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ],
          ),
          Text('Source: ${e['source_name']} · Sale date: ${e['transaction_date']}'),
          Text('Reviewed: $reviewedAt (device local time)'),
          Text('Current status: ${e['current_state']}'),
          const SizedBox(height: 7),
          Text('Reason: ${e['reason']}'),
        ],
      ),
    );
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
                Text('Transaction review history',
                    style: Theme.of(context).textTheme.titleLarge),
                OutlinedButton.icon(
                  onPressed: _loading ? null : () => _load(_page),
                  icon: const Icon(Icons.refresh, size: 16),
                  label: const Text('Refresh history'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'Read-only audit trail of approvals and exclusions. '
              'It shows the recorded decision, reason, source, and time. '
              'History entries cannot be changed here.',
            ),
            const SizedBox(height: 12),
            if (_loading) const LinearProgressIndicator(),
            if (_error != null)
              Text(_error!, style: const TextStyle(color: Colors.redAccent)),
            if (!_loading && _error == null && _events.isEmpty)
              const Text('No review decisions have been recorded yet.'),
            if (!_loading && _error == null)
              ..._events.map(_eventCard),
            const SizedBox(height: 4),
            Wrap(
              spacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Page ${_page + 1}'),
                TextButton(
                  onPressed: _loading || _page == 0
                      ? null : () => _load(_page - 1),
                  child: const Text('Previous'),
                ),
                TextButton(
                  onPressed: _loading || !_hasMore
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
