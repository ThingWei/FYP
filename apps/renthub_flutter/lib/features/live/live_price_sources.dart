import '../../shared/widgets/section_help.dart';
import '../../shared/widgets/renthub_dialog.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/network/api_client.dart';
import '../../core/network/user_facing_error.dart';
import 'live_pricing_references.dart';
import 'admin_record_models.dart';
import 'admin_record_widgets.dart';
import 'admin_design.dart';

class LivePriceSourcesPanel extends StatefulWidget {
  const LivePriceSourcesPanel({super.key, required this.api});
  final PricingReferenceApi api;
  @override
  State<LivePriceSourcesPanel> createState() => _LivePriceSourcesPanelState();
}

class _LivePriceSourcesPanelState extends State<LivePriceSourcesPanel> {
  Map<String, dynamic>? data;
  String? error, workingSourceId, actionProgress;
  final sourceFeedback = <String, String>{};
  final sourceErrors = <String>{};
  bool loading = false, working = false;
  Timer? poll;
  int page = 1, pageSize = 20;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    poll?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    if (loading) return;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final result = await widget.api.sources();
      if (result['sources'] is! List || result['coverage'] is! List) {
        throw const FormatException('Invalid source response');
      }
      final sources = (result['sources'] as List)
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();
      final coverage = (result['coverage'] as List)
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();
      if (sources.any((row) =>
              row['sourceId'] is! String ||
              row['name'] is! String ||
              row['domains'] is! List) ||
          coverage.any((row) =>
              row['category'] is! String ||
              row['subcategory'] is! String ||
              row['sourceIds'] is! List)) {
        throw const FormatException('Invalid source response');
      }
      if (!mounted) return;
      setState(
          () => data = {...result, 'sources': sources, 'coverage': coverage});
      poll?.cancel();
      if (sources.any((source) => source['running'] == true)) {
        poll = Timer(const Duration(seconds: 5), () {
          if (mounted) _load();
        });
      }
    } catch (exception) {
      if (mounted) setState(() => error = friendlyError(exception));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _action(Map<String, dynamic> source, {bool? enabled}) async {
    if (working) return;
    final title = enabled == null
        ? 'Refresh this source?'
        : enabled
            ? 'Enable this source?'
            : 'Stop using this source?';
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => rentHubDialog(
              scrollable: true,
              title: Text(title),
              content: Text(enabled == false
                  ? 'Automatic updates will stop and prices from this source will no longer be used for suggestions. Other saved references are unchanged.'
                  : '${source['name']} will be checked for explicit rental quotes. This does not create bookings or completed rentals.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Cancel')),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Confirm'))
              ],
            ));
    if (confirmed != true || !mounted) return;
    final id = source['sourceId'] as String;
    setState(() {
      working = true;
      workingSourceId = id;
      actionProgress = enabled == null
          ? 'Starting the update…'
          : enabled
              ? 'Checking ${source['name']} for rental prices… This may take a moment.'
              : 'Disabling ${source['name']}…';
      error = null;
      sourceFeedback.remove(id);
      sourceErrors.remove(id);
    });
    try {
      if (enabled == null) {
        await widget.api.syncSource(id);
      } else {
        await widget.api.setSourceEnabled(id, enabled);
      }
      if (mounted) {
        setState(() => sourceFeedback[id] = enabled == null
            ? 'Price update started. The status will refresh on this page.'
            : enabled
                ? 'Price updates turned on.'
                : 'Price updates turned off.');
        await _load();
      }
    } catch (exception) {
      if (mounted) {
        setState(() {
          sourceErrors.add(id);
          final details = exception is ApiException ? exception.details : null;
          final problem = exception is ApiException &&
                  exception.code == 'PRICE_SOURCE_UNAVAILABLE' &&
                  details is Map
              ? _problem({'errorCode': details['errorCode']})
              : '';
          sourceFeedback[id] =
              problem.isNotEmpty ? problem : friendlyError(exception);
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          working = false;
          workingSourceId = null;
          actionProgress = null;
        });
      }
    }
  }

  String _status(Map<String, dynamic> source) {
    if (source['adapterAvailable'] != true) return 'Setup needed';
    if (source['accessApproved'] != true) return 'Setup needed';
    if (source['running'] == true) return 'Updating';
    if (source['enabled'] != true) return 'Disabled';
    return source['status'] == 'error' ? 'Could not update' : 'Enabled';
  }

  String _problem(Map<String, dynamic> source) => switch (source['errorCode']) {
        'ACCESS_RESTRICTED' =>
          'The source does not currently allow this collection.',
        'NO_VALID_QUOTES' =>
          'No usable prices were found. The source page may have changed.',
        'HTTP_403' =>
          'This price page is not available to RentHub. Previous prices have been kept.',
        'HTTP_429' => 'This source needs a longer wait before the next update.',
        null || '' => '',
        _ =>
          'The source could not be reached or read. Previous references have been kept.',
      };

  Widget _sourceActions(Map<String, dynamic> source) =>
      Wrap(spacing: 8, runSpacing: 8, children: [
        OutlinedButton(
            onPressed: working ||
                    source['enabled'] != true ||
                    source['running'] == true
                ? null
                : () => _action(source),
            child: const Text('Update now')),
        OutlinedButton(
            onPressed: working ||
                    (source['enabled'] != true &&
                        (source['accessApproved'] != true ||
                            source['adapterAvailable'] != true))
                ? null
                : () => _action(source, enabled: source['enabled'] != true),
            child: Text(source['enabled'] == true ? 'Turn off' : 'Turn on')),
      ]);

  Widget _sourceRow(Map<String, dynamic> source) {
    final id = source['sourceId'] as String;
    final busy = workingSourceId == id;
    return SizedBox(
        key: ValueKey('price-source-row-$id'),
        width: double.infinity,
        child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LayoutBuilder(builder: (context, size) {
                    final scale =
                        MediaQuery.textScalerOf(context).scale(14) / 14;
                    final identity = Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                              spacing: 12,
                              runSpacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text('${source['name']}',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium),
                                AdminStatusBadge(_status(source))
                              ]),
                          if ((source['domains'] as List).isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text((source['domains'] as List).join(', '),
                                style: Theme.of(context).textTheme.bodySmall),
                          ],
                        ]);
                    final details = Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                              'Updated: ${source['lastSuccessAt'] == null ? 'Not yet' : adminDate(source['lastSuccessAt'])}',
                              style: Theme.of(context).textTheme.bodySmall),
                          const SizedBox(height: 4),
                          Text(
                              source['acceptedCount'] is num
                      ? '${source['acceptedCount']} price${source['acceptedCount'] == 1 ? '' : 's'}'
                                  : 'Price count not available',
                              style: Theme.of(context).textTheme.bodySmall),
                        ]);
                    if (size.maxWidth >= 900 && size.maxWidth / scale >= 760) {
                      return Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(flex: 4, child: identity),
                            const SizedBox(width: 24),
                            Expanded(flex: 3, child: details),
                            const SizedBox(width: 24),
                            SizedBox(
                                width: 248 * scale.clamp(1, 1.25),
                                child: Align(
                                    alignment: Alignment.centerRight,
                                    child: _sourceActions(source))),
                          ]);
                    }
                    return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          identity,
                          const SizedBox(height: 12),
                          details,
                          const SizedBox(height: 12),
                          Align(
                              alignment: Alignment.centerLeft,
                              child: _sourceActions(source)),
                        ]);
                  }),
                  if (!busy &&
                      source['running'] != true &&
                      !sourceErrors.contains(id) &&
                      _problem(source).isNotEmpty)
                    Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(_problem(source))),
                  if (source['accessApproved'] != true ||
                      source['adapterAvailable'] != true)
                    const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Text(
                            'This source needs setup by the system maintainer before it can be turned on.')),
                  if (busy)
                    Semantics(
                        liveRegion: true,
                        child: Padding(
                            key: ValueKey('price-source-progress-$id'),
                            padding: const EdgeInsets.only(top: 12),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  const LinearProgressIndicator(),
                                  const SizedBox(height: 8),
                                  Text(actionProgress ??
                                      'Updating prices\u2026'),
                                ]))),
                  if (sourceFeedback.containsKey(id))
                    Semantics(
                        liveRegion: true,
                        child: Padding(
                            key: ValueKey('price-source-feedback-$id'),
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(sourceFeedback[id]!,
                                style: sourceErrors.contains(id)
                                    ? TextStyle(
                                        color:
                                            Theme.of(context).colorScheme.error)
                                    : null))),
                ])));
  }

  @override
  Widget build(BuildContext context) {
    final sources = (data?['sources'] as List? ?? []).whereType<Map>().toList();
    final pages = sources.isEmpty ? 1 : (sources.length / pageSize).ceil();
    final shownPage = page.clamp(1, pages);
    final shown =
        sources.skip((shownPage - 1) * pageSize).take(pageSize).toList();
    return AdminSurface(
        padding: EdgeInsets.zero,
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
              padding: const EdgeInsets.all(16),
              child: LayoutBuilder(builder: (context, size) {
                final heading = RentHubSectionHeader(
                    data == null
                        ? 'Price sources'
                        : 'Price sources (${sources.length})',
                    help:
                        'Enabled sources are checked daily while RentHub is running.',
                    style: Theme.of(context).textTheme.titleLarge);
                final refresh = OutlinedButton.icon(
                    key: const ValueKey('refresh-price-sources'),
                    onPressed: loading || working ? null : _load,
                    icon: loading
                        ? const SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.refresh, size: 18),
                    label: const Text('Refresh'));
                if (size.maxWidth < 600) {
                  return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [heading, const SizedBox(height: 12), refresh]);
                }
                return Row(children: [
                  Expanded(child: heading),
                  const SizedBox(width: 16),
                  refresh
                ]);
              })),
          if (data?['schedulerEnabled'] == false)
            const Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Text(
                    'Automatic updates are turned off. You can update each enabled source yourself.')),
          if (loading) const LinearProgressIndicator(minHeight: 2),
          if (error != null)
            Padding(padding: const EdgeInsets.all(16), child: Text(error!)),
          if (!loading && error == null && sources.isEmpty)
            const Padding(
                padding: EdgeInsets.all(24),
                child: Text('No price sources are available yet.')),
          if (sources.isNotEmpty) ...[
            const Divider(height: 1),
            for (var index = 0; index < shown.length; index++) ...[
              _sourceRow(Map<String, dynamic>.from(shown[index])),
              if (index < shown.length - 1) const Divider(height: 1),
            ],
            const Divider(height: 1),
            AdminPagination(
                page: shownPage,
                limit: pageSize,
                total: sources.length,
                loading: loading || working,
                onLimit: (value) => setState(() {
                      pageSize = value;
                      page = 1;
                    }),
                onPage: (value) => setState(() => page = value)),
          ],
        ]));
  }
}
