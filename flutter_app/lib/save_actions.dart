import 'package:flutter/material.dart';
import 'language.dart';

class SaveActions extends StatelessWidget {
  const SaveActions(
      {super.key,
      required this.label,
      this.onSaveAll,
      this.onList,
      this.onMerge,
      this.onSave});

  final Widget label;
  final VoidCallback? onSaveAll, onList, onMerge, onSave;

  @override
  Widget build(BuildContext context) {
    final saveAllButton = OutlinedButton.icon(
      onPressed: onSaveAll,
      icon: const Icon(Icons.library_add_check_outlined, size: 18),
      label: Text(individualLabel),
    );
    final listButton = OutlinedButton.icon(
      onPressed: onList,
      icon: const Icon(Icons.view_list_outlined, size: 18),
      label: Text(tr('区間の一覧…', 'Clip List…')),
    );
    final mergeButton = OutlinedButton.icon(
      onPressed: onMerge,
      icon: const Icon(Icons.merge_outlined, size: 18),
      label: Text(mergeLabel),
    );
    final saveButton = FilledButton.icon(
      onPressed: onSave,
      icon: const Icon(Icons.save_alt, size: 18),
      label: Text(tr('この区間を保存', 'Save This Clip')),
    );

    return ColoredBox(
        color: Colors.white,
        child: SafeArea(
            top: false,
            child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: LayoutBuilder(builder: (context, box) {
                  final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
                  final width = box.maxWidth;
                  final compact = width < 520 * scale;
                  final buttons = [
                    listButton,
                    saveButton,
                    saveAllButton,
                    mergeButton
                  ];
                  return Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      alignment: WrapAlignment.end,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SizedBox(
                            width: width > 1060 * scale
                                ? width - 900 * scale
                                : width,
                            child: label),
                        for (var i = 0; i < buttons.length; i++)
                          SizedBox(
                              width: compact
                                  ? (i >= 2 || width < 340 * scale
                                      ? width
                                      : (width - 8) / 2)
                                  : null,
                              child: buttons[i]),
                      ]);
                }))));
  }
}
