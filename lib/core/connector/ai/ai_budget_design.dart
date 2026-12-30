part of 'ai_requests.dart';

// `design_budget`: a whole budget in one suggestion — main categories,
// subcategories, limits — which is also saved as a category template.
// It builds on what's there: a category the user has is used, or moved into
// place with its history; nothing is renamed, archived or deleted.

/// What the design does with one category.
enum _DesignStep { keep, move, restore, create }

class _DesignNode {
  const _DesignNode({
    required this.item,
    required this.limit,
    required this.existing,
    required this.step,
    required this.children,
  });

  final TemplateCategory item;
  final Money? limit;

  /// The user's own category it uses; null when it's a new one.
  final CategoryRow? existing;
  final _DesignStep step;
  final List<_DesignNode> children;
}

/// The payload — `name`, `categories` (`{name, icon?, color?, limit?,
/// children?: [{name, icon?, limit?}]}`), and `amount`, the dates,
/// `alertLevels` and `note` as in [_BudgetDraft] — against [all], the user's
/// categories, archived ones included.
class _BudgetDesign {
  _BudgetDesign(Map<String, dynamic> p, Iterable<CategoryRow> all) {
    try {
      file = CategoryTemplateFile.decode(
        jsonEncode({
          'format': CategoryTemplateFile.format,
          'version': CategoryTemplateFile.version,
          'name': p['name'],
          'expense': p['categories'],
        }),
      );
    } on FormatException catch (e) {
      throw AiApplyException(e.message);
    }
    if (_optText(p['name'], 60) == null) {
      throw AiApplyException('name is missing');
    }
    if (file.categoryCount > 100) {
      throw AiApplyException('A design has at most 100 categories');
    }
    final mine = [
      for (final c in all)
        if (c.kind == CategoryKind.expense && c.modeId == null) c,
    ];
    final mains = {for (final m in file.expense) _key(m.name)};
    if (mains.length < file.expense.length) {
      throw AiApplyException('Two main categories have the same name');
    }
    // Live before archived, so an old copy never stands in for one in use.
    CategoryRow? find(bool Function(CategoryRow) where) =>
        mine.where((c) => !c.isArchived && where(c)).firstOrNull ??
        mine.where((c) => c.isArchived && where(c)).firstOrNull;

    final raw = p['categories'] as List;
    final placed = <String>{};
    _DesignNode node(
      TemplateCategory item,
      Object? limit,
      CategoryRow? existing,
      List<_DesignNode> children, {
      bool move = false,
    }) => _DesignNode(
      item: item,
      limit: limit == null ? null : _money(limit, 'limit'),
      existing: existing,
      step: existing == null
          ? _DesignStep.create
          : existing.isArchived
          ? _DesignStep.restore
          : move
          ? _DesignStep.move
          : _DesignStep.keep,
      children: children,
    );
    nodes = [
      for (final (i, m) in file.expense.indexed)
        () {
          final json = raw[i] as Map;
          final main = find(
            (c) => c.parentId == null && _key(c.name) == _key(m.name),
          );
          final names = {for (final c in m.children) _key(c.name)};
          if (names.length < m.children.length) {
            throw AiApplyException('${m.name} has a subcategory twice');
          }
          return node(m, json['limit'], main, [
            for (final (j, c) in m.children.indexed)
              () {
                final key = _key(c.name);
                final here = main == null
                    ? null
                    : find((x) => x.parentId == main.id && _key(x.name) == key);
                // A main category of that name moves in, unless the design
                // has it as a main one too, or an earlier one took it.
                final loose = here != null || mains.contains(key)
                    ? null
                    : mine
                          .where(
                            (x) =>
                                !x.isArchived &&
                                x.parentId == null &&
                                _key(x.name) == key,
                          )
                          .firstOrNull;
                final moves = loose != null && placed.add(key);
                if (moves &&
                    mine.any((x) => x.parentId == loose.id && !x.isArchived)) {
                  throw AiApplyException(
                    "${loose.name} has subcategories of its own, so it can't "
                    'go under ${m.name}',
                  );
                }
                return node(
                  c,
                  ((json['children'] as List)[j] as Map)['limit'],
                  here ?? (moves ? loose : null),
                  const [],
                  move: moves,
                );
              }(),
          ]);
        }(),
    ];
    for (final n in nodes) {
      if (n.limit != null && n.children.any((c) => c.limit != null)) {
        throw AiApplyException(
          'Give ${n.item.name} a limit, or its subcategories, not both',
        );
      }
    }
    if (!budgeted.any((n) => n.limit != null) && p['amount'] == null) {
      throw AiApplyException('A budget needs limits, or a total');
    }
  }

