import 'package:flutter/material.dart';

import '../models/policy.dart';

/// Links to the policies in an assistant's answer. They are small and share
/// one card, so the answer above stays the main content.
class AiPolicyCards extends StatelessWidget {
  const AiPolicyCards({
    super.key,
    required this.policies,
    required this.showAll,
    required this.onShowAllChanged,
    required this.onSelected,
  });

  /// How many policies are shown until the user asks for more.
  static const collapsedCount = 3;

  final List<Policy> policies;
  final bool showAll;
  final ValueChanged<bool> onShowAllChanged;
  final ValueChanged<Policy> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final hiddenCount = policies.length - collapsedCount;
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        // Lines up with the answer bubble, which starts after the avatar.
        margin: const EdgeInsets.only(top: 10, left: 44),
        constraints: const BoxConstraints(maxWidth: 570),
        child: Material(
          color: colors.surface,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: colors.outlineVariant),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                child: Text(
                  '답변에 나온 정책 ${policies.length}개',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
              for (final policy
                  in showAll ? policies : policies.take(collapsedCount)) ...[
                const Divider(),
                _PolicyRow(
                  key: ValueKey('aiPolicy-${policy.id}'),
                  policy: policy,
                  onTap: () => onSelected(policy),
                ),
              ],
              if (hiddenCount > 0) ...[
                const Divider(),
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size.fromHeight(44),
                    shape: const RoundedRectangleBorder(),
                  ),
                  onPressed: () => onShowAllChanged(!showAll),
                  child: Text(showAll ? '접기' : '$hiddenCount개 더 보기'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PolicyRow extends StatelessWidget {
  const _PolicyRow({super.key, required this.policy, required this.onTap});

  final Policy policy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final region = policy.region.isEmpty ? '지역 확인 필요' : policy.region;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    policy.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      height: 1.35,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: policy.recruitmentStatus,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: policy.isRecruiting ? colors.primary : null,
                          ),
                        ),
                        TextSpan(text: ' · ${policy.ageLabel} · $region'),
                      ],
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.4,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(Icons.chevron_right, size: 20, color: colors.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}
