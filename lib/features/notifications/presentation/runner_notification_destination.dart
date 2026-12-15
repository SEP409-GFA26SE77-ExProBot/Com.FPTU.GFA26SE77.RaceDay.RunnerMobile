import 'package:flutter/material.dart';
import '../../authentication/domain/entities/user_entity.dart';
import '../../runner/data/runner_activity_api.dart';
import '../../runner/domain/runner_repository.dart';
import '../../runner/presentation/screens/certificates_screen.dart';
import '../../runner/presentation/screens/complaints_screen.dart';
import '../../runner/presentation/screens/event_detail_screen.dart';
import '../../runner/presentation/screens/payment_history_screen.dart';
import '../../runner/presentation/screens/photos_screen.dart';
import '../../runner/presentation/screens/registered_events_screen.dart';
import '../../runner/presentation/screens/registration_detail_screen.dart';
import '../../runner/presentation/screens/results_hub_screen.dart';
import '../../runner/presentation/screens/results_screen.dart';
import '../../runner/presentation/widgets/runner_widgets.dart';
import '../domain/runner_notification.dart';

Widget? runnerNotificationDestination(
  NotificationTarget target, {
  required UserEntity user,
  required RunnerRepository repository,
  required RunnerActivityApi api,
}) {
  switch (target.route) {
    case NotificationRoute.registration:
      return RegistrationDetailScreen(
        registrationId: target.id!,
        user: user,
        repository: repository,
        openPayment: target.openPayment,
      );
    case NotificationRoute.event:
      return EventDetailScreen(
        eventId: target.id!,
        user: user,
        repository: repository,
      );
    case NotificationRoute.results:
      return ResultsHubScreen(api: api);
    case NotificationRoute.eventResults:
      return _ResolvedLink(
        title: 'Kết quả giải chạy',
        load: () async {
          final event = await repository.event(target.id!);
          return LeaderboardScreen(
            api: api,
            eventId: target.id!,
            eventName: event.name,
            initialDistance: target.distanceId,
          );
        },
      );
    case NotificationRoute.photos:
      return PhotosScreen(
        api: api,
        repository: repository,
        initialEventId: target.eventId,
        initialBib: target.bib,
      );
    case NotificationRoute.photo:
      return PhotoDetailScreen(api: api, photoId: target.id!);
    case NotificationRoute.certificates:
      return CertificatesScreen(api: api, repository: repository);
    case NotificationRoute.certificate:
      return CertificateScreen(api: api, registrationId: target.id!);
    case NotificationRoute.payments:
      return PaymentHistoryScreen(
        api: api,
        repository: repository,
        user: user,
        paymentId: target.id,
      );
    case NotificationRoute.continuePayment:
      return _ResolvedLink(
        title: 'Tiếp tục thanh toán',
        load: () async {
          final payment = (await repository.payments())
              .where((p) => p.id == target.id)
              .firstOrNull;
          if (payment == null) {
            throw Exception(
              'Không tìm thấy giao dịch trong tài khoản của bạn.',
            );
          }
          var registrationId = payment.registrationId;
          if (registrationId == null &&
              payment.purpose == 'registration_group' &&
              payment.referenceId != null) {
            final registrations = (await repository.registrations())
                .where((r) => r.groupId == payment.referenceId)
                .toList();
            registrationId =
                (registrations.where((r) => !r.isProxy).firstOrNull ??
                        registrations.firstOrNull)
                    ?.id;
          }
          if (registrationId == null) {
            throw Exception(
              'Giao dịch này không có đơn đăng ký để tiếp tục thanh toán.',
            );
          }
          return RegistrationDetailScreen(
            registrationId: registrationId,
            user: user,
            repository: repository,
            openPayment: !payment.paid,
          );
        },
      );
    case NotificationRoute.complaints:
      return ComplaintsScreen(api: api, repository: repository);
    case NotificationRoute.complaint:
      return ComplaintDetailScreen(api: api, id: target.id!);
    case NotificationRoute.createComplaint:
      return CreateComplaintScreen(
        api: api,
        repository: repository,
        initialEventId: target.id,
        initialDistanceId: target.distanceId,
      );
    case NotificationRoute.registeredEvents:
      return RegisteredEventsScreen(
        user: user,
        repository: repository,
        api: api,
      );
    case NotificationRoute.registrations:
    case NotificationRoute.inbox:
      return null;
  }
}

class _ResolvedLink extends StatefulWidget {
  final String title;
  final Future<Widget> Function() load;
  const _ResolvedLink({required this.title, required this.load});
  @override
  State<_ResolvedLink> createState() => _ResolvedLinkState();
}

class _ResolvedLinkState extends State<_ResolvedLink> {
  late Future<Widget> future = widget.load();
  @override
  Widget build(BuildContext context) => FutureBuilder<Widget>(
    future: future,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.done &&
          snapshot.hasData) {
        return snapshot.data!;
      }
      return Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        body: snapshot.hasError
            ? RunnerNotice(
                snapshot.error.toString(),
                onRetry: () => setState(() => future = widget.load()),
              )
            : const Center(child: CircularProgressIndicator()),
      );
    },
  );
}
