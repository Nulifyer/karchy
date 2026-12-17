# A MacBookPro12,1 can hang on waking from hibernation when the image was
# saved with its Broadcom Wi-Fi driver (brcmfmac) loaded. On that Mac the
# sleep units that write an image (hibernate, hybrid sleep, suspend then
# hibernate) get a drop-in that unloads the driver first and loads it again
# after the wake; a fresh install gets the same from the installer. It writes
# nothing on any other computer, and the same files when run again.
/usr/lib/karchy/wifi-hibernate setup
