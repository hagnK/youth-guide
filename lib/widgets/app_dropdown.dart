import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'navigation_scroll_boundary.dart';

/// A form-compatible dropdown whose menu is anchored to its field.
class AppDropdownField<T> extends StatefulWidget {
  const AppDropdownField({
    super.key,
    required this.items,
    required this.onChanged,
    this.initialValue,
    this.labelText,
    this.hint,
    this.validator,
    this.menuMaxHeight = 360,
    this.adaptiveMenuPosition = false,
    this.fieldKey,
  });

  final T? initialValue;
  final String? labelText;
  final Widget? hint;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;
  final FormFieldValidator<T>? validator;
  final double menuMaxHeight;
  final bool adaptiveMenuPosition;
  final Key? fieldKey;

  @override
  State<AppDropdownField<T>> createState() => _AppDropdownFieldState<T>();
}

class _AppDropdownFieldState<T> extends State<AppDropdownField<T>> {
  final LayerLink _layerLink = LayerLink();
  final GlobalKey _anchorKey = GlobalKey();
  OverlayEntry? _menuEntry;
  bool _menuOpen = false;

  @override
  void didUpdateWidget(covariant AppDropdownField<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onChanged == null) _closeMenu();
  }

  @override
  void dispose() {
    _menuEntry?.remove();
    _menuEntry = null;
    super.dispose();
  }

  List<DropdownMenuItem<T>> _orderedItems(T? selectedValue) {
    final selectedIndex = widget.items.indexWhere(
      (item) => item.value == selectedValue,
    );
    if (selectedIndex < 0) return widget.items;
    return [
      widget.items[selectedIndex],
      ...widget.items.take(selectedIndex),
      ...widget.items.skip(selectedIndex + 1),
    ];
  }

  void _toggleMenu(FormFieldState<T> field) {
    if (widget.onChanged == null) return;
    if (_menuEntry != null) {
      _closeMenu();
    } else {
      _openMenu(field);
    }
  }

  void _openMenu(FormFieldState<T> field) {
    final anchorContext = _anchorKey.currentContext;
    final overlay = Overlay.maybeOf(context);
    final box = anchorContext?.findRenderObject() as RenderBox?;
    if (anchorContext == null || overlay == null || box == null) return;

    FocusManager.instance.primaryFocus?.unfocus();
    final media = MediaQuery.of(anchorContext);
    final fieldTop = box.localToGlobal(Offset.zero).dy;
    final fieldBottom = fieldTop + box.size.height;
    final viewportTop = media.padding.top + 14;
    final viewportBottom =
        media.size.height - media.padding.bottom - media.viewInsets.bottom;
    final availableBelow = math.max(1.0, viewportBottom - fieldBottom - 14);
    final availableAbove = math.max(1.0, fieldTop - viewportTop);
    final desiredHeight = math.min(
      widget.menuMaxHeight,
      widget.items.length * 52.0 + 12,
    );
    final openAbove =
        widget.adaptiveMenuPosition &&
        availableBelow < desiredHeight &&
        availableAbove > availableBelow;
    final availableHeight = openAbove ? availableAbove : availableBelow;
    final maxHeight = math.min(widget.menuMaxHeight, availableHeight);
    final orderedItems = _orderedItems(field.value);
    final menuHeight = math.min(maxHeight, orderedItems.length * 52.0 + 12);
    final fieldWidth = box.size.width;
    final colors = Theme.of(context).colorScheme;

    _menuEntry = OverlayEntry(
      builder: (overlayContext) => Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _closeMenu,
            ),
          ),
          CompositedTransformFollower(
            link: _layerLink,
            showWhenUnlinked: false,
            targetAnchor: openAbove ? Alignment.topLeft : Alignment.bottomLeft,
            followerAnchor: openAbove
                ? Alignment.bottomLeft
                : Alignment.topLeft,
            offset: Offset(0, openAbove ? -6 : 6),
            child: TweenAnimationBuilder<double>(
              duration: const Duration(milliseconds: 140),
              curve: Curves.easeOutCubic,
              tween: Tween(begin: .97, end: 1),
              builder: (context, scale, child) => Transform.scale(
                scale: scale,
                alignment: openAbove
                    ? Alignment.bottomCenter
                    : Alignment.topCenter,
                child: Opacity(opacity: scale, child: child),
              ),
              child: Material(
                color: colors.surface,
                elevation: 6,
                shadowColor: colors.shadow.withValues(alpha: .18),
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: colors.outlineVariant),
                ),
                child: SizedBox(
                  width: fieldWidth,
                  height: menuHeight,
                  child: NavigationScrollBoundary(
                    child: ListView(
                      key: const ValueKey('appDropdownMenuScroll'),
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      children: orderedItems.map((item) {
                        final selected = item.value == field.value;
                        return MenuItemButton(
                          closeOnActivate: false,
                          style: ButtonStyle(
                            minimumSize: const WidgetStatePropertyAll(
                              Size(0, 52),
                            ),
                            padding: const WidgetStatePropertyAll(
                              EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 12,
                              ),
                            ),
                            backgroundColor: WidgetStatePropertyAll(
                              selected
                                  ? colors.primaryContainer
                                  : Colors.transparent,
                            ),
                            foregroundColor: WidgetStatePropertyAll(
                              selected
                                  ? colors.onPrimaryContainer
                                  : colors.onSurface,
                            ),
                          ),
                          trailingIcon: selected
                              ? Icon(
                                  Icons.check_rounded,
                                  size: 20,
                                  color: colors.primary,
                                  semanticLabel: '선택됨',
                                )
                              : null,
                          onPressed: item.enabled && widget.onChanged != null
                              ? () {
                                  _closeMenu();
                                  field.didChange(item.value);
                                  widget.onChanged?.call(item.value);
                                }
                              : null,
                          child: SizedBox(
                            width: math.max(0, fieldWidth - 96),
                            child: Align(
                              alignment: item.alignment,
                              child: DefaultTextStyle.merge(
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                child: item.child,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
    overlay.insert(_menuEntry!);
    setState(() => _menuOpen = true);
  }

  void _closeMenu() {
    if (_menuEntry == null) return;
    _menuEntry!.remove();
    _menuEntry = null;
    if (mounted) setState(() => _menuOpen = false);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: colors.outlineVariant),
    );

    return FormField<T>(
      key: widget.fieldKey,
      initialValue: widget.initialValue,
      validator: widget.validator,
      builder: (field) {
        final selectedIndex = widget.items.indexWhere(
          (item) => item.value == field.value,
        );
        final selectedItem = selectedIndex < 0
            ? null
            : widget.items[selectedIndex];

        return CompositedTransformTarget(
          link: _layerLink,
          child: Semantics(
            key: _anchorKey,
            button: true,
            enabled: widget.onChanged != null,
            expanded: _menuOpen,
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: widget.onChanged == null ? null : () => _toggleMenu(field),
              child: InputDecorator(
                isEmpty: selectedItem == null,
                isFocused: _menuOpen,
                decoration: InputDecoration(
                  labelText: widget.labelText,
                  errorText: field.errorText,
                  filled: true,
                  fillColor: colors.surfaceContainerLowest,
                  border: border,
                  enabledBorder: border,
                  focusedBorder: border.copyWith(
                    borderSide: BorderSide(color: colors.primary, width: 1.5),
                  ),
                  disabledBorder: border.copyWith(
                    borderSide: BorderSide(
                      color: colors.outlineVariant.withValues(alpha: 0.6),
                    ),
                  ),
                  enabled: widget.onChanged != null,
                  suffixIcon: AnimatedRotation(
                    turns: _menuOpen ? .5 : 0,
                    duration: const Duration(milliseconds: 160),
                    child: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      color: widget.onChanged == null
                          ? colors.onSurfaceVariant.withValues(alpha: 0.45)
                          : colors.primary,
                    ),
                  ),
                ),
                child: DefaultTextStyle.merge(
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  child: selectedItem?.child ?? widget.hint ?? const SizedBox(),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
