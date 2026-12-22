import 'package:flutter/material.dart';

import '../controllers/app_controller.dart';
import '../repositories/ai_repository.dart';
import 'ai_assistant_screen.dart';

/// The AI 챗봇 tab. Both assistants live here, and each keeps its own
/// conversation while the other is shown. 정책 추천 comes first and is the
/// one the tab opens on.
class AiChatScreen extends StatefulWidget {
  const AiChatScreen({
    super.key,
    required this.appController,
    this.onViewSavedPolicies,
  });

  final AppController appController;
  final VoidCallback? onViewSavedPolicies;

  @override
  State<AiChatScreen> createState() => _AiChatScreenState();
}

class _AiChatScreenState extends State<AiChatScreen> {
  AiMode _mode = AiMode.policy;

  void _select(Set<AiMode> selection) {
    FocusScope.of(context).unfocus();
    setState(() => _mode = selection.single);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final switcher = SegmentedButton<AiMode>(
      key: const ValueKey('aiModeSwitcher'),
      showSelectedIcon: false,
      style: SegmentedButton.styleFrom(
        selectedBackgroundColor: colors.primaryContainer,
        selectedForegroundColor: colors.primary,
        foregroundColor: colors.onSurfaceVariant,
        side: BorderSide(color: colors.outlineVariant),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
      segments: const [
        ButtonSegment(
          value: AiMode.policy,
          icon: Icon(Icons.manage_search, size: 18),
          label: Text('정책 추천'),
        ),
        ButtonSegment(
          value: AiMode.guide,
          icon: Icon(Icons.forum_outlined, size: 18),
          label: Text('자립 가이드'),
        ),
      ],
      selected: {_mode},
      onSelectionChanged: _select,
    );
    return IndexedStack(
      index: _mode == AiMode.policy ? 0 : 1,
      children: [
        AiAssistantScreen(
          key: const ValueKey('policyAssistant'),
          mode: AiMode.policy,
          appController: widget.appController,
          onViewSavedPolicies: widget.onViewSavedPolicies,
          modeSwitcher: switcher,
        ),
        AiAssistantScreen(
          key: const ValueKey('guideAssistant'),
          mode: AiMode.guide,
          appController: widget.appController,
          modeSwitcher: switcher,
        ),
      ],
    );
  }
}
