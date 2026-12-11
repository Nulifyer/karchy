# shellcheck shell=bash disable=SC2034  # sets KARCHY_* variables used by the other install files
# The installer form: collects every answer up front, then the install runs
# unattended. Sourced by install/karchy-install. Writes KARCHY_* variables.

# Esc or Ctrl-C at a question that asks for an answer ends the installer
# before anything changes; at a yes/no question Esc means No (gum can't tell
# them apart), and Ctrl-C ends it. The final "Erase and install" defaults to No.
form_cancel() {
  ui_line
  ui_line "Install cancelled. Nothing was changed; run karchy-install to start again."
  exit 1
}

# What went wrong with an answer, above the question when it is asked again.
form_retry() {
  ui_line "$1" "$UI_RED"
}

# A yes/no question: 0 yes, 1 no. gum exits 130 on Ctrl-C, which cancels.
form_yes_no() {
  local code=0
  gum confirm "$@" || code=$?
  ((code == 130)) && form_cancel
  return "$code"
}

# Pick one line from stdin with gum filter, again until something matches.
# Runs in a subshell, so a cancel returns 1 and the caller cancels.
form_pick() {
  local header="$1" value="$2" list choice
  list=$(cat)
  while true; do
    choice=$(gum filter --header "$header" --value "$value" <<<"$list") || return 1
    [[ -n $choice ]] && { printf '%s' "$choice"; return; }
    form_retry "Pick one from the list (type to narrow it down)."
  done
}

