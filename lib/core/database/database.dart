import 'package:drift/drift.dart';

// Assuming Drift generation will create this file
part 'database.g.dart';

class Customers extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get phoneNumber => text()();
  RealColumn get currentBalance => real().withDefault(const Constant(0.0))();
  DateTimeColumn get lastUpdated =>
      dateTime().withDefault(currentDateAndTime)();
  BoolColumn get isExcluded => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class Transactions extends Table {
  TextColumn get id => text()();
  TextColumn get customerId => text().references(Customers, #id)();
  RealColumn get amount => real()();
  TextColumn get type => text()(); // 'GAVE' or 'GOT'
  DateTimeColumn get date => dateTime().withDefault(currentDateAndTime)();
  TextColumn get notes => text().nullable()();
  RealColumn get interestRate => real().nullable()();
  TextColumn get interestPeriod =>
      text().nullable()(); // 'DAILY', 'MONTHLY', 'YEARLY'
  TextColumn get interestType => text().nullable()(); // 'SIMPLE', 'COMPOUND'
  DateTimeColumn get lastInterestCalculatedDate => dateTime().nullable()();
  TextColumn get parentTransactionId =>
      text().nullable().references(Transactions, #id)();
  BoolColumn get isInterestEntry =>
      boolean().nullable().withDefault(const Constant(false))();
  BoolColumn get isRecurringParent =>
      boolean().withDefault(const Constant(false))(); // New column
  BoolColumn get isPaid => boolean().withDefault(
    const Constant(false),
  )(); // New column for version 5
  BoolColumn get isExcluded => boolean().withDefault(
    const Constant(false),
  )(); // New column for version 6
  /// Set when the user stops interest on a loan; null while it keeps accruing.
  DateTimeColumn get interestStoppedAt =>
      dateTime().nullable()(); // New column for version 8

  @override
  Set<Column> get primaryKey => {id};
}

class RecurringTransactions extends Table {
  TextColumn get id => text()();
  TextColumn get customerId => text().references(Customers, #id)();
  RealColumn get amount => real()();
  TextColumn get type => text()(); // 'GAVE' or 'GOT'
  TextColumn get frequency => text()(); // 'DAILY', 'MONTHLY', 'YEARLY'
  DateTimeColumn get startDate => dateTime()();
  TextColumn get note => text()();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get lastGeneratedDate => dateTime().nullable()();
  DateTimeColumn get stoppedAt => dateTime().nullable()();
  TextColumn get linkedTransactionId => text().nullable().references(
    Transactions,
    #id,
  )(); // New column: Links config to visual parent

  @override
  Set<Column> get primaryKey => {id};
}

/// Payment cards saved by the user (credit, debit, prepaid, other).
///
/// Named `SavedCards` / `SavedCard` so the generated data class does not clash
/// with Flutter's `Card` widget.
@DataClassName('SavedCard')
class SavedCards extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()(); // Nickname, e.g. "Everyday spends"
  TextColumn get issuer => text()(); // Bank / issuer
  TextColumn get cardType => text()(); // 'CREDIT', 'DEBIT', 'PREPAID', 'OTHER'
  TextColumn get network =>
      text()(); // 'visa', 'mastercard', 'rupay', 'amex', 'other'
  TextColumn get cardNumber => text()(); // Digits only, 13-19 characters
  TextColumn get expiry => text()(); // 'MM/YY'
  TextColumn get holderName => text()();
  TextColumn get colorTone =>
      text().withDefault(const Constant('indigo'))(); // Card face colour key
  BoolColumn get isDefault => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

@DriftDatabase(
  tables: [Customers, Transactions, RecurringTransactions, SavedCards],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  @override
  int get schemaVersion => 9;

  @override
  MigrationStrategy get migration {
    return MigrationStrategy(
      onCreate: (Migrator m) async {
        await m.createAll();
      },
      onUpgrade: (Migrator m, int from, int to) async {
        if (from < 2) {
          try {
            await m.addColumn(transactions, transactions.interestRate);
          } catch (_) {}
          try {
            await m.addColumn(transactions, transactions.interestPeriod);
          } catch (_) {}
          try {
            await m.addColumn(transactions, transactions.interestType);
          } catch (_) {}
          try {
            await m.addColumn(
              transactions,
              transactions.lastInterestCalculatedDate,
            );
          } catch (_) {}
          try {
            await m.addColumn(transactions, transactions.parentTransactionId);
          } catch (_) {}
          try {
            await m.addColumn(transactions, transactions.isInterestEntry);
          } catch (_) {}
        }
        if (from < 3) {
          try {
            await m.createTable(recurringTransactions);
          } catch (_) {}
        }
        if (from < 4) {
          try {
            await m.addColumn(transactions, transactions.isRecurringParent);
          } catch (_) {}
          try {
            await m.addColumn(
              recurringTransactions,
              recurringTransactions.linkedTransactionId,
            );
          } catch (_) {}
        }
        if (from < 5) {
          try {
            await m.addColumn(transactions, transactions.isPaid);
          } catch (_) {}
        }
        if (from < 6) {
          await m.addColumn(customers, customers.isExcluded);
          await m.addColumn(transactions, transactions.isExcluded);
        }
        if (from < 7) {
          await m.createTable(savedCards);
        }
        if (from < 8) {
          final columns = await customSelect(
            'PRAGMA table_info(transactions)',
          ).get();
          if (!columns.any(
            (c) => c.read<String>('name') == 'interest_stopped_at',
          )) {
            await m.addColumn(transactions, transactions.interestStoppedAt);
          }
        }
        if (from < 9) {
          final columns = await customSelect(
            'PRAGMA table_info(recurring_transactions)',
          ).get();
          if (!columns.any((c) => c.read<String>('name') == 'stopped_at')) {
            await m.addColumn(
              recurringTransactions,
              recurringTransactions.stoppedAt,
            );
          }
        }
      },
    );
  }

  // DAO-like methods
  Future<List<Customer>> getAllCustomers() => select(customers).get();
  Stream<List<Customer>> watchAllCustomers() => select(customers).watch();
  Future<int> insertCustomer(CustomersCompanion customer) =>
      into(customers).insert(customer);
  Future updateCustomer(Customer customer) =>
      update(customers).replace(customer);
  Future<void> deleteCustomer(Customer customer) async {
    await (delete(
      transactions,
    )..where((t) => t.customerId.equals(customer.id))).go();
    await (delete(
      recurringTransactions,
    )..where((t) => t.customerId.equals(customer.id))).go();
    await delete(customers).delete(customer);
  }

  Future<Customer?> getCustomerById(String id) {
    return (select(customers)..where((c) => c.id.equals(id))).getSingleOrNull();
  }

  Future<void> deleteAllData() async {
    await delete(recurringTransactions).go();
    await delete(transactions).go();
    await delete(customers).go();
    await delete(savedCards).go();
  }

  // ---- Saved cards ----

  Future<List<SavedCard>> getAllSavedCards() => select(savedCards).get();

  /// Default card first, then newest first.
  Stream<List<SavedCard>> watchAllSavedCards() {
    return (select(savedCards)..orderBy([
          (c) => OrderingTerm.desc(c.isDefault),
          (c) => OrderingTerm.desc(c.createdAt),
        ]))
        .watch();
  }

  /// Inserts or updates a card while keeping exactly one default card:
  /// the first card ever saved becomes the default, and marking a card as the
  /// default clears the flag on every other card.
  Future<void> saveCard(SavedCardsCompanion card) {
    return transaction(() async {
      final isFirstCard = (await select(savedCards).get()).isEmpty;
      final effective = isFirstCard
          ? card.copyWith(isDefault: const Value(true))
          : card;

      await into(savedCards).insertOnConflictUpdate(effective);
      if (effective.isDefault.present && effective.isDefault.value) {
        await (update(savedCards)
              ..where((c) => c.id.equals(card.id.value).not()))
            .write(const SavedCardsCompanion(isDefault: Value(false)));
      }
      await normalizeDefaultSavedCard();
    });
  }

  Future<void> setDefaultSavedCard(String id) {
    return transaction(() async {
      await update(
        savedCards,
      ).write(const SavedCardsCompanion(isDefault: Value(false)));
      await (update(savedCards)..where((c) => c.id.equals(id))).write(
        const SavedCardsCompanion(isDefault: Value(true)),
      );
    });
  }

  Future<void> deleteSavedCard(String id) {
    return transaction(() async {
      await (delete(savedCards)..where((c) => c.id.equals(id))).go();
      await normalizeDefaultSavedCard();
    });
  }

  /// Makes sure that, when any cards exist, exactly one of them is the default.
  Future<void> normalizeDefaultSavedCard() async {
    final cards = await (select(
      savedCards,
    )..orderBy([(c) => OrderingTerm.asc(c.createdAt)])).get();
    if (cards.isEmpty) return;
    final defaults = cards.where((c) => c.isDefault).toList();
    if (defaults.length == 1) return;
    // None marked (e.g. the default was deleted) -> promote the oldest card.
    // Several marked (e.g. merged backups) -> keep the first and clear the rest.
    final keep = defaults.isEmpty ? cards.first : defaults.first;
    await update(
      savedCards,
    ).write(const SavedCardsCompanion(isDefault: Value(false)));
    await (update(savedCards)..where((c) => c.id.equals(keep.id))).write(
      const SavedCardsCompanion(isDefault: Value(true)),
    );
  }

  Future<List<Transaction>> getAllTransactions() => select(transactions).get();
  Stream<List<Transaction>> watchAllTransactions() =>
      select(transactions).watch();

  /// Oldest first. Entries with the same timestamp (the entry form only keeps
  /// minutes) stay in the order they were saved.
  Future<List<Transaction>> getTransactionsForCustomer(String customerId) {
    return (select(transactions)
          ..where((t) => t.customerId.equals(customerId))
          ..orderBy([
            (t) => OrderingTerm.asc(t.date),
            (t) => OrderingTerm.asc(t.rowId),
          ]))
        .get();
  }

  Stream<List<Transaction>> watchTransactionsForCustomer(String customerId) {
    return (select(transactions)
          ..where((t) => t.customerId.equals(customerId))
          ..orderBy([
            (t) => OrderingTerm.desc(t.date),
            (t) => OrderingTerm.desc(t.rowId),
          ]))
        .watch();
  }

  Future<int> insertTransaction(TransactionsCompanion transaction) =>
      into(transactions).insert(transaction);

  Future updateTransaction(Transaction transaction) =>
      update(transactions).replace(transaction);

  Future<void> deleteTransaction(Transaction transaction) =>
      delete(transactions).delete(transaction);

  Future<double> deleteTransactionWithChildren(Transaction transaction) async {
    return this.transaction(() async {
      // 1. Find all interest entries for this parent
      final children = await (select(
        transactions,
      )..where((t) => t.parentTransactionId.equals(transaction.id))).get();

      double totalImpact = 0;

      // 2. Delete children and track their impact
      for (final child in children) {
        // Impact follows the parent's type (GAVE adds to balance, GOT subtracts)
        // So reverse impact: GAVE -> -amount, GOT -> +amount
        totalImpact += (child.type == 'GAVE' ? -child.amount : child.amount);
        await delete(transactions).delete(child);
      }

      // 3. Check if this is a recurring parent and delete the config if so
      final recurringConfig =
          await (select(recurringTransactions)
                ..where((t) => t.linkedTransactionId.equals(transaction.id)))
              .getSingleOrNull();

      if (recurringConfig != null) {
        await delete(recurringTransactions).delete(recurringConfig);
      }

      // 4. Delete parent and track its impact
      totalImpact += (transaction.type == 'GAVE'
          ? -transaction.amount
          : transaction.amount);
      await delete(transactions).delete(transaction);

      return totalImpact;
    });
  }

  Future<Transaction?> getTransactionById(String id) {
    return (select(
      transactions,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
  }

  Future<void> recalculateAllBalances() async {
    final allCustomers = await getAllCustomers();
    for (final customer in allCustomers) {
      final customerTransactions = await (select(
        transactions,
      )..where((t) => t.customerId.equals(customer.id))).get();

      double balance = 0;
      for (final tx in customerTransactions) {
        if (tx.isPaid || tx.isExcluded) continue;

        // GAVE: You gave money (Credit) -> Positive
        // GOT: You got money (Payment) -> Negative (reduces credit)
        if (tx.type == 'GAVE') {
          balance += tx.amount;
        } else {
          balance -= tx.amount;
        }
      }

      // Only update if balance has changed significantly
      if ((balance - customer.currentBalance).abs() > 0.01) {
        await updateCustomer(
          customer.copyWith(
            currentBalance: balance,
            lastUpdated: DateTime.now(),
          ),
        );
      }
    }
  }

  // Analytics methods for Reports & Insights
  Future<List<Transaction>> getTransactionsByDateRange(
    DateTime startDate,
    DateTime endDate,
  ) async {
    return (select(transactions)
          ..where((t) => t.date.isBetweenValues(startDate, endDate))
          ..orderBy([
            (t) => OrderingTerm.desc(t.date),
            (t) => OrderingTerm.desc(t.rowId),
          ]))
        .get();
  }

  Future<Map<String, dynamic>> getFinancialOverview(
    DateTime startDate,
    DateTime endDate,
  ) async {
    final txns = await getTransactionsByDateRange(startDate, endDate);
    final allCustomers = await getAllCustomers();
    final includedCustomerIds = allCustomers
        .where((customer) => !customer.isExcluded)
        .map((customer) => customer.id)
        .toSet();
    final includedTransactions = txns
        .where(
          (transaction) =>
              !transaction.isPaid &&
              !transaction.isExcluded &&
              includedCustomerIds.contains(transaction.customerId),
        )
        .toList();

    double totalGiven = 0;
    double totalReceived = 0;
    int gaveCount = 0;
    int gotCount = 0;

    for (final tx in includedTransactions) {
      if (tx.type == 'GAVE') {
        totalGiven += tx.amount;
        gaveCount++;
      } else {
        totalReceived += tx.amount;
        gotCount++;
      }
    }

    int activeCustomers = 0;
    double totalOutstanding = 0;
    final includedCustomers = allCustomers
        .where((customer) => !customer.isExcluded)
        .toList();
    for (final customer in includedCustomers) {
      if (customer.currentBalance.abs() > 0.01) {
        activeCustomers++;
      }
      totalOutstanding += customer.currentBalance;
    }

    return {
      'totalGiven': totalGiven,
      'totalReceived': totalReceived,
      'totalTransactions': includedTransactions.length,
      'gaveCount': gaveCount,
      'gotCount': gotCount,
      'activeCustomers': activeCustomers,
      'totalCustomers': includedCustomers.length,
      'totalOutstanding': totalOutstanding,
      'avgTransaction': includedTransactions.isEmpty
          ? 0.0
          : (totalGiven + totalReceived) / includedTransactions.length,
    };
  }

  Future<Map<DateTime, Map<String, double>>> getCashFlowData(
    DateTime startDate,
    DateTime endDate,
  ) async {
    final txns = await getTransactionsByDateRange(startDate, endDate);
    final excludedCustomerIds = (await getAllCustomers())
        .where((customer) => customer.isExcluded)
        .map((customer) => customer.id)
        .toSet();
    final Map<DateTime, Map<String, double>> dailyData = {};

    for (final tx in txns) {
      if (tx.isPaid ||
          tx.isExcluded ||
          excludedCustomerIds.contains(tx.customerId)) {
        continue;
      }
      final date = DateTime(tx.date.year, tx.date.month, tx.date.day);
      if (!dailyData.containsKey(date)) {
        dailyData[date] = {'given': 0.0, 'received': 0.0};
      }
      if (tx.type == 'GAVE') {
        dailyData[date]!['given'] = dailyData[date]!['given']! + tx.amount;
      } else {
        dailyData[date]!['received'] =
            dailyData[date]!['received']! + tx.amount;
      }
    }

    // Limit to last 30 data points for performance
    final sortedDates = dailyData.keys.toList()..sort();
    if (sortedDates.length > 30) {
      final limitedData = <DateTime, Map<String, double>>{};
      for (final date in sortedDates.skip(sortedDates.length - 30)) {
        limitedData[date] = dailyData[date]!;
      }
      return limitedData;
    }

    return dailyData;
  }

  Future<Map<String, dynamic>> getBalanceDistribution() async {
    final allCustomers = await getAllCustomers();
    int customersOweYou = 0;
    int youOweCustomers = 0;
    int settled = 0;
    double totalPositive = 0;
    double totalNegative = 0;

    for (final customer in allCustomers) {
      if (customer.isExcluded) continue;
      if (customer.currentBalance > 0.01) {
        customersOweYou++;
        totalPositive += customer.currentBalance;
      } else if (customer.currentBalance < -0.01) {
        youOweCustomers++;
        totalNegative += customer.currentBalance.abs();
      } else {
        settled++;
      }
    }

    return {
      'customersOweYou': customersOweYou,
      'youOweCustomers': youOweCustomers,
      'settled': settled,
      'totalPositive': totalPositive,
      'totalNegative': totalNegative,
    };
  }

  Future<List<Map<String, dynamic>>> getTopCustomers({
    required int limit,
    required bool
    isDebtors, // true for debtors (owe you), false for creditors (you owe)
  }) async {
    final allCustomers = await getAllCustomers();
    final filtered = allCustomers.where((c) {
      if (c.isExcluded) return false;
      if (isDebtors) {
        return c.currentBalance > 0.01;
      } else {
        return c.currentBalance < -0.01;
      }
    }).toList();

    filtered.sort(
      (a, b) => b.currentBalance.abs().compareTo(a.currentBalance.abs()),
    );

    return filtered
        .take(limit)
        .map(
          (c) => {
            'id': c.id,
            'name': c.name,
            'balance': c.currentBalance.abs(),
          },
        )
        .toList();
  }

  // Recurring Transaction DAOs
  Future<List<RecurringTransaction>> getAllActiveRecurringTransactions() {
    return (select(
      recurringTransactions,
    )..where((t) => t.isActive.equals(true))).get();
  }

  Future<List<RecurringTransaction>> getAllRecurringTransactions() =>
      select(recurringTransactions).get();

  Future<int> insertRecurringTransaction(
    RecurringTransactionsCompanion entry,
  ) => into(recurringTransactions).insert(entry);

  Future updateRecurringTransaction(RecurringTransaction entry) =>
      update(recurringTransactions).replace(entry);

  Future<void> deleteRecurringTransaction(RecurringTransaction entry) =>
      delete(recurringTransactions).delete(entry);
}
