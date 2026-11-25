import 'live_payment_countdown.dart';
import '../../shared/widgets/renthub_dialog.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/network/api_client.dart';
import '../../core/network/idempotency_key.dart';
import '../../core/network/user_facing_error.dart';
import '../../core/theme/app_theme.dart';
import '../../modules/user/controllers/auth_controller.dart';
import '../../shared/models/domain_models.dart';
import '../renter/booking/booking_flow.dart' show formatDateRange, formatMoney;
import 'live_authenticated_page.dart';
import 'live_booking_charges.dart';
import 'live_checkout_rewards.dart';
import 'live_renthub_controller.dart';
import 'live_agreement.dart';

Future<void> showLiveCheckout(BuildContext context, String bookingId,
    {double? estimatedTotal, String initialMethod = 'card'}) async {
  await Navigator.push<void>(
      context,
      MaterialPageRoute(
          builder: (_) => LiveAuthenticatedPage(
              renterOnly: true,
              child: LiveCheckoutPage(
                  bookingId: bookingId,
                  estimatedTotal: estimatedTotal,
                  initialMethod: initialMethod))));
}

class LiveCheckoutPage extends StatefulWidget {
  const LiveCheckoutPage(
      {super.key,
      required this.bookingId,
      this.estimatedTotal,
      this.initialMethod = 'card'});
  final String bookingId, initialMethod;
  final double? estimatedTotal;
  @override
  State<LiveCheckoutPage> createState() => _LiveCheckoutPageState();
}

enum _DemoPaymentOutcome { success, declined, cancelled }

