import 'admin_design.dart';
import 'live_listing_image.dart';
import 'admin_case_workspace.dart';
import 'live_listing_photo_viewer.dart';
import '../../shared/widgets/section_help.dart';
import 'admin_item_vision_panel.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/network/user_facing_error.dart';
import '../../core/network/api_client.dart';
import '../../core/theme/app_theme.dart';
import 'admin_record_list_design.dart';
import 'admin_record_models.dart';
import 'live_renthub_controller.dart';
import 'live_photo_widgets.dart';

typedef AdminRecordActions = List<Widget> Function(BuildContext context,
    Map<String, dynamic> record, Future<void> Function() reload);
typedef AdminDetailBody = Widget Function(
    BuildContext context, Map<String, dynamic> record);

class AdminPagination extends StatelessWidget {
  const AdminPagination(
      {super.key,
      required this.page,
      required this.limit,
      required this.total,
      required this.loading,
      required this.onPage,
      this.onLimit});
  final int page, limit, total;
  final bool loading;
  final ValueChanged<int> onPage;
  final ValueChanged<int>? onLimit;
  @override
  Widget build(BuildContext context) => AdminRecordPagination(
      page: page,
      limit: limit,
      total: total,
      loading: loading,
      onPage: onPage,
      onLimit: onLimit);
}

class AdminStatusBadge extends StatelessWidget {
  const AdminStatusBadge(this.label, {super.key});
  final String label;
  @override
  Widget build(BuildContext context) {
    final positive = [
      'Active',
      'Approved',
      'Verified',
      'Successful',
      'In use',
      'Enabled',
      'Completed'
    ].contains(label);
    final negative = [
      'Rejected',
      'Banned',
      'Suspended',
      'Unsuccessful',
      'Could not update',
      'Overdue',
      'Overdue \u2014 needs attention'
    ].contains(label);
    final pending = [
          'Being reviewed',
          'Flagged',
          'More evidence requested',
          'Handover needs review',
          'Escalated'
        ].contains(label) ||
        label == 'Pending' ||
        label == 'Awaiting review' ||
        label.startsWith('Awaiting') ||
        label == 'New documents requested';
    final color = positive
        ? AppColors.success
        : negative
            ? AppColors.error
            : pending
                ? AppColors.warning
                : AppColors.secondaryText;
    return Align(
        alignment: Alignment.centerLeft,
        widthFactor: 1,
        child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
                color: color.withValues(alpha: .08),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: color.withValues(alpha: .2))),
            child: Wrap(
                spacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Icon(
                      positive
                          ? Icons.check_circle_outline
                          : negative
                              ? Icons.block_outlined
                              : pending
                                  ? Icons.schedule_outlined
                                  : Icons.info_outline,
                      size: 15,
                      color: color),
                  Text(label,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: positive
                              ? const Color(0xFF166534)
                              : pending
                                  ? AppColors.text
                                  : color,
                          fontWeight: FontWeight.w600)),
                ])));
  }
}

class AdminRecordsTable extends StatefulWidget {
  const AdminRecordsTable(
      {super.key,
      required this.type,
      this.actions,
      this.detailBody,
      this.header});
  final String type;
  final AdminRecordActions? actions;
  final AdminDetailBody? detailBody;
  final Widget? header;
  @override
  State<AdminRecordsTable> createState() => _AdminRecordsTableState();
}

class _AdminRecordsTableState extends State<AdminRecordsTable> {
  Timer? debounce;
  final search = TextEditingController();
  AdminRecordPageState? state;
  LiveRentHubController? controller;
  String? account;
  String? boundType;
  int revision = -1;

  void _releaseState() {
    debounce?.cancel();
    final previous = state;
    if (previous != null) {
      previous.generation++;
      previous.loading = false;
    }
  }

