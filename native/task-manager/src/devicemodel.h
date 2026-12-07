#pragma once

#include "keyedrows.h"
#include "snapshot.h"

#include <QtQml/qqmlregistration.h>

struct DeviceRow {
  QString key, kind, name, product, series;
  double value = -1;
  QVariantList facts;
  bool operator==(const DeviceRow &) const = default;
};

// Performance's device list: CPU, memory, each disk, each connected
// adapter, each GPU, and fans where the computer reports them. Devices come
// and go as rows inserted and removed.
class DeviceModel : public KeyedRows<DeviceRow> {
  Q_OBJECT
  QML_ELEMENT
  QML_UNCREATABLE("The sampler's devices")

  Q_PROPERTY(int count READ rowCount NOTIFY countChanged)

public:
  enum Role { IdRole = Qt::UserRole + 1, KindRole, NameRole, ProductRole, ValueRole, FactsRole, SeriesRole };

  explicit DeviceModel(QObject *parent = nullptr);

  QVariant data(const QModelIndex &index, int role) const override;
  QHash<int, QByteArray> roleNames() const override;

  // The device's roles as a map, {} when it is gone.
  Q_INVOKABLE QVariantMap get(const QString &id) const;

  void setDevices(const QVector<DeviceData> &devices);

Q_SIGNALS:
  void countChanged();
};
