# The recorder of an agent screen (D-367), part of karchy-agent-screen.
BUILD ?= build
PROTOCOL ?= $(shell pkg-config --variable=pkgdatadir wlr-protocols)/unstable/wlr-screencopy-unstable-v1.xml
CFLAGS ?= -O3
override CFLAGS += -std=c17 -Wall -Wextra -Wno-format-truncation -I$(BUILD) $(shell pkg-config --cflags wayland-client libzstd)
LDLIBS += $(shell pkg-config --libs wayland-client libzstd) -lpthread

$(BUILD)/recorder: recorder.c $(BUILD)/wlr-screencopy.h $(BUILD)/wlr-screencopy.c
	$(CC) $(CFLAGS) $(LDFLAGS) -o $@ recorder.c $(BUILD)/wlr-screencopy.c $(LDLIBS)

$(BUILD)/wlr-screencopy.h: $(PROTOCOL)
	mkdir -p $(BUILD)
	wayland-scanner client-header $< $@

$(BUILD)/wlr-screencopy.c: $(PROTOCOL)
	mkdir -p $(BUILD)
	wayland-scanner private-code $< $@
