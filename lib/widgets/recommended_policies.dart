import 'package:flutter/material.dart';

import '../models/policy.dart';
import '../models/policy_recommendation.dart';
import 'app_widgets.dart';

class RecommendedPolicies extends StatelessWidget {
  const RecommendedPolicies({
    super.key,
    required this.recommendations,
    required this.onSelected,
  });

  final List<PolicyRecommendation> recommendations;
  final ValueChanged<Policy> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.primaryContainer,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.primary.withValues(alpha: .18)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.auto_awesome_outlined,
                size: 20,
                color: colors.primary,
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  '나에게 추천하는 정책',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            recommendations.any((item) => item.policy.isDemo)
                ? '테스트용 가상 정책 · 실제 지원 사업이 아니에요.'
                : recommendations.any((item) => !item.isConfirmed)
                ? '앱에서 나이·지역·소득·취업 조건을 비교한 추천이에요. 신청 자격이 확정된 건 아니니 공식 공고에서 나머지 조건을 확인해 주세요.'
                : '입력 정보와 확인된 지원 조건이 일치하는 정책이에요.',
            style: TextStyle(
              fontSize: 13,
              height: 1.5,
              color: colors.onSurfaceVariant,
            ),
          ),
          for (final recommendation in recommendations) ...[
            const SizedBox(height: 12),
            Material(
              color: colors.surface,
              borderRadius: BorderRadius.circular(10),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: ValueKey('recommended-policy-${recommendation.policy.id}'),
                onTap: () => onSelected(recommendation.policy),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        recommendation.policy.isDemo
                            ? '테스트용 가상 정책 · ${recommendation.policy.keyword}'
                            : recommendation.policy.keyword,
                        style: TextStyle(fontSize: 12, color: colors.primary),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              recommendation.policy.name,
                              style: const TextStyle(
                                fontSize: 17,
                                height: 1.4,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          const Icon(Icons.chevron_right, size: 20),
                        ],
                      ),
                      if (recommendation.policy.summaryLine case final summary
                          when summary.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          summary,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.5,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: recommendation.reasons
                            .map(RequirementLabel.new)
                            .toList(),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
