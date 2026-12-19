#pragma once

#include "entry.h"

#include <QAbstractListModel>
#include <QElapsedTimer>
#include <QFileSystemWatcher>
#include <QHash>
#include <QSet>
#include <QTimer>
#include <QtQml/qqmlregistration.h>
#include <memory>

// One folder as the window shows it: read, sorted and filtered on a worker
// thread, then handed to the view. A change on disk is applied as rows
// inserted, removed or changed, so the view keeps its place and selection.
// Selection lives here, by name, so it survives sorting and live updates.
class FolderModel : public QAbstractListModel {
  Q_OBJECT
  QML_ELEMENT

  Q_PROPERTY(QString location READ location WRITE setLocation NOTIFY locationChanged)
  Q_PROPERTY(Status status READ status NOTIFY statusChanged)
  Q_PROPERTY(QString errorText READ errorText NOTIFY statusChanged)
  Q_PROPERTY(int count READ rowCount NOTIFY countChanged)
  // Everything in the folder, hidden files included, before the filter.
  Q_PROPERTY(int totalCount READ totalCount NOTIFY countChanged)
  Q_PROPERTY(int hiddenCount READ hiddenCount NOTIFY countChanged)
  Q_PROPERTY(bool showHidden READ showHidden WRITE setShowHidden NOTIFY arrangeChanged)
  // How the rows are sorted. While a search shows, its own sort, which
  // starts at "relevance" (best match first, SearchQuery::score) and
  // follows a column chosen during it; the folder's own sort comes back
  // when it ends.
  Q_PROPERTY(QString sortKey READ sortKey WRITE setSortKey NOTIFY arrangeChanged)
  Q_PROPERTY(bool sortDescending READ sortDescending WRITE setSortDescending NOTIFY arrangeChanged)
  // The folder's own sort, the one kept for it, during a search too.
  Q_PROPERTY(QString folderSortKey READ folderSortKey NOTIFY arrangeChanged)
  Q_PROPERTY(bool folderSortDescending READ folderSortDescending NOTIFY arrangeChanged)
  // What the search box has, read as SearchQuery reads it: the rows shown
  // are those it matches.
  Q_PROPERTY(QString filter READ filter WRITE setFilter NOTIFY arrangeChanged)
  // A picker's file type: [{ type: 0 glob | 1 MIME type, pattern }]; files
  // that match none are left out (folders stay). Empty: every file.
  Q_PROPERTY(QVariantList types READ types WRITE setTypes NOTIFY arrangeChanged)
  // Folders only (a picker choosing a folder).
  Q_PROPERTY(bool dirsOnly READ dirsOnly WRITE setDirsOnly NOTIFY arrangeChanged)
  // What Disk usage measured: each item's size on the disk by name, folders
  // included. Those sizes then stand for the listed ones, and the rows sort
  // by size with folders among the files. Empty: the sizes listed.
  Q_PROPERTY(QVariantMap used READ used WRITE setUsed NOTIFY usedChanged)
  // Not "" while the rows are the files under the folder that match this
  // (SearchQuery), rather than the folder itself. Changed during a search,
  // the rows that still match stay: one that only narrows it (a word made
  // longer, a word added) needs no new search, any other starts one once
  // typing pauses.
  Q_PROPERTY(QString search READ search WRITE setSearch NOTIFY searchChanged)
  // The search is still looking.
  Q_PROPERTY(bool searching READ searching NOTIFY searchChanged)
  // It stopped at the most it shows.
  Q_PROPERTY(bool searchLimited READ searchLimited NOTIFY searchChanged)
  Q_PROPERTY(int selectedCount READ selectedCount NOTIFY selectionChanged)
  Q_PROPERTY(qint64 selectedSize READ selectedSize NOTIFY selectionChanged)
  Q_PROPERTY(int selectedFolders READ selectedFolders NOTIFY selectionChanged)
  Q_PROPERTY(bool isTrash READ isTrash NOTIFY locationChanged)
  Q_PROPERTY(bool isLocal READ isLocal NOTIFY locationChanged)
  // How long the last read took, for the window's own checks.
  Q_PROPERTY(int loadMs READ loadMs NOTIFY statusChanged)
  // Whether this person can add, rename and remove items here (Listing's
  // `writable`), as of the last read.
  Q_PROPERTY(bool writable READ writable NOTIFY writableChanged)

public:
  // How the rows are picked and ordered, as a worker thread is handed them.
  struct ArrangeOptions {
    bool showHidden;
    QString key;
    bool desc;
    QString filter;
    bool trash;
    // A picker's file type ([{ type: 0 glob | 1 MIME, pattern }], empty for
    // every file) and its folder-only mode.
    QVariantList types;
    bool dirsOnly = false;
    QHash<QString, qint64> used;
    bool operator==(const ArrangeOptions &) const = default;
  };

  enum Status { Idle, Loading, Ready, Failed, NeedsMount, NotFound };
  Q_ENUM(Status)

  enum Role {
    NameRole = Qt::UserRole + 1, PathRole, UriRole, OpenRole, IsDirRole, IsLinkRole, BrokenRole, HiddenRole,
    SizeRole, ModifiedRole, MimeRole, KindRole, TypeNameRole, SelectedRole, OrigPathRole, DeletedRole,
    MountableRole, FolderRole, ExecutableRole, KeyRole, SizedRole
  };

  explicit FolderModel(QObject *parent = nullptr);
  ~FolderModel() override;

  int rowCount(const QModelIndex &parent = {}) const override;
  QVariant data(const QModelIndex &index, int role) const override;
  QHash<int, QByteArray> roleNames() const override;

