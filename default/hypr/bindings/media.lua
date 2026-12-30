-- Volume, brightness, keyboard backlight, and touchpad controls.
o.bind_group("Hardware keys")
o.bind("XF86AudioRaiseVolume", "Volume up", { audio = "raise" }, { locked = true, repeating = true })
o.bind("XF86AudioLowerVolume", "Volume down", { audio = "lower" }, { locked = true, repeating = true })
o.bind("XF86AudioMute", "Mute", { audio = "mute-toggle" }, { locked = true })
-- Caps Lock and Num Lock stay the apps' keys; the shell hears of them to show
-- which way they went (shell/services/LockKeys.qml). No name, so they are no
-- row in Settings › Keybindings: there is nothing to move to another key.
for _, key in ipairs({ "Caps_Lock", "Num_Lock" }) do
  o.bind(key, nil, hl.dsp.global("karchy:lock-keys"), { locked = true, non_consuming = true, transparent = true, ignore_mods = true })
end
o.bind("XF86AudioMicMute", "Mute microphone", "karchy-audio-input-mute", { locked = true })
-- A laptop's camera key cuts the camera off in hardware. The key is left to
-- apps as well; karchy-camera-privacy shows what the switch did and sets the
-- key's light, and says nothing on a keyboard whose camera has no switch.
o.bind("XF86WebCam", "Camera privacy switch", "karchy-camera-privacy", { locked = true, non_consuming = true })
o.bind("XF86CameraAccessToggle", "Camera privacy switch", "karchy-camera-privacy", { locked = true, non_consuming = true })
o.bind("XF86MonBrightnessUp", "Brightness up", { brightness = "raise" }, { locked = true, repeating = true })
o.bind("XF86MonBrightnessDown", "Brightness down", { brightness = "lower" }, { locked = true, repeating = true })
o.bind("SHIFT + XF86MonBrightnessUp", "Brightness maximum", "karchy-brightness-display 100%", { locked = true, repeating = true })
o.bind("SHIFT + XF86MonBrightnessDown", "Brightness minimum", "karchy-brightness-display 1%", { locked = true, repeating = true })
o.bind("XF86KbdBrightnessUp", "Keyboard brightness up", "karchy-brightness-keyboard up", { locked = true, repeating = true })
o.bind("XF86KbdBrightnessDown", "Keyboard brightness down", "karchy-brightness-keyboard down", { locked = true, repeating = true })
-- MacBooks have no keyboard-backlight keys. Ctrl and the display brightness
-- keys drive the keyboard backlight instead. The labels stay the short ones:
-- the keybindings menu elides a row past 78 characters.
o.bind("CTRL + XF86MonBrightnessDown", "Keyboard brightness down", "karchy-brightness-keyboard down", { locked = true, repeating = true })
o.bind("CTRL + XF86MonBrightnessUp", "Keyboard brightness up", "karchy-brightness-keyboard up", { locked = true, repeating = true })
o.bind("XF86KbdLightOnOff", "Keyboard backlight cycle", "karchy-brightness-keyboard cycle", { locked = true })
o.bind_toggle("XF86TouchpadToggle", "Toggle touchpad", "touchpad", { locked = true })
o.bind("XF86TouchpadOn", "Enable touchpad", "karchy-toggle-touchpad on", { locked = true })
o.bind("XF86TouchpadOff", "Disable touchpad", "karchy-toggle-touchpad off", { locked = true })

-- Precise volume and brightness controls.
o.bind("ALT + XF86AudioRaiseVolume", "Volume up precise", "karchy-audio-output-volume +1", { locked = true, repeating = true })
o.bind("ALT + XF86AudioLowerVolume", "Volume down precise", "karchy-audio-output-volume -1", { locked = true, repeating = true })
o.bind("ALT + XF86MonBrightnessUp", "Brightness up precise", "karchy-brightness-display +1%", { locked = true, repeating = true })
o.bind("ALT + XF86MonBrightnessDown", "Brightness down precise", "karchy-brightness-display 1%-", { locked = true, repeating = true })

-- Media controls.
o.bind("XF86AudioNext", "Next track", { ipc = "media.next" }, { locked = true })
o.bind("ALT + XF86AudioPlay", "Next track", { ipc = "media.next" }, { locked = true })
o.bind("XF86AudioPause", "Pause", { ipc = "media.playPause" }, { locked = true })
o.bind("XF86AudioPlay", "Play", { ipc = "media.playPause" }, { locked = true })
o.bind("XF86AudioPrev", "Previous track", { ipc = "media.previous" }, { locked = true })
o.bind("ALT + SHIFT + XF86AudioPlay", "Previous track", { ipc = "media.previous" }, { locked = true })
o.bind("XF86Eject", "Eject media", "eject", { locked = true })

o.bind("SHIFT + XF86AudioMute", "Switch audio output", "karchy-audio-output-switch", { locked = true })
o.bind("SHIFT + XF86AudioPause", "Switch media source", "karchy-audio-source-switch", { locked = true })
o.bind("SHIFT + XF86AudioPlay", "Switch media source", "karchy-audio-source-switch", { locked = true })
