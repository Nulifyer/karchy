<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>name</key><string>Karchy</string>
  <key>settings</key>
  <array>
    <dict><key>settings</key><dict>
      <key>foreground</key><string>{{ foreground }}</string>
      <key>caret</key><string>{{ bright_foreground }}</string>
      <key>selection</key><string>{{ selection_background }}</string>
      <key>lineHighlight</key><string>{{ mix background foreground 6% }}</string>
    </dict></dict>
    <dict>
      <key>scope</key><string>codex.accent</string>
      <key>settings</key><dict><key>foreground</key><string>{{ accent }}</string></dict>
    </dict>
    <dict>
      <key>scope</key><string>codex.secondary</string>
      <key>settings</key><dict><key>foreground</key><string>{{ muted }}</string></dict>
    </dict>
    <dict>
      <key>scope</key><string>codex.info</string>
      <key>settings</key><dict><key>foreground</key><string>{{ cyan }}</string></dict>
    </dict>
    <dict>
      <key>scope</key><string>codex.success</string>
      <key>settings</key><dict><key>foreground</key><string>{{ green }}</string></dict>
    </dict>
    <dict>
      <key>scope</key><string>codex.warning</string>
      <key>settings</key><dict><key>foreground</key><string>{{ yellow }}</string></dict>
    </dict>
    <dict>
      <key>scope</key><string>codex.danger</string>
      <key>settings</key><dict><key>foreground</key><string>{{ red }}</string></dict>
    </dict>
    <dict>
      <key>scope</key><string>comment, punctuation.definition.comment</string>
      <key>settings</key><dict><key>foreground</key><string>{{ muted }}</string></dict>
    </dict>
    <dict>
      <key>scope</key><string>string, punctuation.definition.string</string>
      <key>settings</key><dict><key>foreground</key><string>{{ green }}</string></dict>
    </dict>
    <dict>
      <key>scope</key><string>constant.numeric, constant.language</string>
      <key>settings</key><dict><key>foreground</key><string>{{ orange }}</string></dict>
    </dict>
    <dict>
      <key>scope</key><string>constant.character, constant.other</string>
      <key>settings</key><dict><key>foreground</key><string>{{ cyan }}</string></dict>
    </dict>
    <dict>
      <key>scope</key><string>keyword, storage.type.function, storage.type.class</string>
      <key>settings</key><dict><key>foreground</key><string>{{ bright_magenta }}</string></dict>
    </dict>
    <dict>
      <key>scope</key><string>storage.modifier</string>
      <key>settings</key><dict><key>foreground</key><string>{{ yellow }}</string></dict>
    </dict>
    <dict>
      <key>scope</key><string>keyword.operator, punctuation.accessor</string>
      <key>settings</key><dict><key>foreground</key><string>{{ bright_blue }}</string></dict>
    </dict>
    <dict>
      <key>scope</key><string>storage.type, entity.name.type, entity.name.class, support.class, entity.name.tag</string>
      <key>settings</key><dict><key>foreground</key><string>{{ yellow }}</string></dict>
    </dict>
    <dict>
      <key>scope</key><string>support.type</string>
      <key>settings</key><dict><key>foreground</key><string>{{ foreground }}</string></dict>
    </dict>
    <dict>
      <key>scope</key><string>entity.name.function, meta.function-call, entity.name.namespace</string>
      <key>settings</key><dict><key>foreground</key><string>{{ blue }}</string></dict>
    </dict>
    <dict>
      <key>scope</key><string>support.function, variable.parameter, variable.other.property</string>
      <key>settings</key><dict><key>foreground</key><string>{{ cyan }}</string></dict>
    </dict>
    <dict>
      <key>scope</key><string>variable</string>
      <key>settings</key><dict><key>foreground</key><string>{{ foreground }}</string></dict>
    </dict>
    <dict>
      <key>scope</key><string>punctuation</string>
      <key>settings</key><dict><key>foreground</key><string>{{ dark_foreground }}</string></dict>
    </dict>
    <dict>
      <key>scope</key><string>invalid, token.error</string>
      <key>settings</key><dict><key>foreground</key><string>{{ red }}</string></dict>
    </dict>
    <dict>
      <key>scope</key><string>markup.heading, entity.name.section</string>
      <key>settings</key><dict><key>foreground</key><string>{{ blue }}</string><key>fontStyle</key><string>bold</string></dict>
    </dict>
    <dict>
      <key>scope</key><string>markup.bold</string>
      <key>settings</key><dict><key>fontStyle</key><string>bold</string></dict>
    </dict>
    <dict>
      <key>scope</key><string>markup.italic</string>
      <key>settings</key><dict><key>fontStyle</key><string>italic</string></dict>
    </dict>
    <dict>
      <key>scope</key><string>markup.underline.link</string>
      <key>settings</key><dict><key>foreground</key><string>{{ cyan }}</string></dict>
    </dict>
    <dict>
      <key>scope</key><string>markup.raw, markup.inline.raw</string>
      <key>settings</key><dict><key>foreground</key><string>{{ green }}</string></dict>
    </dict>
    <dict>
      <key>scope</key><string>markup.quote</string>
      <key>settings</key><dict><key>foreground</key><string>{{ muted }}</string></dict>
    </dict>
    <dict>
      <key>scope</key><string>markup.inserted</string>
      <key>settings</key><dict>
        <key>foreground</key><string>{{ green }}</string>
        <key>background</key><string>{{ mix background green 15% }}</string>
      </dict>
    </dict>
    <dict>
      <key>scope</key><string>markup.deleted</string>
      <key>settings</key><dict>
        <key>foreground</key><string>{{ red }}</string>
        <key>background</key><string>{{ mix background red 15% }}</string>
      </dict>
    </dict>
    <dict>
      <key>scope</key><string>markup.changed</string>
      <key>settings</key><dict><key>foreground</key><string>{{ yellow }}</string></dict>
    </dict>
    <dict>
      <key>scope</key><string>meta.diff.range, meta.diff.header</string>
      <key>settings</key><dict><key>foreground</key><string>{{ cyan }}</string></dict>
    </dict>
  </array>
</dict>
</plist>
