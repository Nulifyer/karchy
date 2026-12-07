#include <QQmlEngineExtensionPlugin>

extern void qml_register_types_Karchy_TaskManager();

class KarchyTaskManagerPlugin : public QQmlEngineExtensionPlugin {
  Q_OBJECT
  Q_PLUGIN_METADATA(IID QQmlEngineExtensionInterface_iid)

public:
  explicit KarchyTaskManagerPlugin(QObject *parent = nullptr) : QQmlEngineExtensionPlugin(parent) {
    volatile auto registration = &qml_register_types_Karchy_TaskManager;
    Q_UNUSED(registration);
  }
};

#include "plugin.moc"