  void _scheduleLoad({bool force = false}) {
    final expected = state, type = boundType;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          identical(state, expected) &&
          widget.type == type &&
          (force || expected?.loading != true)) {
        _load();
      }
    });
  }

  void _bind(LiveRentHubController current) {
    _releaseState();
    controller = current;
    account = current.profile?.id;
    boundType = widget.type;
    state = current.adminRecordPages
        .putIfAbsent(widget.type, AdminRecordPageState.new);
    search.text = state!.search;
    revision = current.adminRecordRevision;
    if (!state!.loaded || state!.error != null || state!.revision != revision) {
      _scheduleLoad();
    }
  }

  @override
  void didUpdateWidget(covariant AdminRecordsTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.type != widget.type) {
      _bind(context.read<LiveRentHubController>());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final current = context.watch<LiveRentHubController>();
    if (controller != current ||
        state == null ||
        account != current.profile?.id ||
        boundType != widget.type) {
      _bind(current);
    }
    if (revision != current.adminRecordRevision) {
      final initial = revision == -1;
      revision = current.adminRecordRevision;
      if (!initial) {
        _scheduleLoad(force: true);
      }
    }
  }

  @override
  void dispose() {
    _releaseState();
    search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final c = controller!,
        s = state!,
        user = c.profile?.id,
        type = widget.type,
        revisionAtStart = c.adminRecordRevision,
        generation = ++s.generation;
    bool current() =>
        mounted &&
        identical(state, s) &&
        generation == s.generation &&
        c.profile?.id == user &&
        widget.type == type &&
        identical(c.adminRecordPages[type], s);
    setState(() {
      s.loading = true;
      s.error = null;
    });
    try {
      final query = Uri(queryParameters: {
        'page': '${s.page}',
        'limit': '${s.limit}',
        if (s.search.isNotEmpty) 'search': s.search,
        if (s.sort != 'newest') 'sort': s.sort,
        if (s.status != 'all') 'status': s.status,
        if (s.documentType != 'all') 'documentType': s.documentType
      }).query;
      final result =
          await c.api.requestEnvelope('GET', '/admin/records/$type?$query');
      final data = result['data'], meta = result['meta'];
      if (data is! List ||
          meta is! Map ||
          meta['total'] is! int ||
          meta['page'] is! int ||
          meta['limit'] is! int ||
          data.any((row) => row is! Map)) {
        throw ApiException(502, 'Invalid record response',
            code: 'INVALID_RESPONSE');
      }
      if (!current()) return;
      s.total = meta['total'] as int;
      if (s.page > 1 && (s.page - 1) * s.limit >= s.total) {
        s.page = s.total == 0 ? 1 : (s.total / s.limit).ceil();
        await _load();
        return;
      }
      setState(() {
        s.items =
            data.map((row) => Map<String, dynamic>.from(row as Map)).toList();
        s.loaded = true;
        s.revision = revisionAtStart;
      });
    } catch (error) {
      if (current()) setState(() => s.error = error);
    } finally {
      if (current()) setState(() => s.loading = false);
    }
  }

  Future<void> _open(Map<String, dynamic> row) async {
    if (['disputes', 'claims'].contains(widget.type)) {
      await openAdminCase(context,
          disputeId: widget.type == 'disputes'
              ? '${row['publicId'] ?? row['id']}'
              : null,
          claimId: widget.type == 'claims'
              ? '${row['publicId'] ?? row['id']}'
              : null);
      return;
    }
    await showAdminRecordDialog(context,
        type: widget.type,
        record: row,
        actions: widget.actions,
        detailBody: widget.detailBody);
  }

  bool get _filtered =>
      state!.search.isNotEmpty ||
      state!.status != 'all' ||
      state!.documentType != 'all' ||
      state!.sort != 'newest';

  void _reset() {
    debounce?.cancel();
    setState(() {
      search.clear();
      state!
        ..search = ''
        ..status = 'all'
        ..documentType = 'all'
        ..sort = 'newest'
        ..page = 1;
    });
    _load();
  }

  void _search(String value) {
    debounce?.cancel();
    setState(() {
      state!.generation++;
      state!
        ..loading = false
        ..items = []
        ..loaded = false
        ..search = value.trim()
        ..page = 1;
    });
    debounce = Timer(const Duration(milliseconds: 350), _load);
  }

  @override
  Widget build(BuildContext context) {
    final s = state;
    if (s == null) return const Center(child: CircularProgressIndicator());
    return Center(
        child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1480),
            child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (widget.header != null) ...[
                        widget.header!,
                        const SizedBox(height: 12)
                      ],
                      AdminPageHeading(
                          title: adminRecordTitles[widget.type] ?? 'Records'),
                      Expanded(
                          child: Container(
                              decoration: BoxDecoration(
                                  color: Colors.white,
                                  border: Border.all(color: AppColors.border),
                                  borderRadius: BorderRadius.circular(12)),
                              clipBehavior: Clip.antiAlias,
                              child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    AdminManagementToolbar(
                                        search: search,
                                        placeholder: _searchHint(widget.type),
                                        total: s.total,
                                        loading: s.loading,
                                        loaded: s.loaded,
                                        filtered: _filtered,
                                        onSearch: _search,
                                        onClear: () {
                                          search.clear();
                                          _search('');
                                        },
                                        onRefresh: _load,
                                        onReset: _reset,
                                        sort: s.sort,
                                        onSort: (value) {
                                          setState(() {
                                            s.sort = value;
                                            s.page = 1;
                                          });
                                          _load();
                                        },
                                        filters: [
                                          if (adminStatusFilters
                                              .containsKey(widget.type))
                                            AdminFilterControl(
                                                label: 'Status',
                                                value: s.status,
                                                options: {
                                                  'all': 'All statuses',
                                                  for (final v
                                                      in adminStatusFilters[
                                                          widget.type]!)
                                                    v: adminLabel(v)
                                                },
                                                onChanged: (value) {
                                                  setState(() {
                                                    s.status = value;
                                                    s.page = 1;
                                                    s.items = [];
                                                    s.loaded = false;
                                                  });
                                                  _load();
                                                }),
                                          if (widget.type == 'verification')
                                            AdminFilterControl(
                                                label: 'Document type',
                                                value: s.documentType,
                                                options: const {
                                                  'all': 'All documents',
                                                  'mykad': 'MyKad',
                                                  'driving_licence':
                                                      'Driving licence'
                                                },
                                                onChanged: (value) {
                                                  setState(() {
                                                    s.documentType = value;
                                                    s.page = 1;
                                                    s.items = [];
                                                    s.loaded = false;
                                                  });
                                                  _load();
                                                }),
                                        ]),
                                    if (s.loading)
                                      const LinearProgressIndicator(
                                          minHeight: 2),
                                    if (s.error != null && s.items.isNotEmpty)
                                      Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 16, vertical: 8),
                                          child: Wrap(
                                              spacing: 12,
                                              crossAxisAlignment:
                                                  WrapCrossAlignment.center,
                                              children: [
                                                Text(friendlyError(s.error!)),
                                                TextButton(
                                                    onPressed: _load,
                                                    child:
                                                        const Text('Try again'))
                                              ])),
                                    const Divider(height: 1),
                                    Expanded(
                                        child: s.items.isEmpty
                                            ? AdminRecordFeedback(
                                                loading: s.loading,
                                                error: s.error != null,
                                                title: s.loading
                                                    ? 'Loading records'
                                                    : s.error != null
                                                        ? 'Records could not be loaded'
                                                        : _filtered
                                                            ? 'No matching records'
                                                            : 'No records yet',
                                                message: s.loading
                                                    ? 'Your records will appear here.'
                                                    : s.error != null
                                                        ? friendlyError(
                                                            s.error!)
                                                        : widget.type ==
                                                                'verification'
                                                            ? 'No verification records match these filters. Try All statuses to include reviewed submissions.'
                                                            : _filtered
                                                                ? 'Try another search or reset the filters.'
                                                                : 'New records will appear here when available.',
                                                onRetry: s.loading
                                                    ? null
                                                    : s.error != null
                                                        ? _load
                                                        : _filtered
                                                            ? _reset
                                                            : _load,
                                                action: s.error != null
                                                    ? 'Try again'
                                                    : _filtered
                                                        ? 'Reset filters'
                                                        : 'Refresh')
                                            : AdminRecordList(columns: [
                                                const AdminRecordColumn(
                                                    'Record',
                                                    flex: 3),
                                                AdminRecordColumn(
                                                    _summaryHeading(
                                                        widget.type),
                                                    flex: 2.4),
                                                const AdminRecordColumn(
                                                    'Status',
                                                    flex: 1.8),
                                                const AdminRecordColumn(
                                                    'Created',
                                                    flex: 1.7),
                                                const AdminRecordColumn(
                                                    'Action',
                                                    flex: 1.7),
                                              ], rows: [
                                                for (final row in s.items)
                                                  AdminRecordListRow(
                                                      identity: TextButton(
                                                          style: TextButton.styleFrom(
                                                              alignment: Alignment
                                                                  .centerLeft,
                                                              padding:
                                                                  const EdgeInsets
                                                                      .symmetric(
                                                                      vertical:
                                                                          4)),
                                                          onPressed: () =>
                                                              _open(row),
                                                          child:
                                                              _recordIdentity(
                                                                  widget.type,
                                                                  row)),
                                                      onOpen: () => _open(row),
                                                      cells: [
                                                        Text(
                                                            _summary(
                                                                widget.type,
                                                                row),
                                                            style: Theme.of(
                                                                    context)
                                                                .textTheme
                                                                .bodyMedium),
                                                        AdminStatusBadge(
                                                            adminRecordStatus(
                                                                widget.type,
                                                                row)),
                                                        Text(
                                                            adminDate(row[
                                                                    'createdAt'] ??
                                                                row[
                                                                    'observedAt'] ??
                                                                row[
                                                                    'appliedAt']),
                                                            style: Theme.of(
                                                                    context)
                                                                .textTheme
                                                                .bodySmall),
                                                        AdminRecordOpenAction(
                                                            onPressed: () =>
                                                                _open(row)),
                                                      ])
                                              ])),
                                    const Divider(height: 1),
                                    AdminPagination(
                                        page: s.page,
                                        limit: s.limit,
                                        total: s.total,
                                        loading: s.loading,
                                        onLimit: (value) {
                                          s.limit = value;
                                          s.page = 1;
                                          _load();
                                        },
                                        onPage: (value) {
                                          s.page = value;
                                          _load();
                                        }),
                                  ]))),
                    ]))));
  }
}

