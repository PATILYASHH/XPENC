import 'dart:math' as math;

import '../../core/money.dart';
import '../../data/database.dart';
import '../../data/tables.dart';

/// Interest on a goal with a rate — a fixed or recurring deposit, a savings
/// scheme. Everything here is an *estimate* for the goal page: the balance
/// only moves when interest is recorded (`AppDatabase.addGoalInterest`).
///
/// Each deposit earns from its own date at the goal's rate, so a recurring
/// deposit's later instalments earn less than its first, and a withdrawal
/// stops earning from the day it left. Interest already recorded (money in
/// on the goal) is kept apart from the deposits, so it's never counted
/// twice.

/// One movement of the goal's own money: positive in, negative out.
typedef GoalFlow = ({DateTime date, Money amount});

/// What a goal's history says about its interest — see [goalInterestSummary].
typedef GoalInterestSummary = ({
  /// What went in, less what came out — deposits only, no interest.
  Money principal,

  /// Interest the rate has earned on [principal] up to today.
  Money earnedSoFar,

  /// Interest already credited to the goal (money in on it).
  Money recorded,

  /// [earnedSoFar] not yet recorded — what "Record interest" suggests.
  Money unrecorded,

  /// The date the lock ends, while it's still ahead; null with no lock or
  /// once it's passed.
  DateTime? maturity,

  /// Deposits plus interest at [maturity], if nothing else goes in.
  Money? maturityValue,

  /// Interest lost by breaking the lock today at the penalty rate; null
  /// with no lock ahead or no penalty.
  Money? breakCost,
});

/// [GoalCompounding] reads as quarterly when none is set — what most bank
/// deposits use.
GoalCompounding effectiveCompounding(GoalCompounding? c) =>
    c ?? GoalCompounding.quarterly;

/// How much 1 grows to from [from] to [to] at [ratePct] a year.
double goalGrowth(
  double ratePct,
  GoalCompounding compounding,
  DateTime from,
  DateTime to,
) {
  final days = to.difference(from).inDays;
  if (days <= 0 || ratePct <= 0) return 1;
  final years = days / 365;
  final r = ratePct / 100;
  final perYear = switch (compounding) {
    GoalCompounding.monthly => 12,
    GoalCompounding.quarterly => 4,
    GoalCompounding.halfYearly => 2,
    GoalCompounding.yearly => 1,
    GoalCompounding.simple => 0,
  };
  if (perYear == 0) return 1 + r * years;
  return math.pow(1 + r / perYear, perYear * years).toDouble();
}

/// What [flows] are worth on [at], each having earned from its own date.
Money goalValueAt(
  List<GoalFlow> flows,
  double ratePct,
  GoalCompounding compounding,
  DateTime at,
) {
  var paise = 0.0;
  for (final f in flows) {
    paise += f.amount.paise * goalGrowth(ratePct, compounding, f.date, at);
  }
  return Money(paise.round());
}

/// The deposits and recorded interest in a goal's [transactions] (every
/// row naming the goal, either side). Transfers in and out, spending from
/// it and balance corrections are deposits; money in on it is interest.
({List<GoalFlow> flows, Money recorded}) goalFlows(
  int goalId,
  Iterable<TransactionRow> transactions,
) {
  final flows = <GoalFlow>[];
  var recorded = const Money.zero();
  for (final t in transactions) {
    if (t.type == TxType.income && t.accountId == goalId) {
      recorded += t.amount;
      continue;
    }
    final Money signed;
    if (t.type == TxType.transfer) {
      if (t.toAccountId == goalId) {
        signed = t.toAmount ?? t.amount;
      } else if (t.accountId == goalId) {
        signed = -t.amount;
      } else {
        continue;
      }
    } else if (t.accountId == goalId) {
      signed = t.type.addsToAccount ? t.amount : -t.amount;
    } else {
      continue;
    }
    flows.add((date: t.date, amount: signed));
  }
  return (flows: flows, recorded: recorded);
}

/// Sums up [detail]'s interest from the goal's [transactions] as of [now].
/// Null for a goal with no rate.
GoalInterestSummary? goalInterestSummary(
  GoalDetailRow detail,
  Iterable<TransactionRow> transactions, {
  DateTime? now,
}) {
  final rate = detail.interestRatePct;
  if (rate == null) return null;
  final today = now ?? DateTime.now();
  final compounding = effectiveCompounding(detail.compounding);
  final (:flows, :recorded) = goalFlows(detail.accountId, transactions);

  final principal = flows.fold(const Money.zero(), (s, f) => s + f.amount);
  var earned = goalValueAt(flows, rate, compounding, today) - principal;
  if (earned.isNegative) earned = const Money.zero();
  final unrecorded = earned.paise > recorded.paise
      ? earned - recorded
      : const Money.zero();

  final lock = detail.lockUntil;
  final maturity = lock != null && lock.isAfter(today) ? lock : null;
  final maturityValue = maturity == null
      ? null
      : goalValueAt(flows, rate, compounding, maturity);

  final penalty = detail.earlyPenaltyPct;
  Money? breakCost;
  if (maturity != null && penalty != null && penalty > 0) {
    final reduced = math.max(0.0, rate - penalty);
    final atPenalty = goalValueAt(flows, reduced, compounding, today);
    breakCost = goalValueAt(flows, rate, compounding, today) - atPenalty;
    if (breakCost.isNegative) breakCost = const Money.zero();
  }

  return (
    principal: principal,
    earnedSoFar: earned,
    recorded: recorded,
    unrecorded: unrecorded,
    maturity: maturity,
    maturityValue: maturityValue,
    breakCost: breakCost,
  );
}

/// "7.1% · quarterly" — the rate and how it compounds.
String compoundingLabel(GoalCompounding c) => switch (c) {
  GoalCompounding.monthly => 'monthly',
  GoalCompounding.quarterly => 'quarterly',
  GoalCompounding.halfYearly => 'half-yearly',
  GoalCompounding.yearly => 'yearly',
  GoalCompounding.simple => 'simple interest',
};

/// `7.1%` without a trailing `.0`.
String formatRatePct(double pct) {
  final s = pct.toStringAsFixed(2);
  return '${s.replaceFirst(RegExp(r'\.?0+$'), '')}%';
}
