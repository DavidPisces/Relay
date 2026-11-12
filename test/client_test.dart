import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:iem_app/core/dlna/client.dart';

String _esc(String s) =>
    s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');

const _ddXml = '''<?xml version="1.0"?>
<root xmlns="urn:schemas-upnp-org:device-1-0">
  <device>
    <friendlyName>ILCE-6000</friendlyName>
    <UDN>uuid:mock-camera</UDN>
    <serviceList>
      <service>
        <serviceType>urn:schemas-upnp-org:service:ContentDirectory:1</serviceType>
        <controlURL>/upnp/control/ContentDirectory</controlURL>
      </service>
    </serviceList>
    <X_DLNADOC>DMS-1.50</X_DLNADOC>
  </device>
</root>''';

const _didl = '''<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/"
  xmlns:dc="http://purl.org/dc/elements/1.1/"
  xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/">
  <container id="PhotoRoot" parentID="0" childCount="1">
    <dc:title>PhotoRoot</dc:title>
    <upnp:class>object.container.storageFolder</upnp:class>
  </container>
</DIDL-Lite>''';

void main() {
  late HttpServer server;
  late Uri ddUrl;

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    ddUrl = Uri.parse('http://127.0.0.1:${server.port}/DmsDesc.xml');
    server.listen((req) async {
      final res = req.response;
      if (req.uri.path == '/DmsDesc.xml') {
        res.headers.contentType = ContentType('text', 'xml', charset: 'utf-8');
        res.write(_ddXml);
      } else if (req.uri.path == '/upnp/control/ContentDirectory') {
        await utf8.decoder.bind(req).join();
        res.headers.contentType = ContentType('text', 'xml', charset: 'utf-8');
        res.write('''<?xml version="1.0"?>
<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/">
  <s:Body>
    <u:BrowseResponse xmlns:u="urn:schemas-upnp-org:service:ContentDirectory:1">
      <Result>${_esc(_didl)}</Result>
      <NumberReturned>1</NumberReturned>
      <TotalMatches>1</TotalMatches>
      <UpdateID>1</UpdateID>
    </u:BrowseResponse>
  </s:Body>
</s:Envelope>''');
      } else {
        res.statusCode = 404;
      }
      await res.close();
    });
  });

  tearDown(() async {
    await server.close(force: true);
  });

  test('connect and browse over real HTTP', () async {
    final client = DlnaClient(ddUrl);
    final dd = await client.connect();
    expect(dd.friendlyName, 'ILCE-6000');
    // The connection watchdog re-reads the DD as a lightweight liveness check.
    await client.ping();
    expect(
      dd.contentDirectory?.controlUrl,
      'http://127.0.0.1:${server.port}/upnp/control/ContentDirectory',
    );

    final page = await client.browse('0');
    expect(page.$2, 1);
    expect(page.$1.length, 1);
    expect(page.$1.first.title, 'PhotoRoot');
    expect(page.$1.first.isContainer, isTrue);
    client.close();
  });

  test('ping fails once the camera stops answering', () async {
    final client = DlnaClient(
      Uri.parse('http://127.0.0.1:${server.port}/missing.xml'),
    );
    addTearDown(client.close);

    await expectLater(client.ping(), throwsA(isA<DlnaException>()));
  });
}
