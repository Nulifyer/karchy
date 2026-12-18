// The recorder of an agent screen (D-367): every picture the screen shows, as
// it changes, and what happened in them. default/agent-screen/recording.py
// runs it and says the rest; docs/architecture.md › Agent screens.
//
//   recorder record FOLDER SECONDS LIMIT-BYTES
//     Records until a line on stdin says "stop", a line "still SECONDS" has
//     been met (no change for that long from then on), the time is up or the
//     limit is reached. Prints "ready" once it has the first picture, then one
//     line of JSON at the end.
//   recorder pick FOLDER FROM TO COUNT X Y WIDTH HEIGHT OUT [FRAME...]
//     The COUNT pictures of FROM..TO (ms) that show most of what happened, the
//     named frames among them, as OUT-<frame>.ppm cut to that rectangle.
//     Prints "<frame> <ms>" for each.
//   recorder raw FOLDER FROM TO STEP
//     Pictures every STEP ms on stdout, 4 bytes a pixel, for ffmpeg.
//   recorder watch
//     The screen as it is now, with the pointer, for the live view: a picture
//     each time the screen changes, as a file in this program's own memory
//     whose path goes to stdout, so nothing is left however it ends. The next
//     one waits for a line on stdin. Ends with the screen or with stdin.
//
// Capture, comparing and compressing run at the same time: a picture missed
// is a flash missed. A change is stored as its rectangle, as the difference
// from the picture before, with a whole picture now and then to start from.

#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>
#include <wayland-client.h>
#include <zstd.h>
#include "wlr-screencopy.h"

enum {
  BUFFERS = 4,
  WAITING = 64,      // pictures in memory that are not compressed yet
  WORKERS = 3,
  KEY_EVERY = 120,   // changes between two whole pictures
  TILE = 80,
  MAX_TILES = 1024,
  RECENT = 16,       // changes looked back on for a flash
  THUMB = 16,
  COLOURS = 1 << 15, // 5 bits each of red, green and blue
};
#define FLASH_MS 150.0      // longer than this is no flash
#define CALM_MS 120.0       // around a flash, in which the place hardly changes otherwise
#define FLASH_PIXELS 40
#define WATCH_MS 33.0       // no more than 30 pictures a second are watched
#define FLASH_CHANGES 3     // what comes back does so within this many changes
#define NEW_PIXELS 300      // of a colour that wasn't there: a flash among things that move
#define VISIBLE 6           // of 255, in one colour: less isn't seen
#define CARET 1             // flags of a change
#define WHOLE 2

typedef struct { int x, y, w, h; } Box;

typedef struct {            // the index on disk
  double at;                // ms, CLOCK_MONOTONIC
  Box box;
  int32_t pixels, flags;
  int64_t offset, size;     // size 0: not stored
} Entry;

typedef struct { int32_t width, height, count, unused; } Header;

static void die(const char *what) {
  fprintf(stderr, "recorder: %s%s%s\n", what, errno ? ": " : "", errno ? strerror(errno) : "");
  exit(1);
}

static void *need(void *memory) {
  if (!memory) die("out of memory");
  return memory;
}

static double now_ms(void) {
  struct timespec t;
  clock_gettime(CLOCK_MONOTONIC, &t);
  return t.tv_sec * 1e3 + t.tv_nsec / 1e6;
}

static int W, H;

// ---- Pictures, shared between the comparison and the compressors

typedef struct Picture { int uses; uint32_t *px; } Picture;
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t work = PTHREAD_COND_INITIALIZER, room = PTHREAD_COND_INITIALIZER;

static Picture *hold(Picture *p) {
  if (p) {
    pthread_mutex_lock(&lock);
    p->uses++;
    pthread_mutex_unlock(&lock);
  }
  return p;
}

static void drop(Picture *p) {
  if (!p) return;
  pthread_mutex_lock(&lock);
  bool last = --p->uses == 0;
  pthread_mutex_unlock(&lock);
  if (last) {
    free(p->px);
    free(p);
  }
}

static Picture *copy_of(const uint32_t *from, int stride) {
  Picture *p = need(malloc(sizeof *p));
  p->uses = 1;
  p->px = need(malloc((size_t)W * H * 4));
  for (int y = 0; y < H; y++)
    memcpy(p->px + (size_t)y * W, from + (size_t)y * stride, (size_t)W * 4);
  return p;
}

// ---- Storing

typedef struct Job { struct Job *next; Picture *now, *before; int entry; } Job;
static Job *jobs, **jobs_end = &jobs;
static int waiting;
static bool closing, full;
static Entry *entries;
static int count, space;
static int64_t stored, limit;
static int data_file;

