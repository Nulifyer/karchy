#include "diskusage.h"

#include <QCoreApplication>
#include <QFile>
#include <QPointer>
#include <QSet>
#include <QThread>
#include <QThreadPool>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <climits>
#include <condition_variable>
#include <functional>
#include <mutex>
#include <set>
#include <string>
#include <string_view>
#include <unordered_map>
#include <vector>

#include <dirent.h>
#include <fcntl.h>
#include <linux/btrfs.h>
#include <linux/magic.h>
#include <sys/ioctl.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <sys/statfs.h>
#include <sys/syscall.h>
#include <unistd.h>

namespace {

constexpr quint32 None = UINT32_MAX;
// A file under this many bytes is counted in its folder and not kept by
// name: a drive's million small files would take memory and never be drawn.
constexpr qint64 KeptFile = 128 << 10;
constexpr int Threads = 4;

// Measuring has threads of its own, so a whole drive never holds the ones
// that list folders or answer the window's questions, and they give way to
// everything else the computer does.
QThreadPool *usagePool() {
  static QThreadPool *pool = [] {
    auto *p = new QThreadPool;
    p->setMaxThreadCount(Threads * 2);
    return p;
  }();
  return pool;
}

enum Flag : quint8 {
  Dir = 1,
  Unreadable = 2,  // couldn't be opened
  Elsewhere = 4,   // another drive, or a snapshot: not measured
};

struct Node {
  quint32 parent = None;
  quint32 first = None;  // its first child
  quint32 next = None;   // the next child of its parent
  quint32 name = 0;      // where its name starts in Tree::names
  quint16 length = 0;
  quint8 flags = 0;
  // Everything under it, itself included when it is a file.
  quint32 files = 0;
  quint32 folders = 0;
  quint32 unreadable = 0;
  qint64 bytes = 0;
};

// The mounts that aren't the measured folder's own drive, by folder: those
// aren't opened at all, as opening one can wait for a server (an automount).
struct Mounts {
  QSet<QByteArray> others;
};

QByteArray unescaped(const QByteArray &s) {
  QByteArray out;
  for (int i = 0; i < s.size(); ++i) {
    if (s[i] == '\\' && i + 3 < s.size()) {
      bool ok = false;
      const int c = s.mid(i + 1, 3).toInt(&ok, 8);
      if (ok) { out += char(c); i += 3; continue; }
    }
    out += s[i];
  }
  return out;
}

bool under(const QByteArray &path, const QByteArray &folder) {
  return path == folder || folder == "/" || (path.startsWith(folder) && path.size() > folder.size() && path[folder.size()] == '/');
}

Mounts mountsFor(const QByteArray &root) {
  Mounts m;
  QFile f(QStringLiteral("/proc/self/mountinfo"));
  if (!f.open(QIODevice::ReadOnly)) return m;
  // The last mount on a folder is the one seen there.
  QHash<QByteArray, QByteArray> device;
  QByteArray own;
  int longest = -1;
  for (const auto &line : f.readAll().split('\n')) {
    const auto parts = line.split(' ');
    if (parts.size() < 5) continue;
    const QByteArray point = unescaped(parts[4]);
    device.insert(point, parts[2]);
    if (under(root, point) && point.size() >= longest) { longest = point.size(); own = parts[2]; }
  }
  for (auto it = device.begin(); it != device.end(); ++it)
    if (it.value() != own) m.others.insert(it.key());
  return m;
}

// A read-only btrfs subvolume: a snapshot. Its files are the ones already
// counted where they are now.
bool isSnapshot(int fd) {
  __u64 flags = 0;
  return ioctl(fd, BTRFS_IOC_SUBVOL_GETFLAGS, &flags) == 0 && (flags & BTRFS_SUBVOL_RDONLY);
}

struct Kid {
  std::string name;
  bool dir = false;
  qint64 bytes = 0;
};

struct Listed {
  std::vector<Kid> kids;  // folders, and files kept by name
  qint64 smallBytes = 0;
  quint32 smallFiles = 0;
};

using FileId = std::pair<dev_t, ino_t>;

}

struct DiskUsage::Tree {
  std::vector<Node> nodes;
  std::string names;

