import 'package:flutter_test/flutter_test.dart';
import 'package:iem_app/core/dlna/dd.dart';

void main() {
  test('parse A6000 device description', () {
    const xml = '''<?xml version="1.0"?>
<root xmlns="urn:schemas-upnp-org:device-1-0">
  <device>
    <friendlyName>ILCE-6000</friendlyName>
    <UDN>uuid:00000000-0000-0010-8000-98f17020c0bb</UDN>
    <manufacturer>Sony</manufacturer>
    <modelName>ILCE-6000</modelName>
    <modelNumber>ILCE-6000</modelNumber>
    <serialNumber>0000001</serialNumber>
    <serviceList>
      <service>
        <serviceType>urn:schemas-upnp-org:service:ContentDirectory:1</serviceType>
        <serviceId>urn:upnp-org:serviceId:ContentDirectory</serviceId>
        <controlURL>/upnp/control/ContentDirectory</controlURL>
        <eventSubURL>/upnp/event/ContentDirectory</eventSubURL>
      </service>
      <service>
        <serviceType>urn:schemas-upnp-org:service:ConnectionManager:1</serviceType>
        <controlURL>/upnp/control/ConnectionManager</controlURL>
      </service>
    </serviceList>
    <X_DLNADOC>DMS-1.50</X_DLNADOC>
  </device>
</root>''';

    final dd = parseDeviceDescription(
      xml,
      Uri.parse('http://10.0.0.1:64321/DmsDesc.xml'),
    );

    expect(dd.friendlyName, 'ILCE-6000');
    expect(dd.udn, contains('98f17020c0bb'));
    expect(dd.manufacturer, 'Sony');
    expect(dd.modelName, 'ILCE-6000');
    expect(dd.modelLabel, 'ILCE-6000');
    expect(dd.serialNumber, '0000001');
    expect(dd.extra['X_DLNADOC'], 'DMS-1.50');
    expect(dd.services.length, 2);
    expect(
      dd.contentDirectory?.controlUrl,
      'http://10.0.0.1:64321/upnp/control/ContentDirectory',
    );
  });
}