static void *compressor(void *unused) {
  (void)unused;
  ZSTD_CCtx *zstd = need(ZSTD_createCCtx());
  uint32_t *plain = need(malloc((size_t)W * H * 4));
  size_t most = ZSTD_compressBound((size_t)W * H * 4);
  void *packed = need(malloc(most));
  for (;;) {
    pthread_mutex_lock(&lock);
    while (!jobs && !closing) pthread_cond_wait(&work, &lock);
    Job *job = jobs;
    if (!job) {
      pthread_mutex_unlock(&lock);
      break;
    }
    jobs = job->next;
    if (!jobs) jobs_end = &jobs;
    Entry entry = entries[job->entry];
    bool skip = full;
    pthread_mutex_unlock(&lock);

    size_t size = 0;
    int64_t offset = 0;
    if (!skip) {
      uint32_t *out = plain;
      Box box = job->before ? entry.box : (Box){ 0, 0, W, H };
      for (int y = box.y; y < box.y + box.h; y++) {
        const uint32_t *a = job->now->px + (size_t)y * W + box.x;
        const uint32_t *b = job->before ? job->before->px + (size_t)y * W + box.x : NULL;
        for (int x = 0; x < box.w; x++) out[x] = b ? a[x] ^ b[x] : a[x];
        out += box.w;
      }
      size = ZSTD_compressCCtx(zstd, packed, most, plain, (size_t)(out - plain) * 4, 1);
      if (ZSTD_isError(size)) size = 0;
    }
    pthread_mutex_lock(&lock);
    if (size && stored + (int64_t)size <= limit) {
      offset = stored;
      stored += size;
    } else {
      size = 0;
      full = true;
    }
    pthread_mutex_unlock(&lock);
    for (size_t done = 0; done < size;) {
      ssize_t wrote = pwrite(data_file, (char *)packed + done, size - done, offset + done);
      if (wrote < 0 && errno == EINTR) continue;
      if (wrote <= 0) {  // the disk is full
        size = 0;
        break;
      }
      done += wrote;
    }
    pthread_mutex_lock(&lock);
    if (!size) full = true;
    entries[job->entry].offset = offset;
    entries[job->entry].size = size;
    waiting--;
    pthread_cond_signal(&room);
    pthread_mutex_unlock(&lock);
    drop(job->now);
    drop(job->before);
    free(job);
  }
  ZSTD_freeCCtx(zstd);
  free(plain);
  free(packed);
  return NULL;
}

static void store(Entry entry, Picture *now, Picture *before) {
  Job *job = need(malloc(sizeof *job));
  *job = (Job){ .now = hold(now), .before = hold(before) };
  pthread_mutex_lock(&lock);
  while (waiting >= WAITING) pthread_cond_wait(&room, &lock);
  if (count == space) {
    space = space ? space * 2 : 256;
    entries = need(realloc(entries, space * sizeof *entries));
  }
  entries[count] = entry;
  job->entry = count++;
  *jobs_end = job;
  jobs_end = &job->next;
  waiting++;
  pthread_cond_signal(&work);
  pthread_mutex_unlock(&lock);
}

// ---- Comparing

typedef struct {
  double at;
  Box box;
  Picture *before, *now;
  int seen[MAX_TILES];      // pixels of the tile that changed visibly
  int turn[MAX_TILES];      // how many changes the tile has had
  bool back[MAX_TILES];     // the tile's change is known to have gone back
  bool calm[MAX_TILES];     // the tile had hardly changed just before
  bool told;
  int *was, *is;            // how many pixels had each colour before it, and after
} Change;

static Change recent[RECENT];
static int recent_count;
static int across, down;

typedef struct { double from, to; Box box; int pixels; } Flash;
static Flash *flashes;
static int flash_count;

// A flash that counts once its place has stayed calm for a moment after it.
typedef struct {
  Flash flash;
  int turn[MAX_TILES];
  struct { Box box; int pixels; } tile[MAX_TILES];
} Suspect;
static Suspect *suspects;
static int suspect_count;

// The rectangle in which two pictures differ; false when they are the same.
static bool differ(const uint32_t *a, int stride, const uint32_t *b, Box *box) {
  int top = 0, bottom = H - 1, left = W, right = -1;
  size_t row = (size_t)W * 4;
  while (top < H && !memcmp(a + (size_t)top * stride, b + (size_t)top * W, row)) top++;
  if (top == H) return false;
  while (!memcmp(a + (size_t)bottom * stride, b + (size_t)bottom * W, row)) bottom--;
  for (int y = top; y <= bottom; y++) {
    const uint32_t *p = a + (size_t)y * stride, *q = b + (size_t)y * W;
    int x = 0;
    while (x < left && p[x] == q[x]) x++;
    if (x < left) left = x;
    x = W - 1;
    while (x > right && p[x] == q[x]) x--;
    if (x > right) right = x;
  }
  *box = (Box){ left, top, right - left + 1, bottom - top + 1 };
  return true;
}

static int tile_of(int x, int y) { return y / TILE * across + x / TILE; }

static void grow(Box *box, int x, int y) {
  if (box->w == 0) {
    *box = (Box){ x, y, 1, 1 };
    return;
  }
  int right = box->x + box->w, bottom = box->y + box->h;
  if (x < box->x) box->x = x;
  if (y < box->y) box->y = y;
  if (x >= right) right = x + 1;
  if (y >= bottom) bottom = y + 1;
  box->w = right - box->x;
  box->h = bottom - box->y;
}

// Pixels of a tile that change i altered and the picture `now` has back.
static int returned(const Change *i, const Picture *now, int tile, Box *box) {
  int x0 = tile % across * TILE, y0 = tile / across * TILE, found = 0;
  int x1 = x0 + TILE < W ? x0 + TILE : W, y1 = y0 + TILE < H ? y0 + TILE : H;
  for (int y = y0; y < y1; y++) {
    const uint32_t *a = i->before->px + (size_t)y * W, *b = i->now->px + (size_t)y * W, *c = now->px + (size_t)y * W;
    int line = 0;
    for (int x = x0; x < x1; x++) line += (a[x] != b[x]) & (a[x] == c[x]);
    if (line && box)
      for (int x = x0; x < x1; x++)
        if (a[x] != b[x] && a[x] == c[x]) grow(box, x, y);
    found += line;
  }
  return found;
}

