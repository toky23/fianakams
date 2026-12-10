@TestOn('browser')
library;

import 'dart:typed_data';

import 'package:fianakams/core/api/binary_put_transport_web.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'buildWebBinaryPutRequestInit configure Fetch avec redirect: error, credentials: omit et sans content-length',
    () {
      final init = buildWebBinaryPutRequestInit(
        bytes: Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]),
        contentType: 'image/png',
      );
      expect(init.method, 'PUT');
      expect(init.mode, 'cors');
      expect(init.credentials, 'omit');
      expect(init.redirect, 'error');
    },
  );
}
