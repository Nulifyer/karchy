#pragma once

#include <QQuickAsyncImageProvider>

// image://files-thumb/<percent-encoded path>: a file's thumbnail at the
// size asked for. From the freedesktop.org thumbnail cache when it has a
// current one; a picture Qt can read is drawn here (and written to the cache,
// so Thunar and the GTK file picker find it too); anything else (videos,
// PDFs) is asked of tumbler, the thumbnailer karchy already runs. No
// thumbnail is an error, and the view keeps its icon.
class ThumbnailProvider : public QQuickAsyncImageProvider {
public:
  ThumbnailProvider();
  QQuickImageResponse *requestImageResponse(const QString &id, const QSize &requestedSize) override;
};
