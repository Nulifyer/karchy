#include "thumbnails.h"

#include <QQmlEngine>
#include <QQmlEngineExtensionPlugin>

extern void qml_register_types_Karchy_Files();

class KarchyFilesPlugin : public QQmlEngineExtensionPlugin {
  Q_OBJECT
  Q_PLUGIN_METADATA(IID QQmlEngineExtensionInterface_iid)

public:
  explicit KarchyFilesPlugin(QObject *parent = nullptr) : QQmlEngineExtensionPlugin(parent) {
    volatile auto registration = &qml_register_types_Karchy_Files;
    Q_UNUSED(registration);
  }

  void initializeEngine(QQmlEngine *engine, const char *) override {
    if (!engine->imageProvider(QStringLiteral("files-thumb")))
      engine->addImageProvider(QStringLiteral("files-thumb"), new ThumbnailProvider);
  }
};

#include "plugin.moc"
