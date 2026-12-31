import 'package:flutter/material.dart';

import '../../core/l10n/l10n.dart';
import '../../core/routing/app_router.dart';
import '../../core/widgets/app_surfaces.dart';
import '../../data/category_template_file.dart';
import '../../data/database.dart';

enum _Answer { add, switchTo }

/// A category template opened with XPENC — Apply in ExoStore, or the file
/// tapped in a file manager. Asks to switch to it there and then; nothing
/// changes until the user picks something.
///
/// Switching first keeps the categories in use as a template of their own
/// (`AppDatabase.switchToTemplateFile`), so Undo works now and switching
/// back works any time later.
///
/// [db] is asked for after the answer, not before: the question can wait
/// under the lock screen, and the duress PIN opens other data.
Future<void> openCategoryTemplate(
  BuildContext context,
  CategoryTemplateFile file, {
  required AppDatabase Function() db,
}) async {
  final answer = await showAppDialog<_Answer>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      key: const Key('category-template-opened'),
      scrollable: true,
      title: Text(tr('Switch to "{0}"?', [file.name])),
      content: Text(
        [
          ?file.description,
          plural(file.categoryCount, '1 category', '{0} categories'),
          tr(
            "Categories you have that aren't in it are archived, not deleted, "
            'and every transaction keeps its category. What you have now is '
            'saved as a template first, so you can switch back any time.',
          ),
        ].join('\n\n'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Tr('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(_Answer.add),
          child: const Tr('Just add it'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(_Answer.switchTo),
          child: const Tr('Switch'),
        ),
      ],
    ),
  );
  if (answer == null) return;

  final store = db();
  try {
    switch (answer) {
      case _Answer.add:
        await store.addTemplateFile(file);
        await _show(store, '/more/categories/templates');
        showAppSnackBar(
          tr('Added "{0}" — tap it to switch to it', [file.name]),
        );
      case _Answer.switchTo:
        final before = await store.switchToTemplateFile(
          file,
          keepAs: _templateName(tr('Before {0}', [file.name])),
        );
        await _show(store, '/more/categories');
        showAppSnackBar(
          tr('Switched to "{0}"', [file.name]),
          action: before == null
              ? null
              : SnackBarAction(
                  label: tr('Undo'),
                  onPressed: () => store.applyCategoryTemplate(before),
                ),
        );
    }
  } on ArgumentError catch (e) {
    showAppSnackBar(e.message?.toString() ?? tr("Couldn't switch."));
  }
}

/// Goes to where the change shows — except during the first-time setup,
/// which the user is in the middle of.
Future<void> _show(AppDatabase db, String location) async {
  if ((await db.getSettings()).onboarded) appRouter.go(location);
}

/// [name] cut to the 60 letters a template's name may have, never through
/// the middle of an emoji.
String _templateName(String name) {
  var letters = name.characters;
  while (letters.string.length > 60) {
    letters = letters.skipLast(1);
  }
  return letters.string.trimRight();
}
