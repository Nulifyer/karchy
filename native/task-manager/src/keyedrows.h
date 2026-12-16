#pragma once

#include <QAbstractListModel>
#include <QHash>
#include <QSet>
#include <QVector>

// A list model whose rows are known by a key, updated by handing it the new
// rows: what left is removed, what came is inserted, a new order is one
// layout change, and changed values are dataChanged. Never a reset after
// the first fill, so a view keeps its delegates, its place and whatever it
// holds by key. Row needs a QString `key` and operator==.
template <typename Row> class KeyedRows : public QAbstractListModel {
public:
  using QAbstractListModel::QAbstractListModel;
  int rowCount(const QModelIndex &parent = {}) const override { return parent.isValid() ? 0 : int(m_rows.size()); }

protected:
  void apply(QVector<Row> next) {
    // A key names one row: of rows that repeat one, the first is kept. (The
    // passes below index m_rows by `next`'s positions, which holds only
    // while each key is there once.)
    QSet<QString> seen;
    seen.reserve(next.size());
    int kept = 0;
    for (int i = 0; i < next.size(); i++) {
      if (seen.contains(next[i].key)) continue;
      seen.insert(next[i].key);
      if (kept != i) next[kept] = std::move(next[i]);
      kept++;
    }
    next.resize(kept);

    QHash<QString, int> at;
    at.reserve(next.size());
    for (int i = 0; i < next.size(); i++) at.insert(next[i].key, i);

    // Rows that left, from the end, in runs.
    for (int i = int(m_rows.size()) - 1; i >= 0;) {
      if (at.contains(m_rows[i].key)) {
        i--;
        continue;
      }
      int first = i;
      while (first > 0 && !at.contains(m_rows[first - 1].key)) first--;
      beginRemoveRows({}, first, i);
      m_rows.remove(first, i - first + 1);
      endRemoveRows();
      i = first - 1;
    }

    // The rows that stay, in their new order: one layout change. A view
    // reads it as a sort (VerticalSortHint), so its delegates are kept.
    bool moved = false;
    for (int i = 1; i < m_rows.size() && !moved; i++) moved = at.value(m_rows[i - 1].key) > at.value(m_rows[i].key);
    if (moved) {
      const QList<QPersistentModelIndex> none;
      Q_EMIT layoutAboutToBeChanged(none, QAbstractItemModel::VerticalSortHint);
      QVector<Row> sorted = m_rows;
      std::stable_sort(sorted.begin(), sorted.end(), [&](const Row &a, const Row &b) { return at.value(a.key) < at.value(b.key); });
      QHash<QString, int> newRow;
      for (int i = 0; i < sorted.size(); i++) newRow.insert(sorted[i].key, i);
      const QModelIndexList from = persistentIndexList();
      QModelIndexList to;
      to.reserve(from.size());
      for (const QModelIndex &idx : from) {
        const int r = idx.row() >= 0 && idx.row() < m_rows.size() ? newRow.value(m_rows[idx.row()].key, -1) : -1;
        to << (r >= 0 ? index(r, idx.column()) : QModelIndex());
      }
      m_rows = sorted;
      changePersistentIndexList(from, to);
      Q_EMIT layoutChanged(none, QAbstractItemModel::VerticalSortHint);
    }

    // Rows that came, where they belong, in runs.
    QSet<QString> have;
    have.reserve(m_rows.size());
    for (const Row &r : std::as_const(m_rows)) have.insert(r.key);
    for (int i = 0; i < next.size();) {
      if (have.contains(next[i].key)) {
        i++;
        continue;
      }
      int last = i;
      while (last + 1 < next.size() && !have.contains(next[last + 1].key)) last++;
      beginInsertRows({}, i, last);
      for (int j = i; j <= last; j++) m_rows.insert(j, next[j]);
      endInsertRows();
      i = last + 1;
    }

    // Values, in runs of changed rows.
    for (int i = 0; i < next.size();) {
      if (m_rows[i] == next[i]) {
        i++;
        continue;
      }
      int last = i;
      while (last + 1 < next.size() && !(m_rows[last + 1] == next[last + 1])) last++;
      for (int j = i; j <= last; j++) m_rows[j] = next[j];
      Q_EMIT dataChanged(index(i), index(last));
      i = last + 1;
    }
  }

  QVector<Row> m_rows;
};