class AdminRecordOpenAction extends StatelessWidget {
  const AdminRecordOpenAction({super.key, required this.onPressed});
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
      onPressed: onPressed,
      icon: const Icon(Icons.arrow_outward, size: 16),
      label: const Text('View details'),
      style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 12)));
}

String _searchHint(String type) => switch (type) {
      'users' || 'verification' => 'Search name or email',
      'listings' => 'Search listing name',
      'bookings' || 'rentals' => 'Search booking or item',
      'disputes' || 'claims' => 'Search case or item',
      'transactions' => 'Search transaction reference',
      _ => 'Search records',
    };

String _summary(String type, Map row) => switch (type) {
      'users' => (row['roles'] as List? ?? []).map(adminLabel).join(' / '),
      'verification' => (row['verificationSummary'] as List? ?? const [])
          .whereType<Map>()
          .map((entry) =>
              '${adminLabel(entry['documentType'])} · ${adminLabel(entry['status'])}')
          .join('  /  '),
      'transactions' =>
        '${adminMoney(row['amount'])}${row['simulated'] == true ? ' · Payment' : ''}',
      'bookings' =>
        '${adminMoney(row['pricing'] is Map ? row['pricing']['total'] : null)}\n${adminLabel(row['renterName'])} / ${adminLabel(row['ownerName'])}\n${adminDate(row['startDate'], calendar: row['listingType'] != 'service')} - ${adminDate(row['endDate'], calendar: row['listingType'] != 'service')}',
      'disputes' =>
        '${adminLabel(row['category'])}\n${adminLabel(row['raisedByName'])} / ${adminLabel(row['respondentName'])}',
      'reviews' =>
        '${row['overallRating'] ?? 'Not available'}/5 · ${adminLabel(row['listingTitle'])}',
      'listings' =>
        '${adminMoney(row['dailyPrice'])} / day\n${adminLabel(row['ownerName'] ?? row['accountNames']?[row['ownerId']])}',
      'pricing-references' =>
        '${adminMoney(row['quotedAmount'])} for ${row['rentalDurationDays'] ?? '?'} day(s) · ${adminLabel(row['sourceName'])}',
      'audit-logs' => row['actorId']?.toString().startsWith('system') == true
          ? 'Scheduled system activity'
          : adminAccount(row, 'actorId'),
      'report-schedules' =>
        '${adminLabel(row['reportType'])} · ${adminLabel(row['cadence'])}',
      'reward-history' => '${row['points'] ?? 'Not available'} points',
      _ => adminLabel(row['reason'] ??
          row['category'] ??
          row['description'] ??
          row['reportType'] ??
          row['listingType']),
    };

Future<void> showAdminRecordDialog(BuildContext context,
        {required String type,
        required Map<String, dynamic> record,
        AdminRecordActions? actions,
        AdminDetailBody? detailBody,
        Future<Map<String, dynamic>> Function()? loadRecord}) =>
    showDialog<void>(
        context: context,
        builder: (_) => _AdminRecordDialog(
            type: type,
            initial: record,
            actions: actions,
            detailBody: detailBody,
            loadRecord: loadRecord));

class _AdminRecordDialog extends StatefulWidget {
  const _AdminRecordDialog(
      {required this.type,
      required this.initial,
      this.actions,
      this.detailBody,
      this.loadRecord});
  final String type;
  final Map<String, dynamic> initial;
  final AdminRecordActions? actions;
  final AdminDetailBody? detailBody;
  final Future<Map<String, dynamic>> Function()? loadRecord;
  @override
  State<_AdminRecordDialog> createState() => _AdminRecordDialogState();
}

class _AdminRecordDialogState extends State<_AdminRecordDialog> {
  Map<String, dynamic>? row;
  Object? error;
  bool loading = true;
  String? account;
  bool accountCaptured = false;
  int request = 0;
  int? revision;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final current =
        context.watch<LiveRentHubController?>()?.adminRecordRevision;
    if (revision != null && current != revision && row != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load();
      });
    }
    revision = current;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final c = context.read<LiveRentHubController?>(),
        user = context.read<LiveRentHubController?>()?.profile?.id,
        version = ++request;
    if (!accountCaptured) {
      account = user;
      accountCaptured = true;
    }
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final result = widget.loadRecord != null
          ? await widget.loadRecord!()
          : c == null
              ? {'record': widget.initial}
              : await c.api.request('GET',
                  '/admin/records/${widget.type}/${Uri.encodeComponent('${widget.initial['id'] ?? widget.initial['publicId'] ?? widget.initial['_id']}')}');
      if (!mounted || request != version || c?.profile?.id != user) return;
      if (result is! Map || result['record'] is! Map) {
        throw ApiException(502, 'Invalid detail response',
            code: 'INVALID_RESPONSE');
      }
      setState(() => row = Map<String, dynamic>.from(result['record'] as Map));
    } catch (e) {
      if (mounted && request == version && c?.profile?.id == user) {
        setState(() => error = e);
      }
    } finally {
      if (mounted && request == version) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sameAccount =
        context.watch<LiveRentHubController?>()?.profile?.id == account;
    final ready = sameAccount && row != null;
    final mobile = MediaQuery.sizeOf(context).width < 600;
    final buttons = ready && !loading && error == null && widget.actions != null
        ? widget.actions!(context, row!, _load)
        : <Widget>[];
    final content = Column(
        mainAxisSize: mobile ? MainAxisSize.max : MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 12, 20),
              child:
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                        color: AppColors.blueSurface,
                        borderRadius: BorderRadius.circular(12)),
                    child: Icon(
                        ['users', 'verification'].contains(widget.type)
                            ? Icons.person_outline
                            : Icons.description_outlined,
                        color: AppColors.primary)),
                const SizedBox(width: 14),
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text(adminRecordTitles[widget.type] ?? 'Record details',
                          style: Theme.of(context)
                              .textTheme
                              .labelLarge
                              ?.copyWith(color: AppColors.secondaryText)),
                      const SizedBox(height: 4),
                      Text(
                          ready
                              ? adminRecordName(widget.type, row!)
                              : 'Record details',
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleLarge),
                      if (ready) ...[
                        const SizedBox(height: 10),
                        AdminStatusBadge(adminRecordStatus(widget.type, row!))
                      ],
                    ])),
                IconButton(
                    tooltip: 'Close details',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close)),
              ])),
          const Divider(height: 1),
          Flexible(
              fit: mobile ? FlexFit.tight : FlexFit.loose,
              child: Material(
                  color: AppColors.surface,
                  child: SingleChildScrollView(
                    padding: EdgeInsets.all(mobile ? 16 : 24),
                    child: loading
                        ? const SizedBox(
                            height: 160,
                            child: Center(child: CircularProgressIndicator()))
                        : !sameAccount
                            ? const Padding(
                                padding: EdgeInsets.all(24),
                                child: Text(
                                    'Your account changed. Close this window and sign in again.'))
                            : error != null
                                ? Padding(
                                    padding: const EdgeInsets.all(24),
                                    child: Column(children: [
                                      Text(friendlyError(error!)),
                                      TextButton(
                                          onPressed: _load,
                                          child: const Text('Try again'))
                                    ]))
                                : row == null
                                    ? const Text(
                                        'This record is not available.')
                                    : Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                            AdminRecordDetails(
                                                type: widget.type, row: row!),
                                            if (widget.detailBody != null)
                                              widget.detailBody!(context, row!),
                                          ]),
                  ))),
          const Divider(height: 1),
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (buttons.isNotEmpty) ...[
                      Wrap(spacing: 8, runSpacing: 8, children: buttons),
                      const SizedBox(height: 12)
                    ],
                    Row(children: [
                      const Spacer(),
                      OutlinedButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Close'))
                    ]),
                  ])),
        ]);
    return mobile
        ? Dialog.fullscreen(
            backgroundColor: AppColors.background,
            child: SafeArea(child: content))
        : Dialog(
            backgroundColor: AppColors.background,
            surfaceTintColor: Colors.transparent,
            insetPadding: const EdgeInsets.all(24),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
                constraints: BoxConstraints(
                    maxWidth: 720,
                    maxHeight: MediaQuery.sizeOf(context).height * .78),
                child: content));
  }
}

