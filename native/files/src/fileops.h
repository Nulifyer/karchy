#pragma once

#include <QMutex>
#include <QObject>
#include <QVariant>
#include <QWaitCondition>
#include <QtQml/qqmlregistration.h>
#include <atomic>
#include <functional>
#include <memory>

class QClipboard;

// What the explorer does to files, and what it knows about places. Copies,
// moves, the Trash and deletes run as jobs on their own threads, each with
// its progress, a question when a name is already taken, and Cancel. The last
// operations can be undone. Also the file clipboard, in the formats other
// file managers and browsers read.
class FileOps : public QObject {
  Q_OBJECT
  QML_ELEMENT
  QML_SINGLETON

  Q_PROPERTY(QVariantList jobs READ jobs NOTIFY jobsChanged)
  Q_PROPERTY(bool canUndo READ canUndo NOTIFY undoChanged)
  Q_PROPERTY(QString undoText READ undoText NOTIFY undoChanged)
  Q_PROPERTY(bool clipboardHasFiles READ clipboardHasFiles NOTIFY clipboardChanged)
  Q_PROPERTY(bool clipboardIsCut READ clipboardIsCut NOTIFY clipboardChanged)
  Q_PROPERTY(QStringList clipboardLocations READ clipboardLocations NOTIFY clipboardChanged)
  Q_PROPERTY(QString home READ home CONSTANT)

public:
  explicit FileOps(QObject *parent = nullptr);
  ~FileOps() override;

  struct Job;

  QVariantList jobs() const;
  bool canUndo() const { return !m_undo.isEmpty(); }
  QString undoText() const;
  bool clipboardHasFiles() const { return !m_clipLocations.isEmpty(); }
  bool clipboardIsCut() const { return m_clipCut; }
  QStringList clipboardLocations() const { return m_clipLocations; }
  QString home() const;

  // Jobs. Each returns the job's id.
  Q_INVOKABLE int copy(const QStringList &sources, const QString &destination);
  Q_INVOKABLE int move(const QStringList &sources, const QString &destination);
  Q_INVOKABLE int trash(const QStringList &locations);
  Q_INVOKABLE int deleteForever(const QStringList &locations);
  // Files in the Trash back where they were.
  Q_INVOKABLE int restore(const QStringList &trashedPaths);
  Q_INVOKABLE int emptyTrash();
  // An archive's files (D-208, through libarchive): `here` puts them beside
  // it, in a new folder named after it unless the archive holds one item
  // whose name is free there; otherwise into `destination`, made when
  // missing. A name already taken is asked about as a copy's is; a
  // protected archive asks for its password (a question of kind
  // "password", answered with resolve(id, password)). The folder the files
  // went into is the first of jobFinished's `touched`.
  Q_INVOKABLE int extract(const QString &archive, const QString &destination, bool here);
  // Files and folders into a new ZIP archive at `archive`, numbered when the
  // name is taken ("Name (2).zip"); the archive made is the first of
  // jobFinished's `touched`.
  Q_INVOKABLE int compress(const QStringList &sources, const QString &archive);
  // An archive's name without its archive extensions ("photos.tar.gz" ->
  // "photos").
  Q_INVOKABLE QString archiveStem(const QString &location) const;
  Q_INVOKABLE void cancel(int id);
  Q_INVOKABLE void dismiss(int id);
  // The answer to a job's question about a name already taken:
  // "replace", "skip" or "both"; `forAll` answers the rest the same way.
  Q_INVOKABLE void resolve(int id, const QString &choice, bool forAll);
  // The last operation undone, as a job; its id, or 0 when there is none.
  Q_INVOKABLE int undo();

