import 'package:material_ui/material_ui.dart';

class TopFilterChips extends StatelessWidget {
  const TopFilterChips({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
  });

  final List<String> options;
  final String selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: ShaderMask(
        shaderCallback: (bounds) => const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [Colors.white, Colors.white, Colors.transparent],
          stops: [0.0, 0.90, 1.0],
        ).createShader(bounds),
        blendMode: BlendMode.dstIn,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.only(right: 14),
          child: Row(
            children: [
              for (var index = 0; index < options.length; index++) ...[
                if (index > 0) const SizedBox(width: 8),
                _buildChip(context, options[index]),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildChip(BuildContext context, String option) {
    final active = selected == option;
    final label = option[0].toUpperCase() + option.substring(1);
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ChoiceChip(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      labelPadding: const EdgeInsets.symmetric(horizontal: 6),
      label: Text(label),
      selected: active,
      showCheckmark: false,
      selectedColor: dark ? Colors.white : colors.primary,
      onSelected: (_) => onSelected(option),
      backgroundColor: Theme.of(context).colorScheme.onSurface
          .withValues(alpha: .14),
      side: BorderSide(
        color: active ? Colors.transparent : const Color(0x24ffffff),
        width: 0.8,
      ),
      shape: const StadiumBorder(),
      labelStyle: TextStyle(
        color: active
            ? (dark ? Colors.black : colors.onPrimary)
            : Theme.of(context).colorScheme.onSurface,
        fontWeight: active ? FontWeight.w700 : FontWeight.w500,
        fontSize: 13,
      ),
    );
  }
}