class AdminRecordDetails extends StatelessWidget {
  const AdminRecordDetails({super.key, required this.type, required this.row});
  final String type;
  final Map<String, dynamic> row;
  @override
  Widget build(BuildContext context) {
    final fields = <String, Object?>{
      'Reference': row['publicId'] ?? row['id'],
      'Created': adminDate(row['createdAt']),
      'Last updated': adminDate(row['updatedAt'])
    };
    if (type == 'users' || type == 'verification') {
      fields.addAll({
        'Name': row['displayName'] ?? 'Name not recorded',
        'Email': row['email'] ?? 'Not provided',
        'Account status': adminLabel(row['accountStatus']),
        'Phone':
            '${row['phone'] ?? ''}'.isEmpty ? 'Not provided' : row['phone'],
        'Identity verification': row['verification'] is Map
            ? adminLabel(row['verification']['status'])
            : 'Not submitted',
        'Driving licence': row['drivingEligibility'] is Map
            ? adminLabel(row['drivingEligibility']['status'])
            : 'Not submitted'
      });
    }
    const labels = {
      'email': 'Email',
      'phone': 'Phone',
      'description': 'Description',
      'details': 'Report details',
      'text': 'Review',
      'messageText': 'Reported message',
      'serviceVenue': 'Service venue',
      'serviceVenueMode': 'Venue arrangement',
      'adminNote': 'Administrator note',
      'category': 'Category',
      'subcategory': 'Specific category',
      'brand': 'Brand / author',
      'productModel': 'Model / title',
      'condition': 'Condition',
      'itemAgeYears': 'Item age (years)',
      'ownerName': 'Owner (recorded name)',
      'renterName': 'Renter (recorded name)',
      'raisedByName': 'Reported by',
      'respondentName': 'Other participant',
      'authorName': 'Review author',
      'subjectName': 'Reviewed participant',
      'reason': 'Reason',
      'resolution': 'Decision',
      'summary': 'Summary',
      'listingTitle': 'Listing',
      'bookingId': 'Booking reference',
      'rentalId': 'Rental reference',
      'targetLabel': 'Reported record',
      'moderationReason': 'Review note',
      'packageNotes': 'Package and excluded charges',
      'variant': 'Version',
      'edition': 'Edition',
      'isbn': 'ISBN',
      'includedLens': 'Included lens',
      'sourceName': 'Price source',
      'rentalDurationDays': 'Quoted rental days',
      'fileName': 'Report file',
      'rowCount': 'Rows in report',
      'cadence': 'Frequency',
      'rangeDays': 'Reporting period (days)',
      'referralCode': 'Referral code',
      'points': 'Points',
      'balanceAfter': 'Balance after this entry',
      'paymentStatus': 'Payment status',
      'fulfilmentMethod': 'Collection / delivery',
      'packageType': 'Package',
      'method': 'Payment method',
      'renterNote': 'Renter note',
      'ownerDecisionReason': 'Owner decision',
      'cancellationReason': 'Cancellation reason'
    };
    for (final entry in labels.entries) {
      if (row[entry.key] != null &&
          '${row[entry.key]}'.isNotEmpty &&
          row[entry.key] is! Map &&
          row[entry.key] is! List) {
        fields[entry.value] = adminLabel(row[entry.key]);
      }
    }
    if (type == 'bookings') {
      fields['Owner approval'] = const {
            'pending': 'Awaiting decision',
            'approved': 'Approved',
            'rejected': 'Declined',
          }[row['status']] ??
          (row['decidedAt'] == null ? 'Not recorded' : 'Decision recorded');
    }
    for (final key in [
      'refereeRewardAmount',
      'dailyPrice',
      'securityDeposit',
      'deliveryFee',
      'amount',
      'amountRequested',
      'quotedAmount'
    ]) {
      if (row['listingType'] == 'service' &&
          ['securityDeposit', 'deliveryFee'].contains(key)) {
        continue;
      }
      if (row.containsKey(key)) {
        fields[const {
          'refereeRewardAmount': 'Invited friend reward',
          'dailyPrice': 'Daily price',
          'securityDeposit': 'Deposit',
          'deliveryFee': 'Delivery fee',
          'amount': 'Amount',
          'amountRequested': 'Amount requested',
          'quotedAmount': 'Advertised rental amount'
        }[key]!] = adminMoney(row[key]);
      }
    }
    final physical = row['listingType'] == 'physical';
    for (final entry in const {
      'startDate': 'Start date',
      'endDate': 'End date',
      'submittedAt': 'Submitted',
      'reviewedAt': 'Reviewed',
      'observedAt': 'Price checked',
      'nextRunAt': 'Next report',
      'lastRunAt': 'Last report',
      'appliedAt': 'Applied',
      'rewardedAt': 'Reward given',
      'periodStart': 'Period begins',
      'periodEnd': 'Period ends',
      'decidedAt': 'Owner decision recorded',
      'cancelledAt': 'Cancelled',
      'expiredAt': 'Expired',
      'activatedAt': 'Rental started',
      'completedAt': 'Completed',
      'serviceDeliveredAt': 'Service delivered',
      'serviceCompletedAt': 'Service completed'
    }.entries) {
      if (row[entry.key] != null) {
        fields[entry.value] = adminDate(row[entry.key],
            calendar: physical && ['startDate', 'endDate'].contains(entry.key));
      }
    }
    for (final entry in const {
      'overallRating': 'Overall rating',
      'communicationRating': 'Communication rating',
      'conditionRating': 'Condition rating',
      'valueRating': 'Value rating'
    }.entries) {
      if (row[entry.key] is num) fields[entry.value] = '${row[entry.key]} / 5';
    }
    if (row['roles'] is List) {
      fields['Roles'] = (row['roles'] as List).map(adminLabel).join(', ');
    }
    for (final who in ['renter', 'owner']) {
      if ('${row['${who}Name'] ?? ''}'.isEmpty && row['${who}Id'] != null) {
        fields['${who == 'owner' ? 'Owner' : 'Renter'} (current account name)'] =
            adminAccount(row, '${who}Id');
      }
    }
    if (type == 'audit-logs') {
      fields['Activity'] = adminAuditAction(row['action']);
      fields['Related record'] = row['targetType'] == null
          ? 'Not recorded'
          : '${adminLabel(row['targetType'])} • ${row['targetId'] ?? ''}';
      final metadata = row['metadata'];
      if (metadata is Map) {
        for (final entry in const {
          'reason': 'Reason',
          'status': 'Updated status',
          'outcome': 'Outcome',
          'amount': 'Amount',
          'enabled': 'Turned on',
          'note': 'Note',
          'acceptedCount': 'Prices updated',
          'skippedCount': 'Prices skipped'
        }.entries) {
          if (metadata[entry.key] != null) {
            fields[entry.value] = entry.key == 'amount'
                ? adminMoney(metadata[entry.key])
                : adminLabel(metadata[entry.key]);
          }
        }
      }
    }
    if (row['simulated'] == true) {
      fields['Payment environment'] = 'Simulated';
    }
    if (row['accountNames'] is Map) {
      for (final key in [
        'actorId',
        'reporterId',
        'payerId',
        'payeeId',
        'referrerId',
        'refereeId',
        'userId'
      ]) {
        if (row[key] != null) {
          fields[const {
            'actorId': 'Account (current name)',
            'reporterId': 'Reporter (current name)',
            'payerId': 'Paid by (current name)',
            'payeeId': 'Recipient (current name)',
            'referrerId': 'Invited by (current name)',
            'refereeId': 'Invited account (current name)',
            'userId': 'Account (current name)'
          }[key]!] = adminAccount(row, key);
        }
      }
    }
    if (row['serviceDetails'] is Map) {
      final service = row['serviceDetails'] as Map;
      fields['Service package'] = service['packageName'];
      fields['Duration'] = service['durationMinutes'] == null
          ? 'Not recorded'
          : '${service['durationMinutes']} minutes';
      fields['Service venue'] = adminLabel(service['venueMode']);
      if (service['inclusions'] is List) {
        fields['Included'] = (service['inclusions'] as List).join(', ');
      }
    }
    for (final group in [
      'pricing',
      'decision',
      'resolution',
      'moderation',
      'flag',
      'reward'
    ]) {
      if (row[group] is Map) {
        final values = row[group] as Map;
        if (group == 'resolution' && values['responsibleParty'] != null) {
          fields['Responsibility finding'] =
              adminLabel(values['responsibleParty']);
        }
        for (final entry in const {
          'baseAmount': 'Rental / service amount',
          'securityDeposit': 'Deposit',
          'damageWaiverFee': 'Optional damage waiver',
          'deliveryFee': 'Delivery charge',
          'platformFee': 'Platform fee',
          'total': 'Total',
          'approvedAmount': 'Approved amount',
          'reason': 'Review reason',
          'payoutStatus': 'Payout status',
          'outcome': 'Decision',
          'renterAmount': 'Held funds returned to renter',
          'ownerAmount': 'Held funds paid to Owner',
          'notes': 'Decision notes',
          'discountAmount': 'Discount amount',
          'code': 'Reward code'
        }.entries) {
          if (row['listingType'] == 'service' &&
              ['securityDeposit', 'damageWaiverFee', 'deliveryFee']
                  .contains(entry.key)) {
            continue;
          }
          if (values[entry.key] != null) {
            fields[entry.value] = values[entry.key] is num
                ? adminMoney(values[entry.key])
                : adminLabel(values[entry.key]);
          }
        }
      }
    }
    if (row['agreement'] is Map) {
      fields['Agreement version'] =
          row['agreement']['version'] ?? 'Not recorded';
      fields['Renter accepted'] = adminDate(row['agreement']['acceptedAt']);
    }
    if (type == 'rentals' &&
        row['overdueInfo'] is Map &&
        row['overdueInfo']['isOverdue'] == true) {
      fields['Return'] = row['overdueInfo']['needsAttention'] == true
          ? 'Overdue — needs attention'
          : 'Overdue';
      fields['Overdue since'] = adminDate(row['overdueInfo']['since']);
    }
    if (type == 'rentals' && row['overdueReminders'] is List) {
      const statuses = {
        'pending': 'Waiting to send',
        'sending': 'Sending',
        'sent': 'Sent',
        'retry': 'Will retry',
        'failed': 'Could not send',
        'uncertain': 'Delivery not confirmed',
        'skipped': 'Not sent',
        'cancelled': 'No longer needed',
        'superseded': 'Replaced by follow-up'
      };
      for (final entry in (row['overdueReminders'] as List).whereType<Map>()) {
        final recipient = const {
              'renter': 'Renter',
              'owner': 'Owner',
              'admin': 'Administrator'
            }[entry['recipient']] ??
            'Participant';
        final channel = entry['channel'] == 'email' ? 'email' : 'notification';
        final stage = entry['stage'] == 'initial'
            ? 'first reminder'
            : entry['stage'] == 'admin'
                ? 'attention alert'
                : 'follow-up';
        fields['$recipient $channel · $stage'] = entry['result'] == 'disabled'
            ? 'Email delivery switched off'
            : entry['result'] == 'opted_out'
                ? 'Email notifications turned off by user'
                : '${statuses[entry['status']] ?? 'Not available'}${entry['sentAt'] == null ? '' : ' · ${adminDate(entry['sentAt'])}'}';
      }
    }
    for (final entry in const {'extension': 'Latest extension'}.entries) {
      if (row[entry.key] is Map) {
        final value = row[entry.key] as Map;
        if (value['condition'] != null) {
          fields['${entry.value} — condition'] = value['condition'];
        }
        if ('${value['notes'] ?? ''}'.isNotEmpty) {
          fields['${entry.value} — notes'] = value['notes'];
        }
        if (value['recordedAt'] != null || value['confirmedAt'] != null) {
          fields[entry.value] =
              adminDate(value['recordedAt'] ?? value['confirmedAt']);
        }
        if (value['depositDeduction'] != null) {
          fields['Deposit deduction'] = adminMoney(value['depositDeduction']);
        }
      }
    }
    for (final group in ['decision', 'resolution', 'moderation', 'flag']) {
      if (row[group] is Map) {
        final values = row[group] as Map;
        for (final entry in const {
          'decidedAt': 'Claim decided',
          'resolvedAt': 'Dispute resolved',
          'moderatedAt': 'Review moderated',
          'flaggedAt': 'Review flagged'
        }.entries) {
          if (values[entry.key] != null) {
            fields[entry.value] = adminDate(values[entry.key]);
          }
        }
        if (values['simulatedSettlement'] == true) {
          fields['Settlement environment'] = 'Simulated';
        }
      }
    }
    final histories = <String, List>{};
    for (final key in [
      'history',
      'responses',
      'extensionHistory',
      'extensionCharges'
    ]) {
      if (row[key] is List && (row[key] as List).isNotEmpty) {
        histories[key] = row[key] as List;
      }
    }
    if (row['verification'] is Map && row['verification']['history'] is List) {
      histories['Document history'] = row['verification']['history'] as List;
    }
    final remaining = Map<String, Object?>.from(fields);
    Map<String, Object?> take(Iterable<String> labels) {
      final result = <String, Object?>{};
      for (final label in labels) {
        if (remaining.containsKey(label)) {
          result[label] = remaining.remove(label);
        }
      }
      return result;
    }

    final metadata = take([
      'Reference',
      'Created',
      'Last updated',
      'Booking reference',
      'Rental reference',
      'Related record',
      'Report file',
      'Rows in report',
      'Agreement version'
    ]);
    final dates = take(fields.keys.where((label) => [
          'Start date',
          'End date',
          'Submitted',
          'Reviewed',
          'Price checked',
          'Next report',
          'Last report',
          'Applied',
          'Reward given',
          'Period begins',
          'Period ends',
          'Owner decision recorded',
          'Cancelled',
          'Expired',
          'Rental started',
          'Completed',
          'Service delivered',
          'Service completed',
          'Renter accepted'
        ].contains(label)));
    final charges = take(fields.keys.where((label) => [
          'Daily price',
          'Deposit',
          'Delivery fee',
          'Delivery charge',
          'Amount',
          'Amount requested',
          'Advertised rental amount',
          'Rental / service amount',
          'Optional damage waiver',
          'Platform fee',
          'Total',
          'Approved amount',
          'Held funds returned to renter',
          'Held funds paid to Owner',
          'Deposit deduction',
          'Discount amount',
          'Invited friend reward',
          'Payment environment',
          'Settlement environment'
        ].contains(label)));
    final decisions = take(fields.keys.where((label) => [
          'Reason',
          'Decision',
          'Decision notes',
          'Review note',
          'Review reason',
          'Administrator note',
          'Payout status',
          'Claim decided',
          'Dispute resolved',
          'Review moderated',
          'Review flagged'
        ].contains(label)));
    final identity = type == 'users' || type == 'verification';
    if (identity) {
      remaining.remove('Name');
      remaining.remove('Account status');
      remaining.remove('Identity verification');
      remaining.remove('Driving licence');
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (remaining.isNotEmpty)
        AdminDetailSection(
            title: identity ? 'Account details' : 'Overview',
            icon: identity ? Icons.person_outline : Icons.description_outlined,
            fields: remaining),
      if (identity) _AdminIdentityStatus(row: row),
      if (dates.isNotEmpty)
        AdminDetailSection(
            title: 'Dates and schedule',
            icon: Icons.calendar_month_outlined,
            fields: dates),
      if (charges.isNotEmpty)
        AdminDetailSection(
            title: 'Charges and amounts',
            icon: Icons.payments_outlined,
            fields: charges),
      if (decisions.isNotEmpty)
        AdminDetailSection(
            title: 'Review and decision',
            icon: Icons.fact_check_outlined,
            fields: decisions),
      if (type == 'bookings' || type == 'rentals')
        AdminRentalEvidence(
            rental: type == 'rentals'
                ? row
                : row['rentalDetails'] is Map
                    ? row['rentalDetails'] as Map
                    : null),
      if (row['sourceUrl'] is String)
        TextButton.icon(
            onPressed: () async {
              final uri = Uri.tryParse(row['sourceUrl'] as String);
              if (uri != null && uri.scheme == 'https') {
                await launchUrl(uri, mode: LaunchMode.externalApplication);
              }
            },
            icon: const Icon(Icons.open_in_new),
            label: const Text('Open source webpage')),
      if (row['vehicleGrantRef'] is String)
        AdminDetailSection(
            title: 'Vehicle registration document',
            icon: Icons.description_outlined,
            child: _AdminPhotoGallery(
                references: [row['vehicleGrantRef'] as String],
                label: 'Private registration document')),
      if (identity)
        _AdminIdentityDocuments(row: row, expanded: type == 'verification'),
      if (type == 'listings' && row['listingType'] != 'service')
        AdminDetailSection(
            title: 'AI photo assessment',
            icon: Icons.manage_search_outlined,
            child: AdminItemVisionPanel(
                listingId: '${row['publicId'] ?? row['id']}',
                photos: (row['images'] as List? ?? const [])
                    .whereType<String>()
                    .toList(),
                initial: row['itemVisionReview'] is Map
                    ? row['itemVisionReview'] as Map
                    : null)),
      if (row['images'] is List || row['evidence'] is List)
        AdminDetailSection(
            title:
                type == 'listings' ? 'Listing photos' : 'Photos and evidence',
            icon: Icons.photo_library_outlined,
            child: _AdminPhotoGallery(
                references: ((row['images'] ?? row['evidence']) as List)
                    .whereType<String>()
                    .toList(),
                listingPhotos: type == 'listings',
                label: type == 'listings' ? 'Photo' : 'Record photo')),
      for (final entry in histories.entries)
        AdminInlineHistory(
            title: entry.key == 'history'
                ? 'History'
                : entry.key == 'responses'
                    ? 'Replies and evidence'
                    : entry.key == 'extensions'
                        ? 'Extension requests'
                        : entry.key,
            rows: entry.value),
      if (metadata.isNotEmpty)
        Card(
            child: ExpansionTile(
                title: const Text('Record information'),
                subtitle: const Text('Reference and activity dates'),
                childrenPadding: const EdgeInsets.all(16),
                children: [
              AdminDetailSection(
                  title: 'Supporting information',
                  icon: Icons.info_outline,
                  fields: metadata)
            ])),
    ]);
  }
}