static bool visible(uint32_t a, uint32_t b) {
  int blue = abs((int)(a & 255) - (int)(b & 255)), green = abs((int)(a >> 8 & 255) - (int)(b >> 8 & 255)),
      red = abs((int)(a >> 16 & 255) - (int)(b >> 16 & 255));
  return (blue > VISIBLE) | (green > VISIBLE) | (red > VISIBLE);
}

static int colour(uint32_t p) { return (p >> 9 & 0x7c00) | (p >> 6 & 0x3e0) | (p >> 3 & 0x1f); }

static void add_flash(Flash flash) {
  flashes = need(realloc(flashes, (flash_count + 1) * sizeof *flashes));
  flashes[flash_count++] = flash;
}

// Suspects whose moment after is over: the tiles that went on changing were
// part of something that moves. `turns` is how often each tile has changed.
static void judge(double at, const int *turns) {
  int left = 0;
  for (int n = 0; n < suspect_count; n++) {
    Suspect *s = &suspects[n];
    if (at - s->flash.to <= CALM_MS) {
      if (left != n) suspects[left] = *s;
      left++;
      continue;
    }
    Flash flash = s->flash;
    for (int t = 0; t < across * down; t++) {
      Box box = s->tile[t].box;
      if (!s->tile[t].pixels || turns[t] - s->turn[t] > 1) continue;
      flash.pixels += s->tile[t].pixels;
      grow(&flash.box, box.x, box.y);
      grow(&flash.box, box.x + box.w - 1, box.y + box.h - 1);
    }
    if (flash.pixels >= FLASH_PIXELS) add_flash(flash);
  }
  suspect_count = left;
}

// A flash while everything moves gives no pixel back, so this goes by colour:
// one that was hardly there before change i, came with it and is gone again,
// while the colours it took the place of are back, a good part of them at the
// same pixels. In a fade they aren't.
static void look_for_colour(const Change *k) {
  for (int n = 0; n < recent_count; n++) {
    Change *i = &recent[n];
    if (i->told || k->at - i->at > FLASH_MS) continue;
    int came = 0, missed = 0;
    for (int c = 0; c < COLOURS; c++) {
      int before = i->was[c], during = i->is[c], after = k->is[c];
      int most = before > after ? before : after, least = before < after ? before : after;
      if (during > most * 4) came += during - most;
      if (least > during) missed += least - during;
    }
    if (came < NEW_PIXELS || missed < came * 0.7) continue;
    Box box = { 0 };
    int there = 0, back = 0;
    for (int y = i->box.y; y < i->box.y + i->box.h; y++)
      for (int x = i->box.x; x < i->box.x + i->box.w; x++) {
        size_t p = (size_t)y * W + x;
        uint32_t before = i->before->px[p], during = i->now->px[p], after = k->now->px[p];
        int c = colour(during);
        if (i->is[c] < 40 || i->is[c] <= 4 * (i->was[c] > k->is[c] ? i->was[c] : k->is[c]) || !visible(before, during)) continue;
        there++;
        back += !visible(before, after);
        grow(&box, x, y);
      }
    if (there < NEW_PIXELS || back < there * 0.35) continue;
    i->told = true;
    add_flash((Flash){ i->at, k->at, box, came });
  }
}

// Whether something that appeared a moment ago is gone again with change k.
// A thing that moves gives back what it covered too, but covers as much
// elsewhere: so most of what changed in and around a tile has to return, or
// all of a tile that changed as a whole. A list that scrolls can look as it
// did by chance, so the place has to be calm before and after.
static void look_for_flash(const Change *k) {
  for (int n = 0; n < recent_count; n++) {
    Change *i = &recent[n];
    if (i->told || k->at - i->at > FLASH_MS) continue;
    Suspect *s = NULL;
    int known[MAX_TILES];
    memset(known, -1, sizeof known);
    for (int t = 0; t < across * down; t++) {
      int turns = k->turn[t] - i->turn[t];
      if (i->back[t] || !i->calm[t] || i->seen[t] < FLASH_PIXELS || !k->seen[t] || turns < 1 || turns > FLASH_CHANGES) continue;
      int changed = 0, back = 0;
      for (int dy = -1; dy <= 1; dy++)
        for (int dx = -1; dx <= 1; dx++) {
          int x = t % across + dx, y = t / across + dy, u = y * across + x;
          if (x < 0 || y < 0 || x >= across || y >= down || !i->seen[u]) continue;
          if (known[u] < 0) known[u] = returned(i, k->now, u, NULL);
          changed += i->seen[u];
          back += known[u];
        }
      bool most = back >= changed * 0.8 && known[t] >= i->seen[t] * 0.8;
      bool all = i->seen[t] >= TILE * TILE / 2 && known[t] >= i->seen[t] * 0.9;
      if (!most && !all) continue;
      i->back[t] = true;
      if (!s) {
        suspects = need(realloc(suspects, (suspect_count + 1) * sizeof *suspects));
        s = &suspects[suspect_count++];
        memset(s, 0, sizeof *s);
        s->flash = (Flash){ .from = i->at, .to = k->at };
        memcpy(s->turn, k->turn, sizeof s->turn);
      }
      s->tile[t].pixels = returned(i, k->now, t, &s->tile[t].box);
    }
  }
}

