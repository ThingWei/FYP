import '../../shared/widgets/section_help.dart';
import '../../shared/widgets/renthub_dialog.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../core/network/api_client.dart';
import '../../core/network/user_facing_error.dart';
import 'live_price_sources.dart';
import 'admin_record_models.dart';
import 'admin_record_list_design.dart';
import 'admin_design.dart';
import 'admin_record_widgets.dart';

String _identityDetails(Map row) => [
      for (final entry in const {
        'isbn': 'ISBN',
        'edition': 'Edition',
        'variant': 'Variant',
        'packageType': 'Package'
      }.entries)
        if (row[entry.key] is String && (row[entry.key] as String).isNotEmpty)
          '${entry.value}: ${row[entry.key]}',
    ].join(' · ');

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
  Future<({String name, String content})?> pickCsv() async {
    final file = await FilePicker.pickFile(
        dialogTitle: 'Choose rental-price CSV',
        type: FileType.custom,
        allowedExtensions: ['csv'],
        windowsOptions: const WindowsOptions(lockParentWindow: true));
    if (file == null) return null;
    if ((await file.length().timeout(readTimeout) ?? 0) > 1048576) {
      throw ApiException(413, 'File exceeds 1 MB');
    }
    final Uint8List bytes;
    try {
      bytes = await file.readAsBytes().timeout(readTimeout);
    } catch (exception) {
      throw ApiException(422, 'CSV file could not be read',
          code: 'CSV_READ_FAILED', details: exception);
    }
    if (bytes.length > 1048576) throw ApiException(413, 'File exceeds 1 MB');
    try {
      return (name: file.name, content: utf8.decode(bytes));
    } on FormatException {
      throw ApiException(422, 'Choose a valid UTF-8 CSV file',
          details: [
            {'field': 'csv', 'message': 'Choose a UTF-8 CSV file'}
          ],
          code: 'CSV_NOT_UTF8');
    }
  }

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

  Future<Map<String, dynamic>> preview(String csv) async =>
      Map<String, dynamic>.from(await client.request(
          'POST', '/admin/pricing-references/preview',
          body: {'csv': csv}).timeout(readTimeout) as Map);
  Future<Map<String, dynamic>> import(String csv) async =>
      Map<String, dynamic>.from(await client.request(
          'POST', '/admin/pricing-references/import',
          body: {'csv': csv, 'confirmed': true}) as Map);
  Future<void> deactivate(String id) async =>
      client.request('PATCH', '/admin/pricing-references/$id/deactivate',
          body: {'confirmed': true});
  Future<Map<String, dynamic>> template() async =>
      Map<String, dynamic>.from(await client
          .request('GET', '/admin/pricing-references/template')
          .timeout(readTimeout) as Map);

  Future<bool> saveTemplate(Map<String, dynamic> template) async {
    if (template['fileName'] is! String || template['content'] is! String) {
      throw ApiException(502, 'Invalid CSV template response',
          code: 'INVALID_RESPONSE');
    }
    try {
      return await FilePicker.saveFile(
            fileName: template['fileName'] as String,
            bytes:
                Uint8List.fromList(utf8.encode(template['content'] as String)),
            mimeType: 'text/csv',
            dialogTitle: 'Save rental-price CSV template',
            windowsOptions: const WindowsOptions(lockParentWindow: true),
          ) !=
          null;
    } catch (exception) {
      throw ApiException(422, 'CSV template could not be saved',
          code: 'CSV_SAVE_FAILED', details: exception);
    }
  }
}

