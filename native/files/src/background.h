#pragma once

#include <QThreadPool>

// The threads that touch files for the window's quick questions and
// operations (does it exist, rename, a new folder, Properties). Files runs
// inside the shell, so nothing that can wait on a disk or a server runs on
// the shell's own thread: a share that stops answering would freeze the bar
// with it. Its own pool, so a call stuck on such a share holds one of these
// and never the threads that read folders.
inline QThreadPool *backgroundPool() {
  static QThreadPool *pool = [] {
    auto *p = new QThreadPool;
    p->setMaxThreadCount(6);
    return p;
  }();
  return pool;
}