// A text cursor: a line that blinks, or a block that slowly goes between the
// same two looks.
static bool caret(Box box, double at, const uint32_t *now, int stride) {
  if (box.h > 48 || box.w > 16) return false;
  if (box.w <= 3 && box.h >= 8) return true;
  const Change *last = recent_count ? &recent[recent_count - 1] : NULL;
  if (!last || memcmp(&box, &last->box, sizeof box) || at - last->at < 250) return false;
  for (int y = box.y; y < box.y + box.h; y++)
    if (memcmp(now + (size_t)y * stride + box.x, last->before->px + (size_t)y * W + box.x, (size_t)box.w * 4)) return false;
  return true;
}

// ---- Wayland

static struct wl_output *output;
static struct wl_shm *shm;
static struct zwlr_screencopy_manager_v1 *manager;

static void global(void *data, struct wl_registry *registry, uint32_t name, const char *interface, uint32_t version) {
  (void)data;
  (void)version;
  if (!strcmp(interface, wl_output_interface.name) && !output)
    output = wl_registry_bind(registry, name, &wl_output_interface, 1);
  else if (!strcmp(interface, wl_shm_interface.name))
    shm = wl_registry_bind(registry, name, &wl_shm_interface, 1);
  else if (!strcmp(interface, zwlr_screencopy_manager_v1_interface.name))
    manager = wl_registry_bind(registry, name, &zwlr_screencopy_manager_v1_interface, 3);
}
static void global_gone(void *data, struct wl_registry *registry, uint32_t name) { (void)data; (void)registry; (void)name; }
static const struct wl_registry_listener registry_events = { global, global_gone };

static struct { struct wl_buffer *buffer; uint32_t *px; } buffers[BUFFERS];
static uint32_t format, stride_bytes;
static int blue, green, red, pixel_size;   // where each colour is in a pixel of the copy, and its bytes
static uint32_t *as_read;                  // a copy in another format, made into 4-byte pixels

// The compositor copies the screen in the format its renderer reads back
// fastest: 4-byte XRGB8888 when sway draws without the graphics card, 3-byte
// BGR888 with NVIDIA's GL. The pixels are worked with as 4 bytes, blue first.
static bool know_format(uint32_t form) {
  static const struct { uint32_t form; int blue, green, red, size; } known[] = {
    { 0, 0, 1, 2, 4 },            // ARGB8888
    { 1, 0, 1, 2, 4 },            // XRGB8888
    { 0x34324241, 2, 1, 0, 4 },   // ABGR8888
    { 0x34324258, 2, 1, 0, 4 },   // XBGR8888
    { 0x34324742, 2, 1, 0, 3 },   // BGR888
    { 0x34324752, 0, 1, 2, 3 },   // RGB888
  };
  for (size_t n = 0; n < sizeof known / sizeof *known; n++)
    if (known[n].form == form) {
      blue = known[n].blue, green = known[n].green, red = known[n].red, pixel_size = known[n].size;
      return true;
    }
  return false;
}

// A copy's pixels as 4 bytes, blue first, and how many there are to a row.
static const uint32_t *readable(const uint32_t *px, int *stride) {
  if (blue == 0 && green == 1 && red == 2 && pixel_size == 4) {
    *stride = stride_bytes / 4;
    return px;
  }
  if (!as_read) as_read = need(malloc((size_t)W * H * 4));
  for (int y = 0; y < H; y++) {
    const unsigned char *from = (const unsigned char *)px + (size_t)y * stride_bytes;
    uint32_t *to = as_read + (size_t)y * W;
    for (int x = 0; x < W; x++, from += pixel_size)
      to[x] = 0xff000000u | (uint32_t)from[red] << 16 | (uint32_t)from[green] << 8 | from[blue];
  }
  *stride = W;
  return as_read;
}

static int in_use;          // the buffer the pending copy goes to
static int with_pointer;
static bool ready, failed, first = true;
static double ready_at;

static void on_buffer(void *data, struct zwlr_screencopy_frame_v1 *frame, uint32_t form, uint32_t width, uint32_t height, uint32_t stride) {
  (void)data;
  (void)frame;
  if (W && ((int)width != W || (int)height != H || stride != stride_bytes)) {
    failed = true;
    return;
  }
  if (!W && !know_format(form)) die("the screen comes in a pixel format that isn't read here");
  format = form;
  W = width;
  H = height;
  stride_bytes = stride;
}
static void on_flags(void *data, struct zwlr_screencopy_frame_v1 *frame, uint32_t flags) { (void)data; (void)frame; (void)flags; }
static void on_ready(void *data, struct zwlr_screencopy_frame_v1 *frame, uint32_t high, uint32_t low, uint32_t nano) {
  (void)data;
  (void)frame;
  ready_at = ((uint64_t)high << 32 | low) * 1e3 + nano / 1e6;
  ready = true;
}
static void on_failed(void *data, struct zwlr_screencopy_frame_v1 *frame) { (void)data; (void)frame; failed = true; }
static void on_damage(void *data, struct zwlr_screencopy_frame_v1 *frame, uint32_t x, uint32_t y, uint32_t w, uint32_t h) {
  (void)data; (void)frame; (void)x; (void)y; (void)w; (void)h;
}
static void on_dmabuf(void *data, struct zwlr_screencopy_frame_v1 *frame, uint32_t form, uint32_t w, uint32_t h) {
  (void)data; (void)frame; (void)form; (void)w; (void)h;
}
static void on_listed(void *data, struct zwlr_screencopy_frame_v1 *frame) {
  (void)data;
  if (failed) return;
  if (!buffers[0].buffer) {
    if ((int64_t)W * H > 64 << 20 || stride_bytes < (uint32_t)W * pixel_size) die("an unexpected picture size");
    size_t size = (size_t)stride_bytes * H;
    int file = memfd_create("karchy-agent-screen", MFD_CLOEXEC);
    if (file < 0 || ftruncate(file, size * BUFFERS)) die("no memory for the pictures");
    char *all = mmap(NULL, size * BUFFERS, PROT_READ | PROT_WRITE, MAP_SHARED, file, 0);
    if (all == MAP_FAILED) die("no memory for the pictures");
    struct wl_shm_pool *pool = wl_shm_create_pool(shm, file, size * BUFFERS);
    for (int n = 0; n < BUFFERS; n++) {
      buffers[n].px = (uint32_t *)(all + size * n);
      buffers[n].buffer = wl_shm_pool_create_buffer(pool, size * n, W, H, stride_bytes, format);
    }
    wl_shm_pool_destroy(pool);
    close(file);
  }
  if (first) zwlr_screencopy_frame_v1_copy(frame, buffers[in_use].buffer);
  else zwlr_screencopy_frame_v1_copy_with_damage(frame, buffers[in_use].buffer);
  first = false;
}
static const struct zwlr_screencopy_frame_v1_listener frame_events = {
  on_buffer, on_flags, on_ready, on_failed, on_damage, on_dmabuf, on_listed,
};

