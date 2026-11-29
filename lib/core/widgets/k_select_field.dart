import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_motion.dart';
import '../theme/app_tokens.dart';
import 'k_field.dart';
import 'k_sheet.dart';

/// Tactile modal-sheet selector with KField styling and search support.
///
/// Styled identically to [KField] with a trailing chevron; tapping opens a
/// [showKSheet] list with live search when there are more than 8 options,
/// optional grouped sections ([groupBy]), an optional leading [headerAction],
/// and a gold check on the selected row.
class KSelectField<T> extends StatelessWidget {
  const KSelectField({
    super.key,
    required this.items,
    required this.itemLabel,
    required this.onChanged,
    this.value,
    this.label,
    this.hintText,
    this.sheetTitle,
    this.itemSubtitle,
    this.errorText,
    this.helperText,
    this.enabled = true,
    this.prefixIcon,
    this.headerAction,
    this.groupBy,
    this.searchHintText = 'Search options…',
  });

  final List<T> items;
  final String Function(T item) itemLabel;
  final String? Function(T item)? itemSubtitle;
  final T? value;
  final ValueChanged<T?>? onChanged;
  final String? label;
  final String? hintText;
  final String? sheetTitle;
  final String? errorText;
  final String? helperText;
  final bool enabled;
  final Widget? prefixIcon;

  /// Optional action row rendered as the very first row inside the picker sheet
  /// (e.g. "+ New course").
  final Widget? headerAction;

  /// Optional grouping function to render labelled eyebrow sections inside the
  /// sheet (e.g. "Suggested for IDS-SEM7" and "All 24 courses").
  final String? Function(T item)? groupBy;

  final String searchHintText;