  QString location() const { return m_location; }
  void setLocation(const QString &location);
  Status status() const { return m_status; }
  QString errorText() const { return m_error; }
  int totalCount() const { return m_all ? m_all->size() : 0; }
  int hiddenCount() const { return m_hiddenCount; }
  bool showHidden() const { return m_showHidden; }
  void setShowHidden(bool v);
  QString sortKey() const { return m_search.isEmpty() ? m_sortKey : m_searchKey; }
  void setSortKey(const QString &v);
  bool sortDescending() const { return m_search.isEmpty() ? m_desc : m_searchDesc; }
  void setSortDescending(bool v);
  QString folderSortKey() const { return m_sortKey; }
  bool folderSortDescending() const { return m_desc; }
  QString filter() const { return m_filter; }
  void setFilter(const QString &v);
  QVariantList types() const { return m_types; }
  void setTypes(const QVariantList &v);
  bool dirsOnly() const { return m_dirsOnly; }
  void setDirsOnly(bool v);
  QVariantMap used() const;
  void setUsed(const QVariantMap &v);
  QString search() const { return m_search; }
  void setSearch(const QString &v);
  bool searching() const { return m_searching; }
  bool searchLimited() const { return m_searchLimited; }
  int selectedCount() const { return m_selected.size(); }
  qint64 selectedSize() const;
  int selectedFolders() const;
  bool isTrash() const;
  bool isLocal() const;
  int loadMs() const { return m_loadMs; }
  bool writable() const { return m_writable; }

  Q_INVOKABLE void reload();
  // The folder's own sort, the one kept for it, also during a search (where
  // sortKey is the search's).
  Q_INVOKABLE void setFolderSort(const QString &key, bool desc);
  Q_INVOKABLE QVariantMap get(int row) const;
  Q_INVOKABLE int indexOfName(const QString &name) const;
  // Type-to-find: the next row from `from` whose name starts with `prefix`.
  Q_INVOKABLE int findPrefix(const QString &prefix, int from) const;

  Q_INVOKABLE bool isSelected(int row) const;
  Q_INVOKABLE void select(int row, bool on);
  Q_INVOKABLE void toggle(int row);
  Q_INVOKABLE void selectOnly(int row);
  Q_INVOKABLE void selectRange(int from, int to, bool keep);
  Q_INVOKABLE void selectAll();
  Q_INVOKABLE void clearSelection();
  Q_INVOKABLE void selectNames(const QStringList &names);
  // A selection box being drawn: what it does to the selection there was as
  // it began, then each time it changes the files it covers (rows and columns
  // of the view; a list has one column), and Escape, which puts that
  // selection back.
  enum BandMode { BandReplace, BandAdd, BandToggle };
  Q_ENUM(BandMode)
  Q_INVOKABLE void bandBegin(int mode);
  Q_INVOKABLE void bandSelect(int firstRow, int lastRow, int firstColumn, int lastColumn, int columns);
  Q_INVOKABLE void bandCancel();
  // Each selected file's location: its local path where it has one, else
  // its URI. In the order the view shows them.
  Q_INVOKABLE QStringList selectedLocations() const;
  Q_INVOKABLE QStringList selectedNames() const;
  Q_INVOKABLE QVariantList selectedEntries() const;

Q_SIGNALS:
  void locationChanged();
  void statusChanged();
  void writableChanged();
  void countChanged();
  void arrangeChanged();
  void usedChanged();
  void searchChanged();
  void selectionChanged();
  // A read finished; `fresh` when it was a new location, not a refresh.
  void loaded(bool fresh);

private:
  struct Arranged;
  void startRead(bool fresh);
  // `keep`: the rows shown that match the search stay while it looks.
  void startSearch(bool keep);
  // The rows that match the search as it is now, the others gone.
  void narrow();
  ArrangeOptions options() const;
  void arrange();
  void applyReset(QVector<Entry> rows, quint64 generation);
  void applyDiff(QVector<Entry> rows);
  void rebuildIndex();
  void setStatus(Status s, const QString &error = {});
  void watch();
  void emitRow(int row, const QVector<int> &roles);
  void setSelection(const QSet<QString> &next);
  QString typeName(const QString &mime) const;

  QString m_location;
  Status m_status = Idle;
  QString m_error;
  bool m_showHidden = false;
  QString m_sortKey = QStringLiteral("name");
  bool m_desc = false;
  QString m_filter;
  QVariantList m_types;
  bool m_dirsOnly = false;
  QHash<QString, qint64> m_used;
  QString m_search;
  SearchQuery::Query m_query;
  QString m_searchKey = QStringLiteral("relevance");
  bool m_searchDesc = false;
  // The next result's place, and what this search has found so far.
  int m_seq = 0;
  QSet<QString> m_searchSeen;
  // The rows are search results, in their order, not the folder's.
  bool m_resultsShown = false;
  QTimer m_searchDelay;
  bool m_searching = false;
  bool m_searchLimited = false;
  int m_hiddenCount = 0;
  int m_loadMs = 0;
  bool m_writable = true;

  std::shared_ptr<const QVector<Entry>> m_all;
  QVector<Entry> m_rows;
  QHash<QString, int> m_rowOf;
  QSet<QString> m_selected;
  int m_bandMode = BandReplace;
  QSet<QString> m_bandBefore;
  mutable QHash<QString, QString> m_typeNames;

  quint64 m_generation = 0;
  quint64 m_arrangeGeneration = 0;
  QElapsedTimer m_burst;
  std::shared_ptr<std::atomic<bool>> m_cancel;
  QFileSystemWatcher m_watcher;
  QTimer m_changed;
};