class AdminDetailSection extends StatelessWidget {
  const AdminDetailSection(
      {super.key,
      required this.title,
      required this.icon,
      this.fields = const {},
      this.child,
      this.help});
  final String title;
  final IconData icon;
  final Map<String, Object?> fields;
  final Widget? child;
  final String? help;
  @override
  Widget build(BuildContext context) => Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
          color: AppColors.background,
          border: Border.all(color: AppColors.border),
          borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        RentHubSectionHeader(title,
            icon: icon,
            help: help,
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 16),
        if (fields.isNotEmpty)
          LayoutBuilder(builder: (context, size) {
            final twoColumns = size.maxWidth >= 560;
            return Wrap(spacing: 24, runSpacing: 18, children: [
              for (final entry in fields.entries)
                SizedBox(
                    width: twoColumns && '${entry.value}'.length < 90
                        ? (size.maxWidth - 24) / 2
                        : size.maxWidth,
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(entry.key,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: AppColors.secondaryText)),
                          const SizedBox(height: 4),
                          SelectableText(adminLabel(entry.value),
                              style: Theme.of(context)
                                  .textTheme
                                  .bodyMedium
                                  ?.copyWith(fontWeight: FontWeight.w500)),
                        ])),
            ]);
          }),
        if (child != null && fields.isNotEmpty) const SizedBox(height: 16),
        if (child != null) child!,
      ]));
}

