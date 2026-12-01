import 'dart:isolate';
import 'dart:typed_data';
import 'package:image/image.dart' as img;

/// A progress photo made smaller: the picture to keep and a little preview.
class ResizedPhoto {
  final Uint8List full; // about 1200 pixels on the longer side, JPEG
  final Uint8List thumb; // about 240 pixels, JPEG
  const ResizedPhoto(this.full, this.thumb);
}

img.Image _fit(img.Image im, int maxSide) {
  final longer = im.width > im.height ? im.width : im.height;
  if (longer <= maxSide) return im;
  return im.width >= im.height
      ? img.copyResize(im, width: maxSide)
      : img.copyResize(im, height: maxSide);
}

ResizedPhoto? _resize(Uint8List bytes) {
  try {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return null;
    final upright = img.bakeOrientation(decoded); // turns it as the camera held it
    final full = img.encodeJpg(_fit(upright, 1200), quality: 80);
    final thumb = img.encodeJpg(_fit(upright, 240), quality: 70);
    return ResizedPhoto(Uint8List.fromList(full), Uint8List.fromList(thumb));
  } catch (_) {
    return null;
  }
}

/// Makes a picture smaller without blocking the app (this can take a few
/// seconds for a photo from a phone camera). Returns null if the picture
/// cannot be read (JPEG and PNG work).
Future<ResizedPhoto?> resizePhoto(Uint8List bytes) =>
    Isolate.run(() => _resize(bytes));
