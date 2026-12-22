import 'package:flutter/material.dart';

import '../controllers/public_reviews_controller.dart';
import '../models/user_profile.dart' show relativeTimeLabel;
import '../repositories/review_repository.dart';

enum _ReviewAction { edit, delete }

/// The public reviews of one policy. Anyone may try to edit or delete one;
/// the server lets only its PIN through.
class PublicReviewsSection extends StatelessWidget {
  const PublicReviewsSection({
    super.key,
    required this.controller,
    required this.now,
    required this.myReviewIds,
    required this.keyFor,
    required this.onEdit,
    required this.onDelete,
    this.highlightedId,
  });

  final PublicReviewsController controller;
  final DateTime now;

  /// Reviews written on this device, labelled as such.
  final Set<String> myReviewIds;

  /// Lets the screen scroll to a review it was asked to show.
  final GlobalKey Function(String reviewId) keyFor;
  final ValueChanged<PublicReview> onEdit;
  final ValueChanged<PublicReview> onDelete;
  final String? highlightedId;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      if (!controller.isAvailable) return const SizedBox.shrink();
      final colors = Theme.of(context).colorScheme;
      final reviews = controller.reviews;
      final error = controller.error;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final review in reviews) _card(context, review),
          if (controller.isLoading && !controller.hasLoaded)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: SizedBox.square(
                  dimension: 24,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
              ),
            ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(error, style: TextStyle(color: colors.error)),
                  ),
                  TextButton(
                    onPressed: controller.isLoading ? null : controller.load,
                    child: const Text('다시 시도'),
                  ),
                ],
              ),
            )
          else if (controller.hasLoaded && reviews.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('아직 공개 후기가 없어요. 첫 후기를 남겨 주세요.'),
            ),
          if (controller.hasMore)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const ValueKey('morePublicReviews'),
                onPressed: controller.isLoadingMore
                    ? null
                    : controller.loadMore,
                child: Text(
                  controller.isLoadingMore ? '불러오는 중…' : '후기 더 보기',
                ),
              ),
            ),
        ],
      );
    },
  );

  Widget _card(BuildContext context, PublicReview review) {
    final colors = Theme.of(context).colorScheme;
    final mine = myReviewIds.contains(review.id);
    return KeyedSubtree(
      key: keyFor(review.id),
      child: AnimatedContainer(
        key: ValueKey('publicReview-${review.id}'),
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.fromLTRB(16, 4, 4, 16),
        decoration: BoxDecoration(
          color: highlightedId == review.id
              ? colors.primaryContainer
              : colors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.public, size: 14, color: colors.onSurfaceVariant),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    [
                      '공개 후기',
                      if (mine) '내가 쓴 후기',
                      '${relativeTimeLabel(review.createdAt, now)}'
                          '${review.isEdited ? ' (수정됨)' : ''}',
                    ].join(' · '),
                    style: TextStyle(
                      color: colors.onSurfaceVariant,
                      fontSize: 12,
                    ),
                  ),
                ),
                PopupMenuButton<_ReviewAction>(
                  key: ValueKey('publicReviewMenu-${review.id}'),
                  tooltip: '후기 수정·삭제',
                  icon: const Icon(Icons.more_vert, size: 20),
                  onSelected: (action) => switch (action) {
                    _ReviewAction.edit => onEdit(review),
                    _ReviewAction.delete => onDelete(review),
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: _ReviewAction.edit,
                      child: Text('수정'),
                    ),
                    PopupMenuItem(
                      value: _ReviewAction.delete,
                      child: Text('삭제'),
                    ),
                  ],
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Text(review.body, style: const TextStyle(height: 1.6)),
            ),
          ],
        ),
      ),
    );
  }
}