# gum draws the form; jq reads the disks (install/disks.sh). An answer file
# needs only jq.
form_require_tools() {
  local -a missing=()
  local tool
  for tool in "$@"; do
    type -P "$tool" >/dev/null || missing+=("$tool")
  done
  ((${#missing[@]})) || return 0
  log "installing ${missing[*]} for the installer"
  pacman -Sy --noconfirm --needed "${missing[@]}" >>"$KARCHY_INSTALL_LOG" 2>&1 || die "could not install ${missing[*]}"
}

# Where karchy goes (D-272): every disk by its model, size and what is on it
# now, the device name last. Picking it is the whole choice; the summary
# names it again in red before anything is erased. Changing the disks from
# the summary comes back here with the earlier pick selected; the first time,
# an empty internal disk is selected when there is one.
form_disk() {
  local -a rows paths
  local choice i selected=""
  mapfile -t paths < <(disks_table | cut -f1)
  ((${#paths[@]})) || die "no disk to install on: lsblk lists none besides the install media"
  mapfile -t rows < <(disks_picker_rows)
  if ((${#paths[@]} == 1)); then
    KARCHY_DISK=${paths[0]}
    form_screen
    return
  fi
  for i in "${!paths[@]}"; do
    if [[ ${paths[i]} == "${KARCHY_DISK:-}" ]]; then
      selected=${rows[i]}
      break
    fi
    [[ -n $selected || $(disks_field "${paths[i]}" kind) != internal ]] || ! disks_empty "${paths[i]}" || selected=${rows[i]}
  done
  choice=$(gum choose --header "Where do you want to install karchy? That disk is erased." \
    ${selected:+--selected "$selected"} "${rows[@]}") || form_cancel
  for i in "${!rows[@]}"; do
    [[ ${rows[i]} == "$choice" ]] && KARCHY_DISK=${paths[i]}
  done
  form_screen
}

# One question for disk encryption and login together (D-130), so the plain
# answer is the safe one: Encrypted is selected already. Without encryption
# the computer still asks for the password at every boot: no install starts
# without one (user, 2026-11-19).
FORM_PROTECT_ENCRYPTED="Encrypted: the disk password at boot also logs you in"
FORM_PROTECT_LOGIN="Not encrypted: a sign-in screen asks for your password at boot"

form_protection() {
  local choice
  while true; do
    choice=$(gum choose --header "Disk encryption" --selected "$FORM_PROTECT_ENCRYPTED" \
      "$FORM_PROTECT_ENCRYPTED" "$FORM_PROTECT_LOGIN") || form_cancel
    if [[ $choice == "$FORM_PROTECT_ENCRYPTED" ]]; then
      KARCHY_ENCRYPT=encrypted
      return
    fi
    ui_line "Without encryption, anyone who has this computer or its disk can read" "$UI_RED"
    ui_line "your files. The sign-in screen only keeps people out of the desktop." "$UI_RED"
    ui_line
    if form_yes_no --default=false --affirmative "Don't encrypt" --negative "Choose again" \
      "Install without disk encryption?"; then
      KARCHY_ENCRYPT=login
      return
    fi
    form_screen
  done
}

# How a choice reads in the answers and in the summary.
form_protection_label() {
  case "$KARCHY_ENCRYPT" in
    encrypted) echo "encrypted; the disk password also logs you in" ;;
    login) echo "not encrypted; sign-in screen at boot" ;;
  esac
}

# The other internal disks (D-132, D-272), each asked about in turn: keep
# its files, which are then mounted (D-24), or erase it and use it for
# storage, encrypted with the system disk or not; an empty disk can also stay
# empty. Every disk or volume that is used gets a name, shown in Files and
# used for its folder in /mnt. An encrypted volume on a kept disk opens at
# boot with the system disk once its password is known: the install password
# is tried first. Encrypted storage needs an encrypted system disk, where the
# key that opens it at boot is kept.
#
# The answers: KARCHY_ENCRYPT_DISKS and KARCHY_PLAIN_DISKS (disks to erase),
# KARCHY_DISK_NAMES ("<disk or volume>=<name>") and KARCHY_UNLOCK (kept
# encrypted volume -> its password). form_disk_plan reads them back.
declare -gA KARCHY_UNLOCK=()
KARCHY_DISK_NAMES=()

FORM_KEEP="Keep its files and use it"
FORM_ERASE_ENCRYPTED="Erase it and use it for storage, encrypted"
FORM_ERASE_PLAIN="Erase it and use it for storage, not encrypted"
FORM_USE_ENCRYPTED="Use it for storage, encrypted"
FORM_USE_PLAIN="Use it for storage, not encrypted"
FORM_LEAVE_EMPTY="Leave it empty"

form_other_disks() {
  local -a disks options
  local disk choice name default
  KARCHY_ENCRYPT_DISKS="" KARCHY_PLAIN_DISKS=""
  KARCHY_DISK_NAMES=()
  KARCHY_UNLOCK=()
  FORM_OTHERS_ASKED=""
  mapfile -t disks < <(disks_others "$KARCHY_DISK")
  for disk in "${disks[@]}"; do
    form_disk_heading "$disk"
    if disks_empty "$disk"; then
      options=()
      ! install_encrypted || options+=("$FORM_USE_ENCRYPTED")
      options+=("$FORM_USE_PLAIN" "$FORM_LEAVE_EMPTY")
      default=${options[0]}
    else
      options=("$FORM_KEEP")
      ! install_encrypted || options+=("$FORM_ERASE_ENCRYPTED")
      options+=("$FORM_ERASE_PLAIN")
      default=$FORM_KEEP
    fi
    choice=$(gum choose --header "What should karchy do with it?" --selected "$default" "${options[@]}") || form_cancel
    case "$choice" in
      "$FORM_ERASE_ENCRYPTED" | "$FORM_USE_ENCRYPTED" | "$FORM_ERASE_PLAIN" | "$FORM_USE_PLAIN")
        name=$(form_name "Name in Files" "$(form_free_name Data)") || form_cancel
        KARCHY_DISK_NAMES+=("$disk=$name")
        if [[ $choice == "$FORM_ERASE_ENCRYPTED" || $choice == "$FORM_USE_ENCRYPTED" ]]; then
          KARCHY_ENCRYPT_DISKS+="${KARCHY_ENCRYPT_DISKS:+ }$disk"
        else
          KARCHY_PLAIN_DISKS+="${KARCHY_PLAIN_DISKS:+ }$disk"
        fi
        ;;
      "$FORM_KEEP") form_keep_volumes "$disk" ;;
    esac
    form_screen
  done
  ((${#disks[@]} == 0)) || FORM_OTHERS_ASKED=1
  form_screen
}

# The disk a question is about, above it: its model and size, and what is
# on it now.
form_disk_heading() {
  ui_line "Another disk: $(disks_title "$1")"
  ui_line "On it now: $(disks_field "$1" contents)" "$UI_DIM"
  ui_line
}

# The volumes of a kept disk that karchy mounts, each with a name, and the
# password of each encrypted one. An encrypted volume left locked, or one
# that holds no filesystem karchy mounts, gets no name.
form_keep_volumes() {
  local disk="$1" line part fstype label default name pass inner
  local -a volumes
  mapfile -t volumes < <(disks_volumes "$disk")
  for line in "${volumes[@]}"; do
    IFS=$'\x1f' read -r part fstype label _ <<<"$line"
    if [[ $fstype == crypto_LUKS ]]; then
      install_encrypted || continue
      pass=$(form_volume_password "$part" "$label")
      # The screen again, without a "wrong password" line under it.
      form_screen
      form_disk_heading "$disk"
      [[ -n $pass ]] || continue
      inner=$(form_peek "$part" "$pass")
      IFS=$'\x1f' read -r fstype label <<<"$inner"
      [[ " ntfs exfat vfat ext4 btrfs xfs " == *" ${fstype:-none} "* ]] || continue
      KARCHY_UNLOCK[$part]=$pass
    fi
    default=$label
    [[ -n $default || $fstype != ntfs ]] || ! disks_windows "$disk" || default=Windows
    default=$(form_free_name "${default:-Disk}")
    name=$(form_name "Name in Files for ${label:-its $(disks_fs_name "$fstype") part}" "$default") || form_cancel
    KARCHY_DISK_NAMES+=("$part=$name")
  done
}

# The password that opens an encrypted volume: the install password when it
# does, otherwise one asked for, again until it opens the volume. Empty when
# the person leaves it locked.
form_volume_password() {
  local part="$1" label="$2" pass
  if printf '%s' "$KARCHY_PASSWORD" | cryptsetup open --test-passphrase --key-file=- "$part" 2>/dev/null; then
    printf '%s' "$KARCHY_PASSWORD"
    return
  fi
  while true; do
    pass=$(gum input --password --header "Password for ${label:-the encrypted part} (Enter leaves it locked)") || form_cancel
    [[ -n $pass ]] || return 0
    if printf '%s' "$pass" | cryptsetup open --test-passphrase --key-file=- "$part" 2>/dev/null; then
      printf '%s' "$pass"
      return
    fi
    form_retry "That password doesn't open ${label:-it}." >&2
  done
}

# What an encrypted volume holds: "<fstype>\x1f<label>", read through a
# read-only mapping that is closed again at once.
form_peek() {
  local part="$1" pass="$2" peek=karchy-peek type="" label=""
  printf '%s' "$pass" | cryptsetup open --readonly --key-file=- "$part" "$peek" 2>/dev/null || return 0
  udevadm settle 2>/dev/null || true
  type=$(blkid -o value -s TYPE "/dev/mapper/$peek" 2>/dev/null || true)
  label=$(blkid -o value -s LABEL "/dev/mapper/$peek" 2>/dev/null || true)
  cryptsetup close "$peek" 2>/dev/null || true
  printf '%s\x1f%s\n' "$type" "$label"
}

# A name for a disk in Files: Enter keeps the suggested one. Letters, digits,
# spaces, dot, dash and underscore, up to 32, and not one another disk has
# (ignoring case, as their folders in /mnt would clash).
form_name() {
  local header="$1" default="$2" name=""
  while true; do
    name=$(gum input --header "$header (Enter keeps $default)" --placeholder "$default" --value "$name") || return 1
    name=${name:-$default}
    if [[ ! $name =~ ^[A-Za-z0-9][A-Za-z0-9\ ._-]{0,31}$ ]]; then
      form_retry "Use letters, digits, spaces, dots, dashes and underscores, up to 32." >&2
    elif form_name_taken "$name"; then
      form_retry "Another disk is already called $name." >&2
    else
      printf '%s' "$name"
      return
    fi
  done
}

form_name_taken() {
  local entry taken
  for entry in "${KARCHY_DISK_NAMES[@]}"; do
    taken=${entry#*=}
    [[ ${taken,,} == "${1,,}" ]] && return 0
  done
  return 1
}

# Words joined with a separator: form_join ", " a b c.
form_join() {
  local separator="$1" out="" word
  shift
  for word in "$@"; do
    out+="${out:+$separator}$word"
  done
  printf '%s' "$out"
}

# The first of "Data", "Data 2", "Data 3" ... no disk has yet.
form_free_name() {
  local name="$1" number=2
  while form_name_taken "$name"; do
    name="$1 $number"
    number=$((number + 1))
  done
  printf '%s' "$name"
}

# What happens to each other internal disk, from the answers (the form's or
# an answer file's): "<disk><TAB><what happens>", what happens starting with
# "erased", "kept" or "stays empty".
form_disk_plan() {
  local disk name line part fstype label
  local -a said
  while IFS= read -r disk; do
    name=$(form_disk_name_of "$disk")
    if [[ " $KARCHY_ENCRYPT_DISKS " == *" $disk "* ]]; then
      printf '%s\terased, becomes %s (encrypted)\n' "$disk" "${name:-storage}"
    elif [[ " $KARCHY_PLAIN_DISKS " == *" $disk "* ]]; then
      printf '%s\terased, becomes %s (not encrypted)\n' "$disk" "${name:-storage}"
    elif disks_empty "$disk"; then
      printf '%s\tstays empty\n' "$disk"
    else
      said=()
      while IFS=$'\x1f' read -r part fstype label _; do
        name=$(form_disk_name_of "$part")
        if [[ $fstype != crypto_LUKS ]]; then
          said+=("shown as ${name:-${label:-$(disks_fs_name "$fstype") part}}")
        elif [[ -n ${KARCHY_UNLOCK[$part]+set} ]]; then
          said+=("shown as ${name:-${label:-encrypted part}}, opens at boot")
        else
          said+=("${label:-the encrypted part} stays locked")
        fi
      done < <(disks_volumes "$disk")
      ((${#said[@]})) || said=("nothing on it that karchy opens")
      printf '%s\tkept, %s\n' "$disk" "$(form_join "; " "${said[@]}")"
    fi
  done < <(disks_others "$KARCHY_DISK")
}

# The name a disk or volume was given, or nothing.
form_disk_name_of() {
  local entry
  for entry in "${KARCHY_DISK_NAMES[@]}"; do
    [[ ${entry%%=*} == "$1" ]] && { printf '%s' "${entry#*=}"; return; }
  done
  return 0
}

# The other disks on the form's screen, by the names they were given:
# "Photos, Archive, Games (erased), Windows".
form_other_disks_label() {
  local entry disk
  local -a parts=()
  for entry in "${KARCHY_DISK_NAMES[@]}"; do
    disk=${entry%%=*}
    [[ " $KARCHY_ENCRYPT_DISKS $KARCHY_PLAIN_DISKS " == *" $disk "* ]] || disk=""
    parts+=("${entry#*=}${disk:+ (erased)}")
  done
  ((${#parts[@]})) || parts=("kept as they are")
  form_join ", " "${parts[@]}"
}


form_password() {
  local first second header="Password (logs you in, and is asked for by sudo)"
  ! install_encrypted || header="Password (unlocks the disk and logs you in)"
  while true; do
    first=$(gum input --password --header "$header") || form_cancel
    second=$(gum input --password --header "Confirm password") || form_cancel
    if [[ -z $first ]]; then
      form_retry "The password can't be empty."
    elif [[ $first != "$second" ]]; then
      form_retry "The passwords don't match."
    else
      break
    fi
  done
  KARCHY_PASSWORD="$first"
}

# The form's screen: the header and the answers given so far. Drawn again
# after each answer, so a question never scrolls the earlier ones away and a
# retry message doesn't outlive its question.
form_screen() {
  ui_header "Install karchy" 14
  [[ $KARCHY_UI == tui ]] || return 0
  ui_line "Esc stops the installer. Nothing is erased until you confirm at the end." "$UI_DIM"
  ui_line
  [[ -z ${KARCHY_KEYMAP:-} ]] || ui_field "Keyboard" "$KARCHY_KEYMAP"
  [[ -z ${KARCHY_DISK:-} ]] || ui_field "Install on" "$(disks_title "$KARCHY_DISK")"
  [[ -z ${KARCHY_ENCRYPT:-} ]] || ui_field "Encryption" "$(form_protection_label)"
  [[ -z ${KARCHY_USER:-} ]] || ui_field "User" "$KARCHY_USER"
  [[ -z ${KARCHY_FULL_NAME:-} ]] || ui_field "Full name" "$KARCHY_FULL_NAME"
  [[ -z ${KARCHY_PASSWORD:-} ]] || ui_field "Password" "set"
  [[ -z ${FORM_OTHERS_ASKED:-} ]] || ui_field "Other disks" "$(form_other_disks_label)"
  [[ -z ${KARCHY_HOSTNAME:-} ]] || ui_field "Computer" "$KARCHY_HOSTNAME"
  [[ -z ${KARCHY_TIMEZONE:-} ]] || ui_field "Timezone" "$KARCHY_TIMEZONE"
  [[ -z ${KARCHY_CHANNEL:-} ]] || ui_field "Updates" "$KARCHY_CHANNEL channel"
  [[ -z ${KARCHY_KEYMAP:-} ]] || ui_line
}

form_run() {
  local reason
  form_require_tools gum jq
  # An unattended config's variables don't belong in a form's first screen.
  unset KARCHY_KEYMAP KARCHY_DISK KARCHY_USER KARCHY_PASSWORD KARCHY_HOSTNAME KARCHY_TIMEZONE KARCHY_CHANNEL
  unset KARCHY_ENCRYPT KARCHY_ENCRYPT_DISKS KARCHY_PLAIN_DISKS
  KARCHY_DISK_NAMES=() FORM_OTHERS_ASKED=""
  KARCHY_UNLOCK=()
  form_screen

  # The layout first: every answer after it, the disk's name and the password
  # that unlocks the disk at boot, is typed with it.
  KARCHY_KEYMAP=$(localectl list-keymaps | form_pick "Keyboard layout" "us") || form_cancel
  loadkeys "$KARCHY_KEYMAP" 2>/dev/null || true
  form_screen
  form_disk
  form_protection
  form_screen

  while true; do
    KARCHY_USER=$(gum input --header "Username" --placeholder "lowercase letters, digits, - or _" --value "${KARCHY_USER:-}") || form_cancel
    reason=$(form_user_refusal "$KARCHY_USER")
    [[ -n $reason ]] || break
    form_retry "$reason"
  done
  form_screen

  form_password
  form_screen
  # After the password: an encrypted volume on a kept disk is tried with it.
  form_other_disks
  form_screen
  # The account's full name, shown at the sign-in screen and in Settings ›
  # Users, and git's author name.
  KARCHY_FULL_NAME=""
  while true; do
    KARCHY_FULL_NAME=$(gum input --header "Full name (optional)" --value "$KARCHY_FULL_NAME") || form_cancel
    reason=$(form_user_refusal "$KARCHY_USER" "$KARCHY_FULL_NAME")
    [[ -n $reason ]] || break
    form_retry "$reason"
  done
  while true; do
    KARCHY_EMAIL=$(gum input --header "Email (for git, optional)" --value "${KARCHY_EMAIL:-}") || form_cancel
    [[ -z $KARCHY_EMAIL || $KARCHY_EMAIL =~ ^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$ ]] && break
    form_retry "That doesn't look like an email address (name@example.com). Leave it empty to skip."
  done

  # The default shows as a placeholder, which typing replaces; a prefilled
  # value would be added to ("karchykarchy"). Only a name that was typed and
  # refused comes back in the field, to be corrected.
  KARCHY_HOSTNAME=""
  while true; do
    KARCHY_HOSTNAME=$(gum input --header "Computer name (Enter keeps karchy)" --placeholder "karchy" \
      --value "$KARCHY_HOSTNAME") || form_cancel
    KARCHY_HOSTNAME=${KARCHY_HOSTNAME:-karchy}
    [[ $KARCHY_HOSTNAME =~ ^[A-Za-z0-9][A-Za-z0-9-]{0,62}$ ]] && break
    form_retry "Use letters, digits and -."
  done
  form_screen

  KARCHY_TIMEZONE=$(timedatectl list-timezones | form_pick "Timezone" "") || form_cancel
  form_screen

  # Only channels with a release: before karchy's first release, stable has
  # none, and installing from it would fail after the disk is erased.
  local -a channels=()
  local channel header="Release channel for karchy's own updates (Settings can change it later)"
  for channel in stable nightly; do
    channel_published "$channel" && channels+=("$channel")
  done
  ((${#channels[@]} > 0)) || die "karchy's package repositories at $KARCHY_REPO_SERVER can't be reached; nothing was changed. Check the network and run karchy-install again."
  KARCHY_CHANNEL=$(gum choose --header "$header" --selected "${channels[0]}" "${channels[@]}") || form_cancel
  form_screen

  KARCHY_SECUREBOOT=no
  if firmware_setup_mode; then
    # gum draws its question on one line and cuts it at the screen's edge,
    # so the explanation goes above it, each line within 80 columns.
    ui_line "The firmware is in Setup Mode, so karchy can enroll its own keys" "$UI_DIM"
    ui_line "(with Microsoft's, for GPU firmware and dual boot)." "$UI_DIM"
    if form_yes_no --default=true "Set up Secure Boot?"; then
      KARCHY_SECUREBOOT=yes
    fi
  fi

  KARCHY_BEES=yes
  ui_line "bees finds identical data and stores it once: it saves space with" "$UI_DIM"
  ui_line "worktrees, caches and copied VM disks." "$UI_DIM"
  if ! form_yes_no --default=true "Deduplicate the disk in the background?"; then
    KARCHY_BEES=no
  fi
}

# Why a name (and a full name, the second argument) can't be the new
# account's, or nothing. The rule is the one
# Settings › Users applies to accounts added later (system/users): its
# shape, and the names the installed system makes for itself (root, service
# users, groups), which useradd would refuse only after the disk is erased.
form_user_refusal() {
  local reason
  reason=$("$KARCHY_SRC/system/users/users-settings" check add "$1" admin "${2:-}" 2>&1 >/dev/null) || true
  printf '%s' "${reason#users-settings: }"
}

# Whether a release channel has a published repository (its database).
channel_published() {
  curl -fsL --max-time 20 -o /dev/null "$KARCHY_REPO_SERVER/repo-$1/karchy.db"
}

# The last question, under the summary. Erase and install starts; Change
# disks asks the disk questions again, keeping every other answer; Stop
# (selected) ends the installer with nothing changed. 0 to install, 1 to
# change the disks.
FORM_INSTALL="Erase and install"
FORM_CHANGE_DISKS="Change disks"
FORM_STOP="Stop"

form_confirm() {
  local choice
  choice=$(gum choose --header "Erase and install karchy?" --selected "$FORM_STOP" \
    "$FORM_INSTALL" "$FORM_CHANGE_DISKS" "$FORM_STOP") || form_cancel
  case "$choice" in
    "$FORM_INSTALL") return 0 ;;
    "$FORM_CHANGE_DISKS") return 1 ;;
    *) form_cancel ;;
  esac
}

form_change_disks() {
  FORM_OTHERS_ASKED=""
  form_screen
  form_disk
  form_protection
  form_screen
  form_other_disks
  form_screen
}

# The encrypted volumes on the kept disks that the install password opens,
# into KARCHY_UNLOCK: an answer file's kept encrypted disks open at boot when
# they share the password. Only with an encrypted system disk, where their
# keys go.
form_unlock_with_password() {
  local disk part fstype
  KARCHY_UNLOCK=()
  install_encrypted || return 0
  while IFS= read -r disk; do
    [[ " $KARCHY_ENCRYPT_DISKS $KARCHY_PLAIN_DISKS " != *" $disk "* ]] || continue
    while IFS=$'\x1f' read -r part fstype _; do
      [[ $fstype == crypto_LUKS ]] || continue
      printf '%s' "$KARCHY_PASSWORD" | cryptsetup open --test-passphrase --key-file=- "$part" 2>/dev/null || continue
      KARCHY_UNLOCK[$part]=$KARCHY_PASSWORD
    done < <(disks_volumes "$disk")
  done < <(disks_others "$KARCHY_DISK")
}

# Load answers from a file instead of asking (unattended installs and tests).
# The file sets the same KARCHY_* variables; it must be readable only by root.
form_load() {
  local file="$1"
  [[ -f $file ]] || die "config file not found: $file"
  form_require_tools jq
  KARCHY_DISK_NAMES=()
  # shellcheck source=/dev/null
  source "$file"
  local var
  for var in KARCHY_DISK KARCHY_USER KARCHY_PASSWORD KARCHY_HOSTNAME KARCHY_TIMEZONE; do
    [[ -n ${!var:-} ]] || die "$file does not set $var"
  done
  local refusal
  refusal=$(form_user_refusal "$KARCHY_USER")
  [[ -z $refusal ]] || die "$file names \"$KARCHY_USER\" as the user. $refusal Nothing was changed."
  refusal=$(form_user_refusal "$KARCHY_USER" "${KARCHY_FULL_NAME:-}")
  [[ -z $refusal ]] || die "$file sets KARCHY_FULL_NAME to \"$KARCHY_FULL_NAME\". $refusal Nothing was changed."
  [[ -b $KARCHY_DISK ]] || die "$file names $KARCHY_DISK as the disk, which is not a disk on this computer (lsblk lists them); nothing was changed."
  KARCHY_KEYMAP=${KARCHY_KEYMAP:-us}
  KARCHY_BEES=${KARCHY_BEES:-yes}
  # The form's question about disk encryption (D-130): encrypted (the
  # default) or login (no encryption, a sign-in screen at boot). There is no
  # install that starts without a password.
  KARCHY_ENCRYPT=${KARCHY_ENCRYPT:-encrypted}
  [[ $KARCHY_ENCRYPT =~ ^(encrypted|login)$ ]] ||
    die "KARCHY_ENCRYPT is \"$KARCHY_ENCRYPT\"; it must be encrypted (the default) or login (no disk encryption, a sign-in screen at boot). karchy has no install that starts without a password; nothing was changed."
  # Other internal disks to erase and encrypt (D-132), separated by spaces.
  KARCHY_ENCRYPT_DISKS=${KARCHY_ENCRYPT_DISKS:-}
  local disk
  for disk in $KARCHY_ENCRYPT_DISKS; do
    install_encrypted || die "KARCHY_ENCRYPT_DISKS needs KARCHY_ENCRYPT=encrypted: the key that opens those disks at boot is kept on the encrypted system disk; nothing was changed."
    [[ -b $disk && $(lsblk -dno TYPE "$disk" 2>/dev/null) == disk ]] || die "$file names $disk in KARCHY_ENCRYPT_DISKS, which is not a disk on this computer (lsblk lists them); nothing was changed."
    [[ $disk != "$KARCHY_DISK" ]] || die "$file names $disk both as the system disk and in KARCHY_ENCRYPT_DISKS; nothing was changed."
  done
  # Other internal disks to erase as plain storage (D-272).
  KARCHY_PLAIN_DISKS=${KARCHY_PLAIN_DISKS:-}
  for disk in $KARCHY_PLAIN_DISKS; do
    [[ -b $disk && $(lsblk -dno TYPE "$disk" 2>/dev/null) == disk ]] || die "$file names $disk in KARCHY_PLAIN_DISKS, which is not a disk on this computer (lsblk lists them); nothing was changed."
    [[ $disk != "$KARCHY_DISK" ]] || die "$file names $disk both as the system disk and in KARCHY_PLAIN_DISKS; nothing was changed."
    [[ " $KARCHY_ENCRYPT_DISKS " != *" $disk "* ]] || die "$file names $disk in both KARCHY_ENCRYPT_DISKS and KARCHY_PLAIN_DISKS; nothing was changed."
  done
  # Names in Files for erased disks and kept volumes: "<device>=<name>".
  local entry name
  local -a names=("${KARCHY_DISK_NAMES[@]}")
  KARCHY_DISK_NAMES=()
  for entry in "${names[@]}"; do
    name=${entry#*=}
    [[ $entry == /dev/*=* && $name =~ ^[A-Za-z0-9][A-Za-z0-9\ ._-]{0,31}$ ]] ||
      die "$file has \"$entry\" in KARCHY_DISK_NAMES; each is <device>=<name>, the name letters, digits, spaces, dots, dashes and underscores, up to 32; nothing was changed."
    ! form_name_taken "$name" || die "$file names two disks $name in KARCHY_DISK_NAMES; nothing was changed."
    KARCHY_DISK_NAMES+=("$entry")
  done
  # An encrypted volume on a kept disk opens at boot when the install
  # password opens it.
  form_unlock_with_password
  [[ -z ${KARCHY_KEYRING_KEY_FILE:-} || $KARCHY_ENCRYPT != login ]] ||
    die "KARCHY_KEYRING_KEY_FILE can't be used with KARCHY_ENCRYPT=login: there the keyring opens with the sign-in password, not with a key; nothing was changed."
  # dev: a local packaging/build, for VM tests only.
  KARCHY_CHANNEL=${KARCHY_CHANNEL:-stable}
  [[ $KARCHY_CHANNEL =~ ^(stable|nightly|dev)$ ]] || die "KARCHY_CHANNEL must be stable or nightly"
  channel_published "$KARCHY_CHANNEL" ||
    die "The $KARCHY_CHANNEL channel has no release at $KARCHY_REPO_SERVER/repo-$KARCHY_CHANNEL (or it can't be reached); nothing was changed. Set KARCHY_CHANNEL to a channel with a release."
  # auto: set up Secure Boot when the firmware is in Setup Mode.
  KARCHY_SECUREBOOT=${KARCHY_SECUREBOOT:-auto}
  if [[ $KARCHY_SECUREBOOT == "auto" ]]; then
    KARCHY_SECUREBOOT=no
    firmware_setup_mode && KARCHY_SECUREBOOT=yes
  elif [[ $KARCHY_SECUREBOOT == "yes" ]] && ! firmware_setup_mode; then
    die "KARCHY_SECUREBOOT=yes, but the firmware is not in Setup Mode: clear its Secure Boot keys first, or use auto"
  fi
  KARCHY_FULL_NAME=${KARCHY_FULL_NAME:-}
  KARCHY_EMAIL=${KARCHY_EMAIL:-}
}