  static String _key(String name) => name.trim().toLowerCase();

  late final CategoryTemplateFile file;
  late final List<_DesignNode> nodes;

  /// What the budget lists: a main category, or its subcategories when the
  /// limits are on those.
  Iterable<_DesignNode> get budgeted => nodes.expand(
    (n) => n.children.any((c) => c.limit != null) ? n.children : [n],
  );
}

/// `add_categories`: a few new ones — `categories` (`{name, kind?, parentId?,
/// icon?, color?, limit?}`) — whose limits go in the budget `budgetId`, or in
/// Monthly without it.
class _NewCategories {
  _NewCategories(
    Map<String, dynamic> p,
    Iterable<CategoryRow> all,
    Iterable<MultiBudget> budgets,
  ) {
    final raw = p['categories'];
    if (raw is! List || raw.isEmpty || raw.length > 20) {
      throw AiApplyException('categories must be a list of 1 to 20');
    }
    final budgetId = _optInt(p['budgetId'], 'budgetId');
    budget = budgets.where((b) => b.budget.id == budgetId).firstOrNull;
    if (budgetId != null && budget == null) {
      throw AiApplyException("That budget isn't in XPENC any more");
    }
    final seen = <(int?, CategoryKind, String)>{};
    items = [
      for (final r in raw)
        () {
          if (r is! Map) throw AiApplyException('categories must be objects');
          final TemplateCategory item;
          try {
            // The template reader's checks on the name, icon and colour.
            item = CategoryTemplateFile.decode(
              jsonEncode({
                'format': CategoryTemplateFile.format,
                'version': CategoryTemplateFile.version,
                'expense': [
                  {'name': r['name'], 'icon': r['icon'], 'color': r['color']},
                ],
              }),
            ).expense.single;
          } on FormatException catch (e) {
            throw AiApplyException(e.message);
          }
          final kind = switch (r['kind']) {
            null || 'expense' => CategoryKind.expense,
            'income' => CategoryKind.income,
            _ => throw AiApplyException('kind must be expense or income'),
          };
          final parentId = _optInt(r['parentId'], 'parentId');
          final parent = all
              .where((c) => c.id == parentId && !c.isArchived)
              .firstOrNull;
          if (parentId != null &&
              (parent == null ||
                  parent.parentId != null ||
                  parent.modeId != null ||
                  parent.kind != kind)) {
            throw AiApplyException(
              "${item.name} can't go under that category",
            );
          }
          final key = _BudgetDesign._key(item.name);
          final same = all.where(
            (c) =>
                c.modeId == null &&
                c.kind == kind &&
                c.parentId == parentId &&
                _BudgetDesign._key(c.name) == key,
          );
          if (!seen.add((parentId, kind, key)) ||
              same.any((c) => !c.isArchived)) {
            throw AiApplyException('${item.name} is in XPENC already');
          }
          final limit = r['limit'] == null ? null : _money(r['limit'], 'limit');
          if (kind == CategoryKind.income && limit != null) {
            throw AiApplyException('Budgets only count money out');
          }
          if (budget != null && budget!.categoryIds.contains(parentId)) {
            throw AiApplyException(
              '${item.name} would already count in ${parent!.name} there',
            );
          }
          return (
            item: item,
            kind: kind,
            parent: parent,
            archived: same.firstOrNull,
            limit: limit,
          );
        }(),
    ];
  }