class _AdminIdentityStatus extends StatelessWidget {
  const _AdminIdentityStatus({required this.row});
  final Map<String, dynamic> row;
  @override
  Widget build(BuildContext context) => AdminDetailSection(
      title: 'Verification status',
      icon: Icons.verified_user_outlined,
      child: LayoutBuilder(
          builder: (context, size) =>
              Wrap(spacing: 16, runSpacing: 16, children: [
                for (final kind in ['mykad', 'driving_licence'])
                  SizedBox(
                      width: size.maxWidth >= 560
                          ? (size.maxWidth - 16) / 2
                          : size.maxWidth,
                      child: Builder(builder: (context) {
                        final summaries =
                            (row['verificationSummary'] as List? ?? const [])
                                .whereType<Map>();
                        final summary = summaries
                            .where((value) => value['documentType'] == kind)
                            .firstOrNull;
                        final current = kind == 'mykad'
                            ? row['verification']
                            : row['drivingEligibility'];
                        final status = summary?['status'] ??
                            (current is Map &&
                                    (kind != 'mykad' ||
                                        current['documentType'] == 'mykad')
                                ? current['status']
                                : null);
                        return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(adminLabel(kind),
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodyMedium
                                      ?.copyWith(fontWeight: FontWeight.w600)),
                              const SizedBox(height: 8),
                              AdminStatusBadge(status == null
                                  ? 'Not submitted'
                                  : adminLabel(status)),
                              const SizedBox(height: 6),
                              Text(
                                  kind == 'mykad'
                                      ? 'Required for renting and publishing listings'
                                      : 'Required for vehicle renters',
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(
                                          color: AppColors.secondaryText)),
                            ]);
                      })),
              ])));
}

