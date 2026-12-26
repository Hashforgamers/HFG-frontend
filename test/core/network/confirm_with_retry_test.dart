import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hash/core/network/confirm_with_retry.dart';
import 'package:hash/core/network/interceptors/retry_interceptor.dart';

DioException _http(int status) {
  final options = RequestOptions(path: '/confirm');
  return DioException.badResponse(
    statusCode: status,
    requestOptions: options,
    response: Response(requestOptions: options, statusCode: status),
  );
}

/// Always answers 500 and counts the calls.
class _FailingAdapter implements HttpClientAdapter {
  int calls = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls++;
    return ResponseBody.fromString('{}', 500);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  var calls = 0;
  setUp(() => calls = 0);

  Future<Map<String, dynamic>> run(
    List<Object> errors, {
    List<Map<String, dynamic>> bookings = const [],
  }) => confirmWithRetry(
    bookingIds: [1, 2],
    retryDelay: Duration.zero,
    fetchBookings: () async => bookings,
    confirm: () async {
      if (calls < errors.length) throw errors[calls++];
      calls++;
      return {'ok': true};
    },
  );

  test('repeats confirm after a timeout and a 5xx', () async {
    expect(await run([TimeoutException('slow'), _http(502)]), {'ok': true});
    expect(calls, 3);
  });

  test('a clear 4xx is not repeated', () async {
    await expectLater(run([_http(409)]), throwsA(isA<DioException>()));
    expect(calls, 1);
  });

  test('finds bookings the server confirmed without answering', () async {
    final lost = List.filled(4, TimeoutException('slow'));
    final result = await run(
      lost,
      bookings: [
        {'booking_id': 1, 'status': 'confirmed'},
        {'booking_id': 2, 'status': 'confirmed'},
      ],
    );
    expect(result['already_confirmed'], true);
    expect(calls, 4);
  });

  test('fails when only part of the checkout is confirmed', () async {
    await expectLater(
      run(
        List.filled(4, TimeoutException('slow')),
        bookings: [
          {'booking_id': 1, 'status': 'confirmed'},
          {'booking_id': 2, 'status': 'pending_verified'},
        ],
      ),
      throwsA(isA<TimeoutException>()),
    );
  });

  group('RetryInterceptor', () {
    Future<int> callsFor(String method, String path) async {
      final adapter = _FailingAdapter();
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test'))
        ..httpClientAdapter = adapter;
      dio.interceptors.add(
        RetryInterceptor(dio: dio, retryDelay: Duration.zero),
      );
      await expectLater(
        dio
            .request(path, options: Options(method: method))
            .timeout(const Duration(seconds: 5)),
        throwsA(isA<DioException>()),
      );
      return adapter.calls;
    }

    test('never repeats orders, top-ups or confirm', () async {
      expect(await callsFor('POST', '/api/create_order'), 1);
      expect(await callsFor('POST', '/api/users/7/wallet/add-funds'), 1);
      expect(await callsFor('POST', '/api/bookings/confirm'), 1);
    });

    test('still repeats other requests', () async {
      expect(await callsFor('GET', '/api/users/7/wallet'), greaterThan(1));
    });
  });
}