static struct zwlr_screencopy_frame_v1 *ask_frame(void) {
  struct zwlr_screencopy_frame_v1 *frame = zwlr_screencopy_manager_v1_capture_output(manager, with_pointer, output);
  zwlr_screencopy_frame_v1_add_listener(frame, &frame_events, NULL);
  return frame;
}

// ---- Recording

static Picture *current;
static double last_change;
static int since_whole;
static int *colours;
static int turns[MAX_TILES];

static int *count_colours(const uint32_t *px) {
  int *counts = need(calloc(COLOURS, sizeof *counts));
  for (size_t n = 0; n < (size_t)W * H; n++) counts[colour(px[n])]++;
  return counts;
}

static void take(const uint32_t *copy, double at) {
  int stride;
  const uint32_t *px = readable(copy, &stride);
  Entry entry = { .at = at };
  if (!current) {
    across = (W + TILE - 1) / TILE;
    down = (H + TILE - 1) / TILE;
    if (across * down > MAX_TILES) die("an unexpected picture size");
    current = copy_of(px, stride);
    entry.box = (Box){ 0, 0, W, H };
    entry.flags = WHOLE;
    colours = count_colours(current->px);
    store(entry, current, NULL);
    return;
  }
  if (!differ(px, stride, current->px, &entry.box)) return;
  if (caret(entry.box, at, px, stride)) entry.flags |= CARET;
  Picture *now = copy_of(px, stride);

  static Change change;
  static double turned[MAX_TILES][2];   // when each tile changed last, and before that
  memset(change.seen, 0, sizeof change.seen);
  memset(change.back, 0, sizeof change.back);
  change.told = false;
  change.was = colours;
  change.is = need(malloc(COLOURS * sizeof *colours));
  memcpy(change.is, colours, COLOURS * sizeof *colours);
  for (int y = entry.box.y; y < entry.box.y + entry.box.h; y++) {
    const uint32_t *a = now->px + (size_t)y * W, *b = current->px + (size_t)y * W;
    for (int x = entry.box.x; x < entry.box.x + entry.box.w;) {
      int end = (x / TILE + 1) * TILE, tile = tile_of(x, y), seen = 0;
      if (end > entry.box.x + entry.box.w) end = entry.box.x + entry.box.w;
      for (; x < end; x++) {
        seen += visible(a[x], b[x]);
        change.is[colour(b[x])]--;
        change.is[colour(a[x])]++;
      }
      change.seen[tile] += seen;
    }
  }
  judge(at, turns);
  for (int t = 0; t < across * down; t++) {
    change.calm[t] = at - turned[t][1] > CALM_MS;
    entry.pixels += change.seen[t];
    if (!change.seen[t]) continue;
    turns[t]++;
    turned[t][1] = turned[t][0];
    turned[t][0] = at;
  }
  memcpy(change.turn, turns, sizeof turns);
  colours = change.is;
  change.at = at;
  change.box = entry.box;
  change.before = hold(current);
  change.now = hold(now);
  if (!(entry.flags & CARET)) {
    look_for_colour(&change);
    look_for_flash(&change);
    if (entry.pixels) last_change = at;
  }
  if (recent_count == RECENT) {
    drop(recent[0].before);
    drop(recent[0].now);
    free(recent[0].was);    // its `is` is the next one's `was`
    memmove(recent, recent + 1, sizeof *recent * --recent_count);
  }
  recent[recent_count++] = change;

  Picture *before = current;
  if (++since_whole >= KEY_EVERY) {
    since_whole = 0;
    entry.flags |= WHOLE;
    store(entry, now, NULL);
  } else {
    store(entry, now, before);
  }
  current = now;
  drop(before);
}

static struct wl_display *connect_screen(void) {
  struct wl_display *display = wl_display_connect(NULL);
  if (!display) die("no screen to record");
  wl_registry_add_listener(wl_display_get_registry(display), &registry_events, NULL);
  wl_display_roundtrip(display);
  if (!output || !shm || !manager) die("this screen can't be recorded");
  return display;
}