String _referenceError(Object exception) {
  if (exception is ApiException) {
    switch (exception.code) {
      case 'CSV_READ_FAILED':
        return 'We couldn’t read that CSV. Make sure it is available on this computer and not locked, then choose it again.';
      case 'CSV_NOT_UTF8':
        return 'Save the file as CSV UTF-8 and choose it again.';
      case 'CSV_SAVE_FAILED':
        return 'We couldn’t save the CSV. Choose a folder you can write to and try again. If the file dialog does not open, fully close and restart RentHub.';
      case 'INVALID_PRICE_CSV':
        return 'This CSV could not be previewed. Use the downloaded template headers, add at least one observation and check quoting, dates and numeric values.';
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
    return 'The CSV request took too long. Check that the RentHub API is running, then try again. Your selected file is kept.';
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
  bool loading = false, working = false, reviewed = false;
  bool errorOnSavedPrices = false;
  String? error, fileName, selectedCsv, feedback;
  Map<String, dynamic>? preview;
  List<Map<String, dynamic>> items = [];
  int page = 1, total = 0;
  int previewPage = 1, previewLimit = 20;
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

  Future<void> _run(Future<void> Function() action) async {
    if (working) return;
    setState(() {
      working = true;
      error = null;
      errorOnSavedPrices = false;
      feedback = null;
    });
    try {
      await action();
    } catch (exception) {
      if (mounted) {
        setState(() {
          error = _referenceError(exception);
          feedback = null;
        });
      }
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> _pick() => _run(() async {
        final file = await widget.api.pickCsv();
        if (file == null || !mounted) return;
        final csv = file.content;
        setState(() {
          selectedCsv = csv;
          fileName = file.name;
          preview = null;
          previewPage = 1;
          reviewed = false;
          feedback = 'Reading $fileName and checking the CSV…';
        });
        final checked = await widget.api.preview(csv);
        if (mounted) {
          setState(() {
            preview = checked;
            feedback = null;
          });
        }
      });
  Future<void> _previewAgain() => _run(() async {
        final checked = await widget.api.preview(selectedCsv!);
        if (mounted) {
          setState(() {
            preview = checked;
            feedback = null;
            reviewed = false;
          });
        }
      });
  Future<void> _download() => _run(() async {
        setState(() => feedback = 'Preparing the CSV template…');
        final template = await widget.api.template();
        if (!mounted) return;
        setState(() =>
            feedback = 'Choose where to save the CSV in the file dialog.');
        final saved = await widget.api.saveTemplate(template);
        if (mounted) {
          setState(() => feedback = saved
              ? 'CSV template saved. Open it in Excel or a text editor, add observations, then choose it here to preview.'
              : 'Save cancelled. No file was downloaded.');
        }
      });
  Future<void> _import() async {
    if (working) return;
    final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => rentHubDialog(
              scrollable: true,
              title: const Text('Import reviewed prices?'),
              content: const Text(
                  'These will be used as advertised asking prices, not completed rentals. Existing observations will not be overwritten.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Cancel')),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Confirm import'))
              ],
            ));
    if (accepted != true || !mounted) return;
    await _run(() async {
      final result = await widget.api.import(selectedCsv!);
      if (!mounted) return;
      setState(() {
        feedback =
            '${result['imported']} imported; ${result['duplicates']} duplicates skipped.';
        preview = null;
        reviewed = false;
        selectedCsv = null;
        fileName = null;
        page = 1;
      });
      await _load();
    });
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
    await _run(() async {
      await widget.api.deactivate(item['publicId'] as String);
      if (mounted) await _load();
    });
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
                                : 'Check the price sources below or import a reviewed file.',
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
                        const SizedBox(height: 12),
                        LivePriceSourcesPanel(api: widget.api),
                        const SizedBox(height: 16),
                        ExpansionTile(
                          key: const ValueKey('manual-price-import'),
                          title: RentHubSectionHeader(
                              'Import prices from a file',
                              help:
                                  'Optional: review a CSV file before saving its prices. Already have a filled CSV? Choose it below. Get a blank CSV only when preparing new price references.',
                              style: Theme.of(context).textTheme.titleMedium),
                          children: [
                            Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(spacing: 12, runSpacing: 8, children: [
                                    FilledButton.icon(
                                        onPressed: working ? null : _pick,
                                        icon: const Icon(Icons.upload_file),
                                        label: const Text('Choose CSV')),
                                    TextButton.icon(
                                        onPressed: working ? null : _download,
                                        icon: const Icon(Icons.download),
                                        label: const Text('Get blank CSV')),
                                  ]),
                                  const SizedBox(height: 8),
                                  const _CsvPreparationGuide(),
                                  const SizedBox(height: 8),
                                  const Text(
                                      'UTF-8 CSV · up to 1 MB / 500 rows · MYR only. Use explicit rental amounts and periods. Exclude sale prices, “from” rates and inseparable service bundles.'),
                                  if (working) const LinearProgressIndicator(),
                                  if (error != null && !errorOnSavedPrices)
                                    Padding(
                                        padding: const EdgeInsets.symmetric(
                                            vertical: 12),
                                        child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(error!),
                                              TextButton(
                                                  onPressed: working
                                                      ? null
                                                      : selectedCsv != null
                                                          ? _previewAgain
                                                          : _load,
                                                  child: const Text(
                                                      'Retry preview / refresh')),
                                              const Text(
                                                  'No automatic import retry is made. You can refresh to check whether a previous import completed.'),
                                            ])),
                                  if (feedback != null)
                                    Padding(
                                        padding: const EdgeInsets.all(12),
                                        child: Text(feedback!)),
                                  if (fileName != null)
                                    Text('Selected: $fileName'),
                                  if (preview != null)
                                    Card(
                                        child: Padding(
                                            padding: const EdgeInsets.all(16),
                                            child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                      '${preview!['rowCount']} rows · ${preview!['newCount']} new · ${preview!['duplicateCount']} duplicates'),
                                                  if ((preview!['errors']
                                                          as List)
                                                      .isNotEmpty)
                                                    AdminInlineHistory(
                                                        title:
                                                            'Rows to correct',
                                                        rows: preview!['errors']
                                                            as List,
                                                        initiallyExpanded:
                                                            true),
                                                  for (final row
                                                      in (preview!['rows']
                                                              as List)
                                                          .skip((previewPage -
                                                                  1) *
                                                              previewLimit)
                                                          .take(previewLimit))
                                                    Padding(
                                                        padding:
                                                            const EdgeInsets
                                                                .symmetric(
                                                                vertical: 8),
                                                        child: AdminSurface(
                                                            padding:
                                                                const EdgeInsets
                                                                    .all(16),
                                                            child: Column(
                                                                crossAxisAlignment:
                                                                    CrossAxisAlignment
                                                                        .stretch,
                                                                children: [
                                                                  Text(
                                                                      '${row['brand']} ${row['productModel']}',
                                                                      style: Theme.of(
                                                                              context)
                                                                          .textTheme
                                                                          .titleMedium),
                                                                  const SizedBox(
                                                                      height:
                                                                          8),
                                                                  Text(
                                                                      '${row['category']} / ${row['subcategory']}'),
                                                                  Text(
                                                                      '${adminMoney(row['quotedAmount'])} for ${row['rentalDurationDays']} day(s)'),
                                                                  const SizedBox(
                                                                      height:
                                                                          12),
                                                                  Text(
                                                                      '${row['sourceName']}'),
                                                                  SelectableText(
                                                                      '${row['sourceUrl']}'),
                                                                  Text(
                                                                      'Checked ${adminDate(row['observedAt'], calendar: true)}'),
                                                                  if ('${row['packageNotes'] ?? ''}'
                                                                      .isNotEmpty) ...[
                                                                    const SizedBox(
                                                                        height:
                                                                            8),
                                                                    Text(
                                                                        '${row['packageNotes']}')
                                                                  ],
                                                                  if (_identityDetails(
                                                                          row)
                                                                      .isNotEmpty)
                                                                    Text(_identityDetails(
                                                                        row)),
                                                                  const SizedBox(
                                                                      height:
                                                                          8),
                                                                  Text(
                                                                      row['canonicalProductId'] ==
                                                                              null
                                                                          ? 'No catalogue match; original product text will be kept.'
                                                                          : 'Matched a catalogue entry.',
                                                                      style: Theme.of(
                                                                              context)
                                                                          .textTheme
                                                                          .bodySmall),
                                                                ]))),
                                                  AdminPagination(
                                                      onLimit: (value) =>
                                                          setState(() {
                                                            previewLimit =
                                                                value;
                                                            previewPage = 1;
                                                          }),
                                                      page: previewPage,
                                                      limit: previewLimit,
                                                      total: (preview!['rows']
                                                              as List)
                                                          .length,
                                                      loading: working,
                                                      onPage: (v) => setState(
                                                          () =>
                                                              previewPage = v)),
                                                  if (preview!['valid'] ==
                                                      true) ...[
                                                    CheckboxListTile(
                                                        contentPadding:
                                                            EdgeInsets.zero,
                                                        value: reviewed,
                                                        onChanged: working
                                                            ? null
                                                            : (value) => setState(
                                                                () => reviewed =
                                                                    value ??
                                                                        false),
                                                        title: const Text(
                                                            'I reviewed the sources: explicit Malaysian rental quotes, not sale prices, minimum rates or inseparable service bundles.')),
                                                    FilledButton(
                                                        onPressed:
                                                            !working && reviewed
                                                                ? _import
                                                                : null,
                                                        child: const Text(
                                                            'Import reviewed prices')),
                                                  ],
                                                ]))),
                                ])
                          ],
                        ),
                      ]))),
        ),
      );
}

