import 'package:flutter_test/flutter_test.dart';
import 'package:soledayo_prox/services/cloud_api.dart';

void main() {
  test('server addresses the operator might type', () {
    expect(CloudApi.apiBase('prox.church.org'), 'https://prox.church.org/api/prox');
    expect(CloudApi.apiBase('https://prox.church.org/'), 'https://prox.church.org/api/prox');
    expect(CloudApi.apiBase('https://prox.church.org/api'), 'https://prox.church.org/api/prox');
    expect(CloudApi.apiBase('https://prox.church.org/api/prox/'), 'https://prox.church.org/api/prox');
    expect(CloudApi.apiBase('http://192.168.0.5:8000'), 'http://192.168.0.5:8000/api/prox');
    expect(CloudApi.apiBase('  '), '');
  });
}