  late final MultiBudget? budget;
  late final List<
    ({
      TemplateCategory item,
      CategoryKind kind,
      CategoryRow? parent,
      CategoryRow? archived,
      Money? limit,
    })
  >
  items;
}

Future<Map<String, Object?>> _applyCategories(
  AppDatabase db,
  Map<String, dynamic> p,
) => db.transaction(() async {
  final plan = _NewCategories(
    p,
    await db.select(db.categories).get(),
    await db.watchMultiBudgets().first,
  );
  final ids = <int>[];
  final limits = <Map<String, Object?>>[];
  for (final n in plan.items) {
    final int id;
    if (n.archived case final old?) {
      id = old.id;
      await db.unarchiveCategory(id);
    } else {
      id = await db.addCategory(
        name: n.item.name,
        kind: n.kind,
        colorValue: n.item.colorValue,
        iconKey: n.item.iconKey,
        parentId: n.parent?.id,
      );
    }
    ids.add(id);
    if (n.kind != CategoryKind.expense) continue;
    if (plan.budget != null) {
      limits.add({'categoryId': id, 'limit': n.limit?.paise});
    } else if (n.limit != null) {
      await db.upsertBudget(categoryId: id, amount: n.limit!);
    }
  }
  final before = plan.budget;
  if (before != null && limits.isNotEmpty) {
    final draft = _BudgetDraft(
      {'categories': limits},
      before,
      await db.watchAllCategories().first,
    );
    final b = before.budget;
    await db.saveMultiBudget(
      id: b.id,
      name: b.name,
      amount: draft.amount,
      categoryIds: draft.categoryIds,
      limits: draft.limits,
      iconKey: b.iconKey,
      colorValue: b.colorValue,
      startDate: b.startDate,
      endDate: b.endDate,
      renewsMonthly: b.renewsMonthly,
      alertLevels: b.alertLevelsPct,
      note: b.note,
    );
  }
  return {'categoryIds': ids};
});

List<(String, String)> _categoryDetails(
  Map<String, dynamic> p,
  Iterable<CategoryRow> all,
  Iterable<MultiBudget> budgets,
  String Function(Object? raw) amount,
) {
  final _NewCategories d;
  try {
    d = _NewCategories(p, all, budgets);
  } on AiApplyException catch (e) {
    return [(tr('Category'), e.message)];
  }
  return [
    for (final n in d.items)
      (
        n.parent == null ? n.item.name : '${n.parent!.name} › ${n.item.name}',
        [
          n.archived == null
              ? tr('New category')
              : tr('Yours, back from the archive'),
          if (n.kind == CategoryKind.income) tr('Income'),
          if (n.limit != null) amount(n.limit!.paise),
        ].join(' · '),
      ),
    if (d.budget != null || d.items.any((n) => n.limit != null))
      (tr('Budget'), d.budget?.budget.name ?? tr('Monthly')),
  ];
}