static void record(const char *folder, double seconds) {
  struct wl_display *display = connect_screen();

  char path[4096];
  snprintf(path, sizeof path, "%s/pictures", folder);
  data_file = open(path, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0600);
  if (data_file < 0) die(path);

  pthread_t threads[WORKERS];
  bool started = false;
  double start = 0, end = 0, still = 0, still_from = 0;
  const char *why = NULL;
  struct zwlr_screencopy_frame_v1 *frame = ask_frame();
  char line[256];
  size_t have = 0;
  while (!why) {
    while (wl_display_prepare_read(display)) wl_display_dispatch_pending(display);
    if (!ready && !failed) {
      wl_display_flush(display);
      double wait = started ? end - now_ms() : 5000;
      if (started && still) {
        double left = (last_change > still_from ? last_change : still_from) + still - now_ms();
        if (left < wait) wait = left;
      }
      struct pollfd files[2] = { { wl_display_get_fd(display), POLLIN, 0 }, { STDIN_FILENO, POLLIN, 0 } };
      int got = poll(files, 2, wait > 0 ? (int)wait + 1 : 0);
      if (got > 0 && files[0].revents) {
        if (wl_display_read_events(display) < 0) failed = true;
        wl_display_dispatch_pending(display);
      } else {
        wl_display_cancel_read(display);
      }
      if (got > 0 && files[1].revents) {
        ssize_t more = read(STDIN_FILENO, line + have, sizeof line - 1 - have);
        if (more <= 0) why = "asked";
        else {
          have += more;
          line[have] = 0;
          char *next;
          while ((next = strchr(line, '\n'))) {
            *next = 0;
            if (!strncmp(line, "still ", 6)) {
              still = atof(line + 6) * 1e3;
              still_from = now_ms();
            } else {
              why = "asked";
            }
            have -= next + 1 - line;
            memmove(line, next + 1, have + 1);
          }
          if (have == sizeof line - 1) have = 0;
        }
      }
    } else {
      wl_display_cancel_read(display);
    }
    if (failed || wl_display_get_error(display)) {
      if (!started) die("the screen could not be copied");
      why = "failed";
      break;
    }
    if (ready) {
      ready = false;
      const uint32_t *px = buffers[in_use].px;
      zwlr_screencopy_frame_v1_destroy(frame);
      // The next picture is asked for before this one is looked at.
      in_use = (in_use + 1) % BUFFERS;
      double at = ready_at;
      frame = ask_frame();
      wl_display_flush(display);
      if (!started) {
        start = now_ms();
        end = start + seconds * 1e3;
        for (int n = 0; n < WORKERS; n++)
          if (pthread_create(&threads[n], NULL, compressor, NULL)) die("no threads");
        if (at > start || at < start - 5000) at = start;
      }
      take(px, at);
      if (!started) {
        started = true;
        puts("ready");
        fflush(stdout);
      }
    }
    if (started && !why) {
      double now = now_ms();
      pthread_mutex_lock(&lock);
      bool stop = full;
      pthread_mutex_unlock(&lock);
      if (stop) why = "full";
      else if (now >= end) why = "time";
      else if (still && now >= (last_change > still_from ? last_change : still_from) + still) why = "still";
    } else if (!started && now_ms() - start > 5000 && start) {
      why = "failed";
    }
  }
  double stopped = now_ms();
  judge(stopped + 2 * CALM_MS, turns);

  pthread_mutex_lock(&lock);
  closing = true;
  pthread_cond_broadcast(&work);
  pthread_mutex_unlock(&lock);
  if (started)
    for (int n = 0; n < WORKERS; n++) pthread_join(threads[n], NULL);
  int kept = 0;
  while (kept < count && entries[kept].size) kept++;
  if (kept < count) why = "full";

  snprintf(path, sizeof path, "%s/index", folder);
  FILE *file = fopen(path, "wb");
  Header header = { W, H, kept, 0 };
  if (!file || fwrite(&header, sizeof header, 1, file) != 1 || fwrite(entries, sizeof *entries, kept, file) != (size_t)kept || fclose(file))
    die(path);

  printf("{\"stopped\":\"%s\",\"size\":[%d,%d],\"start\":%.3f,\"end\":%.3f,\"bytes\":%lld,\"changes\":[", why, W, H, start, stopped, (long long)stored);
  for (int n = 1; n < kept; n++)
    printf("%s[%.3f,%d,%d,%d,%d,%d,%d]", n > 1 ? "," : "", entries[n].at, entries[n].box.x, entries[n].box.y, entries[n].box.w,
           entries[n].box.h, entries[n].pixels, entries[n].flags & CARET);
  printf("],\"flashes\":[");
  for (int n = 0; n < flash_count; n++)
    printf("%s[%.3f,%.3f,%d,%d,%d,%d,%d]", n ? "," : "", flashes[n].from, flashes[n].to, flashes[n].box.x, flashes[n].box.y, flashes[n].box.w,
           flashes[n].box.h, flashes[n].pixels);
  puts("]}");
}

// ---- Watching

