# Settings › Storage no longer counts what files hold against what they take
# (D-248): the package took karchy-storage-measure.service and its script
# away. Its last result stays behind in the service's state folder,
# /var/lib/karchy/storage, which nothing reads now. Remove the result, and
# the folder when nothing else is in it. A count still running when the
# update came is stopped first, so it doesn't write the file back.
unit=karchy-storage-measure.service
if [[ ! -e /usr/lib/systemd/system/$unit ]]; then
  case $(systemctl show "$unit" -P ActiveState 2>/dev/null) in
    active | activating) systemctl stop "$unit" ;;
    failed) systemctl reset-failed "$unit" ;;
  esac
fi
rm -f /var/lib/karchy/storage/measurement.json /var/lib/karchy/storage/.measurement.*
if [[ -d /var/lib/karchy/storage && ! -L /var/lib/karchy/storage ]]; then
  rmdir --ignore-fail-on-non-empty /var/lib/karchy/storage
fi