  // Quick operations and questions, on the background threads (they can
  // wait on a disk or a server). Each returns its id at once; `answered(id,
  // result)` brings the result.
  // Rename: { error, location } (the new location).
  Q_INVOKABLE int rename(const QString &location, const QString &newName);
  // A new folder or file in `parent`, named after `name` and numbered when
  // the name is taken: { error, location }.
  Q_INVOKABLE int makeFolder(const QString &parent, const QString &name);
  Q_INVOKABLE int makeFile(const QString &parent, const QString &name, const QString &templatePath);
  // Whether a location is there, and a folder: { exists, isDir }.
  Q_INVOKABLE int lookup(const QString &location);
  // Why the last copy or move was refused before it started.
  Q_INVOKABLE QString lastError() const { return m_lastError; }

  // The clipboard.
  Q_INVOKABLE void setClipboard(const QStringList &locations, bool cut);
  Q_INVOKABLE void clearClipboard();
  Q_INVOKABLE void copyText(const QString &text);

  // Places and names.
  // A typed or pasted address as a location: "~/x", a path, file://, smb://,
  // \\server\share. "" when it isn't one.
  Q_INVOKABLE QString normalize(const QString &text) const;
  Q_INVOKABLE QString parentOf(const QString &location) const;
  Q_INVOKABLE QString nameOf(const QString &location) const;
  Q_INVOKABLE QString localPath(const QString &location) const;
  Q_INVOKABLE QString uriOf(const QString &location) const;
  // The XDG folder of a kind: "DOWNLOAD", "PICTURES", "TEMPLATES", ...
  Q_INVOKABLE QString userDir(const QString &kind) const;
  Q_INVOKABLE QVariantList templates() const;
  // Free and total bytes of the volume a location is on: { free, size } or {}.
  Q_INVOKABLE QVariantMap space(const QString &location) const;
  // Writes what the filesystem under `location` holds in memory (syncfs) on
  // a background thread, then answers with `answered(id, {})`: btrfs counts
  // what a copy took only once it is written, so the free space read before
  // that is the old figure. Local filesystems only; -1 for the others.
  Q_INVOKABLE int settle(const QString &location);
  // The volume's own folder a location is on, when it isn't the system's:
  // { root, name } or {}.
  Q_INVOKABLE QVariantMap volumeOf(const QString &location) const;
  // Two locations on the same filesystem: a drop there moves, elsewhere copies.
  Q_INVOKABLE bool sameDevice(const QString &a, const QString &b) const;
  Q_INVOKABLE QString urisText(const QStringList &locations) const;
  Q_INVOKABLE QStringList fromUris(const QVariant &urls) const;
  // The keyboard's modifiers now: what a drop does depends on them.
  Q_INVOKABLE int modifiers() const;

  // Called from job threads.
  void post(Job *job);
  void finished(Job *job);

Q_SIGNALS:
  // A quick operation or question ended.
  void answered(int id, const QVariantMap &result);
  void jobsChanged();
  void undoChanged();
  void clipboardChanged();
  // A job ended: what it did, in a sentence, and the folders it changed.
  // `result`: { handled } how many of a copy's, move's or trash's sources it
  // did (none when every one was skipped), { undoable } whether it added an
  // Undo step, { landed } where a copy's or move's sources went, each by its
  // final name.
  void jobFinished(int id, bool ok, const QString &message, const QStringList &touched, const QVariantMap &result);

private:
  int start(std::shared_ptr<Job> job);
  // `work` on a background thread, then `then` with its result on this one
  // (to record what Undo needs) before `answered`.
  int later(std::function<QVariantMap()> work, std::function<void(const QVariantMap &)> then = {});
  void readClipboard();

  QList<std::shared_ptr<Job>> m_jobs;
  int m_nextId = 1;
  QString m_lastError;
  struct UndoStep {
    QString text;
    QString kind;  // "move", "copy", "trash", "rename", "create"
    QList<QPair<QString, QString>> pairs;  // from, to
  };
  QList<UndoStep> m_undo;
  QStringList m_clipLocations;
  bool m_clipCut = false;
  friend struct Job;
};
