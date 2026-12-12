# karchy's themes in the apps of a Windows computer. Run it in PowerShell with
#
#   irm https://github.com/Nulifyer/karchy/releases/download/repo-stable/karchy-themes.ps1 | iex
#
# and choose a theme and the apps to give it. Running it again brings them up
# to date with karchy's newest release of the theme, or changes or removes it.
# With arguments:
#
#   & ([scriptblock]::Create((irm <the address above>))) -Theme nord -Apps helix,vscode
#   & ([scriptblock]::Create((irm <the address above>))) update     (or remove, list)
#
# Each app gets a theme file of its own and one line in its config that loads
# it, marked "karchy-themes", so changing the theme only replaces the file and
# removing it takes the line out again. A setting the theme replaces (Helix's
# theme, VS Code's colour theme) is kept and put back on remove. This is
# karchy-themes.sh for Windows; the two work alike.
#
# The list shows each theme's colours, and a sample of the chosen theme to
# confirm, in Windows Terminal and in Windows 10's console window from version
# 1703. NO_COLOR leaves them out; KARCHY_THEMES_COLOR=truecolor or none chooses
# for the window.
#
# KARCHY_THEMES_URL fetches the themes from another address, or a folder, with
# karchy-themes.zip as packaging/share-themes/build makes it.
param(
  [string]$Action = '',
  [string]$Theme = '',
  [string[]]$Apps = @(),
  [switch]$Nightly
)

