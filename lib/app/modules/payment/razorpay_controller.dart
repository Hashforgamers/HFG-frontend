import 'package:hash/app/modules/payment/razorpay_branding.dart';
import 'dart:async';
import 'package:hash/core/utils/app_snackbar.dart';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hash/app/modules/arena/views/payment_success.dart';
import 'package:hash/core/repositories/model/capture_payment_model.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';
import 'package:hash/core/network/api_endpoints.dart';
import 'package:hash/core/network/confirm_with_retry.dart';
import 'package:hash/core/repositories/remote/remote_repo_interface.dart';
import 'package:hash/core/service/segment_sdk_service.dart';
import 'package:hash/core/service/fb_events_service.dart';
import 'package:hash/core/service/analytics_service.dart';
import 'package:hash/core/service_locator.dart';
import 'package:hash/app/modules/arena/controllers/booking_controller.dart';
import 'package:hash/core/repositories/model/purchase_pass_model.dart';
import 'package:hash/core/repositories/model/booking_model.dart';
import 'package:hash/core/repositories/model/extra_services_model.dart';
import 'package:hash/app/data/services/user_controller.dart';
import 'package:hash/app/modules/wallet/controllers/wallet_controller.dart';
import 'package:hash/core/utils/haptics.dart';
import 'package:intl/intl.dart';
import 'package:hash/features/mini_games/html_games/super_over_analytics.dart';

enum PaymentType { slotBooking, passPurchase }

class RazorpayController extends GetxController {
  Razorpay? _razorpay;
  final _remoteRepo = locator<RemoteRepoInterface>();
  final segmentService = locator<SegmentSdkService>();
  final fbEventsService = locator<FbEventsService>();
  final AnalyticsService _analytics = locator<AnalyticsService>();
  final userController = Get.find<UserController>();

  RxList<int> bookingIdList = <int>[].obs;

  /// The slot each held booking belongs to, from the create reply. A squad
  /// gets one booking per slot, so the two cannot be paired by position.
  Map<int, int> bookingSlotIds = {};

  /// Runs once after a gateway booking is confirmed.
  Future<void> Function(List<int> bookingIds)? onBookingConfirmed;
  RxList<Map<String, dynamic>> cartItemsList =
      <Map<String, dynamic>>[].obs; // Add this line to store cart items
  RxString voucherCode = ''.obs;
  RxString bookingDate = ''.obs;
  RxBool isPaymentInProgress = false.obs;
  RxString paymentStatus = ''.obs;
  PaymentType? _currentPaymentType;
  double? _checkoutAmount;
  String? _passIdForPurchase;

  // Context surfaced on the success screen after a gateway booking. Set by the
  // summary screen via [setSuccessContext] before checkout opens, so the
  // confirmation shows the real amount, slot time and email instead of blanks.
  double successAmount = 0;
  String successTimeText = '';
  String successEmail = '';
  String successCafeName = '';
  String successConsoleText = '';

  double _pendingWalletContribution = 0;
  String? _pendingWalletDebitReferenceId;
  String? _pendingWalletRefundReferenceId;

  @override
  void onInit() {
    super.onInit();
    _initializeRazorpayIfNeeded();
  }

  @override
  void onClose() {
    _razorpay?.clear();
    _razorpay = null;
    super.onClose();
  }

  void _initializeRazorpayIfNeeded() {
    if (_razorpay != null) return;
    _razorpay = Razorpay()
      ..on(Razorpay.EVENT_PAYMENT_SUCCESS, _handlePaymentSuccess)
      ..on(Razorpay.EVENT_PAYMENT_ERROR, _handlePaymentError)
      ..on(Razorpay.EVENT_EXTERNAL_WALLET, _handleExternalWallet);
  }

  void setPassIdForPurchase(String passId) {
    final normalized = passId.trim();
    _passIdForPurchase = normalized.isEmpty ? null : normalized;
  }

  /// Details shown on the success screen after a successful gateway booking.
  void setSuccessContext({
    required double amount,
    required String timeText,
    required String email,
    String cafeName = '',
    String consoleText = '',
  }) {
    successAmount = amount;
    successTimeText = timeText;
    successEmail = email;
    successCafeName = cafeName;
    successConsoleText = consoleText;
  }

  /// A currency string for the success screen, or empty when unknown.
  String get _successTotalText {
    if (successAmount <= 0) return '';
    return successAmount % 1 == 0
        ? successAmount.toStringAsFixed(0)
        : successAmount.toStringAsFixed(2);
  }

