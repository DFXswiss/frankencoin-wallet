import 'dart:async';
import 'dart:developer';

import 'package:erc20/erc20.dart';
import 'package:frankencoin_wallet/generated/i18n.dart';
import 'package:frankencoin_wallet/src/core/open_crypto_pay/models.dart';
import 'package:frankencoin_wallet/src/core/open_crypto_pay/open_crypto_pay_fee.dart';
import 'package:frankencoin_wallet/src/core/open_crypto_pay/open_crypto_pay_service.dart';
import 'package:frankencoin_wallet/src/entities/crypto_currency.dart';
import 'package:frankencoin_wallet/src/stores/app_store.dart';
import 'package:frankencoin_wallet/src/stores/balance_store.dart';
import 'package:frankencoin_wallet/src/utils/ensure_positive_amount.dart';
import 'package:frankencoin_wallet/src/view_model/send_view_model.dart';
import 'package:frankencoin_wallet/src/wallet/create_transaction.dart';
import 'package:frankencoin_wallet/src/wallet/erc20_extension.dart';
import 'package:frankencoin_wallet/src/wallet/is_evm_address.dart';
import 'package:mobx/mobx.dart';
import 'package:web3dart/web3dart.dart';

part 'send_open_crypto_pay_view_model.g.dart';

class SendOpenCryptoPayViewModel = SendOpenCryptoPayViewModelBase
    with _$SendOpenCryptoPayViewModel;

abstract class SendOpenCryptoPayViewModelBase with Store {
  final AppStore appStore;
  final BalanceStore balanceStore;
  final OpenCryptoPayService openCryptoPayService;
  final OpenCryptoPayRequest request;

  SendOpenCryptoPayViewModelBase(
      this.appStore, this.openCryptoPayService, this.balanceStore,
      {required this.request}) {
    reaction((_) => spendCurrency, (_) {
      _resetFee();
      _refreshFee();
    });
  }

  @observable
  BigInt cryptoAmount = BigInt.zero;

  /// Current gas price (in wei) reported by the node of [spendCurrency].
  @observable
  BigInt? _networkGasPrice;

  /// Gas limit for the ERC-20 transfer of [cryptoAmount] in [spendCurrency].
  @observable
  int _gasLimit = 0;

  @observable
  int timeLeft = 0;

  @observable
  CryptoCurrency spendCurrency = CryptoCurrency.zchf;

  @observable
  ExecutionState state = InitialExecutionState();

  /// Gas price (in wei) that is signed for this payment: the node's current
  /// gas price, raised to the payee's minimum if that is within
  /// [maxPayeeMinFeeMultiplier] times the node's price. `null` while the node's
  /// price is unknown or if the payee's minimum exceeds the bound.
  @computed
  BigInt? get gasPrice {
    final networkGasPrice = _networkGasPrice;
    if (networkGasPrice == null) return null;
    return boundedOpenCryptoPayGasPrice(
      networkGasPrice: networkGasPrice,
      payeeMinFee: request.gasFees[spendCurrency.blockchain],
    );
  }

  /// Whether the payee asks for a gas price above the accepted bound.
  @computed
  bool get isFeeTooHigh => _networkGasPrice != null && gasPrice == null;

  /// Network fee (in wei of the native asset) shown to the user, computed from
  /// the same [gasPrice] and gas limit that are signed.
  @computed
  BigInt get networkFee => (gasPrice ?? BigInt.zero) * BigInt.from(_gasLimit);

  /// Network fee (in wei) of the signed transaction awaiting confirmation.
  @observable
  BigInt? signedNetworkFee;

  /// Receive address of the signed transaction awaiting confirmation.
  @observable
  String? signedReceiveAddress;

  @action
  bool needsRefill() {
    // A non-positive amount is never paid, so no currency is selected and no
    // top-up is started for it; createTransaction rejects it
    if (!isPositiveAmount(cryptoAmount)) return true;

    for (final zchf in [
      CryptoCurrency.polZCHF,
      CryptoCurrency.baseZCHF,
      CryptoCurrency.opZCHF,
      CryptoCurrency.arbZCHF,
      CryptoCurrency.zchf,
    ]) {
      if (balanceStore.getBalance(zchf) >= cryptoAmount) {
        log('Choose ${zchf.blockchain.name} for Open CryptoPay');
        spendCurrency = zchf;
        return true;
      }
    }
    return false;
  }