& {
  # The channel whose release this copy came from, whose themes it fetches;
  # packaging/share-themes/build sets it. -Nightly fetches nightly's.
  $Released = 'stable'
  $ErrorActionPreference = 'Stop'
  Set-StrictMode -Version 2

  # A path from a base and a relative path written with backslashes, in the
  # system's own separators.
  function J([string]$Base, [string]$Relative) { [IO.Path]::Combine([string[]](@($Base) + ($Relative -split '\\'))) }

  $AppData = $env:APPDATA
  $LocalAppData = $env:LOCALAPPDATA
  $UserHome = if ($env:USERPROFILE) { $env:USERPROFILE } else { $HOME }
  $State = J $AppData 'karchy-themes'
  $Choices = J $State 'choices'
  $Mark = 'karchy-themes'
  $Utf8 = New-Object System.Text.UTF8Encoding $false

  $AppIds = @('alacritty', 'helix', 'neovim', 'micro', 'vscode', 'discord', 'obsidian', 't3code', 'claude', 'codex', 'opencode', 'pi')
  $AppName = @{
    alacritty = 'Alacritty'; helix = 'Helix'; neovim = 'Neovim'; micro = 'micro'
    vscode = 'VS Code'; discord = 'Discord (Vesktop, Vencord)'; obsidian = 'Obsidian'
    t3code = 'T3 Code'; claude = 'Claude Code'; codex = 'Codex'; opencode = 'OpenCode'; pi = 'Pi'
  }
  $T3Home = if ($env:T3CODE_HOME) { $env:T3CODE_HOME } else { J $UserHome '.t3' }
  $ClaudeHome = if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { J $UserHome '.claude' }
  $CodexDir = if ($env:CODEX_HOME) { $env:CODEX_HOME } else { J $UserHome '.codex' }
  $OpenCodeDir = if ($env:XDG_CONFIG_HOME) { J $env:XDG_CONFIG_HOME 'opencode' } else { J $UserHome '.config\opencode' }
  $PiDir = J $UserHome '.pi\agent'
  $script:Notes = New-Object System.Collections.Generic.List[string]
  $script:Bundle = $null
  $script:ThemeIds = @()
  $script:ThemeName = @{}
  $script:ThemeMode = @{}
  $script:Palette = @{}
  $script:Color = 'none'
  # The start of an escape sequence, as every PowerShell writes it.
  $Csi = [string][char]27 + '['
  $SampleWidth = 40

  function Fail([string]$Message) { throw "karchy-themes: $Message" }
  function Have([string]$Command) { [bool](Get-Command $Command -ErrorAction SilentlyContinue) }
  function Note([string]$Text) { $script:Notes.Add($Text) }

  # ---------------------------------------------------------------- files

  function Read-Text([string]$Path) { [IO.File]::ReadAllText($Path) }
  function Write-Text([string]$Path, [string]$Text) { [IO.File]::WriteAllText($Path, $Text, $Utf8) }

  # A config file's lines, the line ending it uses, and whether its last line
  # ends in one: a file without keeps it that way, so taking the theme out
  # gives the file back exactly.
  function Read-Lines([string]$Path) {
    $text = Read-Text $Path
    $nl = if ($text.Contains("`r`n")) { "`r`n" } else { "`n" }
    $final = $text.Length -eq 0 -or $text.EndsWith("`n")
    $lines = New-Object System.Collections.Generic.List[string]
    if ($text.Length -gt 0) {
      if ($text.EndsWith("`n")) { $text = $text.Substring(0, $text.Length - 1).TrimEnd("`r") }
      foreach ($line in ($text -split "`r?`n")) { $lines.Add($line) }
    }
    return @{ Lines = $lines; Nl = $nl; Final = $final }
  }
  function Write-Lines([string]$Path, $Lines, [string]$Nl, [bool]$Final) {
    if ($Lines.Count -eq 0) { Write-Text $Path ''; return }
    $text = $Lines -join $Nl
    if ($Final) { $text += $Nl }
    Write-Text $Path $text
  }

  function Put([string]$From, [string]$To) {
    New-Item -ItemType Directory -Force -Path (Split-Path $To) | Out-Null
    Copy-Item -Force $From $To
  }

  # A config file the app hasn't got is made, and noted, so remove takes it
  # away again when nothing but karchy-themes' lines were ever in it.
  function Ensure-File([string]$Path) {
    if (Test-Path -LiteralPath $Path -PathType Leaf) { return }
    New-Item -ItemType Directory -Force -Path (Split-Path $Path), $State | Out-Null
    Write-Text $Path ''
    Add-Content -LiteralPath (J $State 'created') -Value $Path -Encoding UTF8
  }

  function Tidy-Created {
    $list = J $State 'created'
    if (-not (Test-Path $list)) { return }
    $rest = @()
    foreach ($path in (Get-Content $list | Select-Object -Unique)) {
      if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { continue }
      $kept = (Read-Text $path) -split "`r?`n" | Where-Object { $_ -notmatch '^\s*$' -and $_ -notmatch '^\s*[{}]*\s*$' }
      if ($kept) { $rest += $path } else { Remove-Item -Force -LiteralPath $path }
    }
    if ($rest) { Set-Content -Path $list -Value $rest -Encoding UTF8 } else { Remove-Item -Force $list }
  }

  # A setting the theme replaces, kept the first time so remove puts it back.
  function Remember([string]$Name, [string]$Value) {
    $dir = J $State 'previous'
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $file = J $dir $Name
    if (-not (Test-Path $file)) { Write-Text $file $Value }
  }
  # What Remember kept, or $null. It stays kept until Forget, once it is put
  # back.
  function Recall([string]$Name) {
    $file = J (J $State 'previous') $Name
    if (-not (Test-Path $file)) { return $null }
    return Read-Text $file
  }
  function Forget([string]$Name) {
    Remove-Item -Force -ErrorAction SilentlyContinue (J (J $State 'previous') $Name)
  }

  # A name for a folder, to remember its settings by.
  function Key-Of([string]$Prefix, [string]$Path) {
    $sha = [Security.Cryptography.SHA256]::Create()
    $hash = $sha.ComputeHash($Utf8.GetBytes($Path))
    return "$Prefix-" + (($hash[0..7] | ForEach-Object { $_.ToString('x2') }) -join '')
  }

  # The lines karchy-themes keeps in a config file sit between "<comment>
  # karchy-themes begin" and "... end". A begin line with no end after it (the
  # end deleted by hand) goes alone, so the person's lines after it stay.
  function Remove-Block([string]$Path, [string]$Comment) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return }
    $doc = Read-Lines $Path; $lines = $doc.Lines; $nl = $doc.Nl; $final = $doc.Final
    $begin = "$Comment $Mark begin"; $end = "$Comment $Mark end"
    $at = $lines.IndexOf($begin)
    if ($at -lt 0) { return }
    $closed = $lines.IndexOf($end, $at) -gt $at
    $out = New-Object System.Collections.Generic.List[string]
    $skip = $false
    foreach ($line in $lines) {
      if ($line -eq $begin) { $skip = $closed; continue }
      if ($skip -and $line -eq $end) { $skip = $false; continue }
      if (-not $skip) { $out.Add($line) }
    }
    Write-Lines $Path $out $nl $final
  }

  function Add-Block([string]$Path, [string]$Comment, [string]$Where, [string[]]$Block) {
    Remove-Block $Path $Comment
    Ensure-File $Path
    $doc = Read-Lines $Path; $lines = $doc.Lines; $nl = $doc.Nl; $final = $doc.Final
    $add = @("$Comment $Mark begin") + $Block + @("$Comment $Mark end")
    if ($Where -eq 'top') { $lines.InsertRange(0, [string[]]$add) } else { $lines.AddRange([string[]]$add) }
    Write-Lines $Path $lines $nl $final
  }

  # Lines ending in "# karchy-themes" are karchy-themes' own; "# karchy-themes: "
  # before a line is one of the person's it turned off.
  function Remove-Marked([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return }
    $doc = Read-Lines $Path; $lines = $doc.Lines; $nl = $doc.Nl; $final = $doc.Final
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($line in $lines) {
      if ($line.EndsWith("# $Mark")) { continue }
      if ($line.StartsWith("# ${Mark}: ")) { $out.Add($line.Substring("# ${Mark}: ".Length)); continue }
      $out.Add($line)
    }
    Write-Lines $Path $out $nl $final
  }

  # A JSON file read strictly: a file with comments (VS Code's settings may
  # have them) is left alone, as writing it again would lose them.
  function Read-Json([string]$Path) {
    $text = Read-Text $Path
    if ($text.Trim().Length -eq 0) { return [PSCustomObject]@{} }
    try {
      if ($PSVersionTable.PSVersion.Major -ge 6) { [void][Text.Json.JsonDocument]::Parse($text) }
      return ConvertFrom-Json -InputObject $text
    } catch { return $null }
  }
  function Write-Json([string]$Path, $Object) { Write-Text $Path ((ConvertTo-Json -InputObject $Object -Depth 100) + "`n") }
  function Is-Object($Value) { $Value -is [Management.Automation.PSCustomObject] }

  # Set a JSON value as a property. An array is built here as a plain object[]:
  # one passed through a function's output comes back wrapped, and Windows
  # PowerShell writes a wrapped array as {"value": [...], "Count": n}.
  function Set-JsonProperty($Object, [string]$Key, [string]$Json) {
    $parsed = ConvertFrom-Json -InputObject $Json
    if ($Json.TrimStart().StartsWith('[')) {
      $items = New-Object System.Collections.ArrayList
      foreach ($item in $parsed) { [void]$items.Add($item) }
      $Object | Add-Member -Force -NotePropertyName $Key -NotePropertyValue $items.ToArray()
    } else {
      $Object | Add-Member -Force -NotePropertyName $Key -NotePropertyValue $parsed
    }
  }

  # Json-Set <file> <key> <JSON value> <name to remember it by>; false when the
  # file can't be read.
  function Json-Set([string]$Path, [string]$Key, [string]$Value, [string]$Name) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { Ensure-File $Path }
    $object = Read-Json $Path
    if ($null -eq $object -or -not (Is-Object $object)) { return $false }
    $old = $object.PSObject.Properties[$Key]
    Remember $Name $(if ($old) { ConvertTo-Json -InputObject $old.Value -Compress -Depth 100 } else { 'null' })
    Set-JsonProperty $object $Key $Value
    Write-Json $Path $object
    return $true
  }

  # Json-Restore <file> <key> <test of the value> <name>: the setting Json-Set
  # replaced, put back while the value still passes the test (is karchy's):
  # one the person chose since stays.
  function Json-Restore([string]$Path, [string]$Key, [scriptblock]$Ours, [string]$Name) {
    $old = Recall $Name
    if ($null -eq $old) { return $true }
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { Forget $Name; return $true }
    $object = Read-Json $Path
    if ($null -eq $object -or -not (Is-Object $object)) { return $false }
    $now = $object.PSObject.Properties[$Key]
    if ($now -and (& $Ours $now.Value)) {
      if ($old -eq 'null') { $object.PSObject.Properties.Remove($Key) } else { Set-JsonProperty $object $Key $old }
      Write-Json $Path $object
    }
    Forget $Name
    return $true
  }

  # ----------------------------------------------------------------- apps

  # Alacritty's version as a number, 14 for 0.14.x; 0 when it can't say.
  function Alacritty-Version {
    if (-not (Have alacritty)) { return 0 }
    $ErrorActionPreference = 'Continue'
    $text = (& alacritty --version 2>$null | Out-String)
    if ($text -match '(\d+)\.(\d+)') { return [int]$Matches[1] * 1000 + [int]$Matches[2] }
    return 0
  }
  function Found-alacritty { Have alacritty }
  function Apply-alacritty([string]$Id) {
    $dir = J $AppData 'alacritty'
    $conf = J $dir 'alacritty.toml'; $theme = J $dir 'karchy-theme.toml'
    Put (J $script:Bundle "$Id\alacritty.toml") $theme
    $version = Alacritty-Version
    if ($version -gt 0 -and $version -lt 13) {
      Note "Alacritty: this version reads alacritty.yml; Alacritty 0.13 or newer reads karchy's theme."
      return
    }
    Ensure-File $conf
    if ((Read-Text $conf).Contains("'$theme'")) { return }
    $doc = Read-Lines $conf; $lines = $doc.Lines; $nl = $doc.Nl; $final = $doc.Final
    $import = -1; $general = -1
    for ($i = 0; $i -lt $lines.Count; $i++) {
      if ($import -lt 0 -and $lines[$i] -match '^\s*(general\.)?import\s*=\s*\[') { $import = $i }
      if ($general -lt 0 -and $lines[$i] -match '^\s*\[general\]') { $general = $i }
    }
    # Imports load before the config, so its own colours, if any, stay. Since
    # 0.14 the import is general.import; 0.13 has it at the top level. A key
    # before the first table is the top level's, and a dotted key there can't
    # sit beside a [general] table, so the line goes into that table if the
    # config has one.
    if ($import -ge 0) {
      $at = $lines[$import].IndexOf('[')
      $lines[$import] = $lines[$import].Substring(0, $at + 1) + "'$theme', " + $lines[$import].Substring($at + 1)
    } elseif ($version -eq 13) {
      $lines.Insert(0, "import = ['$theme'] # $Mark")
    } elseif ($general -ge 0) {
      $lines.Insert($general + 1, "import = ['$theme'] # $Mark")
    } else {
      $lines.Insert(0, "general.import = ['$theme'] # $Mark")
    }
    Write-Lines $conf $lines $nl $final
  }
  function Remove-alacritty {
    $dir = J $AppData 'alacritty'
    $conf = J $dir 'alacritty.toml'; $theme = J $dir 'karchy-theme.toml'
    Remove-Item -Force -ErrorAction SilentlyContinue $theme
    if (-not (Test-Path $conf)) { return }
    Remove-Marked $conf
    Write-Text $conf ((Read-Text $conf).Replace("'$theme', ", ''))
  }

  function Found-helix { Have hx }
  function Apply-helix([string]$Id) {
    $conf = J $AppData 'helix\config.toml'
    Put (J $script:Bundle "$Id\helix.toml") (J $AppData 'helix\themes\karchy.toml')
    Ensure-File $conf
    # A key before the first table is the top level's: the theme goes first,
    # and one of the person's own is turned off, as TOML allows only one.
    $doc = Read-Lines $conf; $lines = $doc.Lines; $nl = $doc.Nl; $final = $doc.Final
    $out = New-Object System.Collections.Generic.List[string]
    $out.Add("theme = `"karchy`" # $Mark")
    $table = $false
    foreach ($line in $lines) {
      if ($line -match '^\s*\[') { $table = $true }
      if (-not $table -and $line -match '^\s*theme\s*=') {
        if (-not $line.EndsWith("# $Mark")) { $out.Add("# ${Mark}: $line") }
        continue
      }
      $out.Add($line)
    }
    Write-Lines $conf $out $nl $final
  }
  function Remove-helix {
    Remove-Marked (J $AppData 'helix\config.toml')
    Remove-Item -Force -ErrorAction SilentlyContinue (J $AppData 'helix\themes\karchy.toml')
  }

  function Neovim-Init {
    $vim = J $LocalAppData 'nvim\init.vim'; $lua = J $LocalAppData 'nvim\init.lua'
    if ((Test-Path $vim) -and -not (Test-Path $lua)) { return $vim } else { return $lua }
  }
  function Found-neovim { Have nvim }
  function Apply-neovim([string]$Id) {
    Put (J $script:Bundle "$Id\neovim-colors.lua") (J $LocalAppData 'nvim-data\site\colors\karchy.lua')
    $init = Neovim-Init
    # Last in the config, so it follows a colour scheme the config sets.
    if ($init.EndsWith('.vim')) {
      Add-Block $init '"' 'end' @('silent! colorscheme karchy')
    } else {
      Add-Block $init '--' 'end' @('pcall(vim.cmd.colorscheme, "karchy")')
    }
  }
  function Remove-neovim {
    $init = Neovim-Init
    if ($init.EndsWith('.vim')) { Remove-Block $init '"' } else { Remove-Block $init '--' }
    Remove-Item -Force -ErrorAction SilentlyContinue (J $LocalAppData 'nvim-data\site\colors\karchy.lua')
  }

  function Found-micro { Have micro }
  function Apply-micro([string]$Id) {
    $dir = J $UserHome '.config\micro'
    Put (J $script:Bundle "$Id\micro.micro") (J $dir 'colorschemes\karchy.micro')
    if (-not (Json-Set (J $dir 'settings.json') 'colorscheme' '"karchy"' 'micro')) {
      Note "micro: set `"colorscheme`": `"karchy`" in $dir\settings.json."
    }
  }
  function Remove-micro {
    $dir = J $UserHome '.config\micro'
    if (-not (Json-Restore (J $dir 'settings.json') 'colorscheme' { param($v) $v -eq 'karchy' } 'micro')) {
      Note "micro: set `"colorscheme`" back to the one you use in $dir\settings.json."
    }
    Remove-Item -Force -ErrorAction SilentlyContinue (J $dir 'colorschemes\karchy.micro')
  }

  # A program run with its output dropped, giving its exit code. Windows
  # PowerShell turns a program's error output into errors, which stop the
  # script, and VS Code's command writes warnings there.
  function Run-Quiet([string]$Command, [string[]]$Arguments) {
    $ErrorActionPreference = 'Continue'
    & $Command @Arguments 2>&1 | Out-Null
    return $LASTEXITCODE
  }

  # VS Code and VSCodium, each with its own settings.
  function VSCode-Editors { @('code', 'codium') | Where-Object { Have $_ } }
  function VSCode-Settings([string]$Cmd) {
    if ($Cmd -eq 'code') { J $AppData 'Code\User\settings.json' } else { J $AppData 'VSCodium\User\settings.json' }
  }
  function Found-vscode { [bool](VSCode-Editors) }
  function Apply-vscode([string]$Id) {
    $label = "Karchy $($script:ThemeName[$Id])"
    $editors = @(VSCode-Editors)
    if (-not $editors) { Note "VS Code: its code command isn't on this computer, so the themes weren't installed."; return }
    foreach ($cmd in $editors) {
      if ((Run-Quiet $cmd @('--install-extension', (J $script:Bundle 'karchy-themes.vsix'), '--force')) -ne 0) {
        Note "VS Code: $cmd could not install the themes."
        continue
      }
      if (-not (Json-Set (VSCode-Settings $cmd) 'workbench.colorTheme' "`"$label`"" "vscode-$cmd")) {
        Note "VS Code: choose `"$label`" in Preferences: Color Theme (its settings hold comments, which this script leaves alone)."
      }
    }
  }
  function Remove-vscode {
    foreach ($cmd in @(VSCode-Editors)) {
      if (-not (Json-Restore (VSCode-Settings $cmd) 'workbench.colorTheme' { param($v) $v -is [string] -and $v.StartsWith('Karchy ') } "vscode-$cmd")) {
        Note 'VS Code: choose your colour theme again in Preferences: Color Theme.'
      }
      [void](Run-Quiet $cmd @('--uninstall-extension', 'nulifyer.karchy-themes'))
    }
  }

  # Vesktop and Discord with Vencord keep their themes the same way.
  function Discord-Dirs { @('vesktop', 'Vencord') | ForEach-Object { J $AppData $_ } | Where-Object { Test-Path $_ -PathType Container } }
  function Found-discord { [bool](Discord-Dirs) }
  function Apply-discord([string]$Id) {
    $n = 0
    foreach ($dir in @(Discord-Dirs)) {
      $n++
      Put (J $script:Bundle "$Id\vesktop.css") (J $dir 'themes\karchy.theme.css')
      if (-not (Json-Set (J $dir 'settings\settings.json') 'enabledThemes' '["karchy.theme.css"]' (Key-Of 'discord' $dir))) {
        Note 'Discord: turn on the Karchy theme in Settings > Vencord > Themes.'
      }
    }
    if ($n -eq 0) { Note "Discord: Vesktop or Vencord hasn't run on this computer, so it has no themes folder yet." }
  }
  function Remove-discord {
    foreach ($dir in @(Discord-Dirs)) {
      if (-not (Json-Restore (J $dir 'settings\settings.json') 'enabledThemes' { param($v) @($v).Count -eq 1 -and @($v)[0] -eq 'karchy.theme.css' } (Key-Of 'discord' $dir))) {
        Note 'Discord: turn the Karchy theme off in Settings > Vencord > Themes.'
      }
      Remove-Item -Force -ErrorAction SilentlyContinue (J $dir 'themes\karchy.theme.css')
    }
  }

  function Obsidian-Vaults {
    $list = J $AppData 'obsidian\obsidian.json'
    if (-not (Test-Path $list)) { return }
    $data = Read-Json $list
    if ($null -eq $data -or -not $data.PSObject.Properties['vaults']) { return }
    foreach ($vault in $data.vaults.PSObject.Properties) {
      if ($vault.Value.PSObject.Properties['path']) { $vault.Value.path }
    }
  }
  function Found-obsidian { [bool](Obsidian-Vaults) }
  function Apply-obsidian([string]$Id) {
    $n = 0
    foreach ($vault in @(Obsidian-Vaults)) {
      if (-not (Test-Path (J $vault '.obsidian') -PathType Container)) { continue }
      $n++
      $theme = J $vault '.obsidian\themes\Karchy'
      Put (J $script:Bundle "$Id\obsidian.css") (J $theme 'theme.css')
      Write-Text (J $theme 'manifest.json') "{`n  `"name`": `"Karchy`",`n  `"version`": `"1.0.0`",`n  `"minAppVersion`": `"0.16.0`",`n  `"author`": `"karchy`"`n}`n"
      if (-not (Json-Set (J $vault '.obsidian\appearance.json') 'cssTheme' '"Karchy"' (Key-Of 'obsidian' $vault))) {
        Note "Obsidian: choose the Karchy theme in Settings > Appearance in $vault."
      }
    }
    if ($n -eq 0) { Note 'Obsidian: it has no vaults on this computer yet.' }
  }
  function Remove-obsidian {
    foreach ($vault in @(Obsidian-Vaults)) {
      if (-not (Test-Path (J $vault '.obsidian') -PathType Container)) { continue }
      if (-not (Json-Restore (J $vault '.obsidian\appearance.json') 'cssTheme' { param($v) $v -eq 'Karchy' } (Key-Of 'obsidian' $vault))) {
        Note "Obsidian: choose another theme in Settings > Appearance in $vault."
      }
      Remove-Item -Recurse -Force -ErrorAction SilentlyContinue (J $vault '.obsidian\themes\Karchy')
    }
  }

  # T3 Code's environment theme, which `t3 theme set` sets; a window keeps one
  # picked in its own Settings > Appearance.
  function T3-Theme {
    $ErrorActionPreference = 'Continue'
    $first = & t3 theme show 2>$null | Select-Object -First 1
    if ("$first" -match '^Environment theme: "(.*)"\.$') { return $Matches[1] }
    return ''
  }
  function Found-t3code { (Have t3) -or (Test-Path (J $T3Home 'userdata') -PathType Container) }
  function Apply-t3code([string]$Id) {
    Put (J $script:Bundle "$Id\t3code.json") (J $T3Home 'userdata\themes\karchy.json')
    if (-not (Have t3)) { Note 'T3 Code: choose Karchy in Settings > Appearance.'; return }
    Remember 't3code' (T3-Theme)
    if ((Run-Quiet 't3' @('theme', 'set', 'karchy')) -ne 0) { Note 'T3 Code: choose Karchy in Settings > Appearance.' }
    if ((Test-Path (J $AppData 't3code-v2')) -or (Test-Path (J $AppData 't3code'))) {
      Note 'T3 Code: a window with a theme of its own keeps it; choose Karchy in its Settings > Appearance.'
    }
  }
  function Remove-t3code {
    $old = Recall 't3code'
    if ((Have t3) -and $null -ne $old) {
      # Only while the theme is still karchy's: one the person chose since stays.
      if ((T3-Theme) -eq 'karchy') {
        if (-not $old -or (Run-Quiet 't3' @('theme', 'set', $old)) -ne 0) { [void](Run-Quiet 't3' @('theme', 'clear')) }
      }
      Forget 't3code'
    }
    Remove-Item -Force -ErrorAction SilentlyContinue (J $T3Home 'userdata\themes\karchy.json')
  }

  function Found-claude { (Have claude) -or (Test-Path $ClaudeHome -PathType Container) }
  function Apply-claude([string]$Id) {
    # Claude Code reads its themes folder again when a file changes.
    Put (J $script:Bundle "$Id\claude.json") (J $ClaudeHome 'themes\karchy.json')
    if (-not (Json-Set (J $ClaudeHome 'settings.json') 'theme' '"custom:karchy"' 'claude')) {
      Note 'Claude Code: choose Karchy in /theme.'
    }
  }
  function Remove-claude {
    if (-not (Json-Restore (J $ClaudeHome 'settings.json') 'theme' { param($v) $v -eq 'custom:karchy' } 'claude')) {
      Note 'Claude Code: choose your theme again in /theme.'
    }
    Remove-Item -Force -ErrorAction SilentlyContinue (J $ClaudeHome 'themes\karchy.json')
  }

  # Codex's theme is tui.theme in config.toml. The line goes into its [tui]
  # table, or a [tui] table of its own at the end; a theme line there already
  # is turned off and put back on remove.
  function Found-codex { (Have codex) -or (Test-Path $CodexDir -PathType Container) }
  function Apply-codex([string]$Id) {
    $conf = J $CodexDir 'config.toml'
    Put (J $script:Bundle "$Id\codex.tmTheme") (J $CodexDir 'themes\karchy.tmTheme')
    Remove-CodexLine
    $text = if (Test-Path -LiteralPath $conf -PathType Leaf) { Read-Text $conf } else { '' }
    if ($text -match '(?m)^\s*tui\s*[.=]') {
      # tui as dotted keys or an inline table: a [tui] table can't join it.
      Note 'Codex: choose karchy in /theme.'
    } elseif ($text -match '(?m)^\s*\[\s*tui\s*\]') {
      $doc = Read-Lines $conf; $nl = $doc.Nl; $final = $doc.Final
      $out = New-Object System.Collections.Generic.List[string]
      $tui = $false; $done = $false
      foreach ($line in $doc.Lines) {
        if ($line -match '^\s*\[') { $tui = $line -match '^\s*\[\s*tui\s*\]' }
        if ($tui -and $line -match '^\s*theme\s*=') { $out.Add("# ${Mark}: $line"); continue }
        $out.Add($line)
        if ($tui -and -not $done) { $out.Add("theme = `"karchy`" # $Mark"); $done = $true }
      }
      Write-Lines $conf $out $nl $final
    } else {
      Add-Block $conf '#' 'end' @('[tui]', 'theme = "karchy"')
    }
  }
  # karchy-themes' line out of [tui], and the person's put back, unless Codex
  # (its /theme) has set another theme since.
  function Remove-CodexLine {
    $conf = J $CodexDir 'config.toml'
    Remove-Block $conf '#'
    if (-not (Test-Path -LiteralPath $conf -PathType Leaf) -or -not (Read-Text $conf).Contains($Mark)) { return }
    $doc = Read-Lines $conf; $nl = $doc.Nl; $final = $doc.Final
    $karchy = '^\s*theme\s*=\s*"karchy"'
    $other = $false; $tui = $false
    foreach ($line in $doc.Lines) {
      if ($line -match '^\s*\[') { $tui = $line -match '^\s*\[\s*tui\s*\]' }
      if ($tui -and $line -match '^\s*theme\s*=' -and -not ($line.EndsWith("# $Mark") -and $line -match $karchy)) { $other = $true }
    }
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($line in $doc.Lines) {
      if ($line.EndsWith("# $Mark")) {
        if ($line -notmatch $karchy) { $out.Add(($line -replace "\s*# $Mark$", '')) }
        continue
      }
      if ($line.StartsWith("# ${Mark}: ")) {
        if (-not $other) { $out.Add($line.Substring("# ${Mark}: ".Length)) }
        continue
      }
      $out.Add($line)
    }
    Write-Lines $conf $out $nl $final
  }
  function Remove-codex {
    Remove-CodexLine
    Remove-Item -Force -ErrorAction SilentlyContinue (J $CodexDir 'themes\karchy.tmTheme')
  }

  # OpenCode 2 keeps its theme in cli.json, as {name, mode}; OpenCode 1 in
  # tui.json, as a name.
  function OpenCode-Major {
    if (Have opencode) {
      $ErrorActionPreference = 'Continue'
      $text = (& opencode --version 2>$null | Out-String)
      if ($text -match '(\d+)') { return [int]$Matches[1] }
      return 2
    }
    if ((Test-Path (J $OpenCodeDir 'tui.json')) -and -not (Test-Path (J $OpenCodeDir 'cli.json'))) { return 1 }
    return 2
  }
  function Found-opencode { (Have opencode) -or (Test-Path $OpenCodeDir -PathType Container) }
  function Apply-opencode([string]$Id) {
    Put (J $script:Bundle "$Id\opencode.json") (J $OpenCodeDir 'themes\karchy.json')
    if ((OpenCode-Major) -lt 2) {
      if (-not (Json-Set (J $OpenCodeDir 'tui.json') 'theme' '"karchy"' 'opencode-tui')) { Note 'OpenCode: choose karchy in /theme.' }
    } else {
      $value = "{`"name`": `"karchy`", `"mode`": `"$($script:ThemeMode[$Id])`"}"
      if (-not (Json-Set (J $OpenCodeDir 'cli.json') 'theme' $value 'opencode-cli')) { Note 'OpenCode: choose karchy in /themes.' }
    }
  }
  function Remove-opencode {
    if (-not (Json-Restore (J $OpenCodeDir 'cli.json') 'theme' { param($v) (Is-Object $v) -and $v.PSObject.Properties['name'] -and $v.name -eq 'karchy' } 'opencode-cli')) {
      Note 'OpenCode: choose your theme again in /themes.'
    }
    if (-not (Json-Restore (J $OpenCodeDir 'tui.json') 'theme' { param($v) $v -eq 'karchy' } 'opencode-tui')) {
      Note 'OpenCode: choose your theme again in /theme.'
    }
    Remove-Item -Force -ErrorAction SilentlyContinue (J $OpenCodeDir 'themes\karchy.json')
  }

  function Found-pi { (Have pi) -or (Test-Path $PiDir -PathType Container) }
  function Apply-pi([string]$Id) {
    Put (J $script:Bundle "$Id\pi.json") (J $PiDir 'themes\karchy-system.json')
    if (-not (Json-Set (J $PiDir 'settings.json') 'theme' '"karchy-system"' 'pi')) {
      Note 'Pi: choose karchy-system in /settings > Theme.'
    }
  }
  function Remove-pi {
    if (-not (Json-Restore (J $PiDir 'settings.json') 'theme' { param($v) $v -eq 'karchy-system' } 'pi')) {
      Note 'Pi: choose your theme again in /settings > Theme.'
    }
    Remove-Item -Force -ErrorAction SilentlyContinue (J $PiDir 'themes\karchy-system.json')
  }

  # --------------------------------------------------------------- themes

  function Get-Bundle([string]$Channel) {
    $base = if ($env:KARCHY_THEMES_URL) { $env:KARCHY_THEMES_URL } else { "https://github.com/Nulifyer/karchy/releases/download/repo-$Channel" }
    $work = J ([IO.Path]::GetTempPath()) ("karchy-themes-" + [Guid]::NewGuid())
    New-Item -ItemType Directory -Path $work | Out-Null
    $script:Work = $work
    $zip = J $work 'karchy-themes.zip'
    Write-Host "Getting karchy's themes..."
    try {
      if ($base -match '^https?://') {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $ProgressPreference = 'SilentlyContinue'
        Invoke-WebRequest -UseBasicParsing -Uri "$base/karchy-themes.zip" -OutFile $zip
      } else {
        Copy-Item (J $base 'karchy-themes.zip') $zip
      }
      Expand-Archive -Path $zip -DestinationPath $work
    } catch {
      Fail "could not get $base/karchy-themes.zip: $($_.Exception.Message)"
    }
    $script:Bundle = J $work 'karchy-themes'
    $tsv = J $script:Bundle 'themes.tsv'
    if (-not (Test-Path $tsv)) { Fail 'the download has no themes in it' }
    $ids = @()
    foreach ($row in (Get-Content $tsv -Encoding UTF8)) {
      $id, $name, $mode = $row -split "`t"
      $ids += $id
      $script:ThemeName[$id] = $name
      $script:ThemeMode[$id] = $mode
    }
    $script:ThemeIds = $ids
  }

  # ---------------------------------------------------------- choices

  function Read-Choices {
    $saved = @{ theme = ''; name = ''; apps = @(); channel = '' }
    if (Test-Path $Choices) {
      foreach ($line in (Get-Content $Choices -Encoding UTF8)) {
        $key, $value = $line -split '=', 2
        if ($key -eq 'apps') { $saved.apps = @($value -split ' ' | Where-Object { $_ }) }
        elseif ($saved.ContainsKey($key)) { $saved[$key] = $value }
      }
    }
    return $saved
  }
  function Write-Choices([string]$Id, [string[]]$Ids, [string]$Channel) {
    New-Item -ItemType Directory -Force -Path $State | Out-Null
    Write-Text $Choices "theme=$Id`nname=$($script:ThemeName[$Id])`napps=$($Ids -join ' ')`nchannel=$Channel`n"
  }
  function App-Names($Ids) { ($Ids | ForEach-Object { if ($AppName.ContainsKey($_)) { $AppName[$_] } else { $_ } }) -join ', ' }

  # ---------------------------------------------------------- prompts

  # Whether this window draws a theme's colours: 'truecolor' or 'none'.
  # Windows Terminal and Windows 10's own console window (version 1703 or
  # newer) draw them. An older console, the ISE and output that isn't a window
  # leave them out, unless KARCHY_THEMES_COLOR says it for the window; NO_COLOR
  # always does.
  function Color-Mode {
    if ($env:NO_COLOR) { return 'none' }
    $want = $env:KARCHY_THEMES_COLOR
    if ($want -eq 'truecolor' -or $want -eq 'none') { return $want }
    try {
      if ([Console]::IsOutputRedirected -or -not $Host.UI.SupportsVirtualTerminal) { return 'none' }
    } catch { return 'none' }
    if ($env:OS -eq 'Windows_NT') {
      if ([Environment]::OSVersion.Version.Build -ge 15063) { return 'truecolor' } else { return 'none' }
    }
    if ($env:COLORTERM -eq 'truecolor' -or $env:COLORTERM -eq '24bit') { return 'truecolor' }
    return 'none'
  }

  # Each theme's colours from its colors.tsv, in $script:Palette[<id>]; false
  # when the download lacks a colour the list and the sample draw.
  function Read-Colours {
    $shown = @('background', 'foreground', 'accent', 'lighter_background', 'muted', 'dark_foreground') + (0..15 | ForEach-Object { "color$_" }) +
      @('code_keyword', 'code_function', 'code_string', 'code_operator', 'code_value')
    foreach ($id in $script:ThemeIds) {
      $file = J $script:Bundle "$id\colors.tsv"
      if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { return $false }
      $colours = @{}
      foreach ($row in (Get-Content -LiteralPath $file -Encoding UTF8)) {
        $key, $value = $row -split "`t"
        if ($value -match '^#[0-9a-fA-F]{6}$') { $colours[$key] = $value }
      }
      foreach ($key in $shown) { if (-not $colours.ContainsKey($key)) { return $false } }
      $script:Palette[$id] = $colours
    }
    return $true
  }

  # The escape sequence that sets a colour: Paint 38 '#81a1c1' for text, 48
  # for the background.
  function Paint([int]$Kind, [string]$Hex) {
    '{0}{1};2;{2};{3};{4}m' -f $Csi, $Kind, [Convert]::ToInt32($Hex.Substring(1, 2), 16),
      [Convert]::ToInt32($Hex.Substring(3, 2), 16), [Convert]::ToInt32($Hex.Substring(5, 2), 16)
  }

  # A theme at a glance, 11 characters wide: its text on its background, then
  # its accent, red, yellow, green, cyan, blue and magenta.
  function Swatch([string]$Id) {
    $c = $script:Palette[$Id]
    $out = (Paint 48 $c['background']) + (Paint 38 $c['foreground']) + ' Aa '
    foreach ($key in @('accent', 'color1', 'color3', 'color2', 'color6', 'color4', 'color5')) { $out += (Paint 48 $c[$key]) + ' ' }
    return $out + "${Csi}0m"
  }

  # One line of the sample, filled out to the sample's width: its background,
  # then a colour and the text in it, over and over.
  function Sample-Line([string]$Id, [string]$Back, [string[]]$Parts) {
    $c = $script:Palette[$Id]
    $out = Paint 48 $c[$Back]
    $length = 0
    for ($i = 0; $i + 1 -lt $Parts.Count; $i += 2) {
      $out += (Paint 38 $c[$Parts[$i]]) + $Parts[$i + 1]
      $length += $Parts[$i + 1].Length
    }
    Write-Host ('  ' + $out + (' ' * ($SampleWidth - $length)) + "${Csi}0m")
  }

  # A theme as its apps show it: a few lines of code coloured as VS Code colours
  # them, an editor's status line, and the 16 colours a terminal gets.
  function Show-Sample([string]$Id) {
    $c = $script:Palette[$Id]
    Write-Host ''
    Sample-Line $Id 'background' @('muted', '  1 ', 'muted', '# Say hello to someone')
    Sample-Line $Id 'background' @('muted', '  2 ', 'code_keyword', 'def ', 'code_function', 'greet', 'dark_foreground', '(', 'foreground', 'name', 'dark_foreground', '):')
    Sample-Line $Id 'background' @('muted', '  3 ', 'code_keyword', '    return ', 'code_string', '"Hello, "', 'code_operator', ' + ', 'foreground', 'name')
    Sample-Line $Id 'lighter_background' @('foreground', '  4 ', 'code_function', 'print', 'dark_foreground', '(', 'code_function', 'greet', 'dark_foreground', '(',
      'code_string', '"karchy"', 'dark_foreground', '), ', 'code_value', '42', 'dark_foreground', ')')
    $out = (Paint 48 $c['color4']) + (Paint 38 $c['background']) + "${Csi}1m NORMAL ${Csi}22m" + (Paint 48 $c['foreground']) + ' hello.py'
    Write-Host ('  ' + $out + (' ' * ($SampleWidth - 17)) + "${Csi}0m")
    $out = (Paint 48 $c['background']) + '    '
    foreach ($n in 0..15) { $out += (Paint 48 $c["color$n"]) + '  ' }
    Write-Host ('  ' + $out + (Paint 48 $c['background']) + (' ' * ($SampleWidth - 36)) + "${Csi}0m")
  }

  # The themes to choose from. In colour each has its colours before its name,
  # which show a light theme as the word does without them.
  function Show-Themes {
    Write-Host ''
    Write-Host 'Themes (pictures of each: https://github.com/Nulifyer/karchy/tree/main/themes)'
    $ids = $script:ThemeIds
    $colour = $script:Color -ne 'none'
    $labels = @(foreach ($id in $ids) {
      if (-not $colour -and $script:ThemeMode[$id] -eq 'light') { "$($script:ThemeName[$id]) (light)" } else { $script:ThemeName[$id] }
    })
    # Each column as wide as the longest name, so every name lines up, and as
    # many columns (up to 3) as the window has room for.
    $width = ($labels | Measure-Object -Property Length -Maximum).Maximum
    $lead = if ($colour) { 12 } else { 0 }
    $screen = 80
    try { if ($Host.UI.RawUI.WindowSize.Width -gt 0) { $screen = $Host.UI.RawUI.WindowSize.Width } } catch { }
    $cols = [Math]::Max(1, [Math]::Min(3, [Math]::Floor($screen / ($width + $lead + 5))))
    $rows = [Math]::Ceiling($ids.Count / $cols)
    for ($r = 0; $r -lt $rows; $r++) {
      $line = ''
      for ($c = 0; $c -lt $cols; $c++) {
        $i = $c * $rows + $r
        if ($i -ge $ids.Count) { continue }
        $line += ('{0,3} ' -f ($i + 1))
        if ($colour) { $line += (Swatch $ids[$i]) + ' ' }
        $line += $labels[$i].PadRight($width) + ' '
      }
      Write-Host $line.TrimEnd()
    }
  }

  # The theme the person chooses. In colour the theme is shown in a sample
  # first, to use or to go back from; nothing is written until then.
  function Choose-Theme {
    $script:Color = Color-Mode
    if ($script:Color -ne 'none' -and -not (Read-Colours)) { $script:Color = 'none' }
    Show-Themes
    $ids = $script:ThemeIds
    while ($true) {
      $answer = (Read-Host 'Theme').Trim()
      $n = 0
      if ([int]::TryParse($answer, [ref]$n) -and $n -ge 1 -and $n -le $ids.Count) { $id = $ids[$n - 1] }
      elseif ($script:ThemeName.ContainsKey($answer)) { $id = $answer }
      else { Write-Host "Type the theme's number."; continue }
      if ($script:Color -eq 'none') { return $id }
      Show-Sample $id
      while ($true) {
        $answer = (Read-Host "Use $($script:ThemeName[$id])? [Y/n]").Trim().ToLower()
        if ($answer -eq '' -or $answer -eq 'y' -or $answer -eq 'yes') { return $id }
        if ($answer -eq 'n' -or $answer -eq 'no') { Show-Themes; break }
        Write-Host 'Type y or n.'
      }
    }
  }

  function Choose-Apps {
    Write-Host ''
    Write-Host 'Apps (* is on this computer)'
    $found = @()
    for ($i = 0; $i -lt $AppIds.Count; $i++) {
      $app = $AppIds[$i]
      $star = ' '
      if (& "Found-$app") { $found += $app; $star = '*' }
      Write-Host (' {0} {1,2} {2}' -f $star, ($i + 1), $AppName[$app])
    }
    while ($true) {
      $answer = (Read-Host 'Apps (numbers like 1 3 5; Enter for the ones with *)').Trim()
      if (-not $answer) {
        if ($found) { return $found }
        Write-Host "None of these apps is on this computer; type the numbers of the ones to theme."
        continue
      }
      $picked = @()
      foreach ($word in ($answer -split '[ ,]+')) {
        $n = 0
        if ([int]::TryParse($word, [ref]$n) -and $n -ge 1 -and $n -le $AppIds.Count) { $picked += $AppIds[$n - 1] } else { $picked = @(); break }
      }
      if ($picked) { return @($picked | Select-Object -Unique) }
      Write-Host "Type the apps' numbers, with spaces between them."
    }
  }

  # ---------------------------------------------------------- actions

  function Apply-Theme([string]$Id, [string[]]$Ids, $Saved, [string]$Channel) {
    if (-not $script:ThemeName.ContainsKey($Id)) { Fail "there is no theme `"$Id`"; the list action shows them" }
    foreach ($app in $Ids) { if ($AppIds -notcontains $app) { Fail "there is no app `"$app`"; the list action shows them" } }
    foreach ($app in $Saved.apps) { if ($Ids -notcontains $app -and $AppIds -contains $app) { & "Remove-$app" } }
    Tidy-Created
    # Noted before any app is touched, so remove finds every one even when one
    # stops this run partway.
    Write-Choices $Id $Ids $Channel
    Write-Host ''
    Write-Host "Karchy's $($script:ThemeName[$Id]) theme in:"
    foreach ($app in $Ids) {
      & "Apply-$app" $Id
      Write-Host "  $($AppName[$app])"
    }
    foreach ($text in $script:Notes) { Write-Host $text }
    Write-Host 'Apps that are open take it when they start again. Run this again to update the theme.'
  }

  function Remove-All($Saved) {
    if (-not $Saved.theme) { Write-Host 'No app here has a karchy theme.'; return }
    foreach ($app in $Saved.apps) { if ($AppIds -contains $app) { & "Remove-$app" } }
    Tidy-Created
    Remove-Item -Force -ErrorAction SilentlyContinue $Choices
    foreach ($dir in @((J $State 'previous'), $State)) {
      if ((Test-Path $dir) -and -not (Get-ChildItem -Force $dir)) { Remove-Item -Force $dir }
    }
    Write-Host "Karchy's theme is out of: $(App-Names $Saved.apps)."
    foreach ($text in $script:Notes) { Write-Host $text }
  }

  # ------------------------------------------------------------- main

  $script:Work = $null
  try {
    $saved = Read-Choices
    $channel = if ($Nightly) { 'nightly' } else { $Released }
    $Apps = @($Apps | ForEach-Object { $_ -split ',' } | Where-Object { $_ })

    switch ($Action) {
      'list' {
        Get-Bundle $channel
        Write-Host 'Themes:'
        foreach ($id in $script:ThemeIds) { Write-Host ('  {0,-22} {1}' -f $id, $script:ThemeName[$id]) }
        Write-Host 'Apps:'
        foreach ($app in $AppIds) { Write-Host ('  {0,-22} {1}' -f $app, $AppName[$app]) }
        return
      }
      'remove' { Remove-All $saved; return }
      'update' {
        if (-not $saved.theme) { Fail 'no app here has a karchy theme; run it without update to choose one' }
        Get-Bundle $channel
        Apply-Theme $saved.theme $saved.apps $saved $channel
        return
      }
      '' { }
      default { Fail "there is no action `"$Action`"; use update, remove or list" }
    }

    # Run with nothing: the theme it has can be updated, changed or removed.
    if (-not $Theme -and -not $Apps -and $saved.theme) {
      $name = if ($saved.name) { $saved.name } else { $saved.theme }
      Write-Host "Karchy's $name theme is in: $(App-Names $saved.apps)."
      Write-Host '  1 Update it'
      Write-Host '  2 Choose another theme or other apps'
      Write-Host '  3 Remove it'
      while ($true) {
        $answer = (Read-Host 'Choice [1]').Trim()
        if ($answer -eq '' -or $answer -eq '1') { Get-Bundle $channel; Apply-Theme $saved.theme $saved.apps $saved $channel; return }
        if ($answer -eq '2') { break }
        if ($answer -eq '3') { Remove-All $saved; return }
        Write-Host 'Type 1, 2 or 3.'
      }
    }

    Get-Bundle $channel
    if (-not $Theme) { $Theme = Choose-Theme }
    if (-not $Apps) { $Apps = @(Choose-Apps) }
    Apply-Theme $Theme $Apps $saved $channel
  } catch {
    Write-Host $_.Exception.Message -ForegroundColor Red
    $script:KarchyThemesFailed = $true
  } finally {
    if ($script:Work) { Remove-Item -Recurse -Force -ErrorAction SilentlyContinue $script:Work }
  }
}

# Run as a file (-File, or & .\karchy-themes.ps1), a failure is its exit code.
# Through irm | iex it runs in the person's own window, which exit would close.
if ($MyInvocation.MyCommand.CommandType -eq 'ExternalScript' -and $MyInvocation.MyCommand.Name -eq 'karchy-themes.ps1' -and
    (Get-Variable -Name KarchyThemesFailed -Scope Script -ValueOnly -ErrorAction SilentlyContinue)) {
  exit 1
}
