import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:runner_mobile/features/runner/data/registration_draft_store.dart';
import 'package:runner_mobile/features/runner/data/runner_activity_api.dart';
import 'package:runner_mobile/features/runner/domain/registration_form_rules.dart';
import 'package:runner_mobile/features/runner/domain/runner_models.dart';
import 'package:runner_mobile/features/runner/presentation/screens/registration_form_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'support/fake_runner_repository.dart';
import 'userweb_runner_parity_test.dart' show runner, validForm;

class _KitApi extends RunnerActivityApi {
  _KitApi(this.sizes) : super(token: 't');
  final List<String> sizes;
  @override
  Future<Json> apparel(String eventId) async => {'shirtSizes': sizes};
}

Future<List<String?>> openSizes(
  WidgetTester tester,
  FakeRunnerRepository repo,
  String current, {
  bool rejected = false,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: RegistrationFormScreen(
        race: await repo.event('e1'),
        user: runner,
        repository: repo,
        existing: rejected
            ? Registration({...repo.reg.data, 'shirtSize': 'XS'})
            : null,
        activityApi: _KitApi(['M', 'XM']),
      ),
    ),
  );
  await tester.pumpAndSettle();
  if (!rejected) {
    await tester.tap(find.byKey(const Key('form-next')));
    await tester.pumpAndSettle();
  }
  final field = find.byKey(ValueKey('shirtSize-$current'));
  await tester.scrollUntilVisible(
    field,
    300,
    scrollable: find.byType(Scrollable).first,
  );
  final button = tester.widget<DropdownButton<String>>(
    find.descendant(of: field, matching: find.byType(DropdownButton<String>)),
  );
  return button.items!.map((item) => item.value).toList();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('events without configured sizes use the default list', () {
    expect(eventShirtSizes({}), defaultShirtSizes);
    expect(eventShirtSizes({'shirtSizes': null}), defaultShirtSizes);
    expect(eventShirtSizes({'shirtSizes': []}), defaultShirtSizes);
    expect(
      eventShirtSizes({
        'shirtSizes': ['M', 'XM'],
      }),
      ['M', 'XM'],
    );
  });

  testWidgets('form offers only the event sizes and drops a stale draft size', (
    tester,
  ) async {
    await const RegistrationDraftStore(
      'u1',
      'e1',
    ).save({...validForm(), 'shirtSize': 'XS'});
    final repo = FakeRunnerRepository()..hasRegistration = false;
    expect(await openSizes(tester, repo, 'null'), ['', 'M', 'XM']);
  });

  testWidgets('resubmitting keeps the size already on the registration', (
    tester,
  ) async {
    expect(
      await openSizes(tester, FakeRunnerRepository(), 'XS', rejected: true),
      ['', 'XS', 'M', 'XM'],
    );
  });
}