  quint32 add(quint32 parent, const char *name, size_t length, quint8 flags) {
    Node n;
    n.parent = parent;
    n.name = quint32(names.size());
    n.length = quint16(length);
    n.flags = flags;
    names.append(name, length);
    const quint32 id = quint32(nodes.size());
    if (parent != None) {
      n.next = nodes[parent].first;
      nodes[parent].first = id;
    }
    nodes.push_back(n);
    return id;
  }

  std::string_view nameOf(quint32 id) const { return {names.data() + nodes[id].name, nodes[id].length}; }

  // Adds each item's figures to the folder it is in. A child always comes
  // after its folder.
  void sum() {
    for (size_t i = nodes.size(); i-- > 1;) {
      Node &p = nodes[nodes[i].parent];
      const Node &n = nodes[i];
      p.bytes += n.bytes;
      p.files += n.files;
      p.folders += n.folders + ((n.flags & Dir) ? 1 : 0);
      p.unreadable += n.unreadable;
    }
  }

  // `other`, already summed, as the child `name` of `parent`: the folder
  // measured again after a change.
  quint32 graft(quint32 parent, const Tree &other, const std::string &name) {
    const quint32 base = quint32(nodes.size());
    const quint32 text = quint32(names.size());
    names += other.names;
    for (Node n : other.nodes) {
      if (n.parent != None) n.parent += base;
      if (n.first != None) n.first += base;
      if (n.next != None) n.next += base;
      n.name += text;
      nodes.push_back(n);
    }
    Node &top = nodes[base];
    top.name = quint32(names.size());
    top.length = quint16(name.size());
    names += name;
    top.parent = parent;
    top.next = nodes[parent].first;
    nodes[parent].first = base;
    return base;
  }
};

// One measurement: folders waiting to be read, taken by several threads.
struct DiskUsage::Scan {
  struct Task {
    std::string path;
    quint32 node;
    dev_t dev;
  };

  std::atomic<bool> cancel{false};
  std::atomic<qint64> files{0};
  std::atomic<qint64> bytes{0};
  std::atomic<qint64> lastReport{0};
  std::function<void()> report;

  std::mutex lock;
  std::condition_variable more;
  std::vector<Task> waiting;
  int busy = 0;
  std::shared_ptr<Tree> tree = std::make_shared<Tree>();
  std::set<FileId> seenLinks;
  std::set<FileId> seenFolders;

  Mounts mounts;
  bool apparent = false;  // a filesystem that doesn't say what files take

  // What `fd` holds (it is closed here).
  Listed list(int fd) {
    Listed out;
    DIR *d = fdopendir(fd);
    if (!d) { ::close(fd); return out; }
    while (struct dirent *de = readdir(d)) {
      if (cancel.load(std::memory_order_relaxed)) break;
      const char *n = de->d_name;
      if (n[0] == '.' && (n[1] == 0 || (n[1] == '.' && n[2] == 0))) continue;
      if (de->d_type == DT_DIR) { out.kids.push_back({n, true, 0}); continue; }
      struct stat st;
      if (fstatat(dirfd(d), n, &st, AT_SYMLINK_NOFOLLOW | AT_NO_AUTOMOUNT) != 0) continue;
      if (S_ISDIR(st.st_mode)) { out.kids.push_back({n, true, 0}); continue; }
      qint64 used = apparent ? qint64(st.st_size) : qint64(st.st_blocks) * 512;
      if (st.st_nlink > 1) {
        std::lock_guard<std::mutex> hold(lock);
        if (!seenLinks.insert({st.st_dev, st.st_ino}).second) used = 0;
      }
      if (used >= KeptFile || st.st_size >= KeptFile) out.kids.push_back({n, false, used});
      else { out.smallBytes += used; ++out.smallFiles; }
      files.fetch_add(1, std::memory_order_relaxed);
      bytes.fetch_add(used, std::memory_order_relaxed);
    }
    closedir(d);
    return out;
  }

