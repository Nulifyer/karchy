#include "devicemodel.h"

DeviceModel::DeviceModel(QObject *parent) : KeyedRows<DeviceRow>(parent) {}

QHash<int, QByteArray> DeviceModel::roleNames() const {
  return {{IdRole, "id"},       {KindRole, "kind"},   {NameRole, "name"},    {ProductRole, "product"},
          {ValueRole, "value"}, {FactsRole, "facts"}, {SeriesRole, "series"}};
}

QVariant DeviceModel::data(const QModelIndex &index, int role) const {
  if (!index.isValid() || index.row() >= m_rows.size()) return {};
  const DeviceRow &r = m_rows[index.row()];
  switch (role) {
  case IdRole: return r.key;
  case KindRole: return r.kind;
  case NameRole: return r.name;
  case ProductRole: return r.product;
  case ValueRole: return r.value;
  case FactsRole: return r.facts;
  case SeriesRole: return r.series;
  }
  return {};
}

QVariantMap DeviceModel::get(const QString &id) const {
  for (const DeviceRow &r : m_rows)
    if (r.key == id)
      return {{QStringLiteral("id"), r.key},       {QStringLiteral("kind"), r.kind},
              {QStringLiteral("name"), r.name},    {QStringLiteral("product"), r.product},
              {QStringLiteral("value"), r.value},  {QStringLiteral("facts"), r.facts},
              {QStringLiteral("series"), r.series}};
  return {};
}

void DeviceModel::setDevices(const QVector<DeviceData> &devices) {
  QVector<DeviceRow> next;
  next.reserve(devices.size());
  for (const DeviceData &d : devices) next << DeviceRow{d.id, d.kind, d.name, d.model, d.series, d.value, d.facts};
  const int before = int(m_rows.size());
  apply(next);
  if (m_rows.size() != before) Q_EMIT countChanged();
}
