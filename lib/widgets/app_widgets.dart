import 'package:flutter/material.dart';

const appTopFloatingNoticeDuration = Duration(seconds: 2);

class AppTopFloatingNotice extends StatelessWidget {
  const AppTopFloatingNotice({
    super.key,
    required this.visible,
    required this.message,
    this.noticeKey,
    this.hiddenKey,
    this.actionKey,
    this.actionLabel,
    this.onAction,
  });

  final bool visible;
  final String message;
  final Key? noticeKey;
  final Key? hiddenKey;
  final Key? actionKey;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Positioned(
    top: 12,
    left: 16,
    right: 16,
    child: IgnorePointer(
      ignoring: !visible || actionLabel == null,
      child: AnimatedSwitcher(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 180),
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, -0.12),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
        ),
        child: visible
            ? Align(
                key: noticeKey,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 688),
                  child: Material(
                    color: const Color(0xFF252B36),
                    elevation: 6,
                    shadowColor: Colors.black38,
                    borderRadius: BorderRadius.circular(16),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 44),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.check_circle_rounded,
                              size: 20,
                              color: Color(0xFF91E6B3),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                message,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Colors.white),
                              ),
                            ),
                            if (actionLabel != null)
                              TextButton(
                                key: actionKey,
                                onPressed: onAction,
                                style: TextButton.styleFrom(
                                  foregroundColor: const Color(0xFFB8C5FF),
                                  minimumSize: const Size(52, 44),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                  visualDensity: VisualDensity.compact,
                                ),
                                child: Text(actionLabel!),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              )
            : SizedBox.shrink(key: hiddenKey),
      ),
    ),
  );
}

class AppBody extends StatelessWidget {
  const AppBody({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 720),
      child: child,
    ),
  );
}

class RequirementLabel extends StatelessWidget {
  const RequirementLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.primaryContainer,
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(text, style: const TextStyle(fontSize: 12, height: 1.35)),
  );
}

class ExampleNotice extends StatelessWidget {
  const ExampleNotice({super.key, this.text = '예시 데이터 · 실제 모집 공고와 다를 수 있어요.'});
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(
      fontSize: 12,
      height: 1.5,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );
}

class SectionHeading extends StatelessWidget {
  const SectionHeading(this.title, {super.key});
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Text(
      title,
      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
    ),
  );
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
    this.icon = Icons.search_off_outlined,
  });
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 12),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          icon,
          size: 32,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        const SizedBox(height: 16),
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(height: 1.6),
        ),
        if (actionLabel != null && onAction != null) ...[
          const SizedBox(height: 20),
          OutlinedButton(onPressed: onAction, child: Text(actionLabel!)),
        ],
      ],
    ),
  );
}