  // Reads one folder; what is in it goes into the tree, its folders wait.
  void read(const Task &task, bool top) {
    quint8 flag = 0;
    Listed listed;
    dev_t dev = task.dev;
    if (!top && mounts.others.contains(QByteArray::fromRawData(task.path.data(), int(task.path.size())))) flag = Elsewhere;
    else {
      // Only the folder asked for may be a link.
      const int fd = ::open(task.path.c_str(), O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NONBLOCK | (top ? 0 : O_NOFOLLOW));
      struct stat st;
      if (fd < 0) flag = Unreadable;
      else if (fstat(fd, &st) != 0) { ::close(fd); flag = Unreadable; }
      else {
        bool again;
        {
          std::lock_guard<std::mutex> hold(lock);
          again = !seenFolders.insert({st.st_dev, st.st_ino}).second;
        }
        if (again || (!top && st.st_dev != dev && isSnapshot(fd))) { ::close(fd); flag = Elsewhere; }
        else { dev = st.st_dev; listed = list(fd); }
      }
    }
    std::lock_guard<std::mutex> hold(lock);
    Node &n = tree->nodes[task.node];
    n.flags |= flag;
    n.unreadable = flag == Unreadable ? 1 : 0;
    n.bytes = listed.smallBytes;
    n.files = listed.smallFiles;
    for (const auto &kid : listed.kids) {
      const quint32 id = tree->add(task.node, kid.name.data(), kid.name.size(), kid.dir ? Dir : 0);
      if (!kid.dir) { tree->nodes[id].bytes = kid.bytes; tree->nodes[id].files = 1; continue; }
      std::string path = task.path;
      if (path.back() != '/') path += '/';
      waiting.push_back({path + kid.name, id, dev});
      more.notify_one();
    }
  }

  // Sets the folder to measure, its real path.
  void begin(const std::string &path) {
    mounts = mountsFor(QByteArray::fromStdString(path));
    struct statfs fs;
    apparent = statfs(path.c_str(), &fs) == 0 && fs.f_type == FUSE_SUPER_MAGIC;
    tree->add(None, "", 0, Dir);
    waiting.push_back({path, 0, 0});
  }

  // Takes folders until none are left and no other thread can add one.
  // True for the thread that read the last.
  bool run() {
    std::unique_lock<std::mutex> hold(lock);
    while (true) {
      more.wait(hold, [this] { return !waiting.empty() || busy == 0 || cancel.load(); });
      if (cancel.load()) { more.notify_all(); return false; }
      if (waiting.empty()) return false;
      const Task task = std::move(waiting.back());
      waiting.pop_back();
      ++busy;
      hold.unlock();
      read(task, task.node == 0);
      if (report) {
        const qint64 now = std::chrono::duration_cast<std::chrono::milliseconds>(std::chrono::steady_clock::now().time_since_epoch()).count();
        qint64 last = lastReport.load();
        if (now - last >= 150 && lastReport.compare_exchange_strong(last, now)) report();
      }
      hold.lock();
      if (--busy == 0 && waiting.empty()) {
        more.notify_all();
        return !cancel.load();
      }
    }
  }
};

namespace {

std::string realPath(const QString &location) {
  char *real = ::realpath(QFile::encodeName(location).constData(), nullptr);
  std::string out = real ? std::string(real) : QFile::encodeName(location).toStdString();
  ::free(real);
  return out;
}

void giveWay() { setpriority(PRIO_PROCESS, id_t(syscall(SYS_gettid)), 10); }

QString decoded(std::string_view name) { return QFile::decodeName(QByteArray(name.data(), int(name.size()))); }

struct Item {
  quint32 node;  // None: the items too small to draw
  qint64 bytes;
  quint32 more;
};

struct Area { double x, y, w, h; };

// Squarified treemap (Bruls, Huizing and van Wijk): rows of blocks as near
// to square as they come, largest first.
std::vector<Area> squarify(const std::vector<Item> &items, Area in) {
  std::vector<Area> out(items.size(), Area{0, 0, 0, 0});
  double total = 0;
  for (const auto &i : items) total += double(i.bytes);
  if (total <= 0 || in.w <= 0 || in.h <= 0) return out;
  const double scale = in.w * in.h / total;
  size_t at = 0;
  while (at < items.size()) {
    const double side = std::min(in.w, in.h);
    if (side <= 0) break;
    double sum = 0, best = 0;
    size_t end = at;
    while (end < items.size()) {
      const double next = sum + double(items[end].bytes) * scale;
      // The row's first is its largest; the one being added, its smallest.
      const double large = double(items[at].bytes) * scale, small = double(items[end].bytes) * scale;
      const double worst = std::max(side * side * large / (next * next), small > 0 ? next * next / (side * side * small) : 1e9);
      if (end > at && worst > best) break;
      best = worst;
      sum = next;
      ++end;
    }
    const double thick = std::min(sum / side, in.w >= in.h ? in.w : in.h);
    double along = 0;
    for (size_t i = at; i < end; ++i) {
      const double length = sum > 0 ? side * double(items[i].bytes) * scale / sum : 0;
      out[i] = in.w >= in.h ? Area{in.x, in.y + along, thick, length} : Area{in.x + along, in.y, length, thick};
      along += length;
    }
    if (in.w >= in.h) { in.x += thick; in.w -= thick; }
    else { in.y += thick; in.h -= thick; }
    at = end;
  }
  return out;
}

struct Drawing {
  const DiskUsage::Tree &tree;
  double gap, header, least;
  QVariantList out;