  BigInt refillAmount() {
    var amount = cryptoAmount;
    for (final zchf in [
      CryptoCurrency.polZCHF,
      CryptoCurrency.baseZCHF,
      CryptoCurrency.opZCHF,
      CryptoCurrency.arbZCHF,
      CryptoCurrency.zchf,
    ]) {
      final refillAmount = cryptoAmount - balanceStore.getBalance(zchf);
      if (refillAmount < amount) amount = refillAmount;
    }
    return amount;
  }

  @action
  Future<void> updateGasPrice() async {
    final currency = spendCurrency;
    final networkGasPrice = await _fetchNetworkGasPrice(currency);
    if (currency == spendCurrency && state is! IsExecutingState) {
      _networkGasPrice = networkGasPrice;
    }
  }

  /// Estimates the gas limit of the ERC-20 transfer. Before the payee's
  /// receive address is known, the transfer to the own address is estimated.
  @action
  Future<void> estimateGas() async {
    final currency = spendCurrency;
    final gasLimit = await _estimateTransferGas(currency);
    if (currency == spendCurrency && state is! IsExecutingState) {
      _gasLimit = gasLimit;
    }
  }

  Future<BigInt> _fetchNetworkGasPrice(CryptoCurrency currency) async =>
      (await appStore.getClient(currency.chainId).getGasPrice()).getInWei;

  Future<int> _estimateTransferGas(CryptoCurrency currency,
      [String? receiveAddress]) async {
    final sender = appStore.wallet!.currentAccount.primaryAddress.address;
    final recipient = receiveAddress != null
        ? EthereumAddress.fromHex(receiveAddress)
        : sender;
    final client = appStore.getClient(currency.chainId);
    final contract = EthereumAddress.fromHex(currency.address);
    final erc20 =
        ERC20(client: client, address: contract, chainId: currency.chainId);
    final gasLimit = await client.estimateGas(
      sender: sender,
      to: contract,
      data: erc20.transferCallData(recipient, cryptoAmount),
    );
    return gasLimit.toInt();
  }

  @action
  void _resetFee() {
    _networkGasPrice = null;
    _gasLimit = 0;
  }

  @action
  void _setFee(BigInt networkGasPrice, int gasLimit) {
    _networkGasPrice = networkGasPrice;
    _gasLimit = gasLimit;
  }

  Future<void> _refreshFee() async {
    // Keep the fee of a payment that is being signed or confirmed unchanged.
    if (state is IsExecutingState) return;
    try {
      await updateGasPrice();
      await estimateGas();
    } catch (e) {
      log('Failed to update the network fee: $e');
    }
  }

  @action
  void updateTimeLeft() {
    if (timeLeft <= 0) return _updateTimeLeftTimer?.cancel();
    timeLeft -= 1;
  }

  Timer? _updateFeeTimer;
  Timer? _updateTimeLeftTimer;

  Future<void> syncFee() async {
    await _refreshFee();

    _updateFeeTimer = Timer.periodic(
        const Duration(seconds: 10), (timer) async => await _refreshFee());
  }

  void startTimeLeft() {
    _updateTimeLeftTimer =
        Timer.periodic(const Duration(seconds: 1), (timer) => updateTimeLeft());
  }

  void stopTimers() {
    _updateFeeTimer?.cancel();
    _updateTimeLeftTimer?.cancel();
  }

  void cancelRequest() {
    openCryptoPayService.cancelOpenCryptoPayRequest(request);
    stopTimers();
  }

  String? _signedTransaction;
  CryptoCurrency? _signedCurrency;

  /// Currency of the signed transaction awaiting confirmation.
  CryptoCurrency? get signedCurrency => _signedCurrency;

