import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatabook/core/providers/language_provider.dart';
import 'package:khatabook/core/ui/popups.dart';
import 'package:khatabook/features/ledger/entry_form.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Opens what [show] puts up, on a phone-sized screen.
Future<void> open(
  WidgetTester tester,
  void Function(BuildContext context) show,
) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(390, 780);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ChangeNotifierProvider(
      create: (_) => LanguageProvider(),
      child: MaterialApp(
        home: Builder(
          builder: (context) =>
              TextButton(onPressed: () => show(context), child: Text('open')),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

Finder key(String name) => find.byKey(ValueKey(name));

void main() {
  testWidgets('the entry form asks for what is missing, then saves', (
    tester,
  ) async {
    EntryDraft? saved;
    await open(
      tester,
      (context) => showLedgerSheet<void>(
        context,
        (_) => EntryForm(
          type: 'GAVE',
          onSave: (draft) async {
            saved = draft;
            return true;
          },
        ),
        framed: true,
      ),
    );

    await tester.tap(key('entry-save'));
    await tester.pump();
    expect(find.text('Enter an amount'), findsOneWidget);

    await tester.enterText(key('entry-amount'), '500');
    await tester.tap(key('entry-interest'));
    await tester.pumpAndSettle();
    await tester.tap(key('entry-save'));
    await tester.pump();
    expect(find.text('Enter the interest rate'), findsOneWidget);
    expect(saved, isNull);

    await tester.enterText(key('entry-rate'), '2');
    await tester.tap(key('entry-save'));
    await tester.pumpAndSettle();
    expect(saved!.amount, 500);
    expect(saved!.rate, 2);
    expect(saved!.period, 'MONTHLY');
    expect(key('entry-save'), findsNothing);
  });

  testWidgets('interest and recurring cannot both be on', (tester) async {
    EntryDraft? saved;
    await open(
      tester,
      (context) => showLedgerSheet<void>(
        context,
        (_) => EntryForm(
          type: 'GOT',
          onSave: (draft) async {
            saved = draft;
            return true;
          },
        ),
        framed: true,
      ),
    );
    await tester.enterText(key('entry-amount'), '100');
    await tester.tap(key('entry-interest'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(key('entry-recurring'));
    await tester.tap(key('entry-recurring'));
    await tester.pumpAndSettle();
    expect(key('entry-rate'), findsNothing);
    expect(key('entry-exclude'), findsNothing);

    await tester.tap(key('entry-save'));
    await tester.pumpAndSettle();
    expect(saved!.recurring, isTrue);
    expect(saved!.interest, isFalse);
  });

  testWidgets('the calendar and time wheels answer what was chosen', (
    tester,
  ) async {
    DateTime? date;
    TimeOfDay? time;
    await open(tester, (context) async {
      date = await pickDate(context, initial: DateTime(2026, 12, 24));
      if (!context.mounted) return;
      time = await pickTime(
        context,
        initial: const TimeOfDay(hour: 15, minute: 28),
      );
    });

    await tester.tap(key('day-10'));
    await tester.tap(key('date-done'));
    await tester.pumpAndSettle();
    await tester.tap(key('time-done'));
    await tester.pumpAndSettle();

    expect(date, DateTime(2026, 12, 10));
    expect(time, const TimeOfDay(hour: 15, minute: 28));
  });

  testWidgets('a question answers the button tapped', (tester) async {
    bool? answer;
    await open(tester, (context) async {
      answer = await askSheet<bool>(
        context,
        title: 'Delete this entry?',
        text: 'This cannot be undone.',
        choices: const [
          (value: true, label: 'Delete', style: AskStyle.danger),
          (value: null, label: 'Cancel', style: AskStyle.plain),
        ],
      );
    });
    await tester.tap(key('ask-true'));
    await tester.pumpAndSettle();
    expect(answer, isTrue);
  });

  testWidgets('a message shows over an open sheet, then goes', (tester) async {
    await open(
      tester,
      (context) => showLedgerSheet<void>(
        context,
        (sheet) => TextButton(
          onPressed: () => showToast(sheet, 'Could not save', ToastKind.error),
          child: const Text('fail'),
        ),
      ),
    );
    await tester.tap(find.text('fail'));
    await tester.pumpAndSettle();
    expect(find.text('Could not save').hitTestable(), findsNothing);
    expect(find.text('Could not save'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text('Could not save'), findsNothing);
  });

  testWidgets('an impossible keyboard height does not break a sheet', (
    tester,
  ) async {
    await open(
      tester,
      (context) => showLedgerSheet<void>(
        context,
        (_) => const PopScaffold(title: 'Sheet', children: [Text('body')]),
        framed: true,
      ),
    );
    tester.view.viewInsets = const FakeViewPadding(bottom: 200000);
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('Sheet'), findsOneWidget);
  });
}