  // Past this many blocks folders stay closed: the window draws each one.
  static constexpr int Most = 350;
  static constexpr int Deepest = 2;

  void draw(quint32 node, Area in, int depth, const QString &path, const QString &top) {
    const Node &n = tree.nodes[node];
    std::vector<Item> items;
    quint32 shown = 0;
    qint64 sum = 0;
    for (quint32 c = n.first; c != None; c = tree.nodes[c].next) {
      const Node &k = tree.nodes[c];
      sum += k.bytes;
      shown += k.files;
      if (k.bytes > 0) items.push_back({c, k.bytes, 0});
    }
    if (n.bytes <= 0) return;
    std::sort(items.begin(), items.end(), [](const Item &a, const Item &b) { return a.bytes != b.bytes ? a.bytes > b.bytes : a.node < b.node; });
    // The rest of the folder in one block: its small files, and the items
    // whose block would be too small to see.
    qint64 rest = n.bytes - sum;
    quint32 more = n.files - std::min(n.files, shown);
    const double scale = in.w * in.h / double(n.bytes);
    while (!items.empty() && double(items.back().bytes) * scale < least * least) {
      rest += items.back().bytes;
      ++more;
      items.pop_back();
    }
    if (rest > 0 && double(rest) * scale >= 1) {
      const auto at = std::find_if(items.begin(), items.end(), [rest](const Item &i) { return i.bytes < rest; });
      items.insert(at, {None, rest, std::max(more, 1u)});
    }
    const auto areas = squarify(items, in);
    for (size_t i = 0; i < items.size(); ++i) {
      // The folder's own items stand a little further apart than theirs.
      const double room = depth == 0 ? gap * 2 : gap;
      const Area a{areas[i].x + room / 2, areas[i].y + room / 2, areas[i].w - room, areas[i].h - room};
      if (a.w < 1 || a.h < 1) continue;
      const bool other = items[i].node == None;
      const bool dir = !other && (tree.nodes[items[i].node].flags & Dir);
      const QString name = other ? QString() : decoded(tree.nameOf(items[i].node));
      const QString full = other ? path : path.isEmpty() ? name : path + '/' + name;
      const QString first = depth == 0 ? name : top;
      const Area inside{a.x + gap, a.y + header, a.w - gap * 2, a.h - header - gap};
      const bool nested = dir && depth < Deepest && out.size() < Most && inside.w >= least * 3 && inside.h >= least * 2
        && tree.nodes[items[i].node].bytes > 0;
      out.push_back(QVariantMap{{"name", name}, {"path", full}, {"top", first}, {"x", a.x}, {"y", a.y}, {"width", a.w},
        {"height", a.h}, {"depth", depth}, {"bytes", double(items[i].bytes)}, {"isDir", dir}, {"nested", nested},
        {"more", int(items[i].more)}});
      if (nested) draw(items[i].node, inside, depth + 1, full, first);
    }
  }
};

}

DiskUsage::DiskUsage(QObject *parent) : QObject(parent) {}

DiskUsage::~DiskUsage() {
  if (m_scan) m_scan->cancel.store(true);
}