class _LiveCheckoutPageState extends State<LiveCheckoutPage>
    with WidgetsBindingObserver {
  final scrollController = ScrollController();
  Booking? booking;
  bool loading = true,
      paying = false,
      uncertain = false,
      blocked = false,
      acceptedFinalTotal = false,
      recorded = false;
  bool choosing = false, rewardChanging = false, revisedTotal = false;
  String? error, message, attemptKey;
  String? attemptOutcome;
  bool foreground = true;
  int decisionGeneration = 0;
  int loadGeneration = 0;
  late String method = widget.initialMethod;
  LiveRentHubController get controller => context.read<LiveRentHubController>();
  bool get changedTotal =>
      revisedTotal ||
      (widget.estimatedTotal != null &&
          booking != null &&
          (widget.estimatedTotal! -
                      (booking!.charges?.rewardDiscount ?? 0) -
                      booking!.total)
                  .abs() >
              .01);
  bool get payable =>
      booking != null &&
      booking!.canContinuePayment &&
      booking!.charges != null &&
      !blocked;
  bool get ready =>
      payable &&
      !paying &&
      !loading &&
      !uncertain &&
      !choosing &&
      !rewardChanging &&
      foreground &&
      error == null &&
      (!changedTotal || acceptedFinalTotal);
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    if (!foreground) decisionGeneration++;
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    scrollController.dispose();
    decisionGeneration++;
    loadGeneration++;
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _load() async {
    final generation = ++loadGeneration;
    final auth = context.read<AuthController>();
    final userId = auth.user?.id;
    bool isCurrent() =>
        mounted && generation == loadGeneration && auth.user?.id == userId;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final value = await controller.getBooking(widget.bookingId);
      if (!isCurrent()) return;
      if (value.renterId != auth.user?.id) {
        throw ApiException(403, 'This checkout belongs to another renter');
      }
      final attempts =
          await controller.bookingPaymentAttempts(widget.bookingId);
      if (!isCurrent()) return;
      final successful = attempts.where((item) => item.status == 'authorized');
      final current = attempts
          .where((item) => item.key == attemptKey && attemptKey != null);
      setState(() {
        if (booking != null && (booking!.total - value.total).abs() > .01) {
          acceptedFinalTotal = false;
          revisedTotal = true;
        }
        booking = value;
        message = null;
        uncertain = false;
        recorded = successful.isNotEmpty &&
            value.paymentStatus == 'unpaid' &&
            value.status == 'pending';
        if (recorded) {
          attemptKey = successful.first.key;
          method = successful.first.method;
          attemptOutcome = 'success';
          message =
              'Your payment is recorded. Finish updating this request without making another payment.';
        } else if (value.awaitingPayment &&
            ((current.isNotEmpty && current.first.status == 'failed') ||
                (attempts.isNotEmpty &&
                    attempts.every((a) => a.status == 'failed')))) {
          attemptKey = null;
          message =
              'The payment was declined. Your request is still unpaid; you can try again.';
        } else if (value.paymentStatus == 'authorized' &&
            value.status == 'pending') {
          message = 'Payment complete — awaiting Owner approval';
        } else if (value.paymentStatus != 'unpaid' ||
            value.status != 'pending') {
          message =
              'This request does not need another payment. Its current booking status is ${value.status}.';
        }
      });
      if (value.paymentStatus != 'unpaid') {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && scrollController.hasClients) {
            scrollController.jumpTo(0);
          }
        });
      }
    } catch (exception) {
      if (isCurrent()) {
        setState(() {
          error = friendlyError(exception);
          uncertain = attemptKey != null;
          blocked = exception is ApiException &&
              [401, 403, 404].contains(exception.status);
        });
      }
    } finally {
      if (isCurrent()) setState(() => loading = false);
    }
  }

  Future<void> _openDemo() async {
    if (!ready) return;
    if (attemptKey != null && attemptOutcome != null) {
      await _pay(attemptOutcome!);
      return;
    }
    final decision = decisionGeneration;
    setState(() => choosing = true);
    final sessionUserId = context.read<AuthController>().user?.id;
    final selected = await showDialog<_DemoPaymentOutcome>(
        context: context,
        builder: (context) =>
            Consumer<AuthController>(builder: (context, auth, _) {
              if (!auth.authenticated ||
                  auth.user?.id != sessionUserId ||
                  auth.selectedRole != UserRole.renter) {
                return rentHubDialog(
                    title: const Text('Session changed'),
                    content: const Text(
                        'Return to the app before continuing payment.'),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Close'))
                    ]);
              }
              return _DemoPaymentDialog(
                  method: method, total: booking!.total, booking: booking!);
            }));
    if (!mounted) return;
    setState(() => choosing = false);
    if (selected == null) return;
    if (!foreground || decision != decisionGeneration) {
      setState(() => message =
          'Payment was not confirmed. Choose Continue payment to try again.');
      return;
    }
    if (selected == _DemoPaymentOutcome.cancelled) {
      setState(() => message = booking!.canContinuePayment
          ? 'Payment cancelled. Continue from Bookings before the countdown ends.'
          : 'Your payment window expired. No payment was taken.');
      return;
    }
    await _pay(selected.name);
  }

  Future<void> _applyReward(String rewardId) async {
    if (!payable ||
        paying ||
        loading ||
        choosing ||
        rewardChanging ||
        uncertain ||
        attemptKey != null) {
      return;
    }
    final auth = context.read<AuthController>();
    final account = auth.user?.id;
    bool current() => mounted && auth.user?.id == account;
    setState(() => rewardChanging = true);
    try {
      await controller.api.request(
          'PUT', '/rewards/checkout/${widget.bookingId}',
          body: {'rewardId': rewardId});
      if (current()) await _load();
    } catch (_) {
      // Read the authoritative total after a lost response. Never repeat the
      // reward or payment mutation automatically.
      if (current()) {
        await _load();
        if (current() && error == null) {
          setState(() =>
              message = 'Check your saved reward and total before continuing.');
        }
      }
    } finally {
      // This state belongs to the route, not a child card that can be rebuilt
      // or disposed while its refreshed charges/checkbox are being inserted.
      if (current()) setState(() => rewardChanging = false);
    }
  }

  Future<void> _pay(String outcome) async {
    if (!ready || !const ['success', 'declined'].contains(outcome)) return;
    final decision = decisionGeneration;
    final sessionUserId = context.read<AuthController>().user?.id;
    setState(() {
      paying = true;
      error = null;
      message = null;
    });
    var writeStarted = false;
    try {
      final fresh = await controller.getBooking(widget.bookingId);
      if (!mounted) return;
      final auth = context.read<AuthController>();
      if (!auth.authenticated ||
          auth.user?.id != sessionUserId ||
          auth.selectedRole != UserRole.renter ||
          fresh.renterId != auth.user?.id) {
        throw ApiException(403, 'This checkout belongs to another renter');
      }
      if (!foreground || decision != decisionGeneration) {
        setState(() => message =
            'Payment was not confirmed. Please review checkout and try again.');
        return;
      }
      final previousTotal = booking!.total;
      setState(() => booking = fresh);
      if (!payable) {
        setState(() => message =
            'This request is no longer payable. Check its current status in Bookings.');
        return;
      }
      if ((fresh.total - previousTotal).abs() > .01) {
        setState(() {
          acceptedFinalTotal = false;
          revisedTotal = true;
          message =
              'The final total changed. Review the charges before continuing.';
        });
        return;
      }
      attemptKey ??= newCheckoutIdempotencyKey();
      attemptOutcome = outcome;
      writeStarted = true;
      final result = await controller.authorizeBookingPayment(
          bookingId: widget.bookingId,
          method: method,
          idempotencyKey: attemptKey!,
          simulationOutcome: outcome);
      if (!mounted) return;
      if (!result.succeeded) {
        setState(() {
          attemptKey = null;
          message =
              'The payment was declined. Your request is still unpaid; you can try again.';
        });
      }
      await _load();
    } catch (exception) {
      if (!mounted) return;
      setState(() {
        error = friendlyError(exception);
        uncertain = writeStarted;
        blocked = exception is ApiException &&
            [401, 403, 404].contains(exception.status);
      });
      if (writeStarted && !blocked) {
        // Read-only reconciliation; never automatically repeat a payment write.
        await _load();
        if (mounted && payable && message == null) {
          setState(() => message =
              'No completed payment was found. You may retry the same payment attempt.');
        }
      }
    } finally {
      if (mounted) setState(() => paying = false);
    }
  }

  Widget card(List<Widget> children, {Key? key}) => Card(
      key: key,
      child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children)));
  @override
  Widget build(BuildContext context) => booking == null
      ? _body(context, null, false)
      : BookingPaymentClock(
          booking: booking!,
          onExpired: _load,
          builder: (context, remaining, expired) =>
              _body(context, remaining, expired));

  Widget _body(BuildContext context, Duration? remaining, bool expired) =>
      Scaffold(
          appBar: AppBar(title: const Text('Checkout')),
          body: SafeArea(
              child: Center(
                  child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 720),
                      child: blocked
                          ? Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(error ??
                                  'Sign in again to access this checkout.'))
                          : loading && booking == null
                              ? const Center(child: CircularProgressIndicator())
                              : ListView(
                                  controller: scrollController,
                                  padding: const EdgeInsets.all(16),
                                  children: [
                                      card([
                                        Text('Checkout',
                                            style: Theme.of(context)
                                                .textTheme
                                                .headlineSmall),
                                        const SizedBox(height: 8),
                                        const Text('Simulated payment',
                                            style: TextStyle(
                                                color:
                                                    AppColors.secondaryText)),
                                        const Text(
                                            'Owner approval is required after payment.')
                                      ]),
                                      if (booking?.awaitingPayment == true)
                                        card([
                                          PaymentCountdownLabel(
                                              remaining: remaining,
                                              expired: expired),
                                          const SizedBox(height: 8),
                                          const Text(
                                              'Complete payment within 10 minutes of starting checkout. Leaving this page does not restart the timer.'),
                                        ]),
                                      if (loading || paying)
                                        const LinearProgressIndicator(),
                                      if (error != null)
                                        card([
                                          Text(error!),
                                          OutlinedButton(
                                              onPressed: loading || paying
                                                  ? null
                                                  : _load,
                                              child: const Text(
                                                  'Check payment status'))
                                        ]),
                                      if (message != null)
                                        card([
                                          Text(message!,
                                              style: const TextStyle(
                                                  fontWeight: FontWeight.w600))
                                        ]),
                                      if (booking != null) ...[
                                        card([
                                          Text(booking!.listingTitle,
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .titleLarge),
                                          const SizedBox(height: 8),
                                          Text('Booking ${booking!.id}'),
                                          Text(formatDateRange(
                                              booking!.start, booking!.end,
                                              service: booking!.listingType ==
                                                  'service')),
                                          const SizedBox(height: 16),
                                          LiveBookingCharges(booking: booking!),
                                          if (changedTotal) ...[
                                            const SizedBox(height: 12),
                                            Text(widget.estimatedTotal == null
                                                ? 'The saved total changed. Review the final charges above before paying.'
                                                : 'Your earlier estimate was ${formatMoney(widget.estimatedTotal!)}. The final total above is saved with this request.'),
                                            CheckboxListTile(
                                                contentPadding: EdgeInsets.zero,
                                                value: acceptedFinalTotal,
                                                onChanged: paying
                                                    ? null
                                                    : (v) => setState(() =>
                                                        acceptedFinalTotal =
                                                            v ?? false),
                                                title: const Text(
                                                    'I have reviewed the final charges'))
                                          ],
                                          TextButton(
                                              onPressed: () =>
                                                  showBookingAgreement(context,
                                                      widget.bookingId),
                                              child:
                                                  const Text('View agreement'))
                                        ]),
                                        if (payable)
                                          card([
                                            CheckoutRewardsSection(
                                                booking: booking!,
                                                enabled: !paying &&
                                                    !loading &&
                                                    !uncertain &&
                                                    !choosing &&
                                                    !rewardChanging &&
                                                    attemptKey == null,
                                                onApply: _applyReward)
                                          ],
                                              key: ValueKey(
                                                  'checkout-rewards-${widget.bookingId}')),
                                        if (payable)
                                          card([
                                            Text('Payment method',
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .titleMedium),
                                            const SizedBox(height: 8),
                                            for (final entry in const [
                                              (
                                                'card',
                                                'Card',
                                                Icons.credit_card
                                              ),
                                              (
                                                'fpx',
                                                'FPX',
                                                Icons.account_balance_outlined
                                              ),
                                              (
                                                'wallet',
                                                'Wallet',
                                                Icons
                                                    .account_balance_wallet_outlined
                                              )
                                            ])
                                              ListTile(
                                                  contentPadding:
                                                      EdgeInsets.zero,
                                                  leading: Icon(entry.$3),
                                                  title: Text(entry.$2),
                                                  trailing: Icon(method ==
                                                          entry.$1
                                                      ? Icons
                                                          .radio_button_checked
                                                      : Icons.radio_button_off),
                                                  onTap: paying ||
                                                          loading ||
                                                          attemptKey != null
                                                      ? null
                                                      : () => setState(() =>
                                                          method = entry.$1)),
                                            const SizedBox(height: 16),
                                            FilledButton(
                                                onPressed:
                                                    ready ? _openDemo : null,
                                                child: Text(recorded
                                                    ? 'Finish recording payment'
                                                    : 'Continue payment'))
                                          ]),
                                        if (booking!.charges == null)
                                          const Text(
                                              'The saved charge breakdown is unavailable. Please contact support before paying.'),
                                      ],
                                      if (uncertain && error == null)
                                        OutlinedButton(
                                            onPressed: paying || loading
                                                ? null
                                                : _load,
                                            child: const Text(
                                                'Check payment status')),
                                      OutlinedButton(
                                          onPressed: paying
                                              ? null
                                              : () => Navigator.pop(context),
                                          child:
                                              const Text('Back to Bookings')),
                                      if (payable)
                                        const Padding(
                                            padding: EdgeInsets.all(8),
                                            child: Text(
                                                'You can leave now. Your unpaid request stays in Bookings until it expires.')),
                                    ])))));
}

