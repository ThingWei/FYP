import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';

/// Admin-only controls. Marketplace pagination and layouts remain independent.
class AdminManagementToolbar extends StatelessWidget {
  const AdminManagementToolbar(
      {super.key,
      required this.search,
      required this.onSearch,
      required this.onClear,
      required this.onRefresh,
      required this.onReset,
      required this.sort,
      required this.onSort,
      required this.total,
      required this.loading,
      this.loaded = true,
      this.placeholder = 'Search records',
      this.filters = const [],
      this.filtered = false});
  final TextEditingController search;
  final ValueChanged<String> onSearch, onSort;
  final VoidCallback onClear, onRefresh, onReset;
  final String sort, placeholder;
  final int total;
  final bool loading, loaded, filtered;
  final List<Widget> filters;

  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.all(16),
      child: LayoutBuilder(builder: (context, size) {
        final narrow = size.maxWidth < 600;
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final searchField = TextField(
            controller: search,
            maxLength: 100,
            decoration: InputDecoration(
                labelText: 'Search records',
                hintText: placeholder,
                counterText: '',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: search.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        onPressed: onClear,
                        icon: const Icon(Icons.close))),
            onChanged: onSearch);
        final refresh = Tooltip(
            message: 'Refresh records',
            child: OutlinedButton.icon(
                onPressed: loading ? null : onRefresh,
                icon: loading
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.refresh, size: 18),
                label: Text(loading ? 'Refreshing' : 'Refresh'),
                style:
                    OutlinedButton.styleFrom(minimumSize: const Size(48, 48))));
        return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (narrow)
                searchField
              else
                Row(children: [
                  Expanded(child: searchField),
                  const SizedBox(width: 16),
                  refresh
                ]),
              const SizedBox(height: 16),
              Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ...filters.map((filter) => SizedBox(
                        width: narrow ? size.maxWidth : 220, child: filter)),
                    SizedBox(
                        width: narrow
                            ? size.maxWidth
                            : math.min(size.maxWidth, 180 * scale),
                        child: AdminFilterControl(
                            label: 'Sort by',
                            value: sort,
                            options: const {
                              'newest': 'Newest first',
                              'oldest': 'Oldest first'
                            },
                            onChanged: loading ? null : onSort)),
                    if (filtered)
                      TextButton.icon(
                          onPressed: onReset,
                          icon: const Icon(Icons.filter_alt_off_outlined,
                              size: 18),
                          label: const Text('Reset filters')),
                    if (narrow) refresh,
                    Semantics(
                        liveRegion: true,
                        child: Text(
                            loaded
                                ? '$total result${total == 1 ? '' : 's'}'
                                : 'Loading records',
                            style: Theme.of(context).textTheme.bodySmall)),
                  ]),
            ]);
      }));
}

class AdminFilterControl extends StatelessWidget {
  const AdminFilterControl(
      {super.key,
      required this.label,
      required this.value,
      required this.options,
      required this.onChanged});
  final String label, value;
  final Map<String, String> options;
  final ValueChanged<String>? onChanged;
  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String>(
      key: ValueKey('$label:$value'),
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(
          labelText: label,
          isDense: true,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 14, vertical: 16)),
      items: [
        for (final entry in options.entries)
          DropdownMenuItem(
              value: entry.key,
              child: Text(entry.value,
                  maxLines: 1, overflow: TextOverflow.ellipsis))
      ],
      onChanged: onChanged == null ? null : (value) => onChanged!(value!));
}

class AdminRecordPagination extends StatelessWidget {
  const AdminRecordPagination(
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
  Widget build(BuildContext context) {
    final pages = math.max(1, (total / limit).ceil());
    final current = page.clamp(1, pages);
    final first = total == 0 ? 0 : (current - 1) * limit + 1;
    final last = math.min(current * limit, total);
    return Padding(
        padding: const EdgeInsets.all(16),
        child: LayoutBuilder(builder: (context, size) {
          final compact = size.maxWidth < 650;
          final numbers = <int>{
            1,
            pages,
            current,
            if (!compact || pages <= 3) current - 1,
            if (!compact || pages <= 3) current + 1,
            if (!compact && current <= 2) 3,
            if (!compact && current >= pages - 1) pages - 2
          }.where((number) => number >= 1 && number <= pages).toList()
            ..sort();
          final info = Text('Showing $first\u2013$last of $total records',
              style: Theme.of(context).textTheme.bodySmall);
          final selector = onLimit == null
              ? null
              : Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                      Text('Rows per page',
                          style: Theme.of(context).textTheme.bodySmall),
                      SizedBox(
                          width: math.max(110,
                              MediaQuery.textScalerOf(context).scale(48) + 48),
                          child: DropdownButtonFormField<int>(
                              key: ValueKey('admin-page-size-$limit'),
                              initialValue: limit,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                  isDense: true,
                                  contentPadding: EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 12)),
                              items: [
                                for (final count in [10, 20, 50])
                                  DropdownMenuItem(
                                      value: count, child: Text('$count'))
                              ],
                              onChanged: loading
                                  ? null
                                  : (value) => onLimit!(value!))),
                    ]);
          final navigation = Wrap(
              spacing: 4,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                IconButton(
                    tooltip: 'Previous page',
                    onPressed: loading || current <= 1
                        ? null
                        : () => onPage(current - 1),
                    icon: const Icon(Icons.chevron_left)),
                for (var index = 0; index < numbers.length; index++) ...[
                  if (index > 0 && numbers[index] - numbers[index - 1] > 1)
                    const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 4),
                        child: Text('\u2026')),
                  Semantics(
                      selected: numbers[index] == current,
                      label: 'Page ${numbers[index]} of $pages',
                      child: Tooltip(
                          message: 'Page ${numbers[index]}',
                          child: OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(48, 48),
                                  padding: EdgeInsets.zero,
                                  backgroundColor: numbers[index] == current
                                      ? AppColors.primary
                                      : null,
                                  foregroundColor: numbers[index] == current
                                      ? Colors.white
                                      : AppColors.primary,
                                  disabledBackgroundColor:
                                      numbers[index] == current
                                          ? AppColors.primary
                                          : null,
                                  disabledForegroundColor:
                                      numbers[index] == current
                                          ? Colors.white
                                          : null,
                                  side: BorderSide(
                                      color: numbers[index] == current
                                          ? AppColors.primary
                                          : AppColors.border),
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8))),
                              onPressed: loading || numbers[index] == current
                                  ? null
                                  : () => onPage(numbers[index]),
                              // Selected is a current-page indicator, not an unavailable destination.
                              child: Text('${numbers[index]}',
                                  style: numbers[index] == current
                                      ? const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w700)
                                      : null)))),
                ],
                IconButton(
                    tooltip: 'Next page',
                    onPressed: loading || current >= pages
                        ? null
                        : () => onPage(current + 1),
                    icon: const Icon(Icons.chevron_right)),
              ]);
          return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 16,
                    runSpacing: 12,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [info, if (selector != null) selector]),
                if (pages > 1) ...[
                  const SizedBox(height: 12),
                  if (compact)
                    Align(alignment: Alignment.centerLeft, child: navigation)
                  else
                    Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('Page $current of $pages',
                              style: Theme.of(context).textTheme.bodySmall),
                          navigation
                        ])
                ],
              ]);
        }));
  }
}

