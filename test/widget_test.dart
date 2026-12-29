import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vps_pilot/main.dart';

void main() {
  testWidgets('Octo renders home shell with empty fleet state',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const ProviderScope(child: VpsPilotApp()));
    await tester.pumpAndSettle();

    expect(find.text('Octo'), findsWidgets);
    expect(find.text('暂无监控主机'), findsOneWidget);
  });
}
