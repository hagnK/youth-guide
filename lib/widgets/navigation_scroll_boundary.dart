import 'package:flutter/widgets.dart';

/// Marks scrollables that must not control the app-level navigation bar.
///
/// Menus and modal content can still scroll normally; their notifications are
/// identified at the shared navigation listener instead of being stopped.
class NavigationScrollBoundary extends InheritedWidget {
  const NavigationScrollBoundary({super.key, required super.child});

  static bool contains(BuildContext? context) =>
      context?.getInheritedWidgetOfExactType<NavigationScrollBoundary>() !=
      null;

  @override
  bool updateShouldNotify(NavigationScrollBoundary oldWidget) => false;
}
