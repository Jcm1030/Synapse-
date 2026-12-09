import 'package:flutter_test/flutter_test.dart';
import 'package:synapse/main.dart';

void main() {
  testWidgets('dashboard displays the core research sections', (tester) async {
    await tester.pumpWidget(const SynapseApp());

    expect(find.text('SYNAPSE'), findsOneWidget);
    expect(find.text('INTELLIGENCE CORE'), findsOneWidget);
    expect(find.text('RESEARCH MODULES'), findsOneWidget);
    expect(find.text('COMPUTE ENVIRONMENT'), findsOneWidget);
    expect(find.text('Knowledge Network'), findsOneWidget);
    expect(find.text('Reasoning Laboratory'), findsOneWidget);
    expect(find.text('Discovery Workspace'), findsOneWidget);
  });
}
