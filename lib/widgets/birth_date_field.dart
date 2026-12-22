import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'navigation_scroll_boundary.dart';

/// A date-only field that commits the wheel selection only after confirmation.
class BirthDateField extends FormField<DateTime> {
  BirthDateField({
    super.key,
    DateTime? value,
    required this.onChanged,
    this.now,
    super.enabled = true,
  }) : super(
         initialValue: value,
         autovalidateMode: AutovalidateMode.onUserInteraction,
         validator: (date) {
           if (date == null) return '생년월일을 선택해 주세요.';
           final day = DateUtils.dateOnly(date);
           final today = DateUtils.dateOnly((now ?? DateTime.now)());
           if (day.isBefore(DateTime(1900)) || day.isAfter(today)) {
             return '1900년 1월 1일부터 오늘까지의 날짜를 선택해 주세요.';
           }
           return null;
         },
         builder: (field) => (field as _BirthDateFieldState)._buildField(),
       );

  final ValueChanged<DateTime> onChanged;
  final DateTime Function()? now;

  @override
  FormFieldState<DateTime> createState() => _BirthDateFieldState();
}

class _BirthDateFieldState extends FormFieldState<DateTime> {
  bool _opening = false;

  @override
  BirthDateField get widget => super.widget as BirthDateField;

  @override
  void didUpdateWidget(covariant BirthDateField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialValue != widget.initialValue) {
      setValue(widget.initialValue);
    }
  }

  Future<void> _pickDate() async {
    if (_opening || !widget.enabled) return;
    _opening = true;
    FocusScope.of(context).unfocus();
    final today = DateUtils.dateOnly((widget.now ?? DateTime.now)());
    final minimum = DateTime(1900);
    var initial = value == null
        ? DateTime(today.year - 25, 1, 1)
        : DateUtils.dateOnly(value!);
    if (initial.isBefore(minimum)) initial = minimum;
    if (initial.isAfter(today)) initial = today;
    final selected = await showModalBottomSheet<DateTime>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (_) => NavigationScrollBoundary(
        child: _BirthDateSheet(
          initial: initial,
          minimum: minimum,
          maximum: today,
        ),
      ),
    );
    if (!mounted) return;
    _opening = false;
    if (selected == null) return;
    didChange(selected);
    widget.onChanged(selected);
  }

  Widget _buildField() {
    final colors = Theme.of(context).colorScheme;
    final date = value;
    final label = date == null
        ? '생년월일 선택'
        : '${date.year}. ${date.month.toString().padLeft(2, '0')}. '
              '${date.day.toString().padLeft(2, '0')}.';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton(
          key: const ValueKey('profileBirthDate'),
          onPressed: widget.enabled ? _pickDate : null,
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
            side: BorderSide(color: hasError ? colors.error : colors.outline),
          ),
          child: Row(
            children: [
              const Icon(Icons.cake_outlined, size: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Text(label, style: TextStyle(color: colors.onSurface)),
              ),
              const Icon(Icons.expand_more, size: 22),
            ],
          ),
        ),
        if (hasError)
          Padding(
            padding: const EdgeInsets.only(top: 8, left: 12),
            child: Text(
              errorText!,
              style: TextStyle(color: colors.error, fontSize: 12),
            ),
          ),
      ],
    );
  }
}

class _BirthDateSheet extends StatefulWidget {
  const _BirthDateSheet({
    required this.initial,
    required this.minimum,
    required this.maximum,
  });

  final DateTime initial;
  final DateTime minimum;
  final DateTime maximum;

  @override
  State<_BirthDateSheet> createState() => _BirthDateSheetState();
}

class _BirthDateSheetState extends State<_BirthDateSheet> {
  late DateTime _selected = widget.initial;
  bool _closing = false;

  void _close({required bool confirmed}) {
    if (_closing) return;
    setState(() => _closing = true);
    Navigator.of(context).pop(confirmed ? _selected : null);
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: SizedBox(
      height: math.min(430, MediaQuery.sizeOf(context).height * .9),
      child: Column(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text(
              '생년월일 선택',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                TextButton(
                  onPressed: _closing ? null : () => _close(confirmed: false),
                  child: const Text('취소'),
                ),
                FilledButton(
                  onPressed: _closing ? null : () => _close(confirmed: true),
                  child: const Text('확인'),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: CupertinoDatePicker(
              key: const ValueKey('birthDatePicker'),
              mode: CupertinoDatePickerMode.date,
              dateOrder: DatePickerDateOrder.ymd,
              initialDateTime: widget.initial,
              minimumDate: widget.minimum,
              maximumDate: widget.maximum,
              minimumYear: widget.minimum.year,
              maximumYear: widget.maximum.year,
              itemExtent: 44,
              backgroundColor: Theme.of(context).colorScheme.surface,
              onDateTimeChanged: (date) {
                final normalized = DateUtils.dateOnly(date);
                if (normalized.isBefore(widget.minimum) ||
                    normalized.isAfter(widget.maximum)) {
                  return;
                }
                _selected = normalized;
              },
            ),
          ),
        ],
      ),
    ),
  );
}
