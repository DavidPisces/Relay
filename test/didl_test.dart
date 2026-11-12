import 'package:flutter_test/flutter_test.dart';
import 'package:iem_app/core/dlna/didl.dart';

void main() {
  test('parse A6000 item with 4 res profiles', () {
    const didl =
        '''<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/"
      xmlns:dc="http://purl.org/dc/elements/1.1/"
      xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/">
  <item id="04_02_0003640680_000027_000001_000000" parentID="1" restricted="1">
    <dc:title>DSC03230.JPG</dc:title>
    <upnp:class>object.item.imageItem.photo</upnp:class>
    <res protocolInfo="http-get:*:image/jpeg:DLNA.ORG_PN=JPEG_LRG;DLNA.ORG_CI=1">http://10.0.0.1:60151/LRG_DSC03230.JPG</res>
    <res protocolInfo="http-get:*:image/jpeg:DLNA.ORG_PN=JPEG_SM;DLNA.ORG_CI=1">http://10.0.0.1:60151/SM_DSC03230.JPG</res>
    <res protocolInfo="http-get:*:image/jpeg:DLNA.ORG_PN=JPEG_TN;DLNA.ORG_CI=1">http://10.0.0.1:60151/TN_DSC03230.JPG</res>
    <res protocolInfo="http-get:*:image/jpeg:*" size="5177344" resolution="6000x4000">http://10.0.0.1:60151/ORG_DSC03230.JPG?token</res>
  </item>
</DIDL-Lite>''';

    final objects = parseDidl(didl);
    expect(objects.length, 1);
    final item = objects.first;
    expect(item.kind, 'item');
    expect(item.title, 'DSC03230.JPG');
    expect(item.id, contains('000027_000001'));
    expect(item.res.length, 4);
    expect(item.resFor('JPEG_SM')?.url, contains('SM_DSC03230.JPG'));
    expect(item.bestPreview?.profile, 'JPEG_SM');
    expect(item.resFor('ORG')?.size, 5177344);
    expect(item.resFor('ORG')?.resolution, '6000x4000');
  });
}
