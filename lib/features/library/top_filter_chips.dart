import 'package:material_ui/material_ui.dart';

import '../../design_system/liquid_glass.dart';

class TopFilterChips extends StatelessWidget {
  const TopFilterChips({
    super.key,
    required this.options,
    required this.onSelected,
  });

  final List<String> options;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: options.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) => ActionChip(
          label: Text(options[index]),
          onPressed: () => onSelected(options[index]),
          backgroundColor: const Color(0x331e283e),
          side: BorderSide.none,
          shape: const StadiumBorder(),
          labelStyle: const TextStyle(color: textColor, fontSize: 13),
        ),
      ),
    );
  }
}
