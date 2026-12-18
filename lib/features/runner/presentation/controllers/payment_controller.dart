import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../domain/runner_models.dart';
import '../../domain/runner_repository.dart';
import '../../domain/registration_group.dart';
import '../../data/registration_groups_api.dart';

class PaymentController extends ChangeNotifier {
  final RunnerRepository repository;
  final String registrationId, userId;
  final RegistrationGroupsApi? groupsApi;
  final String? groupId;
  RegistrationGroup? group;
  Registration? registration;
  RunnerPayment? payment;
  bool busy = false, isMock = false, verified = false, _disposed = false;
  String? error;
  PaymentController({
    required this.repository,
    required this.registrationId,
    required this.userId,
    this.groupsApi,
    this.groupId,
  });
  bool get orderPending =>
      registration?.eventCancelled != true &&
      (group == null
          ? registration?.status == 'pending_payment'
          : group!.status == 'pending_payment');
  bool get settled =>
      registration?.eventCancelled != true &&
      (group == null
          ? ['pending_approval', 'confirmed'].contains(registration?.status)
          : ['paid', 'partially_refunded'].contains(group!.status) &&
                group!.members.every((r) => r.status != 'pending_payment'));
  bool get canPay =>
      !busy && verified && orderPending && payment?.status == 'pending';
  bool get needsReconciliation =>
      registration?.eventCancelled != true &&
      payment?.status == 'paid' &&
      (group == null
          ? ['pending_payment', 'cancelled'].contains(registration?.status)
          : group!.members.any(
              (r) => ['pending_payment', 'cancelled'].contains(r.status),
            ));
  String get recoveryKey => 'runner_payment_${userId}_$registrationId';
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<void> _readRegistration() async {
    final id = groupId ?? group?.id;
    if (id != null) {
      if (groupsApi == null) throw StateError('Thiếu kết nối thanh toán nhóm.');
      group = await groupsApi!.get(id);
      registration = group!.members.firstWhere((r) => r.id == registrationId);
    } else {
      registration = await repository.registration(registrationId);
      if (registration!.groupId != null) {
        if (groupsApi == null) {
          throw StateError('Thiếu kết nối thanh toán nhóm.');
        }
        group = await groupsApi!.get(registration!.groupId!);
      }
    }
  }

  Future<void> _read({bool sync = true}) async {
    verified = false;
    var syncSucceeded = true;
    await _readRegistration();
    final history =
        (await repository.payments())
            .where(
              (p) => group == null
                  ? p.registrationId == registrationId
                  : p.purpose == 'registration_group' &&
                        p.referenceId == group!.id,
            )
            .toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    payment = (history.where((p) => p.paid).firstOrNull ?? history.firstOrNull)
        ?.withCheckoutData(payment);
    if (sync && payment?.status == 'pending') {
      try {
        payment = (await repository.sync(
          payment!.id,
        )).withCheckoutData(payment);
      } catch (e) {
        syncSucceeded = false;
        // Read saved state after an uncertain response; do not assume sync repairs Event.
        error = e.toString();
        final updated = (await repository.payments()).where(
          (p) => p.id == payment!.id,
        );
        payment = updated.firstOrNull?.withCheckoutData(payment) ?? payment;
      }
      await _readRegistration();
    }
    verified = syncSucceeded;
    if (payment != null) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(recoveryKey, payment!.id);
    }
  }

  Future<void> refresh({bool prepareCheckout = false}) async {
    if (busy) return;
    busy = true;
    error = null;
    _notify();
    try {
      try {
        isMock = await repository.paymentMode() == 'mock';
      } catch (_) {
        isMock = false;
      }
      await _read();
      if (prepareCheckout &&
          verified &&
          orderPending &&
          payment?.paid != true &&
          (payment == null ||
              ['cancelled', 'failed', 'expired'].contains(payment!.status) ||
              payment!.qrCode == null)) {
        payment = group == null
            ? await repository.checkout(registrationId)
            : await groupsApi!.checkout(group!.id, registrationId);
        if (payment!.paid) {
          await _readRegistration();
        }
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(recoveryKey, payment!.id);
      }
    } catch (e) {
      error = e.toString();
      verified = false;
    } finally {
      busy = false;
      _notify();
    }
  }

  Future<void> testPayment() async {
    if (!isMock || !canPay) return;
    busy = true;
    error = null;
    _notify();
    try {
      // The existing mock route has no server-side mode guard. Recheck before calling.
      isMock = false;
      isMock = await repository.paymentMode() == 'mock';
      if (!isMock) return;
      await _read();
      if (!verified || !orderPending || payment?.status != 'pending') {
        return;
      }
      try {
        await repository.mockPay(payment!.id);
      } catch (e) {
        error = e.toString();
      }
      await _read();
    } catch (e) {
      error = e.toString();
      verified = false;
    } finally {
      busy = false;
      _notify();
    }
  }

  Future<bool> cancel() async {
    if (busy) return false;
    busy = true;
    error = null;
    _notify();
    var cancelled = false;
    try {
      await _read();
      if (payment?.paid == true) {
        error =
            'Thanh toán đã được ghi nhận. Không thể hủy đơn chưa thanh toán.';
      } else if (verified && orderPending) {
        if (payment?.status == 'pending' &&
            await repository.paymentMode() == 'mock') {
          await repository.mockCancel(payment!.id);
        }
        if (group == null) {
          registration = await repository.cancel(registrationId);
        } else {
          group = await groupsApi!.cancel(group!.id);
          await _readRegistration();
        }
        cancelled = true;
      }
    } catch (e) {
      error = e.toString();
      verified = false;
    } finally {
      busy = false;
      _notify();
    }
    return cancelled;
  }

  Future<void> poll() async {
    if (busy ||
        _disposed ||
        registration?.eventCancelled == true ||
        (payment?.status != 'pending' &&
            !(group != null && !settled && payment?.paid == true))) {
      return;
    }
    busy = true;
    try {
      if (payment?.status == 'pending') {
        payment = (await repository.sync(
          payment!.id,
        )).withCheckoutData(payment);
      }
      if (group != null) group = await groupsApi!.get(group!.id);
      if (payment!.status != 'pending') {
        await _readRegistration();
      }
      verified = true;
      error = null;
    } catch (_) {
      // Keep the QR and allow a manual retry while the next poll is pending.
      verified = false;
    } finally {
      busy = false;
      _notify();
    }
  }
}