  void configureWalletSplit({
    required double walletAmount,
    required String debitReferenceId,
    String? refundReferenceId,
  }) {
    final normalizedRefundReference = refundReferenceId?.trim();
    _pendingWalletContribution = walletAmount > 0 ? walletAmount : 0;
    _pendingWalletDebitReferenceId = debitReferenceId.trim().isEmpty
        ? null
        : debitReferenceId.trim();
    _pendingWalletRefundReferenceId =
        normalizedRefundReference == null || normalizedRefundReference.isEmpty
        ? null
        : normalizedRefundReference;
  }

  Future<void> refundPendingWalletContribution() async {
    if (_pendingWalletContribution <= 0) return;
    if (!Get.isRegistered<WalletController>()) {
      _clearWalletSplit();
      return;
    }

    final walletController = Get.find<WalletController>();
    final refundReferenceId =
        _pendingWalletRefundReferenceId ??
        'wallet_refund_${_pendingWalletDebitReferenceId ?? DateTime.now().millisecondsSinceEpoch}';

    final refunded = await walletController.refundBookingAmount(
      amount: _pendingWalletContribution,
      referenceId: refundReferenceId,
    );

    if (!refunded) {
      AppSnackbar.show(
        'Wallet refund pending',
        'We could not auto-refund your wallet contribution. Please contact support if the balance does not update shortly.',
        snackPosition: SnackPosition.BOTTOM,
      );
    }

    _clearWalletSplit();
  }

  Future<void> cancelPendingBookingPayment() async {
    if (_currentPaymentType == PaymentType.slotBooking) {
      await _releasePendingBookings();
    }
    await refundPendingWalletContribution();
    _reset();
  }