class _DemoPaymentDialog extends StatelessWidget {
  const _DemoPaymentDialog(
      {required this.method, required this.total, required this.booking});
  final Booking booking;
  final String method;
  final double total;

  @override
  Widget build(BuildContext context) => BookingPaymentClock(
      booking: booking,
      builder: (context, remaining, expired) =>
          _dialog(context, remaining, expired));

  Widget _dialog(BuildContext context, Duration? remaining, bool expired) =>
      rentHubDialog(
        backgroundColor: AppColors.background,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        constraints: const BoxConstraints(maxWidth: 420),
        title: Row(children: [
          Icon(
              switch (method) {
                'fpx' => Icons.account_balance_outlined,
                'wallet' => Icons.account_balance_wallet_outlined,
                _ => Icons.credit_card,
              },
              color: AppColors.primary),
          const SizedBox(width: 12),
          Expanded(
              child: Text(switch (method) {
            'fpx' => 'FPX',
            'wallet' => 'Wallet',
            _ => 'Card',
          })),
        ]),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (booking.awaitingPayment) ...[
                  PaymentCountdownLabel(remaining: remaining, expired: expired),
                  const SizedBox(height: 12)
                ],
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: AppColors.blueSurface,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Total'),
                        const SizedBox(height: 4),
                        Text(formatMoney(total),
                            style: Theme.of(context)
                                .textTheme
                                .headlineSmall
                                ?.copyWith(fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(switch (method) {
                  'fpx' => 'Test bank selected. No banking login is needed.',
                  'wallet' =>
                    'Test wallet selected. No wallet credentials are needed.',
                  _ =>
                    'Test card ending 4242. Do not enter a real card number.',
                }),
                const SizedBox(height: 8),
                const Text('Owner approval is still required.',
                    style: TextStyle(color: AppColors.secondaryText)),
              ],
            ),
          ),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        actions: [
          TextButton(
              onPressed: () =>
                  Navigator.pop(context, _DemoPaymentOutcome.cancelled),
              child: const Text('Cancel', textAlign: TextAlign.center)),
          OutlinedButton(
              onPressed: expired
                  ? null
                  : () => Navigator.pop(context, _DemoPaymentOutcome.declined),
              child: const Text('Decline', textAlign: TextAlign.center)),
          FilledButton(
              onPressed: expired
                  ? null
                  : () => Navigator.pop(context, _DemoPaymentOutcome.success),
              child: const Text('Pay', textAlign: TextAlign.center)),
        ],
      );
}
