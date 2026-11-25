import '../../shared/widgets/renthub_dialog.dart';
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/network/api_client.dart';
import '../../core/network/user_facing_error.dart';
import 'live_price_sources.dart';
import 'admin_record_models.dart';
import 'admin_record_list_design.dart';
import 'admin_design.dart';
import 'admin_record_widgets.dart';

class PricingReferenceApi {
  PricingReferenceApi(this.client);
  final ApiClient client;
  int pageSize = 20;
  String search = '', status = 'all', sort = 'newest';
  Future<Map<String, dynamic>> detail(String id) async =>
      Map<String, dynamic>.from(await client.request('GET',
              '/admin/records/pricing-references/${Uri.encodeComponent(id)}')
          as Map);
  static const readTimeout = Duration(seconds: 15);
  Future<Map<String, dynamic>> sources() async =>
      Map<String, dynamic>.from(await client
          .request('GET', '/admin/pricing-references/sources')
          .timeout(readTimeout) as Map);
  Future<void> syncSource(String id) async => client.request('POST',
      '/admin/pricing-references/sources/${Uri.encodeComponent(id)}/sync',
      body: {'confirmed': true});
  Future<void> setSourceEnabled(String id, bool enabled) async =>
      client.request('PATCH',
          '/admin/pricing-references/sources/${Uri.encodeComponent(id)}',
          body: {'enabled': enabled, 'confirmed': true});
  Future<Map<String, dynamic>> list(int page) async {
    final query = Uri(queryParameters: {
      'page': '$page',
      'limit': '$pageSize',
      if (search.isNotEmpty) 'search': search,
      if (status != 'all') 'status': status,
      if (sort != 'newest') 'sort': sort,
    }).query;
    final response = await client
        .requestEnvelope('GET', '/admin/records/pricing-references?$query')
        .timeout(readTimeout);
    return {
      'items': response['data'],
      'total': (response['meta'] as Map)['total']
    };
  }

  Future<void> deactivate(String id) async =>
      client.request('PATCH', '/admin/pricing-references/$id/deactivate',
          body: {'confirmed': true});
}

String _referenceError(Object exception) {
  if (exception is ApiException) {
    switch (exception.code) {
      case 'PRICE_SOURCE_REVIEW_REQUIRED':
        return 'This source needs a one-time access review before it can be enabled. Ask the project maintainer to check the source conditions.';
      case 'PRICE_SOURCE_PARSER_UNAVAILABLE':
      case 'PRICE_SOURCE_UNAVAILABLE':
        return 'This source could not be checked. It may be unavailable or its price page may have changed. Existing references are kept.';
      case 'PRICE_SOURCE_BUSY_OR_DISABLED':
        return 'This source is already updating or is disabled. Refresh the source status to check.';
    }
    if (exception.status == 404) {
      return 'The running API does not have rental-price references available. Restart the API with the latest code, then try again.';
    }
  }
  if (exception is TimeoutException) {
    return 'The price request took too long. Check your connection and try again.';
  }
  return friendlyError(exception);
}

class LivePricingReferencesPage extends StatefulWidget {
  const LivePricingReferencesPage({super.key, required this.api});
  final PricingReferenceApi api;
  @override
  State<LivePricingReferencesPage> createState() =>
      _LivePricingReferencesPageState();
}

class _LivePricingReferencesPageState extends State<LivePricingReferencesPage> {
  bool loading = false, working = false;
  bool errorOnSavedPrices = false;
  String? error, actionError;
  List<Map<String, dynamic>> items = [];
  int page = 1, total = 0;
  int loadVersion = 0;
  bool loaded = false;
  Timer? searchDebounce;
  final search = TextEditingController();
  @override
  void dispose() {
    searchDebounce?.cancel();
    search.dispose();
    loadVersion++;
    super.dispose();
  }

  void _resetFilters() {
    searchDebounce?.cancel();
    search.clear();
    widget.api
      ..search = ''
      ..status = 'all'
      ..sort = 'newest';
    page = 1;
    _load();
  }

  void _search(String value) {
    searchDebounce?.cancel();
    setState(() {
      loadVersion++;
      loading = false;
      loaded = false;
      items = [];
      widget.api.search = value.trim();
      page = 1;
    });
    searchDebounce = Timer(const Duration(milliseconds: 350), _load);
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final version = ++loadVersion;
    setState(() {
      loading = true;
      error = null;
      errorOnSavedPrices = false;
    });
    try {
      final result = await widget.api.list(page);
      if (mounted && version == loadVersion) {
        setState(() {
          items = (result['items'] as List)
              .map((row) => Map<String, dynamic>.from(row as Map))
              .toList();
          total = (result['total'] as num).toInt();
          loaded = true;
        });
        if (page > 1 && (page - 1) * widget.api.pageSize >= total) {
          page = total == 0 ? 1 : (total / widget.api.pageSize).ceil();
          await _load();
        }
      }
    } catch (exception) {
      if (mounted && version == loadVersion) {
        setState(() {
          error = _referenceError(exception);
          errorOnSavedPrices = true;
        });
      }
    } finally {
      if (mounted && version == loadVersion) setState(() => loading = false);
    }
  }