Future<Map<String, Object?>> _applyDesign(
  AppDatabase db,
  Map<String, dynamic> p,
) => db.transaction(() async {
  final all = await db.select(db.categories).get();
  final design = _BudgetDesign(p, all);
  final ids = <_DesignNode, int>{};
  var made = 0;
  Future<int> place(_DesignNode n, int? parentId) async {
    final old = n.existing;
    if (old == null) {
      made++;
      return ids[n] = await db.addCategory(
        name: n.item.name,
        kind: CategoryKind.expense,
        colorValue: n.item.colorValue,
        iconKey: n.item.iconKey,
        parentId: parentId,
      );
    }
    if (n.step == _DesignStep.restore) {
      await (db.update(db.categories)..where((c) => c.id.equals(old.id))).write(
        const CategoriesCompanion(isArchived: Value(false)),
      );
    }
    if (n.step == _DesignStep.move) {
      await db.updateCategory(id: old.id, parentId: Value(parentId));
    }
    return ids[n] = old.id;
  }

  for (final n in design.nodes) {
    final main = await place(n, null);
    for (final c in n.children) {
      await place(c, main);
    }
  }
  final draft = _BudgetDraft(
    {
      ...p,
      'categories': [
        for (final n in design.budgeted)
          {'categoryId': ids[n], 'limit': n.limit?.paise},
      ],
    },
    null,
    await db.watchAllCategories().first,
  );
  final budgetId = await db.saveMultiBudget(
    name: draft.name,
    amount: draft.amount,
    categoryIds: draft.categoryIds,
    limits: draft.limits,
    iconKey: 'other',
    colorValue: _budgetColour,
    startDate: draft.startDate,
    endDate: draft.endDate,
    renewsMonthly: draft.renewsMonthly,
    alertLevels: draft.levels,
    note: draft.note,
  );
  // Switching to a template archives what isn't in it, so this one keeps
  // the money-in categories, which the design says nothing about.
  final income = [
    for (final c in await db.watchAllCategories().first)
      if (c.kind == CategoryKind.income) c,
  ];
  TemplateCategory asItem(CategoryRow c, [List<TemplateCategory>? children]) =>
      TemplateCategory(
        name: c.name,
        colorValue: c.colorValue,
        iconKey: c.iconKey,
        children: children ?? const [],
      );
  // As they look here: a category the user already had keeps its own icon.
  TemplateCategory look(_DesignNode n) => switch (n.existing) {
    final c? => asItem(c, [for (final s in n.children) look(s)]),
    null => TemplateCategory(
      name: n.item.name,
      colorValue: n.item.colorValue,
      iconKey: n.item.iconKey,
      children: [for (final s in n.children) look(s)],
    ),
  };
  final templateId = await db.importCategoryTemplate(
    CategoryTemplateFile(
      name: draft.name,
      income: [
        for (final c in income)
          if (c.parentId == null)
            asItem(c, [
              for (final s in income)
                if (s.parentId == c.id) asItem(s),
            ]),
      ],
      expense: [for (final n in design.nodes) look(n)],
    ),
  );
  return {
    'budgetId': budgetId,
    'templateId': templateId,
    'categoriesCreated': made,
  };
});

List<(String, String)> _designDetails(
  Map<String, dynamic> p,
  Iterable<CategoryRow> all,
  String Function(Object? raw) amount,
  String Function(Object? raw) day,
) {
  final _BudgetDesign d;
  try {
    d = _BudgetDesign(p, all);
  } on AiApplyException catch (e) {
    return [(tr('Budget'), e.message)];
  }
  String words(_DesignNode n) => [
    switch (n.step) {
      _DesignStep.create => tr('New category'),
      _DesignStep.keep => tr('You have it'),
      _DesignStep.move => tr('Yours, moved here with its history'),
      _DesignStep.restore => tr('Yours, back from the archive'),
    },
    if (n.limit != null) amount(n.limit!.paise),
  ].join(' · ');
  final sum = sumOfLimits([for (final n in d.budgeted) ?n.limit]);
  final renews = p['renewsMonthly'] == true;
  final dates = p['startDate'] == null
      ? null
      : '${day(p['startDate'])} – ${day(p['endDate'])}';
  return [
    (tr('Budget'), d.file.name),
    for (final n in d.nodes) ...[
      (n.item.name, words(n)),
      for (final c in n.children) ('› ${c.item.name}', words(c)),
    ],
    (tr('Total limit'), amount(p['amount'] ?? sum.paise)),
    (
      tr('Time period'),
      dates == null
          ? tr('Every month')
          : renews
          ? '${tr('Every month')}, $dates'
          : dates,
    ),
    (tr('Template'), tr('Saved too, under Categories › Templates')),
    if (_optText(p['note'], 200) case final note?) (tr('Note'), note),
  ];
}
