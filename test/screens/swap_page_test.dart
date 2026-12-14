import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frankencoin_wallet/generated/i18n.dart';
import 'package:frankencoin_wallet/src/core/swap/swap_routes/dfx_route.dart';
import 'package:frankencoin_wallet/src/entities/crypto_currency.dart';
import 'package:frankencoin_wallet/src/entities/custom_erc20_token.dart';
import 'package:frankencoin_wallet/src/screens/send/widgets/confirmation_alert.dart';
import 'package:frankencoin_wallet/src/screens/swap/swap_page.dart';
import 'package:frankencoin_wallet/src/utils/format_fixed.dart';
import 'package:frankencoin_wallet/src/view_model/balance_view_model.dart';
import 'package:frankencoin_wallet/src/view_model/send_view_model.dart';
import 'package:frankencoin_wallet/src/view_model/swap_view_model.dart';
import 'package:frankencoin_wallet/src/widgets/successful_tx_dialog.dart';
import 'package:frankencoin_wallet/src/widgets/wallet_connect/bottom_sheet_message_display.dart';

import '../helpers/fake_wallet_environment.dart';

void main() {
  late SwapViewModel vm;
  late BalanceViewModel balanceVM;
  late FakeBottomSheetService bottomSheets;

  setUpAll(() => S.current = const S());

  setUp(() {
    final appStore = FakeAppStore(FakeNetwork(), wallet: FakeWallet());
    final balanceStore = FakeBalanceStore({});
    vm = SwapViewModel(
      appStore,
      SendViewModel(balanceStore, appStore),
      FakeSwapService(),
    );
    balanceVM = BalanceViewModel(balanceStore);
    bottomSheets = FakeBottomSheetService();
  });

  Future<void> pumpPage(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      // As in main.dart
      localizationsDelegates: const [
        S.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: S.delegate.supportedLocales,
      locale: const Locale('en', ''),
      home: SwapPage(balanceVM, vm, bottomSheets),
    ));
    await tester.pump();
  }

  Future<void> closePage(WidgetTester tester) async {
    // Disposing the page stops the fee timers
    await tester.pumpWidget(const SizedBox());
  }

  Finder amountField() => find.byType(CupertinoTextField).first;

  String receiveText(WidgetTester tester) => tester
      .widget<CupertinoTextField>(find.byType(CupertinoTextField).at(1))
      .controller!
      .text;

  bool swapEnabled(WidgetTester tester) =>
      tester
          .widget<CupertinoButton>(
              find.widgetWithText(CupertinoButton, S.current.send))
          .onPressed !=
      null;

  testWidgets('a typed amount is quoted and enables the swap', (tester) async {
    await pumpPage(tester);

    await tester.enterText(amountField(), '5');
    await tester.pump();
    await tester.pump();

    expect(vm.investAmount, zchfUnits('5'));
    expect(receiveText(tester), formatFixed(zchfUnits('5'), 18));
    expect(swapEnabled(tester), isTrue);

    await closePage(tester);
  });

  for (final text in ['-5', '5..', 'abc', '']) {
    testWidgets('"$text" typed after an amount disables the swap',
        (tester) async {
      await pumpPage(tester);
      await tester.enterText(amountField(), '5');
      await tester.pump();
      await tester.pump();

      await tester.enterText(amountField(), text);
      await tester.pump();
      await tester.pump();

      expect(vm.investAmount, BigInt.zero);
      expect(receiveText(tester), formatFixed(BigInt.zero, 18));
      expect(swapEnabled(tester), isFalse);

      await closePage(tester);
    });
  }

  testWidgets('asks for confirmation and declines', (tester) async {
    await pumpPage(tester);
    await tester.enterText(amountField(), '5');
    await tester.pump();

    // The swap button shows a spinner while the confirmation is open, so the
    // page never settles: pump fixed durations instead
    vm.state = AwaitingConfirmationExecutionState();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(ConfirmationAlert), findsOneWidget);
    await tester.tap(find.text(S.current.cancel));
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(ConfirmationAlert), findsNothing);
    expect(vm.state, isA<InitialExecutionState>());

    await closePage(tester);
  });

  testWidgets('swaps a typed amount after confirmation', (tester) async {
    await pumpPage(tester);
    await tester.enterText(amountField(), '5');
    await tester.pump();
    await tester.pump();

    await tester.tap(find.widgetWithText(CupertinoButton, S.current.send));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(ConfirmationAlert), findsOneWidget);

    await tester.tap(find.text(S.current.confirm));
    await tester.pump(const Duration(milliseconds: 500));

    final route = vm.swapService.getRoute(
        CustomErc20Token.fromCryptoCurrency(CryptoCurrency.zchf),
        CustomErc20Token.fromCryptoCurrency(CryptoCurrency.fps));
    expect((route as FakeSwapRoute).executedAmounts, [zchfUnits('5')]);
    expect(find.byType(SuccessfulTxDialog), findsOneWidget);
    expect(find.text(FakeSwapRoute.swapTxId), findsOneWidget);

    await tester.tap(find.text(S.current.confirm));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(SuccessfulTxDialog), findsNothing);

    await closePage(tester);
  });

  testWidgets('shows the transaction of a successful swap', (tester) async {
    await pumpPage(tester);

    vm.state = ExecutedSuccessfullyState(payload: '0xswap');
    await tester.pumpAndSettle();

    expect(find.byType(SuccessfulTxDialog), findsOneWidget);
    expect(find.text('0xswap'), findsOneWidget);

    await closePage(tester);
  });

  testWidgets('shows a failure', (tester) async {
    await pumpPage(tester);

    vm.state = FailureState('swap failed');
    await tester.pump();

    expect(bottomSheets.sheets.single, isA<BottomSheetMessageDisplayWidget>());
    expect(
        (bottomSheets.sheets.single as BottomSheetMessageDisplayWidget).message,
        'swap failed');

    await closePage(tester);
  });

  testWidgets('a provider failure without the external route is shown',
      (tester) async {
    await pumpPage(tester);

    vm.state = DFXFailureState('provider failed');
    await tester.pump();

    expect(bottomSheets.sheets.single, isA<BottomSheetMessageDisplayWidget>());

    await closePage(tester);
  });

  testWidgets('a provider failure on the external route opens the provider',
      (tester) async {
    final dfxSwapService = FakeDFXSwapService();
    await pumpPage(tester);
    await tester.enterText(amountField(), '5');
    await tester.pump();

    vm.swapRoute = DFX_SwapRoute(
      CustomErc20Token.fromCryptoCurrency(CryptoCurrency.zchf),
      CustomErc20Token.fromCryptoCurrency(CryptoCurrency.fps),
      dfxSwapService,
    );
    vm.state = DFXFailureState('provider failed');
    await tester.pump();

    expect(dfxSwapService.launchedAmounts, [zchfUnits('5')]);
    expect(bottomSheets.sheets, isEmpty);

    await closePage(tester);
  });

  testWidgets('a rebuild does not install the effects twice', (tester) async {
    await pumpPage(tester);
    await pumpPage(tester);

    vm.state = AwaitingConfirmationExecutionState();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(ConfirmationAlert), findsOneWidget);

    await closePage(tester);
  });
}