void DiskUsage::measure(const QString &location) {
  if (m_scan) { m_scan->cancel.store(true); m_scan->more.notify_all(); }
  const quint64 generation = ++m_generation;
  auto scan = std::make_shared<Scan>();
  m_scan = scan;
  m_location = location;
  m_tree.reset();
  m_refreshes.clear();
  m_files = m_bytes = 0;
  ++m_revision;
  Q_EMIT measuringChanged();
  Q_EMIT progressed();
  Q_EMIT changed();

  QPointer<DiskUsage> self(this);
  // The scan holds the report, so the report holds the scan by a weak end.
  scan->report = [self, generation, weak = std::weak_ptr<Scan>(scan)] {
    const auto s = weak.lock();
    if (!s) return;
    const double files = double(s->files.load()), bytes = double(s->bytes.load());
    QMetaObject::invokeMethod(qApp, [self, generation, files, bytes] {
      if (!self || generation != self->m_generation || !self->m_scan) return;
      self->m_files = files;
      self->m_bytes = bytes;
      Q_EMIT self->progressed();
    }, Qt::QueuedConnection);
  };
  const auto work = [self, generation, scan] {
    giveWay();
    if (!scan->run()) return;
    scan->tree->sum();
    QMetaObject::invokeMethod(qApp, [self, generation, scan] {
      if (!self || generation != self->m_generation) return;
      self->m_files = double(scan->files.load());
      self->m_bytes = double(scan->bytes.load());
      self->m_tree = scan->tree;
      self->m_scan.reset();
      ++self->m_revision;
      Q_EMIT self->progressed();
      Q_EMIT self->changed();
      Q_EMIT self->measuringChanged();
    }, Qt::QueuedConnection);
  };
  usagePool()->start([scan, location, work] {
    // Off the window's thread: a share can be slow to say where it is.
    scan->begin(realPath(location));
    for (int i = 1; i < std::min(Threads, QThread::idealThreadCount()); ++i) usagePool()->start(work);
    work();
  });
}

void DiskUsage::clear() {
  if (m_scan) { m_scan->cancel.store(true); m_scan->more.notify_all(); }
  if (m_location.isEmpty()) return;
  ++m_generation;
  m_scan.reset();
  m_tree.reset();
  m_refreshes.clear();
  m_location.clear();
  m_files = m_bytes = 0;
  ++m_revision;
  Q_EMIT changed();
  Q_EMIT measuringChanged();
}

// The node of a measured folder, -1 when it isn't in what was measured.
int DiskUsage::find(const QString &location) const {
  if (!m_tree || m_location.isEmpty() || !location.startsWith('/')) return -1;
  const QByteArray root = QFile::encodeName(m_location), path = QFile::encodeName(location);
  if (!under(path, root)) return -1;
  quint32 at = 0;
  for (const auto &part : path.mid(root.size()).split('/')) {
    if (part.isEmpty()) continue;
    quint32 c = m_tree->nodes[at].first;
    while (c != None && !((m_tree->nodes[c].flags & Dir) && m_tree->nameOf(c) == std::string_view(part.constData(), size_t(part.size()))))
      c = m_tree->nodes[c].next;
    if (c == None) return -1;
    at = c;
  }
  // Another drive's folder is measured on its own when it is opened.
  return m_tree->nodes[at].flags & Elsewhere ? -1 : int(at);
}

bool DiskUsage::covers(const QString &location) const {
  if (m_scan) return under(QFile::encodeName(location), QFile::encodeName(m_location));
  return find(location) >= 0;
}

QVariantMap DiskUsage::sizes(const QString &location) const {
  QVariantMap out;
  const int at = find(location);
  if (at < 0) return out;
  for (quint32 c = m_tree->nodes[size_t(at)].first; c != None; c = m_tree->nodes[c].next) {
    const Node &n = m_tree->nodes[c];
    if (n.flags & (Elsewhere | Unreadable)) continue;
    out.insert(decoded(m_tree->nameOf(c)), double(n.bytes));
  }
  return out;
}

QVariantMap DiskUsage::totals(const QString &location) const {
  const int at = find(location);
  if (at < 0) return {};
  const Node &n = m_tree->nodes[size_t(at)];
  return {{"bytes", double(n.bytes)}, {"files", double(n.files)}, {"folders", double(n.folders)}, {"unreadable", double(n.unreadable)}};
}

QVariantList DiskUsage::blocks(const QString &location, double width, double height, double gap, double header, double least) const {
  const int at = find(location);
  if (at < 0 || width <= 0 || height <= 0) return {};
  Drawing d{*m_tree, gap, header, std::max(1.0, least), {}};
  d.draw(quint32(at), {0, 0, width, height}, 0, QString(), QString());
  return d.out;
}