class _CsvPreparationGuide extends StatelessWidget {
  const _CsvPreparationGuide();

  static const requiredFields = [
    ('Category', 'category', 'Devices'),
    ('Specific category', 'subcategory', 'Cameras'),
    ('Brand / author or publisher', 'brand', 'Canon'),
    ('Model / title or edition', 'model', 'EOS R6 Mark II'),
    ('Quoted rental amount', 'quotedAmount', '350.00'),
    ('Number of rental days', 'rentalDays', '1'),
    ('Currency', 'currency', 'MYR'),
    ('Source name', 'sourceName', 'RENTISM'),
    ('Source webpage', 'sourceUrl', 'https://www.rentism.com.my/price-list/'),
    ('Date you checked the price', 'observedDate', '2026-10-10'),
  ];

  @override
  Widget build(BuildContext context) => Card(
        child: ExpansionTile(
          title: const Text('How to prepare your CSV'),
          subtitle: const Text(
              'Required fields, optional details and a complete example'),
          childrenPadding: const EdgeInsets.all(16),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
                '1. Find an advertised Malaysian rental price with a clear rental period.\n'
                '2. Get the blank CSV and keep its column headings unchanged.\n'
                '3. Add one price observation per row, then save as CSV UTF-8.\n'
                '4. Choose your CSV here, check the preview and confirm import after reviewing the sources.'),
            const SizedBox(height: 16),
            Text('Required columns — one complete example',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            const Text(
                'This example shows the format. Check the source yourself and replace the values and date with your observation.'),
            for (final field in requiredFields)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${field.$1} (${field.$2})',
                          style: Theme.of(context).textTheme.labelLarge),
                      SelectableText(field.$3),
                    ]),
              ),
            const SizedBox(height: 8),
            Text('Optional columns',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            const Text(
                'location, state, condition, itemAgeYears, packageNotes, isbn, edition, variant, packageType\n'
                'Leave unknown details empty. Use package notes to explain what is included or excluded, such as “Body only; lens not included”.'),
            const SizedBox(height: 12),
            const Text(
                'Use exact category names from the listing form. Amounts are numbers only (350.00, not RM350), with at most two decimal places. '
                'Rental days must be whole numbers from 1 to 365; currency must be MYR. Dates use YYYY-MM-DD and cannot be in the future. '
                'Source links must be HTTPS webpages.'),
            const SizedBox(height: 12),
            const Text(
                'Use rental prices, not retail or sale prices. Exclude unclear “from” rates and packages where equipment rental cannot be separated from services. '
                'A weekly quote belongs in quotedAmount with rentalDays = 7; do not enter a daily rate and also set 7 days.'),
            const SizedBox(height: 12),
            const Text(
                'Selecting a file only previews it. Prices are saved after you review and explicitly confirm import.'),
          ],
        ),
      );
}