/// Physical evidence is kept in two labelled galleries, never combined.
class AdminRentalEvidence extends StatelessWidget {
  const AdminRentalEvidence({super.key, required this.rental});
  final Map? rental;

  @override
  Widget build(BuildContext context) {
    final record = rental;
    if (record == null) {
      return const AdminDetailSection(
          title: 'Rental progress',
          icon: Icons.inventory_2_outlined,
          child: Text('No rental record is available for this booking.'));
    }
    if (record['listingType'] == 'service') {
      return AdminDetailSection(
          title: 'Service progress',
          icon: Icons.task_alt,
          fields: {
            'Delivered': adminDate(record['serviceDeliveredAt']),
            'Completed': adminDate(record['serviceCompletedAt']),
          });
    }
    final handover =
        record['handover'] is Map ? record['handover'] as Map : const {};
    final returned = record['returnSubmission'] is Map
        ? record['returnSubmission'] as Map
        : const {};
    final outcome = record['returnOutcome'] is Map
        ? record['returnOutcome'] as Map
        : const {};
    Widget gallery(Map value, String label) {
      final photos =
          (value['evidence'] as List? ?? const []).whereType<String>().toList();
      return photos.isEmpty
          ? const Text('No photos were recorded.')
          : _AdminPhotoGallery(
              references: photos, label: label, listingPhotos: true);
    }

    Map<String, Object?> evidenceFields(Map value) => {
          'Condition': value['condition'] == null
              ? 'Not recorded'
              : adminLabel(value['condition']),
          if ('${value['notes'] ?? ''}'.trim().isNotEmpty)
            'Notes': value['notes'],
          'Submitted': adminDate(value['recordedAt']),
        };
    final nonCollection = record['nonCollectionConfirmation'] is Map
        ? record['nonCollectionConfirmation'] as Map
        : const {};
    final receipt = record['status'] == 'expired'
        ? 'Expired'
        : handover['receiptStatus'] == 'acknowledged'
            ? 'Renter confirmed receipt'
            : record['status'] == 'scheduled' && handover['version'] == 2
                ? adminRecordStatus('rentals', record)
                : 'Renter confirmation was not recorded';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AdminDetailSection(
          title: 'Handover photos & condition',
          icon: Icons.handshake_outlined,
          fields: handover['recordedAt'] == null
              ? const {}
              : {
                  ...evidenceFields(handover),
                  'Receipt': receipt,
                  if (nonCollection['confirmedAt'] != null) ...{
                    'Owner declaration': 'Item was not handed over',
                    'Declaration recorded':
                        adminDate(nonCollection['confirmedAt']),
                  },
                  if (handover['acknowledgedAt'] != null)
                    'Confirmed': adminDate(handover['acknowledgedAt']),
                },
          child: handover['recordedAt'] == null
              ? const Text('Handover has not been recorded.')
              : gallery(handover, 'Handover photo')),
      AdminDetailSection(
          title: 'Return photos & condition',
          icon: Icons.assignment_return_outlined,
          fields: returned['recordedAt'] == null
              ? const {}
              : {
                  ...evidenceFields(returned),
                  'Owner inspection': outcome['confirmedAt'] == null
                      ? 'Awaiting inspection'
                      : 'Completed',
                  if (outcome['confirmedAt'] != null) ...{
                    'Inspected': adminDate(outcome['confirmedAt']),
                    'Reviewed condition':
                        outcome['condition'] ?? 'Not recorded',
                    if ('${outcome['notes'] ?? ''}'.trim().isNotEmpty)
                      'Inspection notes': outcome['notes'],
                    'Deposit deduction':
                        adminMoney(outcome['depositDeduction']),
                  }
                },
          child: returned['recordedAt'] == null
              ? const Text('Return has not been submitted.')
              : gallery(returned, 'Return photo')),
    ]);
  }
}

class _AdminPhotoGallery extends StatelessWidget {
  const _AdminPhotoGallery(
      {required this.references,
      required this.label,
      this.listingPhotos = false});
  final bool listingPhotos;
  final List<String> references;
  final String label;
  @override
  Widget build(BuildContext context) => references.isEmpty
      ? const Text('No documents are available for this record.')
      : LayoutBuilder(builder: (context, size) {
          final columns = size.maxWidth >= 560 ? 2 : 1;
          final width = (size.maxWidth - (columns - 1) * 16) / columns;
          return Wrap(spacing: 16, runSpacing: 16, children: [
            for (var index = 0; index < references.length; index++)
              SizedBox(
                  width: width,
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                            decoration: BoxDecoration(
                                color: AppColors.surface,
                                border: Border.all(color: AppColors.border),
                                borderRadius: BorderRadius.circular(12)),
                            child: LivePhotoThumbnail(
                                reference: references[index],
                                onOpen: listingPhotos
                                    ? () => Navigator.of(context,
                                            rootNavigator: true)
                                        .push<void>(MaterialPageRoute(
                                            builder: (_) => ListingPhotoViewer(
                                                photos: references,
                                                title: label == 'Photo'
                                                    ? 'Listing photos'
                                                    : label,
                                                initialIndex: index)))
                                    : null,
                                label: '$label ${index + 1}',
                                width: width,
                                height: width * .64)),
                        const SizedBox(height: 8),
                        Text('$label ${index + 1}',
                            style: Theme.of(context).textTheme.labelLarge),
                        Text('Select photo to enlarge',
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: AppColors.secondaryText)),
                      ])),
          ]);
        });
}

