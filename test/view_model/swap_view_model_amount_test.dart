import 'package:flutter_test/flutter_test.dart';
import 'package:frankencoin_wallet/src/entities/crypto_currency.dart';
import 'package:frankencoin_wallet/src/view_model/send_view_model.dart';
import 'package:frankencoin_wallet/src/view_model/swap_view_model.dart';

import '../helpers/fake_wallet_environment.dart';

void main() {
  late SwapViewModel vm;

  setUp(() {
    final appStore = FakeAppStore(FakeNetwork(), wallet: FakeWallet());
    vm = SwapViewModel(
      appStore,
      SendViewModel(FakeBalanceStore({}), appStore),
      FakeSwapService(),
    );
  });

  group('SwapViewModel.setInvestAmountFromText', () {
    test('a positive amount enables the swap', () async {
      vm.setInvestAmountFromText('5');

      expect(vm.investAmount, zchfUnits('5'));
      expect(vm.isReadyToCreate, isTrue);
      await settle();
      expect(vm.expectedReturn, zchfUnits('5'));
    });

    test('accepts a comma as decimal separator', () {
      vm.setInvestAmountFromText('1,5');

      expect(vm.investAmount, zchfUnits('15') ~/ BigInt.from(10));
    });

    for (final text in ['', '-5', '5..', 'abc', '0']) {
      test('"$text" after a valid amount disables the swap', () async {
        vm.setInvestAmountFromText('5');

        vm.setInvestAmountFromText(text);

        expect(vm.investAmount, BigInt.zero);
        expect(vm.isReadyToCreate, isFalse);
        await settle();
        // The estimate for 5 that was still pending is not shown
        expect(vm.expectedReturn, BigInt.zero);
        expect(vm.isLoadingEstimate, isFalse);
      });
    }

    test('the same amount again keeps the amount', () {
      vm.setInvestAmountFromText('5');
      vm.setInvestAmountFromText('5.0');

      expect(vm.investAmount, zchfUnits('5'));
    });
  });

  test('the swap starts with the zero amount of ZCHF', () {
    expect(vm.sendCurrency, CryptoCurrency.zchf);
    expect(vm.investAmount, BigInt.zero);
  });
}