  Future<void> _openSheet(BuildContext context) async {
    if (!enabled || onChanged == null) return;
    HapticFeedback.selectionClick();
    await showKSheet<void>(
      context: context,
      title: sheetTitle ?? label ?? 'Select',
      scrollable: false,
      contentPadding: const EdgeInsets.fromLTRB(
        AppTokens.screenPadding,
        AppTokens.s4,
        AppTokens.screenPadding,
        AppTokens.s16,
      ),
      builder: (sheetContext) => _SelectSheetBody<T>(
        items: items,
        selectedValue: value,
        itemLabel: itemLabel,
        itemSubtitle: itemSubtitle,
        headerAction: headerAction,
        groupBy: groupBy,
        searchHintText: searchHintText,
        onSelected: (picked) {
          HapticFeedback.selectionClick();
          Navigator.of(sheetContext).pop();
          onChanged?.call(picked);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasError = errorText != null && errorText!.isNotEmpty;
    final hasSelection = value != null && items.contains(value);
    final displayText = hasSelection
        ? itemLabel(value as T)
        : (hintText ?? 'Select');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (label != null) ...[
          Text(
            label!,
            style: AppTokens.label.copyWith(
              color: enabled ? AppTokens.ink : AppTokens.inkSoft,
            ),
          ),
          const SizedBox(height: AppTokens.s8),
        ],
        Semantics(
          button: true,
          enabled: enabled,
          label: label ?? hintText ?? 'Select option',
          value: hasSelection ? displayText : null,
          child: AnimatedContainer(
            duration: AppMotion.duration(context, AppMotion.fast),
            curve: AppMotion.fastCurve,
            constraints: const BoxConstraints(minHeight: AppTokens.inputHeight),
            decoration: BoxDecoration(
              color: AppTokens.stone,
              borderRadius: BorderRadius.circular(AppTokens.rInput),
              border: Border.all(
                color: hasError ? AppTokens.danger : Colors.transparent,
                width: AppTokens.focusBorderWidth,
              ),
            ),
            child: Material(
              type: MaterialType.transparency,
              borderRadius: BorderRadius.circular(AppTokens.rInput),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: enabled ? () => _openSheet(context) : null,
                borderRadius: BorderRadius.circular(AppTokens.rInput),
                splashColor: AppTokens.splashGold,
                highlightColor: Colors.transparent,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppTokens.s16,
                    vertical: AppTokens.s12,
                  ),
                  child: Row(
                    children: [
                      if (prefixIcon != null) ...[
                        prefixIcon!,
                        const SizedBox(width: AppTokens.s12),
                      ],
                      Expanded(
                        child: Text(
                          displayText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTokens.body.copyWith(
                            color: (hasSelection && enabled)
                                ? AppTokens.ink
                                : AppTokens.inkSoft,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppTokens.s8),
                      const Icon(
                        Icons.expand_more_rounded,
                        size: 20,
                        color: AppTokens.inkSoft,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        if (hasError) ...[
          const SizedBox(height: AppTokens.s6),
          Text(
            errorText!,
            style: AppTokens.caption.copyWith(color: AppTokens.danger),
          ),
        ] else if (helperText != null && helperText!.isNotEmpty) ...[
          const SizedBox(height: AppTokens.s6),
          Text(helperText!, style: AppTokens.caption),
        ],
      ],
    );
  }
}

class _SelectSheetBody<T> extends StatefulWidget {
  const _SelectSheetBody({
    required this.items,
    required this.selectedValue,
    required this.itemLabel,
    required this.onSelected,
    required this.searchHintText,
    this.itemSubtitle,
    this.headerAction,
    this.groupBy,
  });

  final List<T> items;
  final T? selectedValue;
  final String Function(T item) itemLabel;
  final String? Function(T item)? itemSubtitle;
  final Widget? headerAction;
  final String? Function(T item)? groupBy;
  final String searchHintText;
  final ValueChanged<T> onSelected;

  @override
  State<_SelectSheetBody<T>> createState() => _SelectSheetBodyState<T>();
}

class _SelectSheetBodyState<T> extends State<_SelectSheetBody<T>> {
  String _query = '';

  bool get _showSearch => widget.items.length > 8;

  List<T> get _filteredItems {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return widget.items;
    return widget.items.where((item) {
      final label = widget.itemLabel(item).toLowerCase();
      final sub = widget.itemSubtitle?.call(item)?.toLowerCase() ?? '';
      return label.contains(q) || sub.contains(q);
    }).toList();
  }

  List<Widget> _buildRows(List<T> list) {
    final rows = <Widget>[];
    if (widget.headerAction != null) {
      rows.add(widget.headerAction!);
      rows.add(const SizedBox(height: AppTokens.s8));
    }

    if (list.isEmpty) {
      rows.add(
        const Padding(
          padding: EdgeInsets.symmetric(vertical: AppTokens.s24),
          child: Center(
            child: Text('No matching options', style: AppTokens.meta),
          ),
        ),
      );
      return rows;
    }

    if (widget.groupBy == null) {
      for (final item in list) {
        rows.add(_buildOptionRow(item));
      }
      return rows;
    }

    final grouped = <String?, List<T>>{};
    for (final item in list) {
      final key = widget.groupBy!(item);
      grouped.putIfAbsent(key, () => <T>[]).add(item);
    }

    var firstGroup = true;
    for (final entry in grouped.entries) {
      if (entry.key != null && entry.key!.isNotEmpty) {
        rows.add(
          Padding(
            padding: EdgeInsets.only(
              top: firstGroup ? AppTokens.s4 : AppTokens.s16,
              bottom: AppTokens.s8,
              left: AppTokens.s4,
            ),
            child: Text(entry.key!.toUpperCase(), style: AppTokens.eyebrow),
          ),
        );
      }
      firstGroup = false;
      for (final item in entry.value) {
        rows.add(_buildOptionRow(item));
      }
    }
    return rows;
  }

  Widget _buildOptionRow(T item) {
    final selected = item == widget.selectedValue;
    final label = widget.itemLabel(item);
    final subtitle = widget.itemSubtitle?.call(item);

    return Padding(
      padding: const EdgeInsets.only(bottom: AppTokens.s4),
      child: Material(
        color: selected ? AppTokens.goldWash : Colors.transparent,
        borderRadius: BorderRadius.circular(AppTokens.rInput),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => widget.onSelected(item),
          splashColor: AppTokens.splashGold,
          highlightColor: Colors.transparent,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: AppTokens.touchMin),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppTokens.s12,
                vertical: AppTokens.s12,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          label,
                          style: selected
                              ? AppTokens.body.copyWith(
                                  fontWeight: FontWeight.w700,
                                )
                              : AppTokens.body,
                        ),
                        if (subtitle != null && subtitle.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(subtitle, style: AppTokens.meta),
                        ],
                      ],
                    ),
                  ),
                  if (selected) ...[
                    const SizedBox(width: AppTokens.s12),
                    const Icon(
                      Icons.check_rounded,
                      size: 20,
                      color: AppTokens.goldDeep,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = _buildRows(_filteredItems);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_showSearch) ...[
          KField(
            hintText: widget.searchHintText,
            prefixIcon: const Icon(
              Icons.search_rounded,
              size: 20,
              color: AppTokens.inkSoft,
            ),
            textInputAction: TextInputAction.search,
            onChanged: (v) => setState(() => _query = v),
          ),
          const SizedBox(height: AppTokens.s12),
        ],
        Flexible(child: ListView(shrinkWrap: true, children: rows)),
      ],
    );
  }
}
