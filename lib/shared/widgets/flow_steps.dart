import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

/// Ordered onboarding steps; `current` is the step the user acts on now.
class FlowSteps extends StatelessWidget {
  final List<String> steps;
  final int current;
  const FlowSteps({super.key, required this.steps, required this.current});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < steps.length; i++)
          Semantics(
            label:
                '${steps[i]}: ${i < current
                    ? 'đã xong'
                    : i == current
                    ? 'bước hiện tại'
                    : 'chưa tới'}',
            excludeSemantics: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  _Mark(index: i, current: current),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      steps[i],
                      style: TextStyle(
                        fontWeight: i == current
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: i > current
                            ? scheme.onSurfaceVariant
                            : scheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _Mark extends StatelessWidget {
  final int index, current;
  const _Mark({required this.index, required this.current});
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final done = index < current, active = index == current;
    return Container(
      width: 28,
      height: 28,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: done
            ? const Color(0xFFEDF8F1)
            : active
            ? red
            : Colors.transparent,
        border: Border.all(
          color: done
              ? const Color(0xFFC5E6D3)
              : active
              ? red
              : scheme.outlineVariant,
        ),
      ),
      child: done
          ? const Icon(Icons.check, size: 16, color: Color(0xFF21803D))
          : Text(
              '${index + 1}',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: active ? Colors.white : scheme.onSurfaceVariant,
              ),
            ),
    );
  }
}