  // ─────────────────────────── Checkout ───────────────────────────
  void openCheckout({
    required String orderId,
    required String name,
    required String description,
    required double amount, // in ₹
    required String contact,
    required String email,
    PaymentType paymentType =
        PaymentType.slotBooking, // Default to slot booking
  }) {
    _initializeRazorpayIfNeeded();
    final normalizedContact = _normalizePhone(contact);
    final normalizedEmail = email.trim();
    final prefill = <String, dynamic>{};
    if (normalizedContact.isNotEmpty) {
      prefill['contact'] = normalizedContact;
    }
    if (normalizedEmail.isNotEmpty) {
      prefill['email'] = normalizedEmail;
    }
    if (name.trim().isNotEmpty) prefill['name'] = name.trim();

    final options = {
      'key': ApiEndpoints.razorpayKeyWallet,
      'amount': (amount * 100).toInt(),
      'currency': 'INR',
      'name': razorpayMerchantName,
      'description': description,
      'order_id': orderId,
      if (prefill.isNotEmpty) 'prefill': prefill,
      'theme': razorpayTheme,
      'retry': {'enabled': true, 'max_count': 2},
    };

    try {
      isPaymentInProgress(true); // ★ start spinner sooner
      paymentStatus.value = 'Opening payment gateway…';
      _currentPaymentType = paymentType; // Store the payment type
      _checkoutAmount = amount;
      Haptics.cta();

      // Track payment initiated event
      segmentService.onPaymentInitiated(
        bookingId: orderId,
        amount: amount,
        paymentMethodSelected: 'razorpay',
      );
      fbEventsService.onPaymentInitiated(
        bookingId: orderId,
        amount: amount,
        paymentMethodSelected: 'razorpay',
      );
      unawaited(
        _analytics.log(
          AnalyticsEvent.paymentStarted,
          parameters: {
            'checkout_id': orderId,
            'checkout_type': paymentType.name,
            'payment_method': 'razorpay',
            'value': amount,
            'currency': 'INR',
          },
          deduplicationKey: orderId,
        ),
      );

      _razorpay?.open(options);
    } catch (e) {
      isPaymentInProgress(false);
      paymentStatus.value = '';
      _currentPaymentType = null;
      AppSnackbar.show(
        'Checkout Error',
        'Failed to open Razorpay: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
    }
  }

  String _normalizePhone(String value) {
    final digits = value.replaceAll(RegExp(r'[^0-9+]'), '').trim();
    return digits;
  }

  // ─────────────────────────── Handlers ───────────────────────────
  void _handlePaymentSuccess(PaymentSuccessResponse r) async {
    paymentStatus.value = 'Payment successful! Confirming booking…';
    Haptics.criticalSuccess();
    try {
      // Track hash pass purchased event
      segmentService.onHashPassPurchased(
        email:
            userController.user.value.contact?.electronicAddress?.emailId ?? '',
        // amount: amount,
      );

      if (bookingIdList.isEmpty) {
        final paymentType = _currentPaymentType;
        _reset();
        _showPaidNotConfirmed(r.paymentId, paymentType);
        return;
      }

      // Track payment success event
      segmentService.onPaymentSuccess(
        transactionId: r.paymentId ?? '',
        bookingId: bookingIdList.first.toString(),
        paymentGateway: 'razorpay',
      );
      fbEventsService.onPaymentSuccess(
        transactionId: r.paymentId ?? '',
        bookingId: bookingIdList.first.toString(),
        paymentGateway: 'razorpay',
      );

      // capture payment
      final capturePaymentModel = CapturePaymentModel(
        razorpayPaymentId: r.paymentId,
        razorpayOrderId: r.orderId,
        razorpaySignature: r.signature,
      );
      try {
        await _remoteRepo
            .capturePayment(
              capturePaymentModel: capturePaymentModel,
              bookingId: bookingIdList.first,
            )
            .timeout(const Duration(seconds: 20));
      } catch (e) {
        // Orders capture automatically and the server checks the payment
        // itself, so confirm must still run.
        debugPrint('Capture call failed, confirming anyway: $e');
      }

      // Handle different payment types
      if (_currentPaymentType == PaymentType.slotBooking) {
        // Call confirm booking only for slot bookings
        await _confirmBooking(
          bookingIds: bookingIdList.toList(),
          paymentId: r.paymentId!,
          paymentMode: 'gateway',
          voucherCode: voucherCode.value.trim().isEmpty
              ? null
              : voucherCode.value.trim(),
        );
      } else if (_currentPaymentType == PaymentType.passPurchase) {
        final user = await _remoteRepo.getUserFromPreferences();
        final passId =
            _passIdForPurchase ??
            (bookingIdList.isNotEmpty ? bookingIdList.first.toString() : null);

        if (passId == null || passId.isEmpty) {
          throw Exception('Missing pass id for purchase.');
        }

        await _remoteRepo.purchasePass(
          userId: user?['id'].toString() ?? '',
          passModel: PurchasePassModel(
            cafePassId: passId,
            paymentId: r.paymentId!,
            paymentMode: 'gateway',
          ),
        );
        unawaited(
          _analytics.log(
            AnalyticsEvent.paymentSuccess,
            parameters: {
              'payment_method': 'razorpay',
              'checkout_type': PaymentType.passPurchase.name,
              'transaction_id': r.paymentId,
              'value': _checkoutAmount,
              'currency': 'INR',
            },
            deduplicationKey: r.paymentId,
          ),
        );
        paymentStatus.value =
            'Payment successful! Pass purchased successfully!';
        _reset();
        AppSnackbar.show(
          'Success!',
          'Pass purchased successfully!',
          snackPosition: SnackPosition.BOTTOM,
          backgroundColor: const Color(0xff00DC00),
          colorText: Colors.white,
        );
      }
    } catch (e) {
      debugPrint('Payment completion failed: $e');
      final paymentType = _currentPaymentType;
      _reset();
      _showPaidNotConfirmed(r.paymentId, paymentType);
    }
  }

  /// The money is taken and Hash support settles it by hand, so the payment ID
  /// stays on screen until the gamer closes it.
  void _showPaidNotConfirmed(String? paymentId, PaymentType? type) {
    Haptics.error();
    final what = type == PaymentType.passPurchase
        ? 'pass is not active'
        : 'booking is not confirmed';
    Get.dialog(
      AlertDialog(
        backgroundColor: const Color(0xFF1F1F1F),
        title: const Text(
          'Payment received',
          style: TextStyle(color: Colors.white),
        ),
        content: SelectableText(
          'Your payment was received but the $what yet. '
          'Contact support with payment ID ${paymentId ?? 'from your bank or UPI app'}.',
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(onPressed: () => Get.back(), child: const Text('OK')),
        ],
      ),
      barrierDismissible: false,
    );
  }

  void _handlePaymentError(PaymentFailureResponse r) async {
    Haptics.criticalError();
    // Track payment failed event
    segmentService.onPaymentFailed(
      reason: r.message ?? 'Unknown error',
      paymentGateway: 'razorpay',
    );
    fbEventsService.onPaymentFailed(
      reason: r.message ?? 'Unknown error',
      paymentGateway: 'razorpay',
    );

    await _releasePendingBookings();
    await refundPendingWalletContribution();
    _reset();
    AppSnackbar.show(
      'Payment Failed',
      r.message ?? 'Unknown error',
      snackPosition: SnackPosition.BOTTOM,
    );
  }

  void _handleExternalWallet(ExternalWalletResponse r) {
    Haptics.medium();
    AppSnackbar.show(
      'External Wallet',
      r.walletName ?? '',
      snackPosition: SnackPosition.BOTTOM,
    );
  }

  // ───────────────────────── Confirm booking ──────────────────────
  Future<void> _confirmBooking({
    required List<int> bookingIds,
    required String paymentId,
    required String paymentMode,
    String? voucherCode,
    String? userPassId,
  }) async {
    var confirmed = false;
    try {
      // Parse cart items to ExtraServiceItem format
      List<ExtraServiceItem> extraServices = [];
      if (cartItemsList.isNotEmpty) {
        extraServices = cartItemsList.map((item) {
          return ExtraServiceItem(
            categoryId: (item['category_id'] ?? 0) as int,
            itemId: (item['id'] ?? 0) as int,
            quantity: (item['qty'] ?? 1) as int,
          );
        }).toList();
      }

      await _remoteRepo.confirmBooking(
        bookingIds: bookingIds,
        paymentId: paymentId,
        bookDate: bookingDate.value.trim().isEmpty
            ? DateFormat('yyyy-MM-dd').format(DateTime.now())
            : bookingDate.value.trim(),
        paymentMode: paymentMode, // ★ pass it
        voucherCode: voucherCode,
        extraServices: extraServices.isNotEmpty ? extraServices : null,
        userPassId: userPassId,
      );
      confirmed = true;
      unawaited(
        _analytics.log(
          AnalyticsEvent.bookingConfirmed,
          parameters: {
            'booking_id': bookingIds.first.toString(),
            'payment_method': paymentMode,
            'value': successAmount,
            'currency': 'INR',
          },
          deduplicationKey: bookingIds.first.toString(),
        ),
      );
      // deduped by booking id, so the summary screen's call for the same booking is a no-op
      SuperOverAnalytics.bookingConfirmed(
        bookingId: bookingIds.first.toString(),
        value: successAmount,
      );
      unawaited(
        _analytics.log(
          AnalyticsEvent.paymentSuccess,
          parameters: {
            'booking_id': bookingIds.first.toString(),
            'payment_method': paymentMode,
            'transaction_id': paymentId,
            'value': successAmount,
            'currency': 'INR',
          },
          deduplicationKey: bookingIds.first.toString(),
        ),
      );

      try {
        await onBookingConfirmed?.call(bookingIds);
      } catch (e) {
        debugPrint('After-confirm step failed: $e');
      }

      // Clear selected slots after successful payment
      final bookingController = Get.find<BookingController>();
      bookingController.clearSelectedSlots();
      await bookingController.fetchUserBookings(forceRefresh: true);

      final confirmedBookingDate = bookingDate.value.trim().isEmpty
          ? DateFormat('yyyy-MM-dd').format(DateTime.now())
          : bookingDate.value.trim();
      _reset();

      // Navigate to past bookings
      // await Get.to(() => const PastBookingsScreen());

      // Then home (arena tab)
      // Get.find<HomeController>().onItemTapped(1);
      // Get.offAllNamed('/home');
      await Get.off(
        () => PaymentSuccessScreen(
          method: paymentMode,
          paymentId: paymentId,
          bookingId: bookingIds.join(', #'),
          cafeName: successCafeName,
          consoleText: successConsoleText,
          dateText: confirmedBookingDate,
          timeText: successTimeText,
          totalText: _successTotalText,
          email: successEmail,
          onViewInvoice: () {
            Get.offAllNamed('/home', arguments: {'tabIndex': 3});
          },
        ),
      );
    } catch (e) {
      if (confirmed) {
        // Only the follow-up failed; the booking itself is fine.
        debugPrint('Post-confirm step failed: $e');
        _reset();
        Get.offAllNamed('/home', arguments: {'tabIndex': 3});
        return;
      }
      debugPrint('Confirm booking failed: $e');
      // Without a clear refusal the server may still have confirmed it.
      if (isClearRefusal(e)) {
        await _releasePendingBookings();
        await refundPendingWalletContribution();
      }
      _reset();
      _showPaidNotConfirmed(paymentId, PaymentType.slotBooking);
    }
  }

  Future<void> _releasePendingBookings() async {
    final playDate = bookingDate.value;
    for (final hold in Map.of(bookingSlotIds).entries) {
      try {
        await _remoteRepo.releaseBooking(
          bookings: BookingModel(
            slotId: hold.value,
            bookingId: hold.key,
            bookDate: playDate,
          ),
        );
      } catch (_) {
        // The backend may already have expired/released this reservation.
      }
    }
  }

  // ───────────────────────── helper ───────────────────────────────
  void _reset() {
    isPaymentInProgress(false);
    paymentStatus.value = '';
    _currentPaymentType = null;
    _passIdForPurchase = null;
    bookingIdList.clear();
    bookingSlotIds = {};
    onBookingConfirmed = null;
    cartItemsList.clear();
    voucherCode.value = '';
    bookingDate.value = '';
    _clearWalletSplit();
  }

  void _clearWalletSplit() {
    _pendingWalletContribution = 0;
    _pendingWalletDebitReferenceId = null;
    _pendingWalletRefundReferenceId = null;
  }
}