  /// Signs the payment and waits for the user's confirmation. Nothing is sent
  /// to the payee before [commitTransaction] is called.
  @action
  Future<void> createTransaction() async {
    if (!isPositiveAmount(cryptoAmount)) {
      state = FailureState(NonPositiveAmountException(cryptoAmount).toString());
      return;
    }

    final currency = spendCurrency;
    assert([
      CryptoCurrency.zchf,
      CryptoCurrency.polZCHF,
      CryptoCurrency.baseZCHF,
      CryptoCurrency.opZCHF,
      CryptoCurrency.arbZCHF
    ].contains(currency));

    final client = appStore.getClient(currency.chainId);

    _discardSignedTransaction();
    state = CreatingExecutionState();

    try {
      final address = await openCryptoPayService.getOpenCryptoPayAddress(
          request.quote, request.callbackUrl, currency);

      log(address);

      if (!address.isEthereumAddress) {
        state = FailureState(S.current.invalid_receive_address);
        return;
      }

      if (balanceStore.getBalance(currency) < cryptoAmount) {
        state = FailureState(S.current.not_enough_token(
            currency.name,
            balanceStore.getBalance(currency).toString(),
            cryptoAmount.toString()));
        return;
      }

      final networkGasPrice = await _fetchNetworkGasPrice(currency);
      final gasPrice = boundedOpenCryptoPayGasPrice(
        networkGasPrice: networkGasPrice,
        payeeMinFee: request.gasFees[currency.blockchain],
      );
      if (gasPrice == null) {
        if (currency == spendCurrency) _setFee(networkGasPrice, _gasLimit);
        state = FailureState(S.current.open_crypto_pay_fee_too_high);
        return;
      }

      final gasLimit = await _estimateTransferGas(currency, address);

      if (currency != spendCurrency) {
        // The blockchain was changed while the payment was being prepared.
        state = InitialExecutionState();
        _refreshFee();
        return;
      }

      // The fee shown on the page and in the confirmation is computed from
      // exactly the gas price and gas limit that are signed below.
      _setFee(networkGasPrice, gasLimit);

      _signedTransaction = await prepareERC20Transaction(
        client,
        currentAccount: appStore.wallet!.currentAccount.primaryAddress,
        receiveAddress: address,
        amount: cryptoAmount,
        contractAddress: currency.address,
        chainId: currency.chainId,
        gasPrice: gasPrice,
        maxGas: gasLimit,
      );

      if (currency != spendCurrency) {
        // The blockchain was changed while the payment was being signed.
        _discardSignedTransaction();
        state = InitialExecutionState();
        _refreshFee();
        return;
      }

      _signedCurrency = currency;
      signedNetworkFee = gasPrice * BigInt.from(gasLimit);
      signedReceiveAddress = address;
      state = AwaitingConfirmationExecutionState();
    } catch (e) {
      _discardSignedTransaction();
      state = FailureState(e.toString());
    }
  }

  /// Discards the signed transaction after the user declined it.
  @action
  void declineTransaction() {
    _discardSignedTransaction();
    state = InitialExecutionState();
  }

  void _discardSignedTransaction() {
    _signedTransaction = null;
    _signedCurrency = null;
    signedNetworkFee = null;
    signedReceiveAddress = null;
  }

  /// Sends the signed transaction to the payee. Only valid after the user
  /// confirmed the payment created by [createTransaction].
  @action
  Future<void> commitTransaction(OpenCryptoPayRequest request) async {
    final signedTransaction = _signedTransaction;
    final currency = _signedCurrency;
    if (signedTransaction == null ||
        currency == null ||
        state is! AwaitingConfirmationExecutionState) {
      throw Exception("No pending transaction");
    }
    _discardSignedTransaction();
    state = CommittingExecutionState();
    try {
      final txId = await openCryptoPayService.commitOpenCryptoPayRequest(
        signedTransaction,
        callbackUrl: request.callbackUrl,
        blockchain: currency.blockchain.name,
        quote: request.quote,
        asset: currency.symbol,
      );
      state = ExecutedSuccessfullyState(payload: txId);
    } catch (e) {
      log("Failed ${e.toString()}");
      state = FailureState(e.toString());
    }
  }
}
