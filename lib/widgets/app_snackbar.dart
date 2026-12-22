import 'package:flutter/material.dart';

enum AppSnackBarType { success, error, info }

void showAppSnackBar(
  BuildContext context, {
  required String message,
  AppSnackBarType type = AppSnackBarType.success,
  String? actionLabel,
  VoidCallback? onAction,
}) {
  final messenger = ScaffoldMessenger.of(context);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 2),
        content: Row(
          children: [
            Icon(
              switch (type) {
                AppSnackBarType.success => Icons.check_circle_rounded,
                AppSnackBarType.error => Icons.error_rounded,
                AppSnackBarType.info => Icons.info_rounded,
              },
              size: 22,
              color: switch (type) {
                AppSnackBarType.success => const Color(0xFF91E6B3),
                AppSnackBarType.error => const Color(0xFFFFB4AB),
                AppSnackBarType.info => const Color(0xFFB8C5FF),
              },
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                message,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        action: actionLabel == null || onAction == null
            ? null
            : SnackBarAction(label: actionLabel, onPressed: onAction),
      ),
    );
}