// A picture as a BMP, whose pixels are the screen's own: nothing to convert
// here, and next to nothing in the window that shows it.
static char *picture_file(char path[64]) {
  uint32_t size = (uint32_t)W * H * 4;
  struct __attribute__((packed)) {
    char mark[2];
    uint32_t file, unused, start, header;
    int32_t width, height;
    uint16_t planes, bits;
    uint32_t packing, size;
    int32_t across, down;
    uint32_t used, important;
  } head = { { 'B', 'M' }, sizeof head + size, 0, sizeof head, 40, W, -H, 1, 32, 0, size, 2835, 2835, 0, 0 };
  int file = memfd_create("karchy-agent-screen-view", MFD_CLOEXEC);
  if (file < 0 || ftruncate(file, sizeof head + size)) die("no memory for the pictures");
  char *all = mmap(NULL, sizeof head + size, PROT_READ | PROT_WRITE, MAP_SHARED, file, 0);
  if (all == MAP_FAILED) die("no memory for the pictures");
  memcpy(all, &head, sizeof head);
  snprintf(path, 64, "/proc/%d/fd/%d", getpid(), file);
  return all + sizeof head;
}

// The screen has ended. Its last picture goes with this program, so the window
// gets a moment to have read it.
static int watched(bool seen, int status) {
  struct pollfd answer = { STDIN_FILENO, POLLIN, 0 };
  if (!seen) poll(&answer, 1, 5000);
  return status;
}

static int watch(void) {
  with_pointer = 1;
  struct wl_display *display = connect_screen();
  struct zwlr_screencopy_frame_v1 *frame = ask_frame();
  // Two files in turn: the window may still be reading the one before.
  char path[2][64], *file[2] = { NULL, NULL };
  int turn = 0;
  bool seen = true;       // the window has answered for the last picture
  double asked_at = now_ms();
  for (;;) {
    while (wl_display_prepare_read(display)) wl_display_dispatch_pending(display);
    wl_display_flush(display);
    if (failed || wl_display_get_error(display)) return watched(seen, failed && !wl_display_get_error(display));
    // While the window has the last picture unseen, or has just been given
    // one, no copy is asked for; the screen's changes add up until then.
    double left = asked_at + WATCH_MS - now_ms();
    int wait = ready ? 0 : frame || !seen ? -1 : left > 0 ? (int)left + 1 : 0;
    struct pollfd files[2] = { { wl_display_get_fd(display), POLLIN, 0 }, { STDIN_FILENO, POLLIN, 0 } };
    int got = poll(files, 2, wait);
    if (got > 0 && files[0].revents) {
      if (wl_display_read_events(display) < 0) return watched(seen, 0);
      wl_display_dispatch_pending(display);
    } else {
      wl_display_cancel_read(display);
    }
    if (got > 0 && files[1].revents) {
      char answer[64];
      if (read(STDIN_FILENO, answer, sizeof answer) <= 0) return 0;
      seen = true;
    }
    if (ready) {
      ready = false;
      zwlr_screencopy_frame_v1_destroy(frame);
      frame = NULL;
      if (!file[turn]) file[turn] = picture_file(path[turn]);
      int stride;
      const uint32_t *px = readable(buffers[0].px, &stride);
      for (int y = 0; y < H; y++)
        memcpy(file[turn] + (size_t)y * W * 4, px + (size_t)y * stride, (size_t)W * 4);
      seen = false;
      if (puts(path[turn]) < 0 || fflush(stdout)) return 0;
      turn = !turn;
    } else if (!frame && seen && now_ms() >= asked_at + WATCH_MS) {
      frame = ask_frame();
      asked_at = now_ms();
    }
  }
}

// ---- Reading back

static uint32_t *picture;
static int at_entry = -1;

static void load(const char *folder) {
  char path[4096];
  snprintf(path, sizeof path, "%s/index", folder);
  FILE *file = fopen(path, "rb");
  Header header;
  if (!file || fread(&header, sizeof header, 1, file) != 1 || header.count < 1 || header.width < 1 || header.height < 1 ||
      (int64_t)header.width * header.height > 64 << 20)
    die("there is no recording");
  W = header.width;
  H = header.height;
  count = header.count;
  entries = need(malloc(count * sizeof *entries));
  if (fread(entries, sizeof *entries, count, file) != (size_t)count) die("the recording is damaged");
  fclose(file);
  snprintf(path, sizeof path, "%s/pictures", folder);
  data_file = open(path, O_RDONLY | O_CLOEXEC);
  if (data_file < 0) die(path);
  picture = need(calloc((size_t)W * H, 4));
}

// Bring `picture` to what the screen showed after change n.
static void go(int n) {
  int from = at_entry < n ? at_entry + 1 : 0;
  for (int k = n; k >= from; k--)
    if (entries[k].flags & WHOLE) {
      from = k;
      break;
    }
  static uint32_t *plain;
  static char *packed;
  static size_t have;
  if (!plain) plain = need(malloc((size_t)W * H * 4));
  for (int k = from; k <= n; k++) {
    const Entry *e = &entries[k];
    Box box = e->flags & WHOLE ? (Box){ 0, 0, W, H } : e->box;
    if ((size_t)e->size > have) packed = need(realloc(packed, have = e->size));
    if (pread(data_file, packed, e->size, e->offset) != e->size ||
        ZSTD_decompress(plain, (size_t)W * H * 4, packed, e->size) != (size_t)box.w * box.h * 4)
      die("the recording is damaged");
    for (int y = 0; y < box.h; y++) {
      uint32_t *to = picture + (size_t)(box.y + y) * W + box.x;
      const uint32_t *new = plain + (size_t)y * box.w;
      if (e->flags & WHOLE) memcpy(to, new, (size_t)box.w * 4);
      else
        for (int x = 0; x < box.w; x++) to[x] ^= new[x];
    }
  }
  at_entry = n;
}

