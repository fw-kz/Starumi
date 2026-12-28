import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/services/modules/module_error.dart';
import 'package:kazumi/services/modules/module_http_client.dart';
import 'package:kazumi/services/modules/module_models.dart';
import 'package:kazumi/services/modules/module_service.dart';
import 'package:kazumi/services/modules/module_trust.dart';

import '../support/fake_jellyfin.dart';
import '../support/fake_modules.dart';
import '../support/own_certificates.dart';

void main() {
  final module = exampleModule('jellyfin');
  // The computer may have a proxy for all that isn't at the usual address.
  final http = ModuleHttpClient(
      createClient: () => HttpClient()..findProxy = (_) => 'DIRECT');

  Future<List<RemoteShowMatch>> find(String server,
          {ModuleTrust? trust, bool isSigningIn = false}) =>
      ModuleService(
        http: isSigningIn ? http.signingIn() : http,
        credentials: FakeCredentials()
          ..secrets['jellyfin'] = {'token': 'secret-token'},
      ).searchShows(
        module: module,
        nonSecretValues: {
          'baseUrl': ModuleHttpClient.serverAddress(server, trust: trust),
          ...?trust?.entry,
        },
        query: 'Frieren',
      );

  Future<ModuleDoubt> doubtAbout(String server, {ModuleTrust? trust}) async {
    try {
      await find(server, trust: trust, isSigningIn: true);
    } on ModuleDoubt catch (doubt) {
      return doubt;
    }
    fail('Nobody was asked about $server');
  }

  Matcher fails(String code) => throwsA(isA<ModuleException>()
      .having((failure) => failure.code, 'code', code));

  test('a server without https is only told something when people agree',
      () async {
    final away = await FakeJellyfin.start(host: '127.0.0.2');
    addTearDown(away.stop);
    for (final typed in [
      '127.0.0.2:${away.port}',
      'http://127.0.0.2:${away.port}',
      'https://127.0.0.2:${away.port}/web/index.html',
    ]) {
      final doubt = await doubtAbout(typed);
      expect(doubt.message, '127.0.0.2 doesn\'t use https.');
      expect(doubt.trust.isPlain, isTrue);
      // It was only asked whether it is there.
      expect(away.asked.toSet(), {Uri.parse('/')});
      expect(away.headers, isNot(contains('authorization')));

      expect(await find(typed, trust: doubt.trust), hasLength(1));
      expect(away.headers, contains('authorization'));
      away.asked.clear();
    }
    // The same without what was agreed to, and for another server.
    const trust = ModuleTrust.plain('127.0.0.2:1');
    for (final other in [null, trust]) {
      expect(
        () => ModuleHttpClient.validateUrl(away.address, trust: other),
        throwsA(isA<ModuleException>()),
      );
    }
    expect(ModuleHttpClient.serverAddress(away.address, trust: trust),
        startsWith('https://'));
    // Nobody is there to be asked while an episode is looked for.
    await expectLater(find('127.0.0.2:${away.port}'), fails('network'));
  });

  test('one that is off isn\'t taken for one without https', () async {
    final away = await FakeJellyfin.start(host: '127.0.0.2');
    await away.stop();
    await expectLater(find('127.0.0.2:${away.port}', isSigningIn: true),
        fails('network'));
  });

  test('one with its own certificate is known by it, and by no other',
      () async {
    final own = await FakeJellyfin.start(certificate: ownCertificate());
    final doubt = await doubtAbout(own.address);
    expect(doubt.message, 'The certificate of the server isn\'t trusted.');
    expect(doubt.trust.isPlain, isFalse);
    expect(own.asked, isEmpty);
    expect(await find(own.address, trust: doubt.trust), hasLength(1));
    await own.stop();

    // Somebody else in its place.
    final other = await FakeJellyfin.start(
        certificate: ownCertificate(another: true), port: own.port);
    addTearDown(other.stop);
    await expectLater(find(own.address, trust: doubt.trust), fails('doubt'));
    expect(other.asked, isEmpty);
    final again = await doubtAbout(own.address, trust: doubt.trust);
    expect(again.message, contains('another certificate than before'));
    expect(again.trust.certificate, isNot(doubt.trust.certificate));
  });

  test('trust is for one server only', () async {
    final own = await FakeJellyfin.start(certificate: ownCertificate());
    final other = await FakeJellyfin.start(certificate: ownCertificate());
    addTearDown(own.stop);
    addTearDown(other.stop);
    final trust = (await doubtAbout(own.address)).trust;
    final about = await doubtAbout(other.address, trust: trust);
    expect(about.trust.server, '127.0.0.1:${other.port}');
    expect(trust.goesFor(Uri.parse(own.address)), isTrue);
    expect(trust.goesFor(Uri.parse(other.address)), isFalse);
  });

  test('is kept in a way that no module can write itself', () {
    for (final trust in const [
      ModuleTrust.plain('a.example:80'),
      ModuleTrust.certificate('a.example:443', 'f00'),
    ]) {
      final again = ModuleTrust.of(trust.entry)!;
      expect((again.server, again.certificate),
          (trust.server, trust.certificate));
    }
    expect(ModuleTrust.of(const {}), isNull);
    final sly = exampleFile('jellyfin');
    (sly['auth']['fields'] as List).add({'key': '*trust', 'label': 'Colour'});
    expect(exampleModule('jellyfin', changes: sly).askedFields, hasLength(2));
  });
}
