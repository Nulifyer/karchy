# On a computer with 8 GB of memory or less, Chromium-family browsers run
# with Memory Saver: a managed policy in each browser's policy folder that
# exists, written by /usr/lib/karchy/browser-memory-policy. pacman runs it at
# every install and update of karchy-settings; this runs it once for a
# computer whose update brought the helper without running it. It changes
# nothing where the file is already right, and nothing on a computer with
# more memory.
[[ -x /usr/lib/karchy/browser-memory-policy ]] || exit 0
/usr/lib/karchy/browser-memory-policy