class AdminRecordColumn {
  const AdminRecordColumn(this.label, {this.flex = 1});
  final String label;
  final double flex;
}

class AdminRecordListRow {
  const AdminRecordListRow(
      {required this.identity, required this.cells, required this.onOpen});
  final Widget identity;
  final List<Widget> cells;
  final VoidCallback onOpen;
}

/// One scrollable record body: aligned desktop columns, labelled mobile cards.
/// The toolbar, fixed header and footer stay outside the vertical row scroll.
class AdminRecordList extends StatelessWidget {
  const AdminRecordList({super.key, required this.columns, required this.rows});
  final List<AdminRecordColumn> columns;
  final List<AdminRecordListRow> rows;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, size) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        if (size.maxWidth < 860 || size.maxWidth / scale < 670) {
          return ListView.separated(
              padding: const EdgeInsets.all(12),
              itemCount: rows.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final row = rows[index];
                final statusIndex =
                    columns.indexWhere((column) => column.label == 'Status') -
                        1;
                return Material(
                    color: Colors.white,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: const BorderSide(color: AppColors.border)),
                    clipBehavior: Clip.antiAlias,
                    child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              row.identity,
                              const SizedBox(height: 12),
                              Wrap(
                                  spacing: 12,
                                  runSpacing: 8,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    if (statusIndex >= 0)
                                      row.cells[statusIndex],
                                    row.cells.last
                                  ]),
                              for (var index = 0;
                                  index < row.cells.length - 1;
                                  index++)
                                if (index != statusIndex)
                                  Padding(
                                      padding: const EdgeInsets.only(top: 12),
                                      child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(columns[index + 1].label,
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .labelSmall
                                                    ?.copyWith(
                                                        color: AppColors
                                                            .secondaryText)),
                                            const SizedBox(height: 4),
                                            row.cells[index]
                                          ])),
                            ])));
              });
        }
        Widget line(List<Widget> cells, {bool header = false}) =>
            Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
              for (var index = 0; index < columns.length; index++)
                Expanded(
                    flex: (columns[index].flex * 100).round(),
                    child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 12),
                        child: cells[index]))
            ]);
        return Column(children: [
          Container(
              color: AppColors.surface,
              child: DefaultTextStyle(
                  style: Theme.of(context).textTheme.labelMedium!.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.secondaryText),
                  child: line(
                      [for (final column in columns) Text(column.label)],
                      header: true))),
          const Divider(height: 1),
          Expanded(
              child: ListView.separated(
                  itemCount: rows.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final row = rows[index];
                    return Material(
                        color: Colors.white,
                        child: InkWell(
                            onTap: row.onOpen,
                            hoverColor: AppColors.blueSurface,
                            focusColor: AppColors.primaryLight,
                            child: line([row.identity, ...row.cells])));
                  })),
        ]);
      });
}

class AdminRecordFeedback extends StatelessWidget {
  const AdminRecordFeedback(
      {super.key,
      required this.title,
      required this.message,
      this.onRetry,
      this.action = 'Try again',
      this.loading = false,
      this.error = false});
  final String title, message, action;
  final bool loading, error;
  final VoidCallback? onRetry;
  @override
  Widget build(BuildContext context) => Center(
      child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (loading)
                  const CircularProgressIndicator()
                else
                  Icon(
                      error
                          ? Icons.cloud_off_outlined
                          : Icons.search_off_outlined,
                      size: 36,
                      color: AppColors.secondaryText),
                const SizedBox(height: 16),
                Text(title,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                Text(message, textAlign: TextAlign.center),
                if (onRetry != null) ...[
                  const SizedBox(height: 16),
                  OutlinedButton(onPressed: onRetry, child: Text(action))
                ],
              ]))));
}