void DiskUsage::refresh(const QString &folder, const QStringList &again) {
  const int at = find(folder);
  if (at < 0) return;
  QSet<QByteArray> known;
  for (quint32 c = m_tree->nodes[size_t(at)].first; c != None; c = m_tree->nodes[c].next)
    if (m_tree->nodes[c].flags & Dir) known.insert(QByteArray(m_tree->nameOf(c).data(), int(m_tree->nameOf(c).size())));
  for (const auto &name : again) known.remove(QFile::encodeName(name));

  struct Fresh {
    bool read = false;
    Listed listed;
    std::unordered_map<std::string, std::shared_ptr<Tree>> folders;
  };
  const int turn = ++m_nextRefresh;
  m_refreshes.insert(folder, turn);
  const quint64 generation = m_generation;
  QPointer<DiskUsage> self(this);
  usagePool()->start([self, folder, known, turn, generation] {
    giveWay();
    auto fresh = std::make_shared<Fresh>();
    const std::string path = realPath(folder);
    const int fd = ::open(path.c_str(), O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NONBLOCK);
    if (fd >= 0) {
      Scan here;
      struct statfs fs;
      here.apparent = fstatfs(fd, &fs) == 0 && fs.f_type == FUSE_SUPER_MAGIC;
      fresh->listed = here.list(fd);
      fresh->read = true;
      const Mounts mounts = mountsFor(QByteArray::fromStdString(path));
      for (const auto &kid : fresh->listed.kids) {
        if (!kid.dir || known.contains(QByteArray::fromRawData(kid.name.data(), int(kid.name.size())))) continue;
        const std::string sub = path + (path.back() == '/' ? "" : "/") + kid.name;
        Scan scan;
        scan.begin(sub);
        if (mounts.others.contains(QByteArray::fromStdString(sub))) scan.tree->nodes[0].flags |= Elsewhere;
        else { scan.run(); scan.tree->sum(); }
        fresh->folders.emplace(kid.name, scan.tree);
      }
    }
    QMetaObject::invokeMethod(qApp, [self, folder, fresh, turn, generation] {
      if (!self || generation != self->m_generation || self->m_refreshes.value(folder) != turn) return;
      self->m_refreshes.remove(folder);
      const int at = self->find(folder);
      if (at < 0 || !fresh->read) return;
      Tree &tree = *self->m_tree;
      const quint32 node = quint32(at);
      const Node before = tree.nodes[node];
      std::unordered_map<std::string, quint32> kept;
      for (quint32 c = before.first; c != None; c = tree.nodes[c].next)
        if (tree.nodes[c].flags & Dir) kept.emplace(std::string(tree.nameOf(c)), c);
      tree.nodes[node].first = None;
      for (const auto &kid : fresh->listed.kids) {
        if (!kid.dir) {
          const quint32 id = tree.add(node, kid.name.data(), kid.name.size(), 0);
          tree.nodes[id].bytes = kid.bytes;
          tree.nodes[id].files = 1;
          continue;
        }
        const auto made = fresh->folders.find(kid.name);
        if (made != fresh->folders.end()) { tree.graft(node, *made->second, kid.name); continue; }
        const auto it = kept.find(kid.name);
        if (it == kept.end()) continue;
        tree.nodes[it->second].next = tree.nodes[node].first;
        tree.nodes[node].first = it->second;
      }
      qint64 bytes = fresh->listed.smallBytes;
      quint32 files = fresh->listed.smallFiles, folders = 0, unreadable = 0;
      for (quint32 c = tree.nodes[node].first; c != None; c = tree.nodes[c].next) {
        const Node &k = tree.nodes[c];
        bytes += k.bytes;
        files += k.files;
        folders += k.folders + ((k.flags & Dir) ? 1 : 0);
        unreadable += k.unreadable;
      }
      for (quint32 up = node; up != None; up = tree.nodes[up].parent) {
        Node &n = tree.nodes[up];
        n.bytes += bytes - before.bytes;
        n.files += files - before.files;
        n.folders += folders - before.folders;
        n.unreadable += unreadable - before.unreadable;
      }
      ++self->m_revision;
      Q_EMIT self->changed();
    }, Qt::QueuedConnection);
  });
}