  Future<void> _deactivate(Map<String, dynamic> item) async {
    if (working) return;
    final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => rentHubDialog(
              scrollable: true,
              title: const Text('Stop using this price reference?'),
              content: Text('${item['brand']} ${item['productModel']}'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Cancel')),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Deactivate'))
              ],
            ));
    if (accepted != true || !mounted) return;
    setState(() {
      working = true;
      actionError = null;
    });
    try {
      await widget.api.deactivate(item['publicId'] as String);
      if (mounted) await _load();
    } catch (exception) {
      if (!mounted) return;
      setState(() {
        working = false;
        actionError = _referenceError(exception);
      });
      await showDialog<void>(
          context: context,
          builder: (context) => rentHubDialog(
                  title: const Text('Price reference could not be updated'),
                  content: Text(actionError!),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Close'))
                  ]));
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> _showReference(Map<String, dynamic> row) async {
    await showAdminRecordDialog(context,
        type: 'pricing-references',
        record: row,
        loadRecord: () => widget.api.detail(row['publicId'] as String),
        actions: (context, record, reload) => [
              if (record['active'] == true)
                TextButton(
                    onPressed: working
                        ? null
                        : () async {
                            await _deactivate(record);
                            await reload();
                          },
                    child: const Text('Deactivate'))
            ]);
    if (mounted) await _load();
  }

  Widget _savedPrices() {
    final filtered = widget.api.search.isNotEmpty ||
        widget.api.status != 'all' ||
        widget.api.sort != 'newest';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const AdminPageHeading(
          title: 'Saved references',
          subtitle: 'Advertised prices are separate from completed rentals.'),
      if (actionError != null)
        Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(actionError!,
                style: TextStyle(color: Theme.of(context).colorScheme.error))),
      AdminSurface(
          padding: EdgeInsets.zero,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AdminManagementToolbar(
                search: search,
                onSearch: _search,
                onClear: () {
                  search.clear();
                  _search('');
                },
                onReset: _resetFilters,
                onRefresh: _load,
                sort: widget.api.sort,
                onSort: (value) {
                  widget.api.sort = value;
                  page = 1;
                  _load();
                },
                total: total,
                loaded: loaded,
                loading: loading || working,
                filtered: filtered,
                placeholder: 'Search product or source',
                filters: [
                  AdminFilterControl(
                      label: 'Status',
                      value: widget.api.status,
                      options: const {
                        'all': 'All statuses',
                        'active': 'In use',
                        'inactive': 'Not in use'
                      },
                      onChanged: (value) {
                        widget.api.status = value;
                        page = 1;
                        _load();
                      })
                ]),
            if (loading) const LinearProgressIndicator(minHeight: 2),
            if (error != null && errorOnSavedPrices && items.isNotEmpty)
              Padding(padding: const EdgeInsets.all(16), child: Text(error!)),
            const Divider(height: 1),
            SizedBox(
                height: items.isEmpty
                    ? 220
                    : MediaQuery.sizeOf(context).width < 900
                        ? math.min(480, items.length * 440.0)
                        : math.min(
                            480,
                            MediaQuery.textScalerOf(context)
                                .scale(64 + items.length * 100.0)),
                child: items.isEmpty
                    ? AdminRecordFeedback(
                        loading: loading,
                        error: errorOnSavedPrices,
                        title: loading
                            ? 'Loading saved prices'
                            : errorOnSavedPrices
                                ? 'Saved prices could not be loaded'
                                : filtered
                                    ? 'No matching prices'
                                    : 'No saved prices yet',
                        message: errorOnSavedPrices
                            ? error!
                            : filtered
                                ? 'Try another search or reset the filters.'
                                : 'Check the price sources below for available updates.',
                        onRetry: loading
                            ? null
                            : filtered && !errorOnSavedPrices
                                ? _resetFilters
                                : _load,
                        action: filtered && !errorOnSavedPrices
                            ? 'Reset filters'
                            : 'Try again')
                    : AdminRecordList(columns: const [
                        AdminRecordColumn('Product', flex: 2.8),
                        AdminRecordColumn('Advertised price', flex: 2),
                        AdminRecordColumn('Source / checked', flex: 2.3),
                        AdminRecordColumn('Status', flex: 1.5),
                        AdminRecordColumn('Action', flex: 1.7),
                      ], rows: [
                        for (final row in items)
                          AdminRecordListRow(
                              identity: TextButton(
                                  style: TextButton.styleFrom(
                                      alignment: Alignment.centerLeft),
                                  onPressed: () => _showReference(row),
                                  child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                            '${row['brand'] ?? ''} ${row['productModel'] ?? ''}'
                                                .trim(),
                                            style: const TextStyle(
                                                fontWeight: FontWeight.w700)),
                                        if (row['rentalDurationDays'] != null)
                                          Text(
                                              '${row['rentalDurationDays']} day(s)',
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .bodySmall),
                                      ])),
                              onOpen: () => _showReference(row),
                              cells: [
                                Text(
                                    '${adminMoney(row['quotedAmount'])} / ${row['rentalDurationDays']} day(s)'),
                                Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                          '${row['sourceName'] ?? 'Not available'}'),
                                      Text(adminDate(row['observedAt']),
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodySmall)
                                    ]),
                                AdminStatusBadge(row['active'] == true
                                    ? 'In use'
                                    : 'Not in use'),
                                AdminRecordOpenAction(
                                    onPressed: () => _showReference(row)),
                              ])
                      ])),
            const Divider(height: 1),
            AdminPagination(
                page: page,
                limit: widget.api.pageSize,
                total: total,
                loading: loading || working,
                onLimit: (value) {
                  widget.api.pageSize = value;
                  page = 1;
                  _load();
                },
                onPage: (value) {
                  page = value;
                  _load();
                }),
          ])),
    ]);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Rental-price references')),
      body: Center(
          child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1480),
              child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _savedPrices(),
                        const SizedBox(height: 24),
                        LivePriceSourcesPanel(api: widget.api),
                      ])))));
}
