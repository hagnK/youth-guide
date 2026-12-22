import 'package:flutter_test/flutter_test.dart';
import 'package:youth_guide/repositories/function_call.dart';

void main() {
  group('callableResult', () {
    test('returns the result of a successful call', () {
      expect(callableResult(200, '{"result":{"ok":true,"policyIds":["P1"]}}'), {
        'ok': true,
        'policyIds': ['P1'],
      });
      expect(callableResult(200, '{"result":null}'), isNull);
    });

    test('keeps the code and message the server gave', () {
      expect(
        () => callableResult(
          400,
          '{"error":{"message":"알림 권한을 다시 허용해 주세요.","status":"INVALID_ARGUMENT"}}',
        ),
        throwsA(
          isA<FunctionCallException>()
              .having((e) => e.code, 'code', 'invalid-argument')
              .having((e) => e.message, 'message', '알림 권한을 다시 허용해 주세요.'),
        ),
      );
      expect(
        () => callableResult(
          429,
          '{"error":{"message":"오늘은 더 쓸 수 없어요.","status":"RESOURCE_EXHAUSTED"}}',
        ),
        throwsA(
          isA<FunctionCallException>().having(
            (e) => e.code,
            'code',
            'resource-exhausted',
          ),
        ),
      );
    });

    test('falls back to the HTTP status without an error body', () {
      expect(
        () => callableResult(503, '<html>Service Unavailable</html>'),
        throwsA(
          isA<FunctionCallException>()
              .having((e) => e.code, 'code', 'unavailable')
              .having((e) => e.message, 'message', isNull),
        ),
      );
      expect(
        () => callableResult(200, '{"data":1}'),
        throwsA(
          isA<FunctionCallException>().having(
            (e) => e.code,
            'code',
            'internal',
          ),
        ),
      );
    });
  });
}