class _AdminIdentityDocuments extends StatelessWidget {
  const _AdminIdentityDocuments({required this.row, required this.expanded});
  final Map<String, dynamic> row;
  final bool expanded;
  @override
  Widget build(BuildContext context) {
    final verification =
        row['verification'] is Map ? row['verification'] as Map : const {};
    final history =
        (verification['history'] as List? ?? const []).whereType<Map>();
    final groups = <String, List<String>>{};
    for (final type in {
      'mykad',
      'driving_licence',
      if (verification['documentType'] is String)
        verification['documentType'] as String
    }) {
      final previous =
          history.where((item) => item['documentType'] == type).lastOrNull;
      final current = verification['documentType'] == type
          ? verification
          : type == 'driving_licence'
              ? row['drivingEligibility']
              : const {};
      final refs = current is Map &&
              current['documentRefs'] is List &&
              (current['documentRefs'] as List).isNotEmpty
          ? current['documentRefs']
          : previous?['documentRefs'];
      if (refs is List && refs.isNotEmpty) {
        groups[type] = refs.whereType<String>().toList();
      }
      final holder = current is Map && current['holderPhotoRef'] is String
          ? current['holderPhotoRef']
          : previous?['holderPhotoRef'];
      if (type == 'mykad' && holder is String) {
        groups['holder_photo'] = [holder];
      }
    }
    return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Card(
            child: ExpansionTile(
                initiallyExpanded: expanded,
                leading: const Icon(Icons.photo_library_outlined,
                    color: AppColors.primary),
                title: const Text('Identity documents'),
                subtitle:
                    const Text('Protected photos · select a photo to enlarge'),
                childrenPadding: const EdgeInsets.all(20),
                children: [
              if (groups.isEmpty)
                const Text('No documents are available for this record.'),
              for (final entry in groups.entries)
                AdminDetailSection(
                    title: entry.key == 'holder_photo'
                        ? 'Person holding their MyKad'
                        : adminLabel(entry.key),
                    icon: Icons.badge_outlined,
                    child: _AdminPhotoGallery(
                        references: entry.value, label: adminLabel(entry.key))),
            ])));
  }
}

class AdminInlineHistory extends StatefulWidget {
  const AdminInlineHistory(
      {super.key,
      required this.title,
      required this.rows,
      this.initiallyExpanded = false});
  final String title;
  final List rows;
  final bool initiallyExpanded;
  @override
  State<AdminInlineHistory> createState() => _AdminInlineHistoryState();
}

class _AdminInlineHistoryState extends State<AdminInlineHistory> {
  int page = 1, limit = 20;
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Card(
          child: ExpansionTile(
              leading:
                  const Icon(Icons.history_outlined, color: AppColors.primary),
              title: Text(widget.title),
              subtitle: Text(
                  '${widget.rows.length} recorded update${widget.rows.length == 1 ? '' : 's'}'),
              initiallyExpanded: widget.initiallyExpanded,
              children: [
            for (final raw in widget.rows.skip((page - 1) * limit).take(limit))
              if (raw is Map)
                ListTile(
                    title: Text(raw['row'] != null
                        ? 'Row ${raw['row']}:'
                        : [raw['documentType'], raw['status'], raw['type']]
                            .where((v) => v != null)
                            .map(adminLabel)
                            .join(' · ')),
                    subtitle: Text([
                      if (raw['submittedAt'] != null ||
                          raw['createdAt'] != null ||
                          raw['at'] != null)
                        adminDate(raw['submittedAt'] ??
                            raw['createdAt'] ??
                            raw['at']),
                      if (raw['extraDays'] != null)
                        '${raw['extraDays']} extra day(s)',
                      if (raw['amount'] != null) adminMoney(raw['amount']),
                      if (raw['requestedEndDate'] != null)
                        'Requested end: ${adminDate(raw['requestedEndDate'], calendar: true)}',
                      raw['reviewReason'] ??
                          raw['message'] ??
                          raw['text'] ??
                          raw['note'] ??
                          raw['reason'] ??
                          ''
                    ].where((v) => '$v'.isNotEmpty).join('\n'))),
            if (widget.rows.length > limit)
              AdminPagination(
                  onLimit: (value) => setState(() {
                        limit = value;
                        page = 1;
                      }),
                  page: page,
                  limit: limit,
                  total: widget.rows.length,
                  loading: false,
                  onPage: (v) => setState(() => page = v)),
          ])));
}

String _summaryHeading(String type) => switch (type) {
      'users' => 'Roles',
      'listings' => 'Rental price / Owner',
      'bookings' => 'Rental / participants',
      'disputes' => 'Issue / participants',
      'transactions' => 'Amount',
      'reviews' => 'Rating / listing',
      _ => 'Details'
    };

Widget _recordIdentity(String type, Map row) {
  final name = adminRecordName(type, row);
  final person = type == 'users' || type == 'verification';
  final secondary = switch (type) {
    'users' || 'verification' => row['email'],
    'listings' => row['category'],
    'transactions' ||
    'bookings' ||
    'rentals' ||
    'disputes' ||
    'claims' =>
      row['publicId'],
    _ => null,
  };
  final icon = switch (type) {
    'bookings' || 'rentals' => Icons.event_note_outlined,
    'transactions' => Icons.receipt_long_outlined,
    'disputes' || 'claims' => Icons.folder_outlined,
    'reviews' => Icons.star_outline,
    'pricing-references' => Icons.price_check_outlined,
    'audit-logs' => Icons.history,
    _ => Icons.description_outlined,
  };
  return Row(children: [
    Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
            color: AppColors.blueSurface,
            borderRadius: BorderRadius.circular(person ? 22 : 8)),
        clipBehavior: Clip.antiAlias,
        child: type == 'listings' && (row['images'] as List? ?? []).isNotEmpty
            ? LiveListingImage(reference: '${row['images'][0]}', label: name)
            : person
                ? Center(
                    child: Text(
                        name.isEmpty
                            ? '?'
                            : name.characters.first.toUpperCase(),
                        style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary)))
                : Icon(type == 'listings' ? Icons.inventory_2_outlined : icon,
                    size: 22, color: AppColors.primary)),
    const SizedBox(width: 12),
    Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
              fontWeight: FontWeight.w700, color: AppColors.text)),
      if (secondary is String && secondary.isNotEmpty) ...[
        const SizedBox(height: 4),
        Text(secondary,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                fontWeight: FontWeight.w400, color: AppColors.secondaryText)),
      ],
    ])),
  ]);
}