static int shown_at(double at) {
  int n = 0;
  while (n + 1 < count && entries[n + 1].at <= at) n++;
  return n;
}

static void pick(int argc, char **argv) {
  if (argc < 11) die("pick: too few arguments");
  load(argv[2]);
  int from = shown_at(atof(argv[3])), to = shown_at(atof(argv[4])), want = atoi(argv[5]), chosen_count = 0;
  Box cut = { atoi(argv[6]), atoi(argv[7]), atoi(argv[8]), atoi(argv[9]) };
  if (cut.x < 0 || cut.y < 0 || cut.w < 1 || cut.h < 1 || cut.x + cut.w > W || cut.y + cut.h > H) die("pick: outside the picture");
  if (to < from) to = from;
  int frames = to - from + 1, tw = (cut.w + THUMB - 1) / THUMB, th = (cut.h + THUMB - 1) / THUMB;
  size_t small = (size_t)tw * th * 3;
  uint8_t *thumbs = need(malloc(small * frames));
  bool *chosen = need(calloc(frames, 1));
  uint64_t *far = need(malloc(frames * sizeof *far));
  for (int n = 0; n < frames; n++) {
    go(from + n);
    uint8_t *out = thumbs + small * n;
    for (int y = 0; y < th; y++)
      for (int x = 0; x < tw; x++) {
        uint32_t sum[3] = { 0 }, many = 0;
        for (int v = y * THUMB; v < (y + 1) * THUMB && v < cut.h; v++)
          for (int u = x * THUMB; u < (x + 1) * THUMB && u < cut.w; u++) {
            uint32_t p = picture[(size_t)(cut.y + v) * W + cut.x + u];
            sum[0] += p >> 16 & 255;
            sum[1] += p >> 8 & 255;
            sum[2] += p & 255;
            many++;
          }
        for (int c = 0; c < 3; c++) *out++ = sum[c] / many;
      }
    far[n] = UINT64_MAX;
  }
  int add = 0;
  for (int given = 11;; ) {
    if (add >= 0 && add < frames && !chosen[add] && !(entries[from + add].flags & CARET && add)) {
      chosen[add] = true;
      chosen_count++;
      for (int n = 0; n < frames; n++) {
        uint64_t apart = 0;
        const uint8_t *a = thumbs + small * n, *b = thumbs + small * add;
        for (size_t k = 0; k < small; k++) apart += abs(a[k] - b[k]);
        if (apart < far[n]) far[n] = apart;
      }
    }
    if (chosen_count >= want) break;
    if (given == 11 && add != frames - 1 && !chosen[frames - 1] && !(entries[to].flags & CARET)) add = frames - 1;
    else if (given < argc) add = atoi(argv[given++]) - from;
    else {
      // The picture least like any chosen one.
      add = -1;
      for (int n = 0; n < frames; n++)
        if (!chosen[n] && !(entries[from + n].flags & CARET) && far[n] && far[n] != UINT64_MAX && (add < 0 || far[n] > far[add])) add = n;
      if (add < 0) break;
    }
  }
  at_entry = -1;
  for (int n = 0; n < frames; n++) {
    if (!chosen[n]) continue;
    go(from + n);
    char path[4096];
    snprintf(path, sizeof path, "%s-%d.ppm", argv[10], from + n);
    FILE *file = fopen(path, "wb");
    if (!file) die(path);
    fprintf(file, "P6 %d %d 255\n", cut.w, cut.h);
    uint8_t *row = need(malloc((size_t)cut.w * 3));
    for (int y = 0; y < cut.h; y++) {
      for (int x = 0; x < cut.w; x++) {
        uint32_t p = picture[(size_t)(cut.y + y) * W + cut.x + x];
        row[x * 3] = p >> 16;
        row[x * 3 + 1] = p >> 8;
        row[x * 3 + 2] = p;
      }
      fwrite(row, 3, cut.w, file);
    }
    free(row);
    if (fclose(file)) die(path);
    printf("%d %.3f\n", from + n, entries[from + n].at);
  }
}

static void raw(char **argv) {
  load(argv[2]);
  double from = atof(argv[3]), to = atof(argv[4]), step = atof(argv[5]);
  if (!(step > 0)) die("raw: a step above 0");
  int n = shown_at(from);
  for (double at = from; at < to + step; at += step) {
    // Each picture gets its turn, also one shorter than a step, unless that
    // would leave the video more than 3 steps behind.
    if (at > from && n + 1 < count && entries[n + 1].at <= at && entries[n + 1].at <= to) {
      n++;
      while (n + 1 < count && entries[n + 1].at <= at - 3 * step && entries[n + 1].at <= to) n++;
    }
    go(n);
    if (fwrite(picture, 4, (size_t)W * H, stdout) != (size_t)W * H) return;
  }
}

int main(int argc, char **argv) {
  errno = 0;
  if (argc == 5 && !strcmp(argv[1], "record")) {
    limit = atoll(argv[4]);
    record(argv[2], atof(argv[3]));
  } else if (argc >= 11 && !strcmp(argv[1], "pick")) {
    pick(argc, argv);
  } else if (argc == 6 && !strcmp(argv[1], "raw")) {
    raw(argv);
  } else if (argc == 2 && !strcmp(argv[1], "watch")) {
    return watch();
  } else {
    fputs("usage: recorder record|pick|raw FOLDER ... or recorder watch (see recorder.c)\n", stderr);
    return 2;
  }
  return fflush(stdout) ? 1 : 0;
}
